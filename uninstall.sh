#!/bin/bash
# Removes Macbar and everything it keeps on this Mac:
#   curl -fsSL https://raw.githubusercontent.com/rahulornob/macbar-releases/main/uninstall.sh | bash
#
# Macbar's "Uninstall Macbar…" menu item runs this same script (a copy of it, from the app
# bundle) with --wait-pid, after the person confirmed; it then works once Macbar has quit.
#
#   --wait-pid PID   wait for that process to exit instead of quitting Macbar
#   --app PATH       also remove this copy of Macbar.app (the one that was running)
#   --notify         say so in a notification when done (no Terminal to print to)
set -uo pipefail

ID="com.macbar.app"
WAIT_PID=""
EXTRA_APP=""
NOTIFY=0
while (( $# )); do
    case "$1" in
        --wait-pid) WAIT_PID="${2:-}"; shift 2 ;;
        --app) EXTRA_APP="${2:-}"; shift 2 ;;
        --notify) NOTIFY=1; shift ;;
        *) shift ;;
    esac
done

say() { printf '%s\n' "$1"; }
LEFT=()

[[ "$(uname -s)" == "Darwin" ]] || { echo "Macbar runs on macOS; nothing to remove." >&2; exit 1; }

# 1. Stop Macbar and its Now Playing helper.
if [[ -n "$WAIT_PID" ]]; then
    for _ in {1..300}; do kill -0 "$WAIT_PID" 2>/dev/null || break; sleep 0.1; done
elif pgrep -x Macbar >/dev/null 2>&1; then
    say "Quitting Macbar…"
    # A signal, not AppleScript: `quit app` can raise an Automation prompt for Terminal.
    pkill -TERM -x Macbar 2>/dev/null
    for _ in {1..100}; do pgrep -x Macbar >/dev/null 2>&1 || break; sleep 0.1; done
fi
pkill -KILL -x Macbar 2>/dev/null
pkill -f "Macbar.app/Contents/Resources/now-playing.pl" 2>/dev/null

# 2. The app itself, wherever it is installed. Only bundles that really are Macbar.
LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
APPS=("/Applications/Macbar.app" "$HOME/Applications/Macbar.app")
[[ -n "$EXTRA_APP" ]] && APPS+=("$EXTRA_APP")
for app in "${APPS[@]}"; do
    [[ -d "$app" ]] || continue
    [[ "$(defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null)" == "$ID" ]] || continue
    "$LSR" -u "$app" >/dev/null 2>&1
    if rm -rf "$app" 2>/dev/null && [[ ! -e "$app" ]]; then
        say "Removed $app"
    else
        LEFT+=("$app")
    fi
done

# The login item (SMAppService) is registered to the bundle: "Uninstall Macbar…" in the app
# unregisters it before quitting. From Terminal there is no tool for one app's entry, but
# with the bundle gone and unregistered above, Login Items no longer lists it.

# 3. Permissions it was given (Calendar, Screen Recording, Accessibility…).
tccutil reset All "$ID" >/dev/null 2>&1 && say "Reset Macbar's permissions"

# 4. Settings and data: notes, to-dos, water log, activity, caches.
defaults delete "$ID" >/dev/null 2>&1
LIB="$HOME/Library"
for path in \
    "$LIB/Preferences/$ID.plist" \
    "$LIB/Application Support/$ID" \
    "$LIB/Caches/$ID" \
    "$LIB/HTTPStorages/$ID" \
    "$LIB/HTTPStorages/$ID.binarycookies" \
    "$LIB/WebKit/$ID" \
    "$LIB/Saved Application State/$ID.savedState"; do
    [[ -e "$path" ]] && rm -rf "$path"
done
# The per-user cache and temp folders under /var/folders; skipped if getconf has no answer.
for key in DARWIN_USER_CACHE_DIR DARWIN_USER_TEMP_DIR; do
    dir="$(getconf "$key" 2>/dev/null)"
    [[ "$dir" == /* && -e "$dir$ID" ]] && rm -rf "$dir$ID"
done
say "Removed Macbar's settings and data"

# 5. Closed-lid mode's password-free sleep rule, if it was ever turned on. Needs admin.
RULES=()
for rule in /etc/sudoers.d/vorssaint-clamshell /etc/sudoers.d/vorssaint-utils-clamshell /etc/sudoers.d/vorss-clamshell; do
    [[ -e "$rule" ]] && RULES+=("$rule")
done
if (( ${#RULES[@]} )); then
    CMD="pmset -a disablesleep 0; rm -f ${RULES[*]}"
    if [[ -z "$WAIT_PID" ]] && [[ -r /dev/tty ]]; then
        say "Removing the closed-lid sleep rule (asks for your password)…"
        sudo sh -c "$CMD" </dev/tty || LEFT+=("${RULES[@]}")
    else
        osascript -e "do shell script \"$CMD\" with prompt \"Macbar is removing its closed-lid sleep setting.\" with administrator privileges" \
            >/dev/null 2>&1 || LEFT+=("${RULES[@]}")
    fi
fi

if (( ${#LEFT[@]} )); then
    printf '\n! Could not remove (delete these yourself):\n' >&2
    printf '  %s\n' "${LEFT[@]}" >&2
    (( NOTIFY )) && osascript -e 'display notification "Some files could not be removed." with title "Macbar"' >/dev/null 2>&1
    exit 1
fi
printf '\n✓ Macbar is uninstalled.\n'
(( NOTIFY )) && osascript -e 'display notification "Macbar and its data were removed." with title "Macbar uninstalled"' >/dev/null 2>&1
exit 0
