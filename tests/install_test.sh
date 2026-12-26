#!/usr/bin/env bash
# Runs install.sh against a local copy of a release holding ARCHIVE.
# Usage: tests/install_test.sh dist/wtdu-<version>-<suffix>.(tar.gz|zip)
set -euo pipefail

archive=$1
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
release="$tmp/releases/latest/download"
mkdir -p "$release" "$tmp/home"
cp "$archive" "$release/"
name=$(basename "$archive")
if command -v sha256sum >/dev/null 2>&1; then sum=sha256sum; else sum="shasum -a 256"; fi
(cd "$release" && $sum "$name" > SHA256SUMS.txt)

base="file://$tmp/releases"
# Git Bash: curl needs the Windows form of the path.
if command -v cygpath >/dev/null 2>&1; then base="file:///$(cygpath -m "$tmp")/releases"; fi

# WTDU_TTY points nowhere: no terminal, so no question, unless a case below says otherwise.
install() {
    HOME="$tmp/home" SHELL=/bin/bash WTDU_BASE_URL="$base" WTDU_TTY="${tty:-$tmp/no-terminal}" sh "$here/install.sh"
}
unset WTDU_GUI XDG_DATA_HOME WTDU_GUI_DIR
rc() { cat "$tmp/home/.bashrc" "$tmp/home/.bash_profile" 2>/dev/null || true; }

if [ "$(id -u)" = 0 ]; then export WTDU_INSTALL_DIR="$tmp/home/.local/bin"; fi
install
"$tmp/home/.local/bin/wtdu" --version
install
[ "$(rc | grep -c 'added by the wtdu installer')" = 1 ] || { echo "PATH line not added exactly once" >&2; exit 1; }
man1="$tmp/home/.local/share/man/man1"
case "$name" in *.tar.gz) test -f "$man1/wtdu.1" ;; esac

# The graphical app, with a made-up archive beside the real one. The terminal program's archive is
# still the one found by `wtdu-`.
suffix=${name#wtdu-*-}
suffix=${suffix%.tar.gz}
suffix=${suffix%.zip}
case "$suffix" in
    linux-* | macos-*) ;;
    *) suffix= ;; # Windows is covered through install.ps1.
esac
if [ -n "$suffix" ]; then
    gui="wtdu_gui-9.9.9-$suffix.tar.gz"
    mkdir "$tmp/gui"
    printf '#!/bin/sh\necho wtdu-gui 9.9.9\n' > "$tmp/gui/wtdu-gui"
    chmod 755 "$tmp/gui/wtdu-gui"
    cp "$here/packaging/linux/wtdu-gui.desktop" "$here/packaging/wtdu-gui.png" \
        "$here/packaging/wtdu-gui.icns" "$here/packaging/macos/Info.plist" \
        "$here/packaging/man/wtdu-gui.1" "$tmp/gui/"
    program="$tmp/home/.local/bin/wtdu-gui"

    # Missing: said, and the terminal program is installed all the same.
    out=$(WTDU_GUI=1 install)
    case "$out" in *"no graphical app"*) ;; *) echo "a missing app was not reported" >&2; exit 1 ;; esac
    [ ! -e "$program" ]

    # The old lookup, which knows nothing of the app, still finds the terminal program.
    (cd "$tmp/gui" && tar -czf "$release/$gui" ./*)
    (cd "$release" && $sum "$gui" "$name" > SHA256SUMS.txt)
    found=$(awk -v s="-$suffix." '$2 ~ /^\*?wtdu-/ && index($2, s) { sub(/^\*/, "", $2); print $2; exit }' "$release/SHA256SUMS.txt")
    [ "$found" = "$name" ] || { echo "the old lookup picks $found" >&2; exit 1; }

    # No terminal, "no" in advance, "no" at the prompt: nothing but the terminal program.
    install
    [ ! -e "$program" ]
    WTDU_GUI=0 install
    [ ! -e "$program" ]
    echo n > "$tmp/answer-no"
    tty="$tmp/answer-no" install
    [ ! -e "$program" ]

    # "Yes" at the prompt, then again to update in place.
    echo y > "$tmp/answer-yes"
    # Left by an earlier install: the launcher under its old name, and a stale icon cache.
    share="$tmp/home/.local/share"
    mkdir -p "$share/applications" "$share/icons/hicolor"
    touch "$share/applications/wtdu-gui.desktop"
    echo stale > "$share/icons/hicolor/icon-theme.cache"
    touch -t 200001010000 "$share/icons/hicolor/icon-theme.cache" "$share/icons/hicolor"
    tty="$tmp/answer-yes" install
    "$program" --version
    test -f "$man1/wtdu-gui.1"
    WTDU_GUI=1 install
    "$program" --version
    case "$suffix" in
        linux-*)
            if [ "$(id -u)" != 0 ]; then
                desktop="$tmp/home/.local/share/applications/wtdu.desktop"
                grep -q "^Exec=\"$tmp/home/.local/lib/wtdu-gui/wtdu-gui\"" "$desktop"
                test -f "$tmp/home/.local/share/icons/hicolor/256x256/apps/wtdu-gui.png"
                grep -q '^StartupWMClass=wtdu-gui$' "$desktop"
                [ ! -e "$share/applications/wtdu-gui.desktop" ]
                # Against an old date: rebuilding the cache leaves the time in whole seconds.
                touch -t 200101010000 "$tmp/long-ago"
                [ -n "$(find "$share/icons/hicolor" -maxdepth 0 -newer "$tmp/long-ago")" ]
            fi
            ;;
        macos-*) test -x "$tmp/home/Applications/wtdu.app/Contents/MacOS/wtdu-gui" ;;
    esac

    # A damaged app fails by itself: the terminal program is still installed.
    rm "$tmp/home/.local/bin/wtdu" "$program"
    (cd "$release" && { echo "0000  $gui"; $sum "$name"; } > SHA256SUMS.txt)
    WTDU_GUI=1 install
    [ -x "$tmp/home/.local/bin/wtdu" ] && [ ! -e "$program" ]
fi

# A wrong checksum installs nothing.
rm -rf "$tmp/home/.local"
echo "0000  $name" > "$release/SHA256SUMS.txt"
if install; then echo "a bad checksum was accepted" >&2; exit 1; fi
[ ! -e "$tmp/home/.local/bin/wtdu" ] && [ ! -e "$tmp/home/.local/bin/wtdu.exe" ]
echo "install.sh: ok"
