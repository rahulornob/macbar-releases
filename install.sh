#!/bin/bash
# Installs the latest Macbar into Applications and opens it:
#   curl -fsSL https://raw.githubusercontent.com/rahulornob/macbar-releases/main/install.sh | bash
#
# Files fetched with curl carry no "downloaded from the internet" mark, so macOS opens
# Macbar without the unidentified-developer prompt. The DMG and the app inside it are
# checked against Macbar's signing certificate first; anything else is refused.
# MACBAR_INSTALL_DIR and MACBAR_NO_OPEN=1 are for testing.
set -euo pipefail

REPO="rahulornob/macbar-releases"
CERT='certificate leaf = H"ebc1ea497538d8f2d9baad1ee5419be856aa91be"'

fail() { printf '\n✗ %s\n' "$1" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || fail "Macbar runs on macOS."
major="$(sw_vers -productVersion | cut -d. -f1)"
(( major >= 14 )) || fail "Macbar needs macOS 14 Sonoma or later."
# hw.optional.arm64 is 1 on Apple silicon even when this shell runs under Rosetta.
[[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" == 1 ]] \
    || fail "Macbar needs a Mac with Apple silicon (M1 or later)."

echo "Finding the latest Macbar…"
# github.com/…/releases/latest redirects to the newest tag. Unlike the GitHub API it has no
# hourly limit, and release.sh always names the DMG Macbar-<version>.dmg.
LATEST="$(curl -fsSIL -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest" || true)"
TAG="${LATEST##*/tag/}"
[[ "$LATEST" == */tag/* && "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || fail "Could not find a Macbar download. Check your connection and try again."
URL="https://github.com/$REPO/releases/download/$TAG/Macbar-${TAG#v}.dmg"

WORK="$(mktemp -d)"
MOUNT="$WORK/mount"
cleanup() {
    hdiutil detach "$MOUNT" -quiet 2>/dev/null || true
    rm -rf "$WORK"
}
trap cleanup EXIT

echo "Downloading ${URL##*/}…"
curl -fL --progress-bar -o "$WORK/Macbar.dmg" "$URL"

codesign -v --strict -R="$CERT" "$WORK/Macbar.dmg" 2>/dev/null \
    || fail "The download is not signed by Macbar. Nothing was installed."
mkdir -p "$MOUNT"
hdiutil attach "$WORK/Macbar.dmg" -nobrowse -readonly -quiet -mountpoint "$MOUNT" \
    || fail "Could not open the download."
codesign -v --deep --strict -R="identifier \"com.macbar.app\" and $CERT" "$MOUNT/Macbar.app" 2>/dev/null \
    || fail "The app is not signed by Macbar. Nothing was installed."

DEST="${MACBAR_INSTALL_DIR:-/Applications}"
# Update a copy already in ~/Applications in place instead of adding a second one.
if [[ -z "${MACBAR_INSTALL_DIR:-}" && -d "$HOME/Applications/Macbar.app" && ! -d "/Applications/Macbar.app" ]]; then
    DEST="$HOME/Applications"
fi
if [[ ! -w "$DEST" ]]; then
    DEST="$HOME/Applications"
    [[ -d "/Applications/Macbar.app" ]] \
        && echo "Note: an older Macbar in /Applications can't be replaced without admin rights; delete it to avoid two copies."
fi
mkdir -p "$DEST"

if pgrep -x Macbar >/dev/null 2>&1 && [[ -z "${MACBAR_INSTALL_DIR:-}" ]]; then
    echo "Closing the running Macbar…"
    # A signal, not AppleScript: `quit app` can raise an Automation prompt for Terminal.
    pkill -TERM -x Macbar 2>/dev/null || true
    for _ in {1..100}; do pgrep -x Macbar >/dev/null 2>&1 || break; sleep 0.1; done
    pkill -KILL -x Macbar 2>/dev/null || true
fi

echo "Installing into ${DEST}…"
rm -rf "$DEST/.Macbar.app.installing"
ditto "$MOUNT/Macbar.app" "$DEST/.Macbar.app.installing"
rm -rf "$DEST/Macbar.app"
mv "$DEST/.Macbar.app.installing" "$DEST/Macbar.app"
xattr -dr com.apple.quarantine "$DEST/Macbar.app" 2>/dev/null || true

if [[ "${MACBAR_NO_OPEN:-0}" != "1" ]]; then
    open "$DEST/Macbar.app"
fi
printf '\n✓ Macbar is installed in %s and running. Look at the top of your screen.\n' "$DEST"
