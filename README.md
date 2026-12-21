# KeyLock (Mac)

A small menu bar app that locks the **keyboard and trackpad clicks** while the screen stays
normal and awake, so agents and long jobs keep running and nobody can type or click on
your Mac while you are away.

- **Locks by itself** after 1 minute without real keyboard or trackpad use (set anything
  from 5 seconds to 60 minutes in Settings), or from the menu bar: **Lock Now**.
- **While locked:** every key and click is swallowed. Mouse movement, brightness, volume
  and play / next / previous still work. Nothing on screen reacts when someone types or
  clicks.
- **Remote desktop and agents are not blocked.** Only input from the real keyboard and
  trackpad is stopped; input sent by software (Chrome Remote Desktop, automation) passes.
- **Unlock, three ways:**
  1. Type your KeyLock password anywhere. Nothing shows while you type, right or wrong;
     the moment the last key is right it unlocks with a water-drop ripple from the
     centre of every screen out past its edges. Typo? Just
     type the whole password again (Delete also works).
  2. Click the **invisible spot in the bottom-right corner** of the screen (nothing is
     drawn there). A glass panel opens: rest your finger on Touch ID. **Rest, don't
     press**: pressing the Touch ID key is the power button and sleeps the screen.
  3. In the same panel, type your **Mac password** and press Return. This is the
     fallback if you forget the KeyLock password.
- **Reset the KeyLock password** in Settings; it always asks for your Mac password or
  Touch ID first.
- **Surprise (fake search):** while locked, Cmd+Space or a click on the Spotlight icon in
  the menu bar opens a look-alike search with your real app names and icons. Whatever
  they pick, no app opens: a big glass card with confetti shows your text ("No Party,
  Sorry" by default; change it or turn the feature off in Settings). A click on a Dock
  icon or a Stage Manager thumbnail shows the same card. The search lists apps in
  /Applications and its sub-folders (three levels deep), /System/Applications and
  ~/Applications, plus two decoys that always show, installed or not: Zoho Mail and
  Trident (`surpriseDecoyApps` in `Sources/Core/Config.swift`).
- **Trackpad gestures** (swipes, pinch) are blocked while locked, whichever program sends
  them; scrolling from remote desktop still passes.

No network access, no accounts, nothing collected. Key presses are never saved or logged.

## Build and install

Needs the Xcode Command Line Tools (`xcode-select --install`), nothing else.

```bash
./build.sh             # builds build/KeyLock.app
./build.sh --install   # builds and copies it to /Applications
./build.sh --checks    # runs the logic checks (password matching, input rules)
```

## First run

1. Open KeyLock. macOS asks for two permissions. Turn KeyLock on in **System Settings →
   Privacy & Security → Accessibility** and **→ Input Monitoring**.
   - Accessibility: needed to block keys and clicks.
   - Input Monitoring: needed to notice that you are away (only *that* you typed, never what).
2. Settings opens: **Set password…** → Mac password or Touch ID → type the new KeyLock
   password twice (at least 3 keys).
3. Try it safely first (see below), then use **Lock Now** or wait for the auto-lock.

The app is signed so that macOS ties its permissions to the app ID, not to one exact
build, so rebuilding keeps them. If a permission ever shows on in System Settings but
KeyLock still says it is missing, reset it and grant it again:
`tccutil reset Accessibility io.github.rsng-phoenix.keylock` (or `ListenEvent` for Input
Monitoring). The Keychain may ask once to let a new build read the saved password hash;
choose Always Allow.

## Try it safely

```bash
open /Applications/KeyLock.app --args --preview                  # shows fake search, reveal, panel, unlock; blocks nothing
open /Applications/KeyLock.app --args --safety-unlock-after 120  # unlocks by itself after 2 min
```

Quit KeyLock first (menu bar → Quit) so the new launch options take effect.

If anything ever goes wrong while locked, any of these brings the keyboard back:

- Type your KeyLock password, or use Touch ID or your Mac password in the corner-spot panel.
- From another computer: Chrome Remote Desktop, or SSH and run `killall KeyLock`.
- If KeyLock crashes or freezes, macOS drops its block and the keyboard works again.

## What no app can block (macOS limits)

- **Power button:** a short press sleeps the screen; a long press forces a shutdown.
- **Closing the lid** sleeps the Mac, unless Amphetamine is set to stay awake with the lid closed.
- **Secure typing in another app:** when another app has a password box focused, or
  Terminal's *Secure Keyboard Entry* is on, macOS hides key presses from every app,
  KeyLock included, so keys can get through. The menu bar icon shows a warning
  triangle while locked when this is happening.
- **Touch ID** only works while macOS's own Touch ID panel is on screen, which is why the
  corner spot opens it.
- **Hot corners still fire:** moving the pointer is allowed, so a hot corner (System
  Settings → Desktop & Dock → Hot Corners, or apps like HotCorners) still runs its action
  while locked. Clear the corners you don't want strangers to trigger.
- Some newer keys (dictation, Do Not Disturb) may be handled below app level on some Macs.

## How it works

| Part | File |
| --- | --- |
| Catches and drops real input while locked | `Sources/App/InputBlocker.swift` |
| What gets through (media keys, remote input, KeyLock's own panels) | `Sources/Core/InputRules.swift` |
| Corner spot, fake search ranking, surprise text | `Sources/Core/Surprise.swift` |
| App list and Spotlight icon lookup for the fake search | `Sources/App/SurpriseSources.swift` |
| Silent password check on every key | `Sources/Core/PasswordMatcher.swift`, `PasswordHasher.swift` |
| Auto-lock after time away | `Sources/App/IdleWatcher.swift` |
| Touch ID, Mac password, owner check | `Sources/App/OwnerCheck.swift` |
| Unlock panel, fake search, reveal, unlock animation | `Sources/App/UI/` |
| All timings and limits | `Sources/Core/Config.swift` |

The KeyLock password is stored only as a salted PBKDF2 hash in your login Keychain, built
from the physical keys and Shift, so Caps Lock and the keyboard layout do not change it.

## Remove

1. Menu bar → Quit KeyLock, then delete `/Applications/KeyLock.app`.
2. Remove it from Accessibility and Input Monitoring in System Settings.
3. Delete the saved password hash and settings:
   ```bash
   security delete-generic-password -s io.github.rsng-phoenix.keylock
   defaults delete io.github.rsng-phoenix.keylock
   ```
4. Delete this folder.

## Versions

Built and checked on macOS 27.0.1 (Apple Silicon) with Swift 6.4.2 (Command Line Tools).
Runs on macOS 14 or later.
