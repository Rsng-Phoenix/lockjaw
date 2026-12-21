# Changelog

All notable changes to Lockjaw. Dates are in the form YYYY-MM-DD.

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
- The password is stored only as a salted PBKDF2 hash in the login Keychain.
- Settings and the password carry over from the development build (KeyLock).

### Install
- Universal app (Apple Silicon + Intel), macOS 14 or later.
- One-line install from the latest release, build from source, and uninstall:
  see the README.
