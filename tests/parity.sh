#!/usr/bin/env bash
# Parity (TEST-5): `wtdu -o` must print what tests/reference/wtdu.py -o prints.
# Usage: tests/parity.sh PATH_TO_WTDU     (Linux and macOS; needs git and python3)
set -euo pipefail

[ $# -eq 1 ] || { echo "usage: $0 PATH_TO_WTDU" >&2; exit 2; }
wtdu=$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")
script=$(cd "$(dirname "$0")" && pwd -P)/reference/wtdu.py

tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
mkdir -p "$HOME/code" "$HOME/outside" "$HOME/second"

blob() { head -c "$2" /dev/urandom > "$1"; }
repo() {
    git init -q -b main "$1"
    blob "$1/big" "$2"
    git -C "$1" add big
    git -C "$1" commit -qm one
}

cd "$HOME/code"
repo repo 300000
printf 'ignored.log\n' > repo/.gitignore
blob repo/ignored.log 90000
ln repo/ignored.log repo/hard.log
ln -s "$HOME/code/repo/big" repo/soft
git -C repo worktree add -q -b Feature/Upper "$HOME/outside/wt1"
git -C repo worktree add -q -b nested "$HOME/code/repo/nested"
blob repo/nested/own 150000
git -C repo worktree add -q -b locked "$HOME/code/locked"
git -C repo worktree lock --reason "keep me" "$HOME/code/locked"
git -C repo worktree add -q -b gone "$HOME/code/gone"
mv gone "$tmp/moved-away"
git -C repo worktree add -q --detach "$HOME/code/det"
blob det/extra 40000
git clone -q --bare repo bare.git
git -C bare.git worktree add -q -b frombare "$HOME/code/frombare"
mkdir -p node_modules skipme
repo node_modules/dep 20000
repo skipme/inner 30000
repo "$HOME/second/two words" 50000

failures=0
check() {
    local name=$1; shift
    local a b
    set +e
    python3 -I "$script" -o "$@" > "$tmp/py.out" 2> "$tmp/py.err"; a=$?
    "$wtdu" -o "$@" > "$tmp/bl.out" 2> "$tmp/bl.err"; b=$?
    set -e
    local ok=1
    [ "$a" = "$b" ] || ok=0
    # Equal sizes are ordered by thread timing in the script: compare the lines sorted.
    diff <(LC_ALL=C sort "$tmp/py.out") <(LC_ALL=C sort "$tmp/bl.out") > "$tmp/diff" || ok=0
    diff <(grep -E '^(Total:|wtdu: not)' "$tmp/py.err" || true) \
         <(grep -E '^(Total:|wtdu: not)' "$tmp/bl.err" || true) >> "$tmp/diff" || ok=0
    # And the sizes must not increase down the list.
    awk 'BEGIN { m["B"]=1; m["KiB"]=1024; m["MiB"]=1048576; m["GiB"]=1073741824; prev=-1 }
         { v = $1 * m[$2]; if (prev >= 0 && v > prev) exit 1; prev = v }' "$tmp/bl.out" || {
        ok=0; echo "not ordered by size" >> "$tmp/diff"; }
    if [ "$ok" = 1 ]; then
        echo "ok    $name ($(wc -l < "$tmp/bl.out" | tr -d ' ') rows)"
    else
        echo "FAIL  $name (exit: script $a, wtdu $b)"
        cat "$tmp/diff"
        failures=$((failures + 1))
    fi
}

cd "$HOME/code"
check "default root"
check "explicit root" "$HOME/code"
check "tilde root" '~/code'
check "relative root with dots" ../code/./
check "two roots" . "$HOME/second"
check "a nested root" repo
check "filter" -f feature .
check "filter, smartcase" -f Feature .
check "filter, no smartcase match" -f FEATURE .
check "filter, negated" -f '!repo' .
check "filter, two" -f code -f '!locked' .
check "filter, branch anchor" -f '^locked$' .
check "filter, home path" -f '^~/outside' .
check "filter, invalid regex" -f 'a(' .
check "filter, nothing left" -f zzzzzz .
check "no bare" --no-bare .
check "missing only" --missing .
check "locked only" --locked .
check "linked only" --linked .
check "toggles together" --linked --no-bare -f code .
check "exclude" -e skipme .
check "exclude twice" -e skipme -e outside .
check "no default excludes" --no-default-excludes .
check "not a directory" /nonexistent-wtdu
check "a file as root" repo/big

if [ "$failures" != 0 ]; then
    echo "$failures parity check(s) failed" >&2
    exit 1
fi
echo "parity: all checks passed"
