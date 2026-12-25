#!/bin/sh
# Installs wtdu from a GitHub release (Linux and macOS; also Git Bash on Windows).
#
#   curl -fsSL https://raw.githubusercontent.com/XenonIsAwesome/wtdu/main/install.sh | sh
#
# Environment:
#   WTDU_VERSION          version to install, e.g. 0.1.0 (default: latest release)
#   WTDU_INSTALL_DIR      where to put the binary (default: ~/.local/bin; /usr/local/bin as root)
#   WTDU_NO_MODIFY_PATH   set to leave shell startup files alone
#   WTDU_BASE_URL         releases URL, for mirrors and tests
set -eu

say() { printf '%s\n' "$*"; }
die() { printf 'wtdu install: %s\n' "$*" >&2; exit 1; }

fetch() { # url file
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 3 -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$2" "$1"
    else
        die "need curl or wget"
    fi
}

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | cut -d' ' -f1
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | cut -d' ' -f1
    else
        die "need sha256sum or shasum to verify the download"
    fi
}

# Unpacks a .zip. Git Bash does not always have unzip, so fall back to PowerShell.
unpack_zip() { # archive directory
    if command -v unzip >/dev/null 2>&1; then
        unzip -q "$1" -d "$2"
    elif command -v powershell.exe >/dev/null 2>&1; then
        WTDU_ZIP=$(cygpath -w "$1") WTDU_OUT=$(cygpath -w "$2") powershell.exe -NoProfile -NonInteractive \
            -Command 'Expand-Archive -LiteralPath $env:WTDU_ZIP -DestinationPath $env:WTDU_OUT'
    else
        die "need unzip"
    fi
}

# Prints the archive suffix for this machine.
detect() {
    os=$(uname -s)
    arch=$(uname -m)
    case "$arch" in
        x86_64 | amd64) arch=x86_64 ;;
        aarch64 | arm64) arch=aarch64 ;;
        *) die "no build for CPU '$arch'" ;;
    esac
    case "$os" in
        Linux) say "linux-$arch" ;;
        Darwin)
            # A shell running under Rosetta reports x86_64 on Apple silicon.
            if [ "$arch" = aarch64 ] || [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ]; then
                say macos-arm64
            else
                die "no build for Intel Macs; build from source"
            fi
            ;;
        MINGW* | MSYS* | CYGWIN*)
            # Git Bash on Windows ARM64 is often an emulated x86-64 program.
            case "$os ${PROCESSOR_ARCHITEW6432:-} ${PROCESSOR_ARCHITECTURE:-}" in *ARM64*) arch=aarch64 ;; esac
            say "windows-$arch"
            ;;
        *) die "no build for '$os'" ;;
    esac
}

# Makes `$1` reachable from new terminals.
add_to_path() {
    case ":$PATH:" in *":$1:"*) return 0 ;; esac
    if [ -n "${WTDU_NO_MODIFY_PATH:-}" ]; then
        say "Add $1 to your PATH to run wtdu by name."
        return 0
    fi
    line="export PATH=\"$1:\$PATH\""
    case "${SHELL:-}" in
        */zsh) rc="${ZDOTDIR:-$HOME}/.zshrc" ;;
        */bash)
            # macOS terminals start login shells, which read .bash_profile.
            if [ "$(uname -s)" = Darwin ]; then rc="$HOME/.bash_profile"; else rc="$HOME/.bashrc"; fi
            ;;
        */fish)
            rc="$HOME/.config/fish/config.fish"
            line="fish_add_path \"$1\""
            mkdir -p "$HOME/.config/fish"
            ;;
        *) rc="$HOME/.profile" ;;
    esac
    if ! grep -qsF "$line" "$rc"; then
        printf '\n# added by the wtdu installer\n%s\n' "$line" >> "$rc"
        say "Added $1 to PATH in $rc."
    fi
    say "Open a new terminal, or run: $line"
}

main() {
    base=${WTDU_BASE_URL:-https://github.com/XenonIsAwesome/wtdu/releases}
    if [ -n "${WTDU_VERSION:-}" ]; then
        from="$base/download/v${WTDU_VERSION#v}"
    else
        from="$base/latest/download"
    fi
    suffix=$(detect)

    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    fetch "$from/SHA256SUMS.txt" "$tmp/SHA256SUMS.txt" || die "cannot download the release list from $from"

    archive_for() {
        awk -v s="-$1." '$2 ~ /^\*?wtdu-/ && index($2, s) { sub(/^\*/, "", $2); print $2; exit }' "$tmp/SHA256SUMS.txt"
    }
    name=$(archive_for "$suffix")
    if [ -z "$name" ] && [ "$suffix" = windows-aarch64 ]; then
        say "No Windows ARM64 build in this release; installing x86-64, which Windows emulates."
        name=$(archive_for windows-x86_64)
    fi
    [ -n "$name" ] || die "this release has no archive for $suffix"

    say "Downloading $name"
    fetch "$from/$name" "$tmp/$name" || die "download failed"
    want=$(awk -v n="$name" '{ f = $2; sub(/^\*/, "", f) } f == n { print $1; exit }' "$tmp/SHA256SUMS.txt")
    [ "$(sha256_of "$tmp/$name")" = "$want" ] || die "checksum mismatch for $name"

    mkdir "$tmp/out"
    case "$name" in
        *.zip) unpack_zip "$tmp/$name" "$tmp/out"; exe=wtdu.exe ;;
        *) tar -xzf "$tmp/$name" -C "$tmp/out"; exe=wtdu ;;
    esac

    if [ -n "${WTDU_INSTALL_DIR:-}" ]; then
        dir=$WTDU_INSTALL_DIR
    elif [ "$(id -u)" = 0 ]; then
        dir=/usr/local/bin
    else
        dir=$HOME/.local/bin
    fi
    mkdir -p "$dir"
    # Copy beside the target, then rename, so a running wtdu is not overwritten in place.
    cp "$tmp/out/$exe" "$dir/.$exe.new"
    chmod 755 "$dir/.$exe.new"
    mv -f "$dir/.$exe.new" "$dir/$exe"

    version=$("$dir/$exe" --version)
    say "Installed $(printf '%s\n' "$version" | sed -n 1p) to $dir/$exe"
    command -v git >/dev/null 2>&1 || say "Note: wtdu needs git, which is not on your PATH."
    add_to_path "$dir"
}

# Everything runs from here, so a partly downloaded script does nothing.
main "$@"
