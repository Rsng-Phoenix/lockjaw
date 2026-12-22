# Changelog

All notable changes to Lockjaw. Dates are in the form YYYY-MM-DD.

## 1.0.3 — 2026-12-22

### Fixed
- After locking with a right-click (or Control-click) on the menu bar icon, clicks could act
  as right-clicks until the next real right-click: the lock swallowed the release of a button
  or key pressed before it started. Every press now keeps its release.
- Right-click to lock works on the button press, so it no longer misses when the pointer
  moves a little before letting go.
- The menu bar icon's clickable area is sized by macOS like the icons next to it.

## 1.0.2 — 2026-12-21

### Added
- **How to Use Lockjaw**: a short guide in the menu; it also opens once on first start.
- **Check for Updates…** in the menu: shows the version, opens the latest release page in the
  browser and copies the install command. The app itself still never connects.
- **Pause Auto-Lock** in the menu: 5, 10, 30 or 60 minutes, custom minutes, or until
  resumed; the menu bar icon shows a pause mark meanwhile.
- Fake search: choose which apps it shows (all, or only the ones you pick from a list) and
  add names that aren't installed.

## 1.0.1 — 2026-12-21

### Fixed
- No more Keychain prompt after every update: the password hash now lives in a private
  file (`~/Library/Application Support/Lockjaw/password.json`); it moves there by itself.
- The Settings window fits the screen and scrolls; the credit sits in its own footer.
- "Lock after" is a plain number box (the up/down arrows did not respond).
- Finder shows the app's real icon after an update.

### Added
- "Open Lockjaw when I log in" in Settings.
- Touch ID starts by itself when the Touch ID button is pressed while locked: keep a finger
  on it to unlock. Its window can be closed (Cancel or Esc) or switched to the Mac password
  (Use Mac Password…). The corner panel still works too.
- The Mac's own lock screen works normally while Lockjaw is locked (Lockjaw steps aside
  there, and is still locked afterwards); after sleep the lock re-arms itself.

### Changed
- Lock and unlock animations: a band of liquid glass (macOS's live blur, with lit edges and
  a faint rainbow fringe) closes in or spreads out with the rings.
- Made for everyone: the card someone sees when they try to open an app is a neutral lock
  card that shakes (default text "This Mac is locked"); no confetti, and the fake search
  lists only apps that are really installed (the built-in decoy names are gone).

## 1.0.0 — 2026-12-21

First public release (the app was called KeyLock during development).

### Lock and unlock
- Locks the real keyboard and trackpad clicks while the screen stays normal and awake.
  Mouse movement, brightness, volume and play / next / previous keep working.
- Input from remote desktop tools and automation passes through.
- Locks by itself after 5 seconds to 60 minutes without real input, or at once with a
  right-click on the menu bar icon. "Mouse movement counts as use" can be turned off.
- Unlocks when the app's password is typed anywhere (nothing on screen reacts to typing),
  or from an invisible bottom-right corner spot with Touch ID or the Mac password.
- Lock: rings close in from the screen edges and fly into a small glowing lock in the
  top-right corner, which stays while locked and ignores clicks and keys. Unlock: that lock
  flies to the centre and becomes a water-drop ripple. A short fade instead when macOS
  "Reduce motion" is on.
- A small lock appears next to the pointer when a click is blocked. Both locks can be
  turned off in Settings.

### Surprise
- While locked, Cmd+Space or the Spotlight icon opens a look-alike search of your apps
  (plus decoys); any pick, or a click on the Dock or Stage Manager, shows your own text
  with a confetti burst instead. Nothing opens.

### Safety
- Quitting needs the app's password, Touch ID or the Mac password.
- The password was stored only as a salted PBKDF2 hash in the login Keychain (moved to a
  private file in the next version).
- Settings and the password carry over from the development build (KeyLock).

### Install
- Universal app (Apple Silicon + Intel), macOS 14 or later.
- One-line install from the latest release, build from source, and uninstall:
  see the README.
