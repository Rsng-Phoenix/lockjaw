<p align="center">
  <img src="assets/AppIcon.png" width="112" alt="Lockjaw icon">
</p>

<h1 align="center">Lockjaw</h1>

<p align="center">
  Lock your keyboard, keep your agents running.<br>
  Step away from a Claude Code, Codex or Cursor run, a long build or a download:<br>
  no stray key or click can stop it, and the Mac stays awake (even with the lid closed, if you want).
</p>

<p align="center">
  <img alt="License: GPL v3" src="https://img.shields.io/badge/license-GPL%20v3-blue">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white">
  <img alt="Apple Silicon and Intel" src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-555555">
  <img alt="Version 1.0.4" src="https://img.shields.io/badge/version-1.0.4-4CC2FF">
  <img alt="Online only to check for updates" src="https://img.shields.io/badge/network-update%20check%20only-2EA44F">
</p>

https://github.com/user-attachments/assets/934e43f4-b2c9-4dc4-bbaa-8ad6cbdeb5ec

<p align="center"><em>Animated demo. Turn the sound on for the voiceover.</em></p>

---

## Overview

You start an agent or a long job and need to step away. Two things can ruin it:

- **A stray key or click.** One Esc stops Claude Code mid-task, Ctrl+C kills background agents,
  and a cat, a child or a colleague at your desk can type into the wrong window.
- **Sleep.** The Mac idles to sleep or you close the lid, and the run stops.

Lockjaw handles both. While it's locked, the real keyboard and trackpad clicks do nothing (your
agents, automation and remote desktop keep working), and it can keep the Mac awake for as long
as you need, even with the lid closed, with heat protection on by default.

- **Nothing reacts to typing.** Type your Lockjaw password anywhere; the moment the last key is
  right, a water-drop ripple runs across the screen (the default animation) and you're back. A
  wrong key shows nothing.
- **Remote desktop still works.** Only the real keyboard and trackpad are blocked. Input from
  remote desktop tools and automation passes through.
- **Your media keys still work.** Mouse movement, brightness, volume and play / next / previous.
- **Keep Awake, done carefully.** While locked, for a while, until a time, while an app runs or
  a file downloads. Lid closed on the charger (or on battery) if you turn it on, with Low Power
  Mode (on battery) and sleep when the Mac gets hot, and a low-battery stop.
- **A privacy cover, if you want.** Blur or black out the screen while locked, so nobody reads
  it while your agents work underneath.
- **An optional surprise.** Turn on the fake search and someone trying Cmd+Space or the Dock gets
  a look-alike search and a card with your own message instead of the app they wanted.

**Not a security lock.** Your Mac stays signed in. If your company requires the screen to lock
when you walk away, Lockjaw doesn't replace that: security rules (CIS, NIST, ISO 27001) want the
screen hidden and a sign-in to get back. Check your company's rules.

No accounts, nothing collected. Key presses are never saved or logged, and nothing about you
leaves your Mac. Lockjaw goes online only when you open **Check for Updates…**, and only to
GitHub. You don't have to take that on trust: see [Check it yourself](#check-it-yourself).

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

Everything happens inside the app on your Mac. There is no server and no account. The only
time it goes online is when you open **Check for Updates…** (see [Updating](#updating)).

## Installation

### One line (recommended)

```bash
curl -fsSL https://raw.githubusercontent.com/Rsng-Phoenix/lockjaw/main/install.sh | bash
```

What the script does, step by step (it's [install.sh](install.sh), about 250 lines):

1. Checks it's a Mac with macOS 14 or newer, and that Lockjaw isn't running.
2. Downloads `Lockjaw-macOS.zip` of the one version written in the script (`VERSION`), from
   this repository's releases on GitHub.
3. Checks the zip's SHA-256 against the one written in the script (`ZIP_SHA256`), then the
   version and app ID inside, then the app's signature. Anything else is refused and nothing is
   installed, so the command always installs exactly the version this repository names.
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

Menu bar icon → **Check for Updates…**:

1. Lockjaw asks GitHub for the latest release and tells you if a newer version is out.
2. **Update Now** downloads it and checks it: the zip must match the SHA-256 GitHub lists for
   it, and the app inside must be Lockjaw at that version, arrive complete and be able to run on
   this Mac (its minimum macOS and processor; if not, it says so and keeps this version). (Lockjaw's
   signature is ad-hoc, so this proves the app is whole and is Lockjaw, not who built it; the
   download is trusted through GitHub's secure connection and its checksum.)
3. **Restart to Update** asks for your Lockjaw password or Touch ID (the same as Quit), then
   Lockjaw quits, swaps itself and opens again. Settings, password and permissions stay; a
   running Keep Awake stops (start it again after), and a shut Mac sleeps only once Lockjaw has
   opened again (if the swap ends with nothing reopened, exit 4 or 5 below, it isn't told to). The
   new copy is made and checked next to the installed app first, and only then do the two swap
   places; if that fails, the old version stays (or is put back) and is opened, and Lockjaw
   tells you the update didn't finish. The swap's exit code is in the system log as
   `update.helper exit=N` (`log show --last 1h --predicate 'eventMessage CONTAINS "update.helper"'`):
   0 swapped · 1 Lockjaw was slow to quit · 2 the new copy couldn't be made or failed its check ·
   3 not an update folder · 4 Lockjaw never quit (nothing reopened) · 5 left as `.previous` ·
   6 the app couldn't be set aside or old copies cleared · 7 the old app was put back.
   If even putting it back fails, the old copy waits next to it as `Lockjaw.app.previous`
   (shown in Finder; a `Lockjaw.app.new` may be there too): run the install command again
   (it, and uninstalling, remove both).

It never checks on its own. You can still update by hand: quit Lockjaw and run the install
command again (the window can copy it), or `git pull && ./install.sh --source` in your clone.

### Uninstalling

```bash
./install.sh --uninstall
# or, without a clone:
curl -fsSL https://raw.githubusercontent.com/Rsng-Phoenix/lockjaw/main/install.sh | bash -s -- --uninstall
```

Quit Lockjaw first. This removes the app and resets its Accessibility and Input Monitoring
permissions. If you used lid-closed mode, it also removes its system rule and puts sleep and
Low Power Mode back the way they were if Lockjaw left them changed (it asks for your admin
password for that; if a step fails it says "Partly uninstalled" with the command to run). If a
crash ever left the screen dark, the brightness keys bring it back (uninstalling forgets the
brightness Lockjaw would have put back at its next start). The saved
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
2. Settings opens on **Unlock** (or, once a password is set, on **Permissions** while one is missing): **Set password…**
   asks for your Mac password or Touch ID, then you type the new Lockjaw password twice (at
   least 3 keys).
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
- With the default animation (Glass rings; Settings → Look also has Iris, Curtain, Pulse, Fade
  and None, which skip the flight to the corner), a band of liquid glass closes in from the
  screen edges: whatever is on screen shows through it softly blurred, like looking through
  water, with light catching its edges. The glow at the centre then flies up into a small
  glowing lock in the top-right corner, which stays there while locked. It ignores clicks and
  keys; it is only there so you can see at a glance that the Mac is locked.

### Pausing auto-lock

Menu bar icon → **Pause Auto-Lock**: for 5, 10, 30 or 60 minutes, a custom number of minutes
(up to 24 hours), or **Until I Turn It Back On**. The menu then says until when, the menu bar
icon shows pause bars on its screen, and **Resume Auto-Lock** ends it early. A pause only stops the
automatic lock: right-click still locks at once. Quitting or restarting Lockjaw ends a pause.

### Keeping the Mac awake

On its own, a locked Mac still follows its Battery / Energy settings: the display turns off after
a while, and the Mac may sleep (which stops running jobs). Two ways to change that:

- **While locked:** Settings → Keep Awake → **Keep the Mac awake while locked** (off: the Mac
  follows its own sleep settings), and **Let the display turn off while locked** (off: the
  display stays on too).
- **Any time, from the menu or Settings → Keep Awake:** **Keep Awake** ▸ *Indefinitely*,
  *Minutes* ▸, *Hours* ▸, *Until a Time…*, *Custom…*, *While an App Is Running* ▸ (until that
  app quits), or *While a File Is Downloading…* (until the file stops changing for 2 minutes or
  is renamed when done). Its options: *Allow Display Sleep* (off: the display stays on too) and
  *Stop When Battery Is Below 20%* (on).
- **Settings → Keep Awake** has all of it in one place: the same status line, Start (any of
  the menu's choices) and Turn Off, the while-locked switches, letting the display turn off,
  and stopping on low battery (below 10, 20, 30 or 50%; default 20%). Low
  battery ends a Keep Awake session (one can't start then; Lockjaw says why), and the
  while-locked switch waits until the Mac is on power.
- **Seeing it:** under the lock line, the menu has a Keep Awake line: what keeps the Mac awake
  and for how long (`Keeping awake · 47 min left (until 9:30 PM)`, `… while Safari runs`,
  `Keeping awake while locked`), or `Keep Awake off now` with how the last session ended (time's
  up, the app quit, the download stopped, battery low). While it's kept awake, a second line
  says whether the screen stays on and what closing the lid does now: `Lid closed: Mac stays
  awake` when sleep is off (lid-closed mode, or another app) or the Mac is docked; otherwise,
  with lid-closed mode on, why it would sleep (on battery, battery low, too hot, rule missing,
  or sleep isn't switched off yet and Lockjaw is retrying). The **Keep Awake** menu's title names what's running (`Keep Awake: For 30 min`) and
  that choice is ticked. The same lines show when you point at the menu bar icon, whose screen
  lights up while the Mac is kept awake. **Turn Off Keep Awake** ends it. If Lockjaw couldn't
  turn sleep or Low Power Mode back after lid-closed mode, the second line starts with that,
  and where to fix it (Settings → Lid & Heat).
  Quitting Lockjaw always ends it. A Keep Awake (or Pause) dialog left open closes by itself
  after 2 minutes, so it never holds off auto-lock for longer than that.

It's the same request `caffeinate` makes; `pmset -g assertions` lists it as "Lockjaw: keeping
this Mac awake". With the lid closed, see [Lid closed and heat](#lid-closed-and-heat).

### Lid closed and heat

macOS puts a MacBook to sleep the moment its lid closes, whatever an app asks, and your agents
stop. **Settings → Lid & Heat** can change that, only if you turn it on:

1. **Stay awake with the lid closed, on the charger**, and **Also on battery** if you want
   (that one only works together with the charger switch). Each shows a warning you have to
   accept. The first time, macOS asks for your admin password: Lockjaw adds one small system
   rule, `/etc/sudoers.d/lockjaw-<your account number>` (`id -u` shows it), that allows your
   account only these commands:
   `pmset -a disablesleep 0|1`, `pmset -c lowpowermode 0|1`, `pmset -b lowpowermode 0|1` and
   `pmset sleepnow`. Any app running as you could use those few commands too (keep the Mac
   from sleeping, or put it to sleep), nothing else. Turning both switches off removes it.
2. It works while Lockjaw is keeping the Mac awake: a Keep Awake session, or locked with
   **Keep the Mac awake while locked** on. Then system sleep is off (`pmset -g` shows
   `SleepDisabled 1`), also when idle; the rest of the time it's back on. If sleep was already
   off (another app such as Amphetamine, or you), Lockjaw leaves it alone and never turns it
   back on. If someone else turns it back on, Lockjaw notices that its own change is gone (and,
   while lid-closed mode is still wanted, switches it off again as a new change). macOS has only
   one such switch for everyone, so if Lockjaw switched it off first and another app relies on
   it later, Lockjaw's turning it back on affects that app too.
3. **Turn the screen fully dark when the lid closes** sets the brightness to 0 while it's shut
   and back when it opens. (macOS has no public way to set brightness; if its private one ever
   fails, a black cover is used instead.)
4. **Heat:** when the Mac gets hot with the lid shut, on battery, and Lockjaw keeping it awake,
   Lockjaw turns on Low Power Mode (for battery only, so your own charger setting stays). It
   never slows the Mac with the lid open (you're using it) or on the charger. If it's still hot
   5 minutes after that (counted from when it was first hot with the lid shut; on the charger
   the same time, without slowing down), or very hot at any time, Lockjaw turns sleep back on,
   and with the lid shut the Mac then sleeps. Hot with the lid open doesn't count. It counts as
   cooled down only after 3 minutes below hot (very hot counts until then too), so Low Power
   Mode doesn't flip on and off. With **Slow down when hot** off, on battery there's no Low
   Power Mode step: it sleeps as soon as it's hot (on the charger it still waits that time).
   **Sleep if it stays hot** can only be turned off after a risk warning. **Sleep when hot on
   the charger too** (on by default) decides the charger case: off, a shut Mac on the charger
   keeps running at full speed however warm it gets (very hot still sleeps it), for a desk where
   you close the lid and want full power. macOS still shuts a Mac down by itself at dangerous
   heat.
5. **Battery:** on battery it always stops below your low-battery level (Keep Awake page), even
   with "Stop when battery is below" off.
6. **Docked** (lid shut, on an external display and power): macOS keeps the Mac awake by
   itself, and Lockjaw never puts it to sleep or darkens a screen there.
7. Quitting Lockjaw turns everything back, also when it's stopped with `killall Lockjaw` or
   Ctrl+C. (When the Mac is logging out, restarting or shutting down, it is put back but not
   told to sleep. If it quits with the lid shut and the screen can't take its brightness back yet,
   the next start puts it back; the brightness keys work too.) If it ever crashes (or is
   force-quit with `kill -9`), it puts sleep, Low Power Mode and the brightness back the next
   time it starts. macOS keeps "sleep off" through a restart, so if the Mac itself crashes or
   is forced off while it's on, sleep stays off until Lockjaw opens again: keep **Open Lockjaw
   when I log in** on (Settings → General), or run `sudo pmset -a disablesleep 0`. If it can't
   (the rule was removed by hand), Settings → Lid & Heat says so, with the command to run: `sudo pmset -a disablesleep 0`. If a
   lid switch is on but the rule is missing (say, after reinstalling), it says that too, with an
   **Add System Rule…** button; **Remove System Rule…** is there when the switches are off
   (it also puts back anything that couldn't be put back without the rule, in the same step).

The **screen fully dark** switch has no warning of its own: it only works once the charger
switch (which has one) is on.

A closed Mac cools less well: keep it on a hard surface, never in a bag or sleeve.

### Privacy cover

**Settings → Privacy → Cover the screen while locked** blurs (or blacks out) every screen while
locked, with your own text in the middle ("Locked · work keeps running" unless you change it
under **Text on the cover**; empty shows none). Your agents keep running underneath;
the menu bar, Lockjaw's own panels and the Touch ID window stay on top; unlocking removes it.
The Mac stays signed in, so this is privacy, not your Mac's lock screen. Notification banners
still appear on top: turn on a Focus (Do Not Disturb) while you're away. Someone watching
through Screen Sharing or a remote desktop app sees the cover too.

With the **black** cover, the built-in screen also goes fully dark (brightness 0, so not even
the pointer shows) after **5 seconds** with no real keyboard or trackpad use (Settings →
Privacy: Never, 5, 10, 30 s or 1 min). Move the pointer or press a key and the cover shows
again; type your password to unlock as usual. Agents' input doesn't count, so the screen stays
dark while they work. (Pointer moves wake it only with Input Monitoring allowed; without it,
real and agents' pointer moves can't be told apart, so press a key or click instead.) It saves power and keeps the screen from glowing in a dark room. The
brightness is saved first, so quitting or a crash puts it back (the same way as lid-closed
mode, and the two never fight over it). An external display keeps the black cover, since
macOS can't set its brightness.

### While locked

| Works | Blocked |
|---|---|
| Moving the pointer | Every key, including Esc, Cmd+Tab and F3–F6 |
| Brightness, volume, mute, play / next / previous | Clicks, right-clicks, dragging, scrolling |
| Remote desktop and automation input | Trackpad swipes and pinches |

A small lock appears next to the pointer when a click is blocked, so whoever clicks can tell.
The corner lock glows softly the whole time. In the menu bar icon, a lock drops onto the
laptop's screen and its keyboard goes dark; on unlock the lock opens and lifts away (the default
"Lock drop"; Settings → Look also has Fade and None).

**Sleep and the macOS lock screen.** Lockjaw stays locked through sleep. If the Mac's own lock
screen comes up, Lockjaw steps aside so you can log in there as usual (password, Touch ID,
clicks); once you're back, Lockjaw is still locked until you unlock it.

### Unlocking

1. **Touch ID.** Press the Touch ID button and keep your finger on it: macOS shows its Touch ID
   window and the Mac unlocks. In that window, **Use Mac Password…** opens Lockjaw's panel to
   type your Mac password instead, and **Cancel** (or **Esc**) closes it; it also closes by
   itself after 30 seconds.
2. **Type your Lockjaw password**, anywhere. Nothing shows while you type, right or wrong. Typo?
   Type the whole password again (Delete also works). With Glass rings, the corner lock flies to
   the centre and lands as a water drop, and the glass ripple spreads across the screen (the
   other animations play their own unlock).
   **Or click the invisible spot in the bottom-right corner** of the screen: a glass panel opens
   with Touch ID and a box for your Mac password (next step).
3. In the same panel, **type your Mac password** and press Return. This is the fallback if you
   forget the Lockjaw password.

### When someone tries to open an app

Nothing opens. That's all, unless you turn on **Settings → Privacy → Fake search while locked** (off by default; while off,
Lockjaw doesn't even look at which apps you have). With it on, **Cmd+Space** or a click on the **Spotlight icon** opens a look-alike search. It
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

## The menu bar icon

A small laptop, drawn in one colour so it fits light and dark menu bars:

| Looks like | Means |
|---|---|
| Outline | Unlocked |
| Screen lit (filled) | Lockjaw is keeping the Mac awake |
| Pause bars on the screen | Auto-lock is paused (shown when auto-lock is on) |
| Lock on the screen, keyboard dark | Locked (with Lock drop, the lock drops in when it locks and lifts away when it unlocks; with Fade it fades; with None or Reduce Motion on in macOS, it just switches) |
| "!" on the screen, keyboard dark | Locked, but another app's secure typing hides key presses from Lockjaw |

## Settings

Settings has a sidebar with one short page per topic. Every either/or choice is a switch (only
the seconds/minutes unit of "Lock after" is a picker).

| Page | Setting | Default | What it does |
|---|---|---|---|
| General | Lock by itself when I'm away | On | Auto-lock after the wait below |
| General | Lock after | 1 minute | 5 seconds to 60 minutes, in seconds or minutes |
| General | Mouse movement counts as use | On | Off: only keys, clicks, scrolling and dragging keep it unlocked |
| General | Open Lockjaw when I log in | Off | Starts it with your Mac (also in System Settings → General → Login Items) |
| General | Lock now | — | Locks at once (needs a password and Accessibility) |
| Unlock | Lockjaw password | — | Set or reset (asks for the Mac password or Touch ID first) |
| Keep Awake | Keep the Mac awake while locked | Off | Off: the Mac follows its own sleep settings |
| Keep Awake | Let the display turn off while locked | Off | The Mac stays awake, the screen may turn off |
| Keep Awake | Now: Keep awake … Start / Turn Off | — | The same choices as the menu, with the same status line |
| Keep Awake | Allow display sleep | Off | The same switch as Allow Display Sleep in the menu |
| Keep Awake | Stop when battery is below | On, 20% | 10, 20, 30 or 50%; only on battery; the same as in the menu |
| Lid & Heat | Stay awake with the lid closed, on the charger | Off | Warning first; admin password once (see [Lid closed](#lid-closed-and-heat)) |
| Lid & Heat | Also on battery | Off | Only with the charger switch on; extra warning; always stops below the low-battery level |
| Lid & Heat | Turn the screen fully dark when the lid closes | Off | Only with lid-closed mode on; brightness to 0 while the lid is shut, back when it opens |
| Lid & Heat | Slow down when hot, on battery (Low Power Mode) | On | Only with the lid closed, on battery, and the Mac hot |
| Lid & Heat | Sleep if it stays hot | On | Off only after accepting a risk warning |
| Lid & Heat | Sleep when hot on the charger too | On | Off: on the charger a shut Mac keeps running when hot (very hot still sleeps it) |
| Privacy | Cover the screen while locked | Off | Blur over the screen; unlocking removes it |
| Privacy | Use black instead of blur | Off | A black cover instead |
| Privacy | Text on the cover | Locked · work keeps running | Your own words, one line, up to 60 characters; empty: no text |
| Privacy | Then turn the screen fully off after | 5 s | Never, 5, 10, 30 s or 1 min; only with the black cover |
| Privacy | Fake search while locked | Off | The surprise search and card; off, it doesn't look at your apps at all |
| Privacy | Text they see | This Mac is locked | The text on the lock card |
| Privacy | Only show the apps I pick | Off | Tick apps in a searchable list |
| Privacy | Add a name that isn't installed | none | Extra names for the fake search (up to 20), with or without picking |
| Look | Lock and unlock | Glass rings | Glass rings, Iris, Curtain, Pulse, Fade or None; Preview plays it (Reduce Motion: a short fade; None: nothing) |
| Look | Menu bar icon | Lock drop | Lock drop, Fade or None |
| Look | Show a glowing lock in the top-right corner | On | The corner lock while locked |
| Look | Show a small lock when someone clicks | On | The sign next to the pointer on a blocked click |
| Permissions | Accessibility, Input Monitoring | — | Shows whether each is granted, with a button to open System Settings |
| Updates | Check for Updates… | — | Lockjaw goes online only then, only to GitHub |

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
- **Closing the lid** sleeps the Mac unless you turned on lid-closed mode (Settings → Lid & Heat),
  which needs your admin password once. Whether a Mac stays awake with the lid closed **on
  battery** can depend on the model and macOS version: try it once before relying on it.
- **Not your Mac's lock screen.** The Mac stays signed in, even with the privacy cover.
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

- It never goes online on its own. The only network code is the update check in
  `Sources/App/Updater.swift`, and it runs only when you open **Check for Updates…**: it asks
  GitHub's release API (`api.github.com`) for the latest release and, if you choose **Update
  Now**, downloads that release's zip (from `github.com`, which hands it over from GitHub's
  download server, `release-assets.githubusercontent.com`; a redirect outside GitHub's own
  hosts, `*.github.com` and `*.githubusercontent.com`, is refused). The request carries no account, cookies or stored data: only
  "Lockjaw/<version>" as its name and plain English as its language, so not your Mac's
  language or region. No analytics, no crash reports, no accounts.
- It never saves or sends what you type. While locked it keeps only your last few key presses,
  in memory, to compare with the password; they are never written to disk or to logs.
- It never reads your screen, what's in your files, messages or other apps' windows. (While a File
  Is Downloading… reads only that file's size and dates.)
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
# 1. Network code lives in one file only (the update check), and the checks keep it there:
git clone https://github.com/Rsng-Phoenix/lockjaw.git && cd lockjaw
grep -rlE "URLSession|URLRequest|import Network|CFNetwork|socket\(|NSURLConnection|WebKit" Sources
#    → Sources/App/Updater.swift
grep -rlE "https?://|curl|wget" Sources
#    → Sources/Core/Config.swift (the addresses, and the install command it shows you)

# 2. Watch it live: Lockjaw shows up here only while Check for Updates is checking or downloading.
nettop -p Lockjaw

# 3. See whether it is keeping the Mac awake (only while Keep Awake or the lock setting asks):
pmset -g assertions | grep Lockjaw

# 3b. Lid-closed mode: the one system rule (only if you turned it on), and whether sleep is off:
sudo cat "/etc/sudoers.d/lockjaw-$(id -u)"
pmset -g | grep SleepDisabled

# 4. See everything it logs (update.check, awake.started, lock.started, …):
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
| `./build.sh --checks` | Runs the logic checks (password matching, input rules, settings migration, animation timing, Keep Awake, lid-closed mode and heat, the system rule, update checks with real swap trials, the black cover's blackout and shared dimming, the Keep Awake menu text and the Settings choices, menu bar icon motion and styles, lock animation styles, the cover text, and that only the updater goes online) |
| `./build.sh --icon` | Redraws the icon masters in `assets/` from `tools/MakeIcon.swift`, then builds |
| `./install.sh --source` | Builds and installs |

The source avoids SwiftUI macros so it builds with the Command Line Tools alone. The app is
ad-hoc signed with a requirement tied to its app ID, so macOS keeps its permissions after a rebuild.

## Project structure

```
Sources/Core/       Logic without UI, covered by the checks: password hashing and matching,
                    input rules, idle rules, settings migration, Keep Awake (KeepAwake.swift),
                    lid-closed mode and heat (LidHeat.swift), updates (UpdateRules.swift),
                    black-cover blackout and shared dimming (Blackout.swift),
                    menu bar icon motion (IconMotion.swift), animation styles and cover
                    text (Animations.swift), all timings (Config.swift)
Sources/App/        Input blocker, idle watcher, lock controller, Touch ID / Mac password,
                    storage, settings migration from KeyLock, Keep Awake (PowerKeeper.swift),
                    lid-closed mode and heat (LidKeeper.swift), screen brightness for lid
                    mode and the blackout (ScreenDimmer.swift),
                    update check (Updater.swift, the only network code)
Sources/App/UI/     Animations, corner lock, click sign, unlock panel, fake search,
                    surprise card, menu bar icon, privacy cover, Settings, Quit, How to Use and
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
