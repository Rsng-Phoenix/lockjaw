import AppKit

/// The lock itself: turns blocking on and off and decides what each blocked key or
/// click does. Nothing on screen reacts to typing; only these do something:
/// - the KeyLock password, typed anywhere: unlocks;
/// - a click on the invisible bottom-right corner spot: Touch ID / Mac password panel;
/// - Cmd+Space or a click on the Spotlight menu bar icon: the Surprise fake search;
/// - a click on a Dock icon or a Stage Manager thumbnail: the Surprise reveal.
final class LockController: InputBlockerDelegate {
    enum State {
        case unlocked
        case locked
    }

    enum UnlockMethod: String {
        case keyLockPassword = "keylock-password"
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
    /// The apps the fake search lists (loaded by the app at launch).
    let appCatalog = AppCatalog()

    private var matcher: PasswordMatcher?
    private var macPasswordTyped = ""
    private var checkingMacPassword = false
    private var wrongMacPasswordTries = 0
    private var macPasswordPausedUntil: TimeInterval = 0
    private var panelTimeout: DispatchWorkItem?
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
        guard state == .unlocked else { return nil }
        guard let record else { return .noPassword }
        guard blocker.start() else { return .noAccessibility }
        matcher = PasswordMatcher(record: record)
        lockSession += 1
        state = .locked
        if Permissions.secureTypingIsOn {
            log.warning("lock.secure-typing-on keys-may-pass")
        }
        log.notice("lock.started")
        scheduleSafetyUnlock()
        return nil
    }

    func unlock(_ method: UnlockMethod) {
        guard state == .locked else { return }
        blocker.stop()
        matcher?.clear()
        matcher = nil
        touchID.cancel()
        clearMacPassword()
        panelTimeout?.cancel()
        unlockPanel.hide()
        closeSearch()
        reveal.hide()
        overlay.playUnlock()
        state = .unlocked
        log.notice("lock.ended method=\(method.rawValue, privacy: .public)")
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
            unlock(.keyLockPassword)
            return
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
        guard !unlockPanel.isVisible, AppSettings.shared.surpriseEnabled else { return }
        switch ClickTarget.at(location) {
        case .spotlightIcon:
            openSearch(on: Glass.activeScreen)
        case .dock, .stageManager:
            closeSearch()
            showReveal()
        case .other:
            break
        }
    }

    func allowedClickRects() -> [CGRect] {
        [unlockPanel.clickArea, searchPanel.clickArea].compactMap { $0 }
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
        unlockPanel.show(on: screen, touchIDAvailable: hasTouchID)
        if hasTouchID {
            touchID.start { [weak self] in self?.unlock(.touchID) }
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
    func preview() {
        guard state == .unlocked else { return }
        let screen = Glass.activeScreen
        searchPanel.show(on: screen)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            let results = self.appCatalog.search("zo")
            self.searchPanel.update(query: "zo", results: results, selected: 0,
                                    icon: self.appCatalog.icon(for:))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            self.searchPanel.hide()
            self.reveal.show(text: SurpriseText.display(AppSettings.shared.surpriseText))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self] in
            guard let self else { return }
            self.unlockPanel.show(on: screen, touchIDAvailable: self.touchID.isAvailable)
            self.unlockPanel.setTypedCount(6)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self else { return }
            self.unlockPanel.hide()
            self.overlay.playUnlock()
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
