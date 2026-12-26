#!/usr/bin/env bash
# Smoke test of a built binary: --version, -o and --json on a fixture repository.
# Usage: tests/smoke.sh PATH_TO_WTDU
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)

wtdu=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

git init -q -b main "$tmp/repo"
echo data > "$tmp/repo/file"
git -C "$tmp/repo" add file
git -C "$tmp/repo" commit -qm one
git -C "$tmp/repo" worktree add -q -b side "$tmp/side"
cd "$tmp"

version=$("$wtdu" --version | tr -d '\r')
echo "$version"
[[ ${version%%$'\n'*} =~ ^wtdu\ [0-9]+\.[0-9]+\.[0-9]+$ ]]
pinned=$(sed -n 's/^ *toolchain: "\(.*\)"$/\1/p' "$root/workspace.blood")
grep -qx "compiler: blood $pinned" <<<"$version"
grep -qxE 'os: (linux|macos|windows)' <<<"$version"
grep -qxE 'arch: (x86_64|aarch64)' <<<"$version"
text=$("$wtdu" -o .)
echo "$text"
echo "$text" | grep -F '[main]'
echo "$text" | grep -F '[side]'
json=$("$wtdu" --json .)
echo "$json"
echo "$json" | grep -F '"schema_version":1'
echo "$json" | grep -F '"branch":"side"'
echo "smoke: ok"
