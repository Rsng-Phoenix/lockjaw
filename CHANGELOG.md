# Changelog

All notable changes to Lockjaw. Dates are in the form YYYY-MM-DD.

## 1.0.4 — 2026-12-23

### Added
- **Update from inside the app.** Check for Updates… asks GitHub for the latest release;
  **Update Now** downloads it and checks it against GitHub's SHA-256 and that the app inside is
  Lockjaw at that version, complete, and able to run on this Mac (minimum macOS, processor;
  otherwise it keeps this version); **Restart to Update** asks for your password or Touch
  ID, then swaps the app and reopens it. The new copy is made and checked next to the old one
  first; if the swap fails the old one stays (or is put back) and Lockjaw says so at its next
  start (if even that fails, the old copy is left as `Lockjaw.app.previous` and shown in Finder).

- **Keep Awake** in the menu: indefinitely, for minutes or hours, until a time, a custom
  length, while an app is running, or while a file is downloading. Options: allow display
  sleep, stop when the battery is below 20%. The screen in the menu bar icon lights up meanwhile.
  The menu says what keeps the Mac awake and for how long (time left), whether the screen stays
  on and what closing the lid does now; the Keep Awake menu's title names the running choice and
  ticks it. Pointing at the menu bar icon shows the same.
- **Keep the Mac awake while locked** and **Let the display turn off while locked** switches
  (off by default: the Mac follows its own sleep settings).
- **Settings → Keep Awake** page: start and turn off Keep Awake (the menu's choices and status
  line), those switches, display sleep, and stopping on low battery (10, 20, 30 or 50%).

- **Lid closed and heat** (Settings → Lid & Heat; the lid switches are off until turned on; the
  two that keep it awake each show a warning first): stay awake with the lid closed on the
  charger and, optionally, also on battery; turn the screen dark while the lid is shut. Heat
  protection is on by default: Low Power Mode (lid shut, on battery only) and then sleep when a
  shut Mac stays hot (on the charger too, unless "Sleep when hot on the charger too" is turned
  off to keep full speed there). Low-battery stop. Needs the admin password once for one system
  rule per account (`/etc/sudoers.d/lockjaw-<account number>`, seven `pmset` commands only),
  removed when lid-closed mode is turned off or Lockjaw is uninstalled (so `install.sh
  --uninstall` may now ask for the admin password, to remove it and put sleep and Low Power Mode
  back). Lockjaw only undoes its own changes, never another app's.
- **Animations** (Settings → Look): pick the lock and unlock animation (Glass rings, Iris,
  Curtain, Pulse, Fade or None, with a Preview) and the menu bar icon's (Lock drop, Fade or None).
- **Privacy cover** (Settings → Privacy): blur or black out the screen while locked, with your
  own text on it (or none). With the black cover, the built-in screen turns fully off
  (brightness 0, pointer too) after 5 seconds without real keyboard or trackpad use (Never, 5,
  10, 30 s or 1 min), and shows the cover again on any key, click or scroll (pointer moves too,
  with Input Monitoring allowed).
- **New icon:** an open MacBook with a gold lock on its screen. The menu bar version is a
  one-colour laptop: its screen lights up while the Mac is kept awake, pause bars show while
  auto-lock is paused and "!" when secure typing hides keys. When it locks, a lock drops onto
  the screen, squashes, clicks shut and the keyboard goes dark; on unlock it opens and lifts
  away (no motion with Reduce Motion on).
- Keep Awake and Pause dialogs close by themselves after 2 minutes, so a forgotten one never
  holds off auto-lock for long.
- **Settings** now has a sidebar (General, Unlock, Keep Awake, Lid & Heat, Privacy, Look,
  Permissions, Updates); every either/or choice is a switch.

### Fixed
- Right-clicking the menu bar icon locked and also opened the menu (since 1.0.3).
- The corner lock could stay invisible while locked, though the animation flew to it.

### Changed
- The fake search is now **off by default**, also for anyone who had it on only because it
  used to be the default (turn it back on in Settings → Privacy). While off, Lockjaw doesn't
  scan your apps.
- Lockjaw now goes online, but only when you open Check for Updates…, and only to GitHub.
  All network code is in `Sources/App/Updater.swift`; a check keeps it there.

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
