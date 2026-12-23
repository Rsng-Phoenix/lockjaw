#!/usr/bin/env bash
# Installs Lockjaw into /Applications (or ~/Applications when /Applications is not writable).
# Everything runs from main() on the last line, so a half-downloaded copy runs nothing.
set -euo pipefail

APP_NAME="Lockjaw"
BUNDLE_ID="io.github.rsng-phoenix.lockjaw"
# Earlier name of the app; an old copy is removed so the two never block input together.
LEGACY_APP_NAME="KeyLock"
LEGACY_BUNDLE_ID="io.github.rsng-phoenix.keylock"
REPO="Rsng-Phoenix/lockjaw"
ZIP_NAME="Lockjaw-macOS.zip"
# The one release this script installs, and the SHA-256 of its zip. Both change only with a
# release, here in the repository: a different zip (another version, or a changed file) is
# refused, never installed.
VERSION="1.0.4"
ZIP_SHA256="7a58f543330c6a7f768a22744610e73799039063cca3c84c14873d7df67682d3"
ZIP_URL="https://github.com/$REPO/releases/download/v$VERSION/$ZIP_NAME"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
WORK=""    # temporary download folder, removed on exit
BUILT=""   # the app to install, set by get_app
REMOVE_FAILED=0   # set by remove_app when a copy could not be removed
LID_FAILED=0      # set by remove_lid_rule when something could not be undone
SUDOERS_DIR="/etc/sudoers.d"   # where lid-closed mode's rule lives

usage() {
    cat <<EOF
Installs $APP_NAME into /Applications (or ~/Applications when /Applications is not writable).

One line, no clone needed (installs $APP_NAME $VERSION, checked against its SHA-256):
  curl -fsSL https://raw.githubusercontent.com/$REPO/main/install.sh | bash

From a clone of the repository:
  ./install.sh               download, check and install $APP_NAME $VERSION (also used to update)
  ./install.sh --source      build from source instead (needs the Xcode Command Line Tools)
  ./install.sh --uninstall   remove the app and its macOS permissions
EOF
}

step() { printf '\033[36m==> %s\033[0m\n' "$*"; }
fail() { printf '\033[31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

remove_app() {
    local name="$1" dir
    for dir in "/Applications" "$HOME/Applications"; do
        # Copies an interrupted in-app update left next to the app.
        local extra
        for extra in "$dir/$name.app.previous" "$dir/$name.app.new"; do
            if [[ -d "$extra" ]] && ! rm -rf "$extra" 2>/dev/null; then
                echo "Could not remove $extra (needs an administrator); remove it in Finder." >&2
                REMOVE_FAILED=1
            fi
        done
        [[ -d "$dir/$name.app" ]] || continue
        [[ -x "$LSREGISTER" ]] && "$LSREGISTER" -u "$dir/$name.app" >/dev/null 2>&1 || true
        if rm -rf "$dir/$name.app" 2>/dev/null; then
            echo "Removed $dir/$name.app"
        else
            # Owned by an administrator or another user: say so (on stderr, so it is never hidden).
            echo "Could not remove $dir/$name.app (needs an administrator); remove it in Finder." >&2
            REMOVE_FAILED=1
        fi
    done
}

reset_permissions() {
    tccutil reset Accessibility "$1" >/dev/null 2>&1 || true
    tccutil reset ListenEvent "$1" >/dev/null 2>&1 || true
}

legacy_installed() {
    [[ -d "/Applications/$LEGACY_APP_NAME.app" || -d "$HOME/Applications/$LEGACY_APP_NAME.app" ]]
}

# Lid-closed mode leaves one sudoers rule per account; a crash may also have left system
# sleep off. Both are undone here (asks for the admin password only if there is something).
remove_lid_rule() {
    local rule="$SUDOERS_DIR/lockjaw-$(id -u)"
    local LEGACY_RULE="$SUDOERS_DIR/lockjaw"   # an early test build's shared name
    local sleep_off low_power
    # Records with nothing to undo on the system: a crash's brightness (the next start would
    # have put it back; there is none now) and a sleep owed after an update.
    defaults delete "$BUNDLE_ID" dimmedBrightness 2>/dev/null || true
    defaults delete "$BUNDLE_ID" dimmedDisplay 2>/dev/null || true
    defaults delete "$BUNDLE_ID" sleepOwedAfterUpdate 2>/dev/null || true
    defaults delete "$BUNDLE_ID" updateExpectedVersion 2>/dev/null || true
    sleep_off="$(defaults read "$BUNDLE_ID" sleepDisabledByLockjaw 2>/dev/null || echo 0)"
    low_power="$(defaults read "$BUNDLE_ID" lowPowerSourceByLockjaw 2>/dev/null || true)"
    [[ -f "$rule" || -f "$LEGACY_RULE" || "$sleep_off" == "1" || -n "$low_power" ]] || return 0
    step "Removing its lid-closed rule"
    if [[ "$low_power" == "c" || "$low_power" == "b" ]]; then
        if sudo /usr/bin/pmset "-$low_power" lowpowermode 0; then
            defaults delete "$BUNDLE_ID" lowPowerSourceByLockjaw 2>/dev/null || true
        else
            echo "Run: sudo pmset -$low_power lowpowermode 0"; LID_FAILED=1
        fi
    fi
    if [[ "$sleep_off" == "1" ]]; then
        if sudo /usr/bin/pmset -a disablesleep 0; then
            defaults delete "$BUNDLE_ID" sleepDisabledByLockjaw 2>/dev/null || true
        else
            echo "Run: sudo pmset -a disablesleep 0"; LID_FAILED=1
        fi
    fi
    local file
    for file in "$rule" "$LEGACY_RULE"; do
        if [[ -f "$file" ]]; then
            sudo /bin/rm -f "$file" || { echo "Run: sudo rm -f $file"; LID_FAILED=1; }
        fi
    done
    return 0
}

uninstall() {
    remove_lid_rule
    step "Removing $APP_NAME"
    remove_app "$APP_NAME"
    remove_app "$LEGACY_APP_NAME"
    step "Resetting its Accessibility and Input Monitoring permissions"
    reset_permissions "$BUNDLE_ID"
    reset_permissions "$LEGACY_BUNDLE_ID"
    if (( REMOVE_FAILED )); then
        echo "Partly uninstalled: remove the app(s) named above in Finder."
    fi
    if (( LID_FAILED )); then
        echo "Partly uninstalled: run the command(s) shown above to finish."
    fi
    if (( ! REMOVE_FAILED && ! LID_FAILED )); then
        echo "Uninstalled."
    fi
    echo "If you turned on \"Open $APP_NAME when I log in\", macOS drops it with the app;"
    echo "check System Settings → General → Login Items if it is still listed."
    echo "To also delete the saved password hash and settings:"
    echo "  rm -rf \"$HOME/Library/Application Support/$APP_NAME\""
    echo "  defaults delete $BUNDLE_ID"
    echo "  security delete-generic-password -s $BUNDLE_ID   # only if an earlier version made it"
    echo "and, if you used the old $LEGACY_APP_NAME:"
    echo "  security delete-generic-password -s $LEGACY_BUNDLE_ID"
    echo "  defaults delete $LEGACY_BUNDLE_ID"
}

# Sets BUILT to the app to install: built from this clone, or downloaded. (Not run inside
# $(...): there a failing step would not stop the script.)
get_app() {
    local mode="$1" work="$2" src
    if [[ "$mode" == "source" ]]; then
        src="$(cd "$(dirname "${BASH_SOURCE[0]:-}")" 2>/dev/null && pwd || true)"
        [[ -n "${BASH_SOURCE[0]:-}" && -f "$src/build.sh" ]] \
            || fail "--source must be run from a clone of the repository (./install.sh --source)."
        xcode-select -p >/dev/null 2>&1 || fail "Install the Command Line Tools first:  xcode-select --install"
        step "Building from source"
        # Remove the last build first, so a failed build can never install an old copy.
        rm -rf "$src/build/$APP_NAME.app"
        "$src/build.sh" || fail "The build failed; nothing was installed."
        BUILT="$src/build/$APP_NAME.app"
    else
        step "Downloading $APP_NAME $VERSION"
        curl -fL --progress-bar "$ZIP_URL" -o "$work/$ZIP_NAME" || fail "Download failed: $ZIP_URL"
        local sum
        sum="$(shasum -a 256 "$work/$ZIP_NAME" | awk '{print $1}')"
        [[ "$sum" == "$ZIP_SHA256" ]] \
            || fail "The download is not the $APP_NAME $VERSION release (its SHA-256 doesn't match); nothing was installed."
        ditto -x -k "$work/$ZIP_NAME" "$work" || fail "Could not unzip the download."
        [[ -d "$work/$APP_NAME.app" ]] || fail "The download did not contain $APP_NAME.app."
        local plist="$work/$APP_NAME.app/Contents/Info.plist" version id
        version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist" 2>/dev/null || true)"
        id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist" 2>/dev/null || true)"
        [[ "$version" == "$VERSION" && "$id" == "$BUNDLE_ID" ]] \
            || fail "The download holds ${id:-an unknown app} ${version:-?}, not $APP_NAME $VERSION; nothing was installed."
        BUILT="$work/$APP_NAME.app"
    fi
}

main() {
    local mode="release" arg
    for arg in "$@"; do
        case "$arg" in
            --source)    mode="source" ;;
            --uninstall) mode="uninstall" ;;
            -h|--help)   usage; exit 0 ;;
            *)           fail "Unknown option: $arg  (use --source, --uninstall or --help)" ;;
        esac
    done

    [[ "$(uname -s)" == "Darwin" ]] || fail "$APP_NAME runs on macOS only."
    local macos_major
    macos_major="$(sw_vers -productVersion | cut -d. -f1)"
    (( macos_major >= 14 )) || fail "$APP_NAME needs macOS 14 or newer."

    # Lockjaw asks for its password before it quits, so the installer never force-quits it.
    local name
    for name in "$APP_NAME" "$LEGACY_APP_NAME"; do
        if pgrep -u "$UID" -x "$name" >/dev/null 2>&1; then
            fail "$name is running. Quit it from its menu bar icon (Quit ${name}…), then run this again."
        fi
    done

    if [[ "$mode" == "uninstall" ]]; then
        uninstall
        (( REMOVE_FAILED || LID_FAILED )) && exit 1   # partly uninstalled
        exit 0
    fi

    local built dest
    WORK="$(mktemp -d -t lockjaw-install)"
    trap 'rm -rf "$WORK"' EXIT
    get_app "$mode" "$WORK"
    built="$BUILT"
    [[ -d "$built" ]] || fail "No app to install."

    # An ad-hoc signature shows the files arrived complete and unchanged; it is not a
    # check of who made them (the app is not signed by a registered developer).
    codesign --verify "$built" >/dev/null 2>&1 || fail "The app is damaged or incomplete; not installing it."

    dest="/Applications"
    if [[ ! -w "$dest" ]]; then
        dest="$HOME/Applications"
        mkdir -p "$dest"
    fi

    step "Installing to $dest"
    remove_app "$APP_NAME" >/dev/null    # also a copy left in the other Applications folder
    (( REMOVE_FAILED == 0 )) || fail "Remove the old $APP_NAME named above in Finder, then run this again."
    ditto "$built" "$dest/$APP_NAME.app"
    touch "$dest/$APP_NAME.app"   # a fresh date makes Finder show the new icon, not a cached one
    codesign --verify "$dest/$APP_NAME.app" >/dev/null 2>&1 || fail "The copy in $dest is incomplete; not opening it."
    # The app is not notarized by Apple; this copy came from the release you chose to
    # install, so clear any download flag that would make macOS refuse to open it.
    xattr -dr com.apple.quarantine "$dest/$APP_NAME.app" 2>/dev/null || true
    [[ -x "$LSREGISTER" ]] && "$LSREGISTER" -f "$dest/$APP_NAME.app" >/dev/null 2>&1 || true

    # Only now that the new app is in place: remove the old one.
    if legacy_installed; then
        step "Removing the old $LEGACY_APP_NAME (settings and password carry over to $APP_NAME)"
        remove_app "$LEGACY_APP_NAME"
        reset_permissions "$LEGACY_BUNDLE_ID"
    fi

    step "Opening $APP_NAME"
    open "$dest/$APP_NAME.app"

    echo
    printf '\033[32mInstalled: %s\033[0m\n' "$dest/$APP_NAME.app"
    echo "First run: turn $APP_NAME on in System Settings → Privacy & Security → Accessibility"
    echo "(called \"Device Control and Data Access\" on macOS 27) and → Input Monitoring,"
    echo "then set your $APP_NAME password in the Settings window that opens."
}

main "$@"
