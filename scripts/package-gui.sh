#!/bin/sh
# Puts a built wtdu-gui and what goes with it into DIST/wtdu_gui-<version>-<suffix>.tar.gz (.zip on
# Windows). The underscore matters: the install scripts find the terminal program's archive by
# `wtdu-`.
#
# Usage: scripts/package-gui.sh SUFFIX PROGRAM DIST [LIBRARY...]
set -eu

suffix=${1:?suffix}
program=${2:?program}
dist=${3:?output directory}
shift 3
root=$(cd "$(dirname "$0")/.." && pwd)
version=$(sed -n 's/^pub const VERSION: str = "\(.*\)"$/\1/p' "$root/src/version.blood")
[ -n "$version" ]

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
exe=wtdu-gui
case "$suffix" in windows-*) exe=wtdu-gui.exe ;; esac
cp "$program" "$stage/$exe"
chmod 755 "$stage/$exe"
for lib in "$@"; do
    cp "$lib" "$stage/"
    case "$lib" in *wgpu*) cp "$root"/packaging/licenses/wgpu-native-LICENSE.* "$stage/" ;; esac
done
case "$suffix" in
    linux-*) cp "$root/packaging/linux/wtdu-gui.desktop" "$root/packaging/wtdu-gui.png" "$root/packaging/man/wtdu-gui.1" "$stage/" ;;
    macos-*)
        sed "s/@VERSION@/$version/g" "$root/packaging/macos/Info.plist" > "$stage/Info.plist"
        cp "$root/packaging/wtdu-gui.icns" "$root/packaging/man/wtdu-gui.1" "$stage/" ;;
    windows-*) cp "$root/packaging/wtdu-gui.ico" "$root/packaging/windows/about_wtdu-gui.help.txt" "$stage/" ;;
    *) echo "package-gui: unknown suffix '$suffix'" >&2; exit 1 ;;
esac
cp "$root/README.md" "$root/LICENSE" "$stage/"

mkdir -p "$dist"
dist=$(cd "$dist" && pwd)
name="wtdu_gui-$version-$suffix"
cd "$stage"
case "$suffix" in
    windows-*) 7z a -tzip "$dist/$name.zip" ./* >/dev/null; echo "$dist/$name.zip" ;;
    *) tar -czf "$dist/$name.tar.gz" ./*; echo "$dist/$name.tar.gz" ;;
esac
