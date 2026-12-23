import AppKit

/// The lock itself: turns blocking on and off and decides what each blocked key or
/// click does. Nothing on screen reacts to typing; only these do something:
/// - the Lockjaw password, typed anywhere: unlocks;
/// - a click on the invisible bottom-right corner spot: Touch ID / Mac password panel;
/// - Cmd+Space or a click on the Spotlight menu bar icon: the Surprise fake search;
/// - a click on a Dock icon or a Stage Manager thumbnail: the Surprise reveal.
final class LockController: InputBlockerDelegate {
    enum State {
        case unlocked
        case locked
    }

    enum UnlockMethod: String {
        case appPassword = "app-password"
        case touchID = "touch-id"
        case macPassword = "mac-password"
        case safetyTimer = "safety-timer"
    }

    enum LockFailure {
        case noPassword
        case noAccessibility
    }

    private(set) var state = State.unlocked {
        didSet { onStateChange?(state) }
    }
    var onStateChange: ((State) -> Void)?
    /// Set when the app starts and after every password change.
    var record: PasswordRecord?
    var safetyUnlockAfter: TimeInterval?

    private let blocker = InputBlocker()
    private let overlay = LockOverlay()
    private let unlockPanel = UnlockPanel()
    private let touchID = TouchIDUnlock()
    private let searchPanel = SurpriseSearchPanel()
    private let reveal = SurpriseReveal()
    private let clickSign = ClickSign()
    private let cornerLock = CornerLock()
    private let cover = PrivacyCover()
    /// Real pointer or keyboard use the blocker doesn't see (pointer moves), as uptime seconds;
    /// set by the app (from its idle watcher).
    var lastRealActivity: () -> TimeInterval = { 0 }
    /// While locked: checks whether the black cover's blackout should be on.
    private var blackoutTimer: Timer?
    /// The blackout's countdown starts here at the latest (the lock, a wake, the end of
    /// macOS's lock screen), even without input since.
    private var blackoutCountFrom: TimeInterval = 0
    /// The apps the fake search lists (loaded by the app at launch).
    let appCatalog = AppCatalog()

    private var matcher: PasswordMatcher?
    private var macPasswordTyped = ""
    private var checkingMacPassword = false
    private var wrongMacPasswordTries = 0
    private var macPasswordPausedUntil: TimeInterval = 0
    private var panelTimeout: DispatchWorkItem?
    private var touchIDTimeout: DispatchWorkItem?
    private var systemObservers: [NSObjectProtocol] = []

    /// Sleep and macOS's own lock screen: Lockjaw stays locked through both. While the
    /// macOS lock screen is up it lets everything through (that screen needs clicks and
    /// its own Touch ID), and after the owner logs back in it is still locked.
    func watchSystemLock() {
        let distributed = DistributedNotificationCenter.default()
        systemObservers.append(distributed.addObserver(
            forName: Notification.Name(Config.systemScreenLockedNotification), object: nil,
            queue: .main) { [weak self] _ in self?.systemLockChanged(locked: true) })
        systemObservers.append(distributed.addObserver(
            forName: Notification.Name(Config.systemScreenUnlockedNotification), object: nil,
            queue: .main) { [weak self] _ in self?.systemLockChanged(locked: false) })
        systemObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.syncSystemLock()
            self?.blocker.ensureEnabled()
            // The key that woke the Mac may never reach the lock: count the wake as use.
            self?.blackoutCountFrom = ProcessInfo.processInfo.systemUptime
        })
    }

    /// Whether macOS's own lock screen is up, read from the login session itself (the
    /// notifications above can arrive late; a wrong "still locked" would let input through).
    private var systemScreenIsLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    private var systemLockRecheck: Timer?

    /// Pauses only while macOS's lock screen is really up, and re-reads that every second
    /// while paused, so a missed "unlocked" notice can never leave the lock open.
    private func syncSystemLock() {
        let locked = systemScreenIsLocked
        blocker.isPaused = locked
        systemLockRecheck?.invalidate()
        systemLockRecheck = nil
        guard locked else { return }
        systemLockRecheck = Timer.scheduledTimer(withTimeInterval: Config.systemLockRecheckSeconds,
                                                 repeats: true) { [weak self] _ in
            guard let self, !self.systemScreenIsLocked else { return }
            self.syncSystemLock()
            self.blocker.ensureEnabled()
            log.notice("system.screen locked=false source=recheck")
        }
    }

    private func systemLockChanged(locked: Bool) {
        syncSystemLock()
        guard state == .locked else { return }
        log.notice("system.screen locked=\(locked, privacy: .public) real=\(self.blocker.isPaused, privacy: .public)")
        if locked {
            touchID.cancel()
            touchIDTimeout?.cancel()
            closeUnlockPanel()
            closeSearch()
        } else {
            blocker.ensureEnabled()
        }
    }
    private var lockSession = 0

    private var searchQuery = ""
    private var searchResults: [AppCatalog.Entry] = []
    private var searchSelection = 0
    private var searchTimeout: DispatchWorkItem?

    init() {
        blocker.delegate = self
        unlockPanel.onClose = { [weak self] in self?.closeUnlockPanel() }
        searchPanel.onPick = { [weak self] index in self?.pickSearchResult(index) }
    }

    var canLock: Bool { record != nil && Permissions.accessibility }

    @discardableResult
    func lock() -> LockFailure? {
        guard state == .unlocked, !quitting else { return nil }
        guard let record else { return .noPassword }
        guard blocker.start() else { return .noAccessibility }
        endPreview()
        matcher = PasswordMatcher(record: record)
        lockSession += 1
        syncSystemLock()
        state = .locked
        if AppSettings.shared.coverWhileLocked { cover.show(black: AppSettings.shared.coverBlack) }
        startBlackoutWatch()
        let corner = AppSettings.shared.showCornerLock ? cornerLock.centre : nil
        let session = lockSession
        overlay.playLock(toward: corner) { [weak self] in
            guard let self else { return }
            guard self.state == .locked, self.lockSession == session,
                  AppSettings.shared.showCornerLock else {
                log.notice("corner.skipped locked=\(self.state == .locked, privacy: .public) sameLock=\(self.lockSession == session, privacy: .public) setting=\(AppSettings.shared.showCornerLock, privacy: .public)")
                return
            }
            self.cornerLock.show()
        }
        if Permissions.secureTypingIsOn {
            log.warning("lock.secure-typing-on keys-may-pass")
        }
        log.notice("lock.started")
        scheduleSafetyUnlock()
        return nil
    }

    /// Quitting (a kill signal, logout, restart): keys and clicks go through at once and no new
    /// lock starts (putting lid settings back may take a while before the app ends).
    func releaseInputForQuit() {
        quitting = true
        blocker.stopNow()
        // And the screen can be seen: the blackout's brightness comes back now (not after the lid
        // settings' pmset waits; a shut lid's own dark screen stays the lid's).
        blackoutTimer?.invalidate()
        blackoutTimer = nil
        ScreenDimmer.shared.setBlackout(false)
        cover.hideAtOnce()
    }
    private var quitting = false

    func unlock(_ method: UnlockMethod) {
        guard state == .locked else { return }
        blocker.stop()
        matcher?.clear()
        matcher = nil
        touchID.cancel()
        touchIDTimeout?.cancel()
        clearMacPassword()
        panelTimeout?.cancel()
        unlockPanel.hide()
        closeSearch()
        reveal.hide()
        clickSign.hide()
        let corner = cornerLock.shownCentre
        cornerLock.hide()
        stopBlackoutWatch()
        cover.hide()
        overlay.playUnlock(from: corner)
        state = .unlocked
        log.notice("lock.ended method=\(method.rawValue, privacy: .public)")
    }

    // MARK: Blackout

    /// The lid was opened: like a wake, it counts as use (the screen just came back).
    func lidOpened() { blackoutCountFrom = ProcessInfo.processInfo.systemUptime }

    private func startBlackoutWatch() {
        blackoutCountFrom = ProcessInfo.processInfo.systemUptime
        blackoutTimer?.invalidate()
        blackoutTimer = nil
        // Only with the black cover and a delay (settings can't change while locked). Its panels
        // may come later (no screen at lock time): each check asks whether it's up.
        let settings = AppSettings.shared
        guard settings.coverWhileLocked, settings.coverBlack, settings.blackoutDelaySeconds > 0 else { return }
        // Common modes: it also runs while a menu is open.
        let timer = Timer(timeInterval: Config.blackoutCheckSeconds, repeats: true) { [weak self] _ in
            self?.checkBlackout()
        }
        timer.tolerance = Config.blackoutCheckSeconds * Config.timerToleranceFraction   // (a locked Mac may sit for hours)
        RunLoop.main.add(timer, forMode: .common)
        blackoutTimer = timer
    }

    private func stopBlackoutWatch() {
        blackoutTimer?.invalidate()
        blackoutTimer = nil
        ScreenDimmer.shared.setBlackout(false)
    }

    private func checkBlackout() {
        // While macOS's own lock screen is up, input isn't seen here: its end counts as use
        // (a Touch ID login makes no key press), so the cover shows before going dark.
        if blocker.isPaused { blackoutCountFrom = ProcessInfo.processInfo.systemUptime }
        let lastInput = max(blackoutCountFrom, blocker.lastHardwareInput, lastRealActivity())
        // Not while macOS's own lock screen is up (Lockjaw lets everything through then), nor
        // while the unlock panel or Touch ID waits for the owner.
        let dark = BlackoutRules.shouldBeDark(
            locked: state == .locked && !blocker.isPaused && !unlockPanel.isVisible && !touchID.isListening,
            blackCoverShown: cover.isBlackShown,
            delaySeconds: AppSettings.shared.blackoutDelaySeconds,
            secondsSinceInput: ProcessInfo.processInfo.systemUptime - lastInput)
        ScreenDimmer.shared.setBlackout(dark)
    }

    // MARK: InputBlockerDelegate

    func blockedKeyDown(_ event: CGEvent, shiftHeld: Bool) {
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let action = KeyEntry.action(keyCode: keyCode,
                                     shift: flags.contains(.maskShift) || shiftHeld,
                                     command: flags.contains(.maskCommand),
                                     control: flags.contains(.maskControl),
                                     isRepeat: isRepeat)
        if matcher?.handle(action) == true {
            unlock(.appPassword)
            return
        }
        // Esc closes macOS's Touch ID window (its Cancel button can't be clicked while locked).
        if case .cancel = action, !unlockPanel.isVisible {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.touchID.isListening else { return }
                self.touchID.cancel()
                self.touchIDTimeout?.cancel()
                log.notice("touchid.closed reason=esc")
            }
        }
        let isSearchShortcut = keyCode == KeyCodes.space && flags.contains(.maskCommand) && !isRepeat
        if unlockPanel.isVisible {
            typeIntoUnlockPanel(event, action: action)
        } else if isSearchShortcut {
            searchPanel.isVisible ? closeSearch() : openSearch(on: Glass.activeScreen)
        } else if searchPanel.isVisible {
            typeIntoSearch(event, keyCode: keyCode, action: action)
        }
    }

    func blockedClick(at location: CGPoint) {
        if let screen = screenWithCornerSpot(at: location) {
            openUnlockPanel(on: screen)
            return
        }
        guard !unlockPanel.isVisible else { return }
        let target = AppSettings.shared.surpriseEnabled ? ClickTarget.at(location) : .other
        switch target {
        case .spotlightIcon:
            openSearch(on: Glass.activeScreen)
        case .dock, .stageManager:
            closeSearch()
            showReveal()
        case .other:
            showClickSign()
        }
    }

    /// Runs on the next turn of the run loop: this is called from inside the input catcher,
    /// which must return at once or macOS switches it off for being slow.
    private func showClickSign() {
        guard AppSettings.shared.showClickSign else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.state == .locked else { return }
            self.clickSign.show(at: NSEvent.mouseLocation)
        }
    }

    func allowedClickRects() -> [CGRect] {
        // macOS's Touch ID window too, so its Cancel and "Use Mac Password…" can be clicked.
        [unlockPanel.clickArea, searchPanel.clickArea].compactMap { $0 } + touchID.windowRects
    }

    func powerKeyPressed() {
        listenForTouchID(reason: "power-key")
    }

    /// Starts Touch ID without the panel: the owner just rests a finger on the button.
    /// Runs on the next turn of the run loop (called from inside the input catcher).
    private func listenForTouchID(reason: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.state == .locked, !self.unlockPanel.isVisible,
                  !self.blocker.isPaused, !self.touchID.isListening,
                  self.touchID.isAvailable else { return }
            log.notice("touchid.listen reason=\(reason, privacy: .public)")
            let session = self.lockSession
            self.touchID.start(onSuccess: { [weak self] in self?.unlock(.touchID) },
                               onFallback: { [weak self] in self?.openUnlockPanel(on: Glass.activeScreen) })
            self.touchIDTimeout?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.lockSession == session, !self.unlockPanel.isVisible else { return }
                self.touchID.cancel()
            }
            self.touchIDTimeout = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Config.touchIDListenSeconds, execute: work)
        }
    }

    // MARK: Touch ID / Mac password panel

    private func screenWithCornerSpot(at location: CGPoint) -> NSScreen? {
        NSScreen.screens.first {
            CornerSpot.rect(screen: Glass.quartzRect($0.frame), size: Config.cornerSpotSize)
                .contains(location)
        }
    }

    private func openUnlockPanel(on screen: NSScreen?) {
        guard state == .locked, !unlockPanel.isVisible else { return }
        closeSearch()
        clearMacPassword()
        let hasTouchID = touchID.isAvailable
        log.notice("unlock.panel opened touchid=\(hasTouchID, privacy: .public)")
        unlockPanel.show(on: screen, touchIDAvailable: hasTouchID)
        if hasTouchID {
            // In the panel already: "Use Mac Password…" just leaves the panel's password box.
            touchID.start(onSuccess: { [weak self] in self?.unlock(.touchID) }, onFallback: {})
        }
        restartPanelTimeout()
    }

    private func closeUnlockPanel() {
        touchID.cancel()
        clearMacPassword()
        panelTimeout?.cancel()
        unlockPanel.hide()
    }

    private func restartPanelTimeout() {
        panelTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.closeUnlockPanel() }
        panelTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.unlockPanelSeconds, execute: work)
    }

    // MARK: Surprise fake search

    private func openSearch(on screen: NSScreen?) {
        guard state == .locked, AppSettings.shared.surpriseEnabled else { return }
        searchQuery = ""
        searchResults = []
        searchSelection = 0
        searchPanel.show(on: screen)
        restartSearchTimeout()
    }

    private func closeSearch() {
        searchTimeout?.cancel()
        searchQuery = ""
        searchResults = []
        searchPanel.hide()
    }

    private func typeIntoSearch(_ event: CGEvent, keyCode: UInt16, action: KeyAction) {
        restartSearchTimeout()
        switch (keyCode, action) {
        case (KeyCodes.downArrow, _):
            searchSelection = min(searchSelection + 1, max(searchResults.count - 1, 0))
        case (KeyCodes.upArrow, _):
            searchSelection = max(searchSelection - 1, 0)
        case (_, .cancel):
            closeSearch()
            return
        case (_, .submit):
            pickSearchResult(searchSelection)
            return
        case (_, .removeLast):
            if !searchQuery.isEmpty { searchQuery.removeLast() }
            refreshSearchResults()
        case (_, .add):
            guard let text = typedText(event) else { return }
            searchQuery += text
            refreshSearchResults()
        default:
            return
        }
        searchPanel.update(query: searchQuery, results: searchResults, selected: searchSelection,
                           icon: appCatalog.icon(for:))
    }

    private func refreshSearchResults() {
        searchResults = appCatalog.search(searchQuery)
        searchSelection = 0
    }

    /// Whatever they pick, no app opens: the reveal shows instead.
    private func pickSearchResult(_ index: Int) {
        guard searchPanel.isVisible, !searchQuery.isEmpty else { return }
        let picked = searchResults.indices.contains(index) ? searchResults[index].name : "none"
        closeSearch()
        showReveal()
        log.notice("surprise.revealed picked=\(picked, privacy: .public)")
    }

    private func showReveal() {
        reveal.show(text: SurpriseText.display(AppSettings.shared.surpriseText))
    }

    private func restartSearchTimeout() {
        searchTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.closeSearch() }
        searchTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.surpriseSearchSeconds, execute: work)
    }

    // MARK: Mac password fallback

    private func typeIntoUnlockPanel(_ event: CGEvent, action: KeyAction) {
        restartPanelTimeout()
        if action == .cancel {
            closeUnlockPanel()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard !checkingMacPassword, now >= macPasswordPausedUntil else { return }
        switch action {
        case .removeLast:
            if !macPasswordTyped.isEmpty { macPasswordTyped.removeLast() }
        case .submit:
            submitMacPassword()
            return
        case .add:
            // Only real typing keys (no Command/Control, repeats, F-keys or arrows).
            guard let text = typedText(event) else { return }
            macPasswordTyped += text
        case .cancel, .ignore:
            return
        }
        unlockPanel.setTypedCount(macPasswordTyped.count)
    }

    private func submitMacPassword() {
        guard !macPasswordTyped.isEmpty else { return }
        let candidate = macPasswordTyped
        clearMacPassword()
        checkingMacPassword = true
        unlockPanel.showHint("Checking…")
        MacPassword.verify(candidate) { [weak self] result in
            guard let self else { return }
            self.checkingMacPassword = false
            guard self.state == .locked else { return }
            switch result {
            case .correct:
                self.wrongMacPasswordTries = 0
                self.unlock(.macPassword)
            case .wrong:
                self.wrongMacPasswordTries += 1
                let pauses = Config.macPasswordWrongPauses
                let pause = pauses[min(self.wrongMacPasswordTries, pauses.count) - 1]
                self.macPasswordPausedUntil = ProcessInfo.processInfo.systemUptime + pause
                self.unlockPanel.shake()
                self.unlockPanel.showHint(pause > 1
                    ? "Wrong password · wait \(Int(pause)) s"
                    : "Wrong password")
                log.notice("macpassword.wrong tries=\(self.wrongMacPasswordTries, privacy: .public)")
            case .couldNotCheck:
                self.unlockPanel.showHint("Couldn't check the password · try Touch ID")
            }
        }
    }

    private func clearMacPassword() {
        macPasswordTyped = ""
        unlockPanel.setTypedCount(0)
    }

    /// The character(s) the key would type, using the active keyboard layout and Caps Lock,
    /// exactly as the Mac login window would read them.
    private func typedText(_ event: CGEvent) -> String? {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: chars.count, actualStringLength: &length,
                                       unicodeString: &chars)
        guard length > 0 else { return nil }
        let text = String(utf16CodeUnits: chars, count: length)
        let isPrintable = text.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0)
        }
        return isPrintable ? text : nil
    }

    // MARK: Testing aids

    /// Shows each screen element in turn without blocking anything (`--preview`).
    /// True while `--preview` runs; auto-lock waits so a real lock can't cut it short.
    private(set) var isPreviewing = false
    private var previewSession = 0

    /// A real lock during `--preview`: drop the preview's remaining steps and screens.
    private func endPreview() {
        guard isPreviewing else { return }
        isPreviewing = false
        previewSession += 1
        searchPanel.hide()
        reveal.hide()
        unlockPanel.hide()
        clickSign.hide()
        cornerLock.hide()
    }

    /// Settings → Look → Preview: the lock animation, a short pause, then the unlock one.
    /// Nothing is locked or blocked.
    func previewAnimation() {
        guard state == .unlocked, !isPreviewing else { return }
        let session = lockSession
        // (Pressed again meanwhile: only the newest one plays its unlock.)
        animationPreviewToken += 1
        let token = animationPreviewToken
        overlay.playLock(toward: nil) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + Config.animationPreviewPauseSeconds) {
                guard let self, self.state == .unlocked, self.lockSession == session,
                      self.animationPreviewToken == token else { return }
                self.overlay.playUnlock(from: nil)
            }
        }
    }

    private var animationPreviewToken = 0

    func preview() {
        guard state == .unlocked else { return }
        if AppSettings.shared.surpriseEnabled { appCatalog.loadIfNeeded() }
        isPreviewing = true
        let session = previewSession
        let screen = Glass.activeScreen
        // Each step: (pauses before it, in Config.previewStepSeconds, what to show).
        // Nothing is blocked meanwhile.
        let steps: [(Double, () -> Void)] = [
            (0, {
                let corner = AppSettings.shared.showCornerLock ? self.cornerLock.centre : nil
                self.overlay.playLock(toward: corner) {
                    if corner != nil { self.cornerLock.show() }
                }
            }),
            (1, { self.searchPanel.show(on: screen) }),
            (0.3, {
                self.searchPanel.update(query: "zo", results: self.appCatalog.search("zo"),
                                        selected: 0, icon: self.appCatalog.icon(for:))
            }),
            (0.9, {
                self.searchPanel.hide()
                self.reveal.show(text: SurpriseText.display(AppSettings.shared.surpriseText))
            }),
            (1, { self.clickSign.show(at: NSEvent.mouseLocation) }),
            (0.6, {
                self.unlockPanel.show(on: screen, touchIDAvailable: self.touchID.isAvailable)
                self.unlockPanel.setTypedCount(6)
            }),
            (1.2, {
                self.unlockPanel.hide()
                let corner = self.cornerLock.shownCentre
                self.cornerLock.hide()
                self.overlay.playUnlock(from: corner)
                self.isPreviewing = false
            }),
        ]
        var time: TimeInterval = 0
        for (pauses, show) in steps {
            time += pauses * Config.previewStepSeconds
            // A real lock started meanwhile: stop the preview so it can't unlock-animate it.
            DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
                guard let self, self.previewSession == session, self.state == .unlocked else { return }
                show()
            }
        }
    }

    private func scheduleSafetyUnlock() {
        guard let seconds = safetyUnlockAfter else { return }
        let session = lockSession
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.lockSession == session else { return }
            self.unlock(.safetyTimer)
        }
    }
}
