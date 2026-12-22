<p align="center">
  <img src="assets/AppIcon.png" width="112" alt="Lockjaw icon">
</p>

<h1 align="center">Lockjaw</h1>

<p align="center">
  Lock your Mac's keyboard and trackpad clicks while the screen stays awake,<br>
  so long jobs keep running and nobody can type or click while you're away.
</p>

<p align="center">
  <img alt="License: GPL v3" src="https://img.shields.io/badge/license-GPL%20v3-blue">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white">
  <img alt="Apple Silicon and Intel" src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-555555">
  <img alt="Version 1.0.3" src="https://img.shields.io/badge/version-1.0.3-4CC2FF">
  <img alt="No network access" src="https://img.shields.io/badge/network-none-2EA44F">
</p>

---

## Overview

The macOS lock screen hides your screen and stops anything that needs it. Lockjaw is the other
kind of lock: the screen looks normal and keeps working (builds, downloads, automation, a remote
session), but the real keyboard and trackpad clicks do nothing until you unlock.

- **Nothing reacts to typing.** Type your Lockjaw password anywhere; the moment the last key is
  right, a water-drop ripple runs across the screen and you're back. A wrong key shows nothing.
- **Remote desktop still works.** Only the real keyboard and trackpad are blocked. Input from
  remote desktop tools and automation passes through.
- **Your media keys still work.** Mouse movement, brightness, volume and play / next / previous.
- **A little surprise.** Someone tries Cmd+Space or the Dock? They get a look-alike search and a
  card with your own message instead of the app they wanted.

No network access, no accounts, nothing collected. Key presses are never saved or logged,
and nothing ever leaves your Mac. You don't have to take that on trust: see
[Check it yourself](#check-it-yourself).

## How it works

1. **It listens to input at the system level.** With your permission (Accessibility), macOS
   lets Lockjaw see every key press and click before apps do, and drop it.
2. **Real hardware vs software.** macOS marks each event with the process that sent it. The
   built-in keyboard and trackpad have none (process 0); a remote desktop tool or a script has
   its own. While locked, Lockjaw drops only the first kind, so remote sessions and automation
   keep working.
3. **Some keys always pass.** Brightness, volume and media keys, and moving the pointer.
4. **Unlocking.** Each key you press while locked is compared with your password. The password
   is never stored: only a salted PBKDF2 hash of it, in a file only your account can read
   (`~/Library/Application Support/Lockjaw/password.json`), so even Lockjaw can't read it back. When the last keys match, it unlocks. A wrong key does nothing visible.
5. **Auto-lock.** With Input Monitoring, Lockjaw notices *that* you used the real keyboard or
   trackpad (never *what* you typed) and starts the lock after the wait you set.
6. **The surprise.** Cmd+Space, the Spotlight icon, the Dock and Stage Manager are recognised
   by where a blocked click or key lands, and answered with Lockjaw's own window. No other app is
   opened or touched.

Everything happens inside the app on your Mac. There is no server, no account and no update
check.

## Installation

### One line (recommended)

```bash
curl -fsSL https://raw.githubusercontent.com/Rsng-Phoenix/lockjaw/main/install.sh | bash
```

What the script does, step by step (it's [install.sh](install.sh), about 170 lines):

1. Checks it's a Mac with macOS 14 or newer, and that Lockjaw isn't running.
2. Downloads `Lockjaw-macOS.zip` from this repository's latest release on GitHub.
3. Checks the app's signature is complete and unchanged.
4. Copies it to `/Applications` (or `~/Applications` if `/Applications` is not writable) and
   opens it.

It needs no `sudo`, installs nothing else, and never force-quits a running Lockjaw (quit it
first; it asks for its password). The first time Lockjaw opens it asks for two permissions; see
[First launch](#first-launch).

Prefer to read the script before running it?

```bash
curl -fsSL https://raw.githubusercontent.com/Rsng-Phoenix/lockjaw/main/install.sh -o install.sh
less install.sh        # read it
bash install.sh        # then run it
```

### Download

Get `Lockjaw-macOS.zip` from **[Releases](https://github.com/Rsng-Phoenix/lockjaw/releases/latest)**,
unzip it and move **Lockjaw** to Applications. Each release lists the zip's SHA-256; compare it
with `shasum -a 256 Lockjaw-macOS.zip`. The app is not notarized by Apple: if macOS blocks
the first launch, open *System Settings → Privacy & Security* and click **Open Anyway**.

### From source

Requirements: macOS 14 or newer and the Xcode Command Line Tools. Full Xcode is not needed.

```bash
xcode-select --install          # once, if not installed yet
git clone https://github.com/Rsng-Phoenix/lockjaw.git
cd lockjaw
./install.sh --source
```

This builds a universal app (Apple Silicon + Intel) and installs it the same way.

### Updating

Menu bar icon → **Check for Updates…** shows your version, opens the latest release page in your
browser and copies the install command. Quit Lockjaw, paste the command in Terminal, done. (Or
`git pull && ./install.sh --source` in your clone.)

### Uninstalling

```bash
./install.sh --uninstall
# or, without a clone:
curl -fsSL https://raw.githubusercontent.com/Rsng-Phoenix/lockjaw/main/install.sh | bash -s -- --uninstall
```

This removes the app and resets its Accessibility and Input Monitoring permissions. The saved
password hash and settings are kept until you delete them:

```bash
rm -rf ~/Library/Application\ Support/Lockjaw
defaults delete io.github.rsng-phoenix.lockjaw
security delete-generic-password -s io.github.rsng-phoenix.lockjaw   # only if 1.0.0 made it
# only if you used the development build (KeyLock):
security delete-generic-password -s io.github.rsng-phoenix.keylock
defaults delete io.github.rsng-phoenix.keylock
```

### First launch

1. macOS asks for two permissions. Turn **Lockjaw** on in *System Settings → Privacy & Security*:
   - **Accessibility** (called *Device Control and Data Access* on macOS 27): blocks keys and clicks.
   - **Input Monitoring**: notices that you are away (only *that* you typed, never what).
2. Settings opens: **Set password…** asks for your Mac password or Touch ID, then you type the
   new Lockjaw password twice (at least 3 keys).
3. A short **How to use Lockjaw** window opens once (it's in the menu any time).
4. Try it safely first (see [Try it safely](#try-it-safely)), then right-click the menu bar icon
   to lock.

Coming from the development build (**KeyLock**)? Your settings and password carry over. macOS may
ask once to let Lockjaw read the old password from your Keychain: choose **Allow** (or set a
new password). Lockjaw then keeps it in its own file and never asks again. The installer removes the old app.

## Usage

### Locking

- **Right-click** the menu bar icon (or Control-click) to lock at once, or choose **Lock Now**
  from its menu.
- Or let it lock by itself after the time you set without real keyboard or trackpad use.
- A band of liquid glass closes in from the screen edges: whatever is on screen shows through
  it softly blurred, like looking through water, with light catching its edges. The glow at
  the centre then flies up into a small glowing lock in the top-right corner, which stays
  there while locked. It ignores clicks and
  keys; it is only there so you can see at a glance that the Mac is locked.

### Pausing auto-lock

Menu bar icon → **Pause Auto-Lock**: for 5, 10, 30 or 60 minutes, a custom number of minutes
(up to 24 hours), or **Until I Turn It Back On**. The menu then says until when, the menu bar
icon shows a small pause mark, and **Resume Auto-Lock** ends it early. A pause only stops the
automatic lock: right-click still locks at once. Quitting or restarting Lockjaw ends a pause.

### While locked

| Works | Blocked |
|---|---|
| Moving the pointer | Every key, including Esc, Cmd+Tab and F3–F6 |
| Brightness, volume, mute, play / next / previous | Clicks, right-clicks, dragging, scrolling |
| Remote desktop and automation input | Trackpad swipes and pinches |

A small lock appears next to the pointer when a click is blocked, so whoever clicks can tell.
The corner lock glows softly the whole time, and the menu bar icon shows a filled key.

**Sleep and the macOS lock screen.** Lockjaw stays locked through sleep. If the Mac's own lock
screen comes up, Lockjaw steps aside so you can log in there as usual (password, Touch ID,
clicks); once you're back, Lockjaw is still locked until you unlock it.

### Unlocking

1. **Touch ID.** Press the Touch ID button and keep your finger on it: macOS shows its Touch ID
   window and the Mac unlocks. In that window, **Use Mac Password…** opens Lockjaw's panel to
   type your Mac password instead, and **Cancel** (or **Esc**) closes it; it also closes by
   itself after 30 seconds.
2. **Type your Lockjaw password**, anywhere. Nothing shows while you type, right or wrong. Typo?
   Type the whole password again (Delete also works). The corner lock flies to the centre and
   lands as a water drop, and the glass ripple spreads across the screen.
   **Or click the invisible spot in the bottom-right corner** of the screen: a glass panel opens
   with Touch ID and a box for your Mac password (next step).
3. In the same panel, **type your Mac password** and press Return. This is the fallback if you
   forget the Lockjaw password.

### When someone tries to open an app

While locked, **Cmd+Space** or a click on the **Spotlight icon** opens a look-alike search. It
lists all the apps on the Mac, or only the ones you pick in Settings, plus any names you add
there (even apps you don't have, so the one they look for is always "there"). Whatever is
picked, no app opens: a glass card with a lock
and your text (default "This Mac is locked") appears and gives a short shake, like the macOS
login box after a wrong password. A click on a **Dock icon** or a **Stage Manager** thumbnail
shows the same card.

### Quitting

**Quit Lockjaw…** in the menu asks for the Lockjaw password, or Touch ID or the Mac password.
Requests from scripts or other apps get the same password window. Logging out, restarting and
shutting down are always allowed.

## Settings

| Setting | Default | What it does |
|---|---|---|
| Lock by itself when I'm away | On | Auto-lock after the wait below |
| Lock after | 1 minute | 5 seconds to 60 minutes, in seconds or minutes |
| Mouse movement counts as use | On | Off: only keys, clicks, scrolling and dragging keep it unlocked |
| Show a small lock when someone clicks | On | The sign next to the pointer on a blocked click |
| Show a glowing lock in the top-right corner | On | The corner lock while locked; off also skips the flight to and from it |
| Open Lockjaw when I log in | Off | Starts it with your Mac (also shown in System Settings → General → Login Items) |
| Fake search while locked | On | The surprise search and card |
| Text they see | This Mac is locked | The text on the lock card |
| Apps it shows | All my apps | Or "Only the ones I pick": tick them in a searchable list of your apps |
| Add a name that isn't installed | none | Extra names for the fake search (up to 20) |
| Lockjaw password | — | Set or reset (asks for the Mac password or Touch ID first) |

## Try it safely

```bash
open /Applications/Lockjaw.app --args --preview                  # shows every screen, blocks nothing
open /Applications/Lockjaw.app --args --safety-unlock-after 120  # unlocks by itself after 2 minutes
```

Quit Lockjaw first so the options take effect. If anything goes wrong while locked, any of these
brings the keyboard back: the password, the corner panel (Touch ID or Mac password), a remote
session, `killall Lockjaw` over SSH, or a crash (macOS drops the block when the app stops).

## Limits — read before relying on it

Lockjaw is a convenience lock, not a security product. There is **no warranty** (see
[LICENSE](LICENSE)).

- **The power button** can't be blocked by any app: a short press sleeps the screen, a long press
  forces a shutdown. Your Mac login password still protects you after a restart.
- **Closing the lid** sleeps the Mac unless something keeps it awake with the lid closed.
- **Secure typing in another app** (a focused password box, or Terminal's *Secure Keyboard Entry*)
  hides key presses from every app, Lockjaw included, so keys can get through. The menu bar icon
  shows a warning mark while locked when this happens.
- **Hot corners still fire**, because moving the pointer is allowed. Clear the corners you don't
  want others to trigger (*System Settings → Desktop & Dock → Hot Corners*).
- **Anyone at an unlocked Mac** can still force-quit it (Activity Monitor, `kill`). The password
  only guards the normal Quit. While locked, quit requests from scripts are refused.
- **Free signing.** The app is signed without a paid Apple developer certificate, and macOS
  remembers its permissions by app ID. Another app signed the same way with the same ID could
  inherit them, so only install Lockjaw from this repository's releases or your own build.
- **Some keys** (dictation, Do Not Disturb) may be handled below app level on some Macs.
- **A short password** is easier to guess: with nothing on screen a guesser types blind, but 3
  letters or digits is about 46,000 combinations. Use more keys if it matters.

## Privacy

**What Lockjaw never does**

- It never connects to the internet. The app contains no networking code at all: no
  analytics, no crash reports, no accounts. **Check for Updates…** only opens the release page
  in your browser; the app itself checks nothing online.
- It never saves or sends what you type. While locked it keeps only your last few key presses,
  in memory, to compare with the password; they are never written to disk or to logs.
- It never reads your screen, files, messages or other apps' windows.
- It never stores your password. Only a salted PBKDF2 hash, in a file only your account can
  read. (Not the Keychain: for apps without a paid Apple developer ID, macOS asks again
  after every update, which would make the prompt meaningless.)

**What it does keep, all on your Mac**

- The settings you choose (`defaults read io.github.rsng-phoenix.lockjaw`).
- The password hash (`~/Library/Application Support/Lockjaw/password.json`).
- Short system log lines such as `lock.started` and `lock.ended method=touch-id`, never keys or passwords.

**Why the two permissions**

- *Accessibility* is what lets any app block keys and clicks; Lockjaw can't lock without it.
- *Input Monitoring* lets it notice that you're away. Without it, auto-lock falls back to the
  system idle timer.

### Check it yourself

You don't need to trust the author. Any of these shows what the app can and can't do:

```bash
# 1. The app links no networking framework (no output = none):
otool -L /Applications/Lockjaw.app/Contents/MacOS/Lockjaw | grep -i network

# 2. The source has no network code (no output = none):
git clone https://github.com/Rsng-Phoenix/lockjaw.git && cd lockjaw
grep -rnE "URLSession|URLRequest|import Network|CFNetwork|socket\(" Sources

# 3. Watch it live: Lockjaw never shows up here.
nettop -p Lockjaw

# 4. See everything it logs:
log stream --predicate 'subsystem == "io.github.rsng-phoenix.lockjaw"'
```

Or skip the release and [build it from source](#from-source): the whole app is in `Sources/`.

## Troubleshooting

| Symptom | Fix |
|---|---|
| "Needs Accessibility permission" although it is switched on | Run `tccutil reset Accessibility io.github.rsng-phoenix.lockjaw`, open Lockjaw and switch it on again. Same with `ListenEvent` for Input Monitoring. |
| macOS says the app can't be opened | *System Settings → Privacy & Security → Open Anyway*, or install with the one-line installer. |
| Keys get through while locked | Another app has secure typing on (warning mark on the menu bar icon). Close its password box or turn off Terminal's *Secure Keyboard Entry*. |
| It never locks by itself | Something keeps touching the mouse: turn off **Mouse movement counts as use**. |
| "KeyLock is still running" | Quit the old KeyLock from its menu bar icon, then open Lockjaw again. |
| Touch ID panel doesn't appear | Use the Mac password in the same panel, or your Lockjaw password. |

## Building from source

| Command | Output |
|---|---|
| `./build.sh` | `build/Lockjaw.app` (universal) and `release/Lockjaw-macOS.zip` |
| `./build.sh --checks` | Runs the logic checks (password matching, input rules, settings migration, animation timing) |
| `./build.sh --icon` | Redraws the icon masters in `assets/` from `tools/MakeIcon.swift`, then builds |
| `./install.sh --source` | Builds and installs |

The source avoids SwiftUI macros so it builds with the Command Line Tools alone. The app is
ad-hoc signed with a requirement tied to its app ID, so macOS keeps its permissions after a rebuild.

## Project structure

```
Sources/Core/       Logic without UI, covered by the checks: password hashing and matching,
                    input rules, idle rules, settings migration, all timings (Config.swift)
Sources/App/        Input blocker, idle watcher, lock controller, Touch ID / Mac password,
                    storage, settings migration from KeyLock
Sources/App/UI/     Animations, corner lock, click sign, unlock panel, fake search,
                    surprise card, menu bar icon, Settings, Quit, How to Use and
                    Check for Updates windows, BlackWolf signature
tools/              Icon drawing (MakeIcon.swift) and the logic checks
assets/             App icon masters (dark app icon, light in-app version)
build.sh            Universal build, zip
install.sh          One-line / source install, uninstall
LICENSE             GNU GPL v3
NOTICE              Copyright, credit terms and BlackWolf trademark terms
```

## License

GNU GPL v3, see [LICENSE](LICENSE) and [NOTICE](NOTICE). You're free to use, study, change and
share Lockjaw, as long as you **credit the author**, keep changes open source under the same
license and state what you changed. For example: *"Based on Lockjaw by Priyanshu Pradhan (BlackWolf)"*.

The **BlackWolf** name and wolf logo are trademarks and are not covered by the GPL. Modified
versions must keep the credit, but must not present themselves as an official BlackWolf release.

**Author:** Priyanshu Pradhan (BlackWolf)

---

<p align="center">
  <sub>Copyright © 2026 Priyanshu Pradhan · BlackWolf™</sub>
</p>
