#!/bin/sh
# Every long option in a usage line must be in that program's man page and PowerShell help topic.
# Usage: tests/man_test.sh
set -eu
cd "$(dirname "$0")/.."

status=0
check() { # source program
    options=$(grep -m1 '"usage: ' "$1" | grep -oE -e '--[a-z][a-z-]*')
    [ -n "$options" ] || { echo "no usage line in $1" >&2; exit 1; }
    for option in $options; do
        # In roff a hyphen that is typed as one is written "\-".
        roff=$(printf '%s' "$option" | sed 's/-/\\-/g')
        grep -qF -e "$roff" "packaging/man/$2.1" || { echo "$2.1 lacks $option" >&2; status=1; }
        grep -qF -e "$option" "packaging/windows/about_$2.help.txt" || { echo "about_$2 lacks $option" >&2; status=1; }
    done
}
check src/cli.blood wtdu
check gui/src/main.blood wtdu-gui
[ "$status" = 0 ] && echo "man pages: ok"
exit "$status"
