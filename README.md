<img src="packaging/wtdu-gui.png" alt="wtdu icon" align="right" width="128">

# wtdu

**W**ork**T**ree **D**isk **U**sage: an ncdu-style terminal browser for the disk space taken by git
worktrees, for finding and removing leftover ones.

wtdu scans directories for git repositories, asks each for its worktrees (including ones outside the
scanned directory), measures them, and lists them largest first. It needs `git` on `PATH`.

## Install

Linux and macOS:

```bash
curl -fsSL https://raw.githubusercontent.com/XenonIsAwesome/wtdu/main/install.sh | sh
```

Windows (PowerShell):

```powershell
irm https://raw.githubusercontent.com/XenonIsAwesome/wtdu/main/install.ps1 | iex
```

The scripts pick the archive for your OS and CPU, check it against the release's `SHA256SUMS.txt`,
and install `wtdu` to `~/.local/bin` (`/usr/local/bin` as root) or
`%LOCALAPPDATA%\Programs\wtdu`, adding that directory to your `PATH` if needed. Set `WTDU_VERSION`,
`WTDU_INSTALL_DIR` or `WTDU_NO_MODIFY_PATH` to change what they do.

### Manual pages

The scripts also install the documentation:

| Platform | Read it with | Installed in |
|---|---|---|
| Linux, macOS | `man wtdu`, `man wtdu-gui` | `~/.local/share/man` (`/usr/local/share/man` as root) |
| Windows (PowerShell) | `Get-Help about_wtdu`, `Get-Help about_wtdu-gui` | a `wtdu` module in your PowerShell `Modules` folders |

The `wtdu-gui` page comes with the app.

### By hand

Download the archive for your platform from the
[releases page](https://github.com/XenonIsAwesome/wtdu/releases), check it against `SHA256SUMS.txt`,
unpack it and put `wtdu` (`wtdu.exe`) on your `PATH`. The archive also has the man page (`wtdu.1`,
read it with `man ./wtdu.1`) or, on Windows, the help topic (`about_wtdu.help.txt`, plain text).

| Archive | For |
|---|---|
| `wtdu-<version>-linux-x86_64.tar.gz` | Linux, any x86-64 CPU (static) |
| `wtdu-<version>-linux-aarch64.tar.gz` | Linux, ARM64 (static) |
| `wtdu-<version>-windows-x86_64.zip` | Windows 10/11 x86-64 (experimental) |
| `wtdu-<version>-windows-aarch64.zip` | Windows ARM64 (experimental, may be absent) |
| `wtdu-<version>-macos-arm64.tar.gz` | macOS 15 or newer, Apple silicon |

The binaries are not signed. On macOS, a downloaded binary is quarantined; remove the mark once:

```bash
xattr -d com.apple.quarantine ./wtdu
```

On Windows, SmartScreen may warn: choose "More info", then "Run anyway".

## Usage

```bash
wtdu ~/code            # interactive browser
wtdu -o ~/code         # plain text list (also when stdout is not a terminal)
wtdu --json ~/code     # one JSON object
```

![The terminal browser: worktrees listed largest first](docs/screenshots/tui-main.png)

| Details of a worktree | Removing marked worktrees |
|---|---|
| ![Details](docs/screenshots/tui-details.png) | ![Removal](docs/screenshots/tui-remove.png) |

Press `h` for the help panel:

![The help panel: every key, flag and status letter](docs/screenshots/tui-help.png)

The browser is coloured in the Blood language's red, `#dc1f3a` (terminals without true colour get the
nearest shade; `NO_COLOR` turns colour off).

`wtdu [DIRS...]` scans the current directory by default.

| Flag | Meaning |
|---|---|
| `-o`, `--text` | Print a plain text list |
| `--json` | Print JSON (progress goes to stderr) |
| `-e NAME`, `--exclude NAME` | Also skip directories with this name (repeatable) |
| `--no-default-excludes` | Also descend into `node_modules`, `.cache`, `.venv`, ... |
| `-f REGEX`, `--filter REGEX` | Only worktrees whose path or branch matches; `!` negates; smartcase; repeatable |
| `--no-bare` | Hide bare repositories |
| `--missing` | Only worktrees whose directory is missing |
| `--locked` | Only locked worktrees |
| `--linked` | Hide main checkouts |
| `--bench` | Scan, then print timings instead of the list (with `--json`, as JSON) |
| `-j N`, `--jobs N` | Directory scanning threads, up to 32 (default: chosen for you) |
| `-h`, `--help` / `--version` | Help / version, Blood compiler, OS and CPU |

Exit status: 0 on success, 1 when an argument is not a directory or git is missing, 2 for usage
errors, 130 when a non-interactive run is interrupted with Ctrl-C.

### Keys

| Key | Action |
|---|---|
| Up/Down, `j`/`k` | Move |
| PgUp/PgDn; Ctrl-D/Ctrl-U | Page; half page |
| `g`/`G`, Home/End | First; last |
| Enter, `i`, `l`, Right | Details |
| `/`, `?` | Search forward, backward |
| `n`, `N` | Next, previous match |
| `f` | Filter by path or branch |
| `B` `!` `L` `*` | Toggle: hide bare, only missing, only locked, hide main |
| `F` | Clear filters |
| `s` / `o` / `p` | Sort by size / path / repository (again to reverse) |
| Space / `u` | Mark and move down / clear marks |
| `d` | Remove the marked worktrees, or the selected one |
| `b` | Shell in the selected worktree |
| `r` | Rescan |
| `h`, F1 | Help |
| `q` | Quit |

When a popup does not fit the screen, the arrow keys (or `j`/`k`, PgUp/PgDn) scroll it.

Row: size, `+` if marked, size bar, flag (`*` main checkout, `!` missing, `L` locked, `B` bare),
status (`M` modified or untracked files, `?` unknown or not checked yet), path, branch.

### Removal

wtdu removes worktrees only with `git worktree remove`; it never deletes files itself. It refuses
main checkouts and bare repositories. It asks before removing, and asks again for each `-f`
(uncommitted changes) or `-f -f` (locked worktree).

## The graphical app: wtdu-gui

`wtdu-gui` is the same tool as a desktop window in the manner of WinDirStat: a tree list above and a
treemap below, where every file in every worktree is a rectangle as large as the space it takes.

![The window: tree list, treemap and details](docs/screenshots/main.png)

| Zoomed into a worktree | Removing one | Choosing folders |
|---|---|---|
| ![Zoomed](docs/screenshots/zoomed.png) | ![Removal](docs/screenshots/remove.png) | ![Folders](docs/screenshots/folders.png) |

### Installing it

The install scripts ask, after installing `wtdu`, whether to install the app too
(`Also install the graphical app (wtdu-gui)? [y/N]`). `WTDU_GUI=1` or `WTDU_GUI=0` answers in
advance; with no terminal to ask on, nothing but `wtdu` is installed.

```bash
curl -fsSL https://raw.githubusercontent.com/XenonIsAwesome/wtdu/main/install.sh | WTDU_GUI=1 sh
```

It goes to `~/.local/lib/wtdu-gui` (`/usr/local/lib/wtdu-gui` as root) with a `wtdu-gui` link next
to `wtdu`, plus a menu entry on Linux and `~/Applications/wtdu.app` on macOS. On Windows it sits
beside `wtdu.exe`, with a Start menu shortcut. Running the script again updates it.

| Platform | State |
|---|---|
| Linux x86-64, ARM64 | Supported; Ubuntu 22.04 or a distribution as new |
| macOS, Apple silicon | Supported |
| Windows x86-64 | Experimental; a release may not have it |
| Windows ARM64 | Experimental; a release without it installs the x86-64 one, which Windows emulates |

It needs `git`, and on Linux a Vulkan driver and a few system libraries. On Ubuntu and Debian:

```bash
sudo apt-get install git libwayland-client0 libxkbcommon0 libxcb1 libxcb-randr0 libharfbuzz0b libfontconfig1 libfreetype6 libvulkan1 mesa-vulkan-drivers
```

`libwgpu_native.so` comes in the archive and is found next to the program. The Browse… button also
needs `zenity` or `kdialog`, which most desktops already have.

### Using it

```bash
wtdu-gui              # choose folders in the window; recent choices are remembered
wtdu-gui ~/code       # scan at once
```

It takes wtdu's scan and filter flags (`-e`, `--no-default-excludes`, `-f`, `--no-bare`,
`--missing`, `--locked`, `--linked`, `-j`, `-h`, `--version`), not `-o`, `--json` or `--bench`.
On Windows the app has no console, so pipe `--help` and `--version` to see them (`wtdu-gui --version | more`).

Click to select, in the list or the treemap; double-click a folder, project or worktree to zoom in.
Every action has a button and a key:

| Key | Action |
|---|---|
| Up/Down, `j`/`k`; PgUp/PgDn; Home/End | Move; page; ends |
| Right/Left | Expand, collapse |
| Enter; Backspace | Zoom in; zoom out |
| `s` / `o` / `p` | Sort by size / path / repository (again to reverse) |
| `/`, `?`, `n`, `N` | Search names and paths, including files |
| `f`; `B` `!` `L` `*`; `F` | Filter; toggles; clear all |
| Space / `u` | Mark / clear marks |
| `d`, Delete | Remove the marked worktrees, or the selected one |
| `b`; `e`; `c` | Open a terminal; open the file manager; copy the path |
| `r`; `O` | Rescan; choose folders |
| F4 | On the folder screen, browse for a folder (the Browse… button) |
| `h`, F1; `q` | Help; quit |

Removal works as in the terminal: only `git worktree remove`, one question first, one more for each
force, and Cancel is the default.

With around a million files, a search or a relayout can take a few hundred milliseconds. On
macOS, "Open folder" on a folder that could be an app bundle shows it in its parent folder.

Folder and project sizes count the worktrees in them, not other files. The only thing the app saves
is the list of recently scanned folders, in `~/.local/state/wtdu`
(`~/Library/Application Support/wtdu` on macOS, `%LOCALAPPDATA%\wtdu` on Windows).

### Uninstalling it

Linux (as root, the same under `/usr/local`):

```bash
rm -r ~/.local/lib/wtdu-gui ~/.local/bin/wtdu-gui ~/.local/share/applications/wtdu.desktop ~/.local/share/icons/hicolor/256x256/apps/wtdu-gui.png ~/.local/share/man/man1/wtdu-gui.1
```

macOS:

```bash
rm -r ~/.local/lib/wtdu-gui ~/.local/bin/wtdu-gui ~/Applications/wtdu.app ~/.local/share/man/man1/wtdu-gui.1
```

Windows (PowerShell):

```powershell
Remove-Item "$env:LOCALAPPDATA\Programs\wtdu\wtdu-gui*", "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\wtdu.lnk"
Remove-Item "$([Environment]::GetFolderPath('MyDocuments'))\*PowerShell\Modules\wtdu\en-US\about_wtdu-gui.help.txt"
```

## JSON

```json
{
  "schema_version": 1,
  "roots": ["/abs/root"],
  "total_bytes": 12345,
  "repo_count": 1,
  "worktrees": [
    {
      "path": "/abs/path",
      "repo": "/abs/main/path",
      "branch": "main",
      "head": "1a2b3c4d",
      "size_bytes": 12345,
      "main": true,
      "bare": false,
      "locked": false,
      "lock_reason": null,
      "missing": false,
      "dirty": false
    }
  ]
}
```

Worktrees are ordered largest first, then by path. `branch` is `null` when detached; `dirty` is
`null` when unknown, missing or bare. Filters apply.

## Benchmarks

The Python script against wtdu 0.1.0 (the static Linux x86-64 release build), on 4 cores of a
2.3 GHz Xeon with Python 3.13 and git 2.43, with a warm disk cache.

### Runtime

| Run (median of 15) | Python | wtdu | Speed-up |
|---|---|---|---|
| Startup (`--help`) | 38 ms | 0.7 ms | 59x |
| `-o`, 4 worktrees, 400 files | 83 ms | 24 ms | 3.5x |
| `-o`, 50 worktrees, 25,000 files | 1264 ms | 186 ms | 6.8x |
| `-o`, 120 worktrees, 240,000 files | 9246 ms | 576 ms | 16.1x |

Times vary with the machine and disk. To repeat them: `tests/bench.py ./wtdu`.

### Directory search threads

Discovery time (`--bench`) on the same machine, by `--jobs`, for generated trees. The last column
is the default, with the number of threads it chose.

Warm disk cache (median of 9):

| Directories | 1 job | 2 jobs | 4 jobs | 8 jobs | 16 jobs | auto |
|---|---|---|---|---|---|---|
| 100 | 0.8 ms | 0.8 ms | 0.7 ms | 0.8 ms | 0.7 ms | 0.8 ms (1) |
| 5,000 | 24.8 ms | 14.4 ms | 11.4 ms | 13.3 ms | 11.5 ms | 11.9 ms (16) |
| 50,000 | 199 ms | 116 ms | 70.8 ms | 74.8 ms | 80.4 ms | 78.1 ms (16) |
| 300,000 | 1175 ms | 754 ms | 418 ms | 417 ms | 419 ms | 434 ms (16) |

Cold disk cache (median of 3):

| Directories | 1 job | 2 jobs | 4 jobs | 8 jobs | 16 jobs | auto |
|---|---|---|---|---|---|---|
| 100 | 7.4 ms | 6.2 ms | 6.0 ms | 7.0 ms | 8.1 ms | 6.5 ms (1) |
| 5,000 | 314 ms | 184 ms | 116 ms | 86.3 ms | 83.6 ms | 83.9 ms (16) |
| 50,000 | 2977 ms | 1695 ms | 1059 ms | 741 ms | 644 ms | 656 ms (16) |
| 300,000 | 17658 ms | 9939 ms | 5856 ms | 4160 ms | 3445 ms | 3532 ms (16) |

With a warm cache the walk is CPU-bound and stops improving at one thread per CPU; with a cold one
it waits on the disk, and more threads keep helping. So the default is four per CPU, up to 16,
and one for a tree the first 256 directories nearly cover. Disks differ: compare with
`wtdu --bench -j N`. To repeat these tables: `tests/bench_jobs.py ./wtdu` (add `--cold`, as root on
Linux).

### Build size

| Build | Program | Download | Also needs |
|---|---|---|---|
| Python script | 25 KiB | 25 KiB | Python 3 (about 22 MiB: Ubuntu 24.04's `python3.12` packages) and git |
| wtdu, linux-x86_64 | 1.86 MiB | 866 KiB | git |
| wtdu, linux-aarch64 | 1.66 MiB | 844 KiB | git |
| wtdu, windows-x86_64 | 1.83 MiB | 824 KiB | git |
| wtdu, windows-aarch64 | 1.69 MiB | 795 KiB | git |
| wtdu, macos-arm64 | 1.68 MiB | 775 KiB | git |

The script is far smaller by itself; wtdu is larger on disk but needs no interpreter.

`--bench` does the same work as the interactive browser (including `git status`) and prints what
it took:

```
$ wtdu --bench ~/code
cpus: 4
jobs: 1 (chosen)
directories: 38
repositories: 4
worktrees: 4
total size: 4.8 MiB (5017600 bytes)
first result: 5.6 ms
discovery: 3.0 ms
git list: 6.6 ms
measure: 14.6 ms
total: 21.3 ms
```

`first result`, `discovery`, `git list` and `total` count from the start of the scan; `measure` is
how long sizes and `git status` took after that.

## Platform support

Linux and macOS are the main platforms. Windows support is experimental, as it is in the
[Blood](https://github.com/anomalyco/blood) compiler wtdu is written in. Windows ARM64 is
cross-compiled and only smoke-tested (`--version`, `-o`, `--json`): there is no compiler for it, so
the test suite does not run there.

## Differences from the Python script

wtdu is a port of `tests/reference/wtdu.py`. `-o` output matches it.

New: results appear while the scan runs (no loading screen), multi-select removal, `--json`, and the
`M`/`?` status column.

Changed:

- Patterns are PCRE, not Python `re`. Ordinary expressions behave the same.
- Pasted text goes into the filter and search prompts, and is ignored elsewhere, so a paste cannot
  run commands or confirm a removal.
- Popups wrap long lines and scroll when they do not fit, instead of being cut off.
- `d` is refused until discovery and the row's measurement have finished.
- Forcing with `-f -f` is offered when git says the working tree is locked, not whenever its message
  contains the word "locked" (which a path can).
- Directories whose names are not valid UTF-8 are not searched for repositories. Their files are
  still counted in sizes.
- On Windows, sizes are NTFS allocation sizes.

## Building from source

Install [Blood](https://github.com/anomalyco/blood) 0.0.23 (and Clang 16+), then:

```bash
blood pkg fetch
```

```bash
blood test src
```

```bash
blood build --release -o wtdu wtdu.main
```

For a static Linux binary (needs `musl-dev`):

```bash
BLOOD_CPU=generic blood build --release --target x86_64-unknown-linux-musl -o wtdu wtdu.main
```

The app on Linux also needs Clang 19 and wgpu-native. `scripts/linux-gui-deps.sh` installs the
system packages (on a CI runner or in a container: it changes the system), and
`scripts/fetch-wgpu.sh` downloads the pinned wgpu-native and writes the compiler wrapper:

```bash
scripts/fetch-wgpu.sh linux-x86_64 ~/.local/wgpu-native
```

```bash
BLOOD_CC=~/.local/wgpu-native/bin/cc blood build --release -o wtdu-gui wtdu.gui.main
```

Copy `~/.local/wgpu-native/lib/libwgpu_native.so` next to the program. For `blood test gui`,
fetch with `WTDU_DEV_RPATH=1` so that the tests find the library where it is, and set `WTDU_SHOTS`
to keep the screenshots. On macOS neither is needed.

`tests/parity.sh ./wtdu` compares the output with the script's (Linux and macOS, needs `python3`).

## Releasing

Push a tag `vX.Y.Z` matching `src/version.blood`. A tag such as `vX.Y.Z-test` publishes a
pre-release, which the install scripts skip unless `WTDU_VERSION=X.Y.Z-test` asks for it. The release workflow builds nothing: it publishes
the archives that the latest finished pull request CI run built from the tagged source, even if some
of its jobs failed or were cancelled. A platform whose build did not finish is left out, and an
archive that did not pass its smoke test is named in the release notes. So merge a pull request that
is up to date with `main` (or tag its head), and do it while the archives are kept: untested ones
for your repository's artifact retention period, tested ones for 90 days.

## License

MIT
