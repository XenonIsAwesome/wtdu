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
#   WTDU_GUI              1 also installs the graphical app (wtdu-gui), 0 does not; unset: ask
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

# Whether to install the graphical app too. Under `curl | sh` the answer comes from the terminal,
# and without one there is no question and no app. (WTDU_TTY is for the tests.)
gui_wanted() {
    case "${WTDU_GUI:-}" in
        1 | y | yes) return 0 ;;
        0 | n | no) return 1 ;;
    esac
    tty=${WTDU_TTY:-/dev/tty}
    (: < "$tty") 2>/dev/null || return 1
    printf 'Also install the graphical app (wtdu-gui)? [y/N] ' >&2
    answer=
    read -r answer < "$tty" || true
    case "$answer" in
        y | Y | yes | Yes | YES) return 0 ;;
        *) return 1 ;;
    esac
}

# Copies a man page to where `man` looks for the programs in `$dir`: beside a bin directory, else in
# the user's data. An older release has no page, and failing to copy one stops nothing.
install_man() { # page
    [ -f "$1" ] || return 0
    case "$dir" in
        */bin) man1=${dir%/bin}/share/man/man1 ;;
        *) man1=${XDG_DATA_HOME:-$HOME/.local/share}/man/man1 ;;
    esac
    if ! { mkdir -p "$man1" && cp "$1" "$man1/"; }; then say "The man page was not installed."; fi
}

# Puts the directory holding the unpacked app where it belongs, replacing an earlier one. A running
# program keeps the files it has open.
replace_dir() { # from to
    mkdir -p "$(dirname "$2")"
    rm -rf "$2.new" "$2.old"
    cp -R "$1" "$2.new"
    if [ -e "$2" ]; then mv "$2" "$2.old"; fi
    mv "$2.new" "$2"
    rm -rf "$2.old"
}

gui_linux() { # unpacked
    lib=${WTDU_GUI_DIR:-}
    if [ "$(id -u)" = 0 ]; then
        lib=${lib:-/usr/local/lib/wtdu-gui}
        share=/usr/local/share
    else
        lib=${lib:-$HOME/.local/lib/wtdu-gui}
        share=${XDG_DATA_HOME:-$HOME/.local/share}
    fi
    replace_dir "$1" "$lib"
    ln -sf "$lib/wtdu-gui" "$dir/wtdu-gui"
    mkdir -p "$share/applications" "$share/icons/hicolor/256x256/apps"
    cp "$lib/wtdu-gui.png" "$share/icons/hicolor/256x256/apps/wtdu-gui.png"
    # Named after the window title, which is what a Wayland window calls itself; StartupWMClass in
    # the file covers X11. An earlier install used the other name.
    sed "s|@PROGRAM@|$lib/wtdu-gui|" "$lib/wtdu-gui.desktop" > "$share/applications/wtdu.desktop"
    rm -f "$share/applications/wtdu-gui.desktop"
    refresh_icons "$share/icons/hicolor"
}

# A desktop can go on reading an icon cache that predates the new icon. Touching the directory
# marks such a cache as old; where there is one and GTK's tool is at hand, it is rebuilt.
refresh_icons() { # theme directory
    touch "$1" || true
    if [ -f "$1/icon-theme.cache" ] && command -v gtk-update-icon-cache >/dev/null 2>&1; then
        gtk-update-icon-cache -f -t -q "$1" || true
    fi
}

gui_macos() { # unpacked
    lib=${WTDU_GUI_DIR:-}
    if [ "$(id -u)" = 0 ]; then lib=${lib:-/usr/local/lib/wtdu-gui}; else lib=${lib:-$HOME/.local/lib/wtdu-gui}; fi
    replace_dir "$1" "$lib"
    ln -sf "$lib/wtdu-gui" "$dir/wtdu-gui"
    app="$HOME/Applications/wtdu.app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp "$lib/Info.plist" "$app/Contents/Info.plist"
    cp "$lib/wtdu-gui.icns" "$app/Contents/Resources/wtdu-gui.icns"
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$lib/wtdu-gui" > "$app/Contents/MacOS/wtdu-gui"
    chmod 755 "$app/Contents/MacOS/wtdu-gui"
}

# Git Bash: the program goes beside wtdu.exe, with a Start menu shortcut.
gui_windows() { # unpacked
    cp "$1"/* "$dir/"
    WTDU_EXE=$(cygpath -w "$dir/wtdu-gui.exe") WTDU_ICON=$(cygpath -w "$dir/wtdu-gui.ico") \
        powershell.exe -NoProfile -NonInteractive -Command '
            $menu = if ($env:WTDU_START_MENU) { $env:WTDU_START_MENU } else { [Environment]::GetFolderPath("Programs") }
            $link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $menu "wtdu.lnk"))
            $link.TargetPath = $env:WTDU_EXE
            $link.IconLocation = $env:WTDU_ICON
            $link.WorkingDirectory = $env:USERPROFILE
            $link.Save()'
}

# Runs in a subshell of its own: whatever goes wrong here, the terminal program stays installed.
install_gui() { # suffix
    name=$(gui_archive_for "$1")
    if [ -z "$name" ] && [ "$1" = windows-aarch64 ]; then name=$(gui_archive_for windows-x86_64); fi
    if [ -z "$name" ]; then
        say "This release has no graphical app for $1; only wtdu was installed."
        return 0
    fi
    say "Downloading $name"
    fetch "$from/$name" "$tmp/$name" || die "download failed: $name"
    verify "$name"
    mkdir "$tmp/gui"
    case "$name" in
        *.zip) unpack_zip "$tmp/$name" "$tmp/gui" ;;
        *) tar -xzf "$tmp/$name" -C "$tmp/gui" ;;
    esac
    case "$1" in
        linux-*) gui_linux "$tmp/gui"; install_man "$tmp/gui/wtdu-gui.1" ;;
        macos-*) gui_macos "$tmp/gui"; install_man "$tmp/gui/wtdu-gui.1" ;;
        windows-*) gui_windows "$tmp/gui" ;;
    esac
    say "Installed wtdu-gui."
    if ! "$dir/wtdu-gui" --version >/dev/null 2>&1; then
        say "Note: wtdu-gui does not start yet. It needs some system libraries; see the README."
    fi
}

verify() { # name
    want=$(awk -v n="$1" '{ f = $2; sub(/^\*/, "", f) } f == n { print $1; exit }' "$tmp/SHA256SUMS.txt")
    [ "$(sha256_of "$tmp/$1")" = "$want" ] || die "checksum mismatch for $1"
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
    gui_archive_for() {
        awk -v s="-$1." '$2 ~ /^\*?wtdu_gui-/ && index($2, s) { sub(/^\*/, "", $2); print $2; exit }' "$tmp/SHA256SUMS.txt"
    }
    name=$(archive_for "$suffix")
    if [ -z "$name" ] && [ "$suffix" = windows-aarch64 ]; then
        say "No Windows ARM64 build in this release; installing x86-64, which Windows emulates."
        name=$(archive_for windows-x86_64)
    fi
    [ -n "$name" ] || die "this release has no archive for $suffix"

    say "Downloading $name"
    fetch "$from/$name" "$tmp/$name" || die "download failed"
    verify "$name"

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
    install_man "$tmp/out/wtdu.1"

    version=$("$dir/$exe" --version)
    say "Installed $(printf '%s\n' "$version" | sed -n 1p) to $dir/$exe"
    command -v git >/dev/null 2>&1 || say "Note: wtdu needs git, which is not on your PATH."
    add_to_path "$dir"

    if gui_wanted; then
        set +e
        (set -e; install_gui "$suffix")
        status=$?
        set -e
        if [ "$status" != 0 ]; then say "The graphical app was not installed; wtdu was."; fi
    fi
}

# Everything runs from here, so a partly downloaded script does nothing.
main "$@"
