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

install() { HOME="$tmp/home" SHELL=/bin/bash WTDU_BASE_URL="$base" sh "$here/install.sh"; }
rc() { cat "$tmp/home/.bashrc" "$tmp/home/.bash_profile" 2>/dev/null || true; }

if [ "$(id -u)" = 0 ]; then export WTDU_INSTALL_DIR="$tmp/home/.local/bin"; fi
install
"$tmp/home/.local/bin/wtdu" --version
install
[ "$(rc | grep -c 'added by the wtdu installer')" = 1 ] || { echo "PATH line not added exactly once" >&2; exit 1; }

# A wrong checksum installs nothing.
rm -rf "$tmp/home/.local"
echo "0000  $name" > "$release/SHA256SUMS.txt"
if install; then echo "a bad checksum was accepted" >&2; exit 1; fi
[ ! -e "$tmp/home/.local/bin/wtdu" ] && [ ! -e "$tmp/home/.local/bin/wtdu.exe" ]
echo "install.sh: ok"
