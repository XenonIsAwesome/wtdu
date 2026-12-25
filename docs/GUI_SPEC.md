# wtdu-gui: implementation spec

This file lives at `docs/GUI_SPEC.md` in `XenonIsAwesome/wtdu`. Ticket: MSC-34.

## 1. Summary

Add `wtdu-gui`, a native desktop window for wtdu in the style of WinDirStat: an expandable tree list
on top and a treemap below, squares inside squares, from folders down to projects, worktrees,
subfolders and files. It does everything the terminal UI does, ships as a separate binary for the
same five targets, and can be started from a terminal or an app launcher.

## 2. Background

- wtdu is already written in Blood (`toolchain: "0.0.23"`). `docs/SPEC.md` is the spec for the
  terminal program; its rules for discovery (SCAN), size measurement (SIZE), filtering (FMT) and
  removal (DEL) apply to the GUI unchanged.
- `docs/SPEC.md` listed a GUI as out of scope. This document supersedes that line only.
- Blood ships a GUI package, `ui` (with `ui.kit`, `ui.app`, `ui.desktop`). Before writing code, read
  `pkg/ui/README.md`, `pkg/ui/AGENTS.md` and `blood guide ui` **at the `v0.0.23` tag**, not on
  `main`: `main` has features 0.0.23 lacks.
- Known limits of `ui` at 0.0.23:
  - Only the left mouse button reaches the app. There are no right or middle clicks.
  - `ui.desktop` has no file dialogs on Linux.
  - `v.canvas` draws at most 256 strokes and 128 triangles.
  - Linux has no horizontal scrolling, no screen reader support and no input method on Wayland.
  - Windows support is experimental.
  - Linux needs Clang 19+, `wgpu-native` v29, a Vulkan driver, and the Wayland, XCB, xkbcommon,
    FreeType, HarfBuzz and Fontconfig development packages.

## 3. Scope

**In scope:** the `wtdu-gui` binary; tree list and treemap; file-level measurement; every terminal UI
action; a folder screen with recent folders; app launchers; packaging, install scripts, CI, release,
tests and README.

**Out of scope:** deleting, trashing, moving or renaming files or folders; a file-type legend pane;
themes and settings screens; native file dialogs; code signing and notarization; package managers;
auto-update; any change to the behavior of the `wtdu` command.

## 4. Decisions (do not reopen)

| Topic | Decision |
|---|---|
| Language | Blood 0.0.23 and its `ui` package |
| Binary | Separate `wtdu-gui`. `wtdu` stays as it is, static on Linux |
| Depth | Down into worktree folders and individual files |
| Layout | Tree list plus treemap, selection linked |
| Colors | By file type; worktree status on borders and labels |
| Navigation | Click selects, double-click zooms, several levels visible, breadcrumb |
| Actions | Everything the terminal UI does |
| Deleting | Whole worktrees only, through `git worktree remove` |
| Platforms | All five wtdu targets; Linux and macOS required; Windows never blocks a release |
| GPU library | `wgpu-native` bundled in the download where it is needed |
| Start-up | Command line and app launcher; with no folders, always ask |
| Install | The install scripts ask whether to install the GUI |

## 5. Requirements

### 5.1 Start-up (RUN)

- **RUN-1** `wtdu-gui [DIRS...]` accepts the same scan and filter flags as `wtdu`: `-e`,
  `--no-default-excludes`, `-f`, `--no-bare`, `--missing`, `--locked`, `--linked`, `-j`, `-h`,
  `--version`. `-o`, `--json` and `--bench` are usage errors (exit 2). Root errors are as in CLI-3.
- **RUN-2** With DIRS, scanning starts immediately.
- **RUN-3** Without DIRS, a folder screen is shown: a path field (prefilled with the current
  directory when started from a terminal, otherwise the home directory), directory name suggestions
  while typing, `~` expansion, the ability to add more than one folder, a Scan button, and a list of
  up to 10 recent folder sets that start a scan on click. It is shown every time.
- **RUN-4** Recent folders are the only saved state: `$XDG_STATE_HOME/wtdu` (default
  `~/.local/state/wtdu`) on Linux, `~/Library/Application Support/wtdu` on macOS,
  `%LOCALAPPDATA%\wtdu` on Windows. A missing or corrupt file is ignored.
- **RUN-5** A toolbar button returns to the folder screen.
- **RUN-6** `git` not found, or a window that cannot open, prints a clear message to stderr and
  exits 1. When there is no terminal (launcher start) and a window can open, show the error in the
  window. On macOS, also look for `git` in `/opt/homebrew/bin` and `/usr/local/bin`, since apps
  started from Finder get a short `PATH`.

### 5.2 Hierarchy (TREE)

- **TREE-1** Levels: scanned root, intermediate folders, project (repository), worktree, folders,
  files. Chains of folders with a single child may be shown as one node (`a/b/c`).
- **TREE-2** A project sits in the folder that holds its main path. All its worktrees are its
  children wherever they are on disk; a worktree outside the project's folder shows its real path.
  A project whose main path is outside every root goes under a top node `Outside scanned folders`.
- **TREE-3** A project's size is the sum of its worktrees; a folder's size is the sum of the
  projects in it. Files that belong to no worktree are not measured. The window says so (a tooltip
  or note on folder nodes).
- **TREE-4** Each file and folder inside a worktree is a node, including `.git`, hidden and ignored
  files. SIZE-1 to SIZE-6 apply: nested worktrees are excluded from their parent, symlinks are not
  followed, and a later hard link to an already counted file has size 0 and says why.
- **TREE-5** A worktree's total equals what `wtdu --json` reports for it on an unchanged tree.
- **TREE-6** Missing worktrees and bare repositories appear in the list; missing ones have size 0.

### 5.3 Tree list (LIST)

- **LIST-1** Upper pane, virtualized (`v.list`), with expand and collapse.
- **LIST-2** Columns: name; size (FMT-1); percent of parent with a bar; file count; flag (FMT-3);
  dirty marker (`M`, `?`); branch. Project and worktree columns are empty where they do not apply.
- **LIST-3** Sort by size (default, descending), path or repository, within each parent. Choosing
  the active sort again reverses it.
- **LIST-4** Selecting in the list highlights the square, and selecting a square expands the list to
  that row and scrolls to it.
- **LIST-5** The divider between the panes can be dragged. The window stays usable at 800x600.

### 5.4 Treemap (MAP)

- **MAP-1** Squarified treemap. Area is proportional to size. Folders, projects and worktrees are
  frames holding their children, with a name and size label when there is room.
- **MAP-2** Files are colored by extension: the 12 extensions with the most bytes in the scan get
  distinct colors that stay stable while zooming; the rest are grey. Hovering shows name, full path,
  size and type in a status line or tooltip.
- **MAP-3** Worktree frames show status by border style and a label or icon, not color alone: main
  checkout, linked, dirty, locked, missing, bare.
- **MAP-4** Click selects the deepest item under the pointer; clicking a frame's label selects the
  frame. Double-click zooms into the folder, project or worktree (for a file, its parent). Enter
  also zooms. Backspace, a breadcrumb and an Up button zoom out.
- **MAP-5** Items too small to draw (under about 3 px a side) are merged into one hatched
  `N small items` block that zooms into their parent.
- **MAP-6** The treemap re-lays out on resize and zoom. Do not exceed the canvas limits in section
  2; nothing may be silently dropped (`Ctx.dropped()` stays 0).

### 5.5 Live scanning (LIVE)

- **GLIVE-1** The window appears at once. Projects and worktrees show in the list as git reports
  them, with a progress line (directories and repositories found, then measured out of total).
- **GLIVE-2** Sizes, the tree and the treemap fill in as worktrees are measured. Selection and zoom
  stay on the same item across updates. Treemap re-layout is throttled to a few times a second.
- **GLIVE-3** Scanning and git calls never run on the UI thread (see `ui.inbox`). Input stays
  responsive within about 100 ms.
- **GLIVE-4** Rescan cancels the running scan and starts again. Closing the window cancels and
  exits promptly.

### 5.6 Actions (ACT)

There are no right clicks, so every action is a toolbar button or a button in a details panel for
the selected item, and also has a keyboard shortcut.

- **ACT-1** Search, forward and backward with wrap (`/`, `?`, `n`, `N`), over names and paths,
  including files. A match is expanded, selected and highlighted.
- **ACT-2** Filter field with FMT-4 semantics (`f`; empty clears), plus toggles for hide bare, only
  missing, only locked and hide main (`B`, `!`, `L`, `*`), and clear all (`F`). Filters affect both
  panes and the totals.
- **ACT-3** Details panel. Worktree: the UI-3 fields. Project: path, worktree count, total size.
  Folder or file: path, size, share of its worktree, file count, type.
- **ACT-4** Mark worktrees (Space, or a checkbox) and clear marks (`u`), per SEL-1 and SEL-2. The
  toolbar shows the marked count and size.
- **ACT-5** Remove worktree (`d`, Delete): DEL-1 to DEL-5 and SEL-3 to SEL-5, with dialogs in place
  of prompts. Forced removals are each confirmed in their own dialog, showing git's first error line
  and the lock reason. The dialog's default button is Cancel. Removal is disabled until discovery
  and that worktree's measurement have finished. With a file or folder selected, Remove is
  disabled.
- **ACT-6** Open shell (`b`): open the system terminal in the selected worktree, or in the selected
  folder. Linux: `$TERMINAL`, then `x-terminal-emulator`, then common terminals; macOS:
  Terminal.app; Windows: Windows Terminal, then `cmd.exe`. Say so if none is found. Pass the path as
  an argument or working directory, never inside a shell string.
- **ACT-7** Open in file manager: a folder opens itself; a file opens its containing folder. wtdu
  never opens or runs a file.
- **ACT-8** Copy path to the clipboard.
- **ACT-9** Rescan (`r`), help with all shortcuts (`h`, F1), quit (`q`). Single-letter shortcuts do
  not fire while a text field has focus; Esc leaves the field or closes the dialog.

### 5.7 Look

Dark theme with the terminal UI's red, `#dc1f3a`, as the accent. Text and markers stay readable on
every treemap color.

## 6. Architecture

- Share discovery, porcelain parsing, measurement rules, filtering, sorting, formatting and removal
  with the terminal program. Do not copy them. Refactor where a module is tied to the terminal.
- Measurement gains an option to keep the per-entry tree. The terminal program must not pay for it
  in memory or speed (check with `wtdu --bench`).
- GUI code lives in its own namespace: hierarchy model, treemap layout (pure, testable), tree list,
  treemap view, dialogs, platform launch helpers.
- `wtdu` must build and link exactly as before: static musl, no `ui` or native GUI dependency. If one
  `package.blood` cannot give that, use a second package (for example `gui/`) that shares the
  sources.
- Store the tree compactly (arena with indexes, names once, paths rebuilt on demand). Target: under
  300 MB of resident memory for 1,000,000 files, not counting GPU driver memory.

## 7. Platforms and packaging

| Target | GUI | Notes |
|---|---|---|
| `linux-x86_64` | required | Dynamic glibc; build in an Ubuntu 22.04 container; bundle `libwgpu_native.so` |
| `linux-aarch64` | required | Same, on an ARM Linux runner |
| `macos-arm64` | required | Metal; bundle `wgpu-native` only if the build actually needs it |
| `windows-x86_64` | best effort | Direct3D 12 and DirectWrite; see Blood's Windows guide |
| `windows-aarch64` | best effort | Cross-compiled, as for `wtdu` |

- **PKG-1** Archives are named `wtdu_gui-<version>-<suffix>.tar.gz` (`.zip` on Windows). The
  underscore is required: existing copies of the install scripts pick the CLI archive by matching
  `wtdu-` and the suffix, so a `wtdu-gui-` name would be picked by mistake.
- **PKG-2** Each holds `wtdu-gui`, bundled libraries with their licenses, an icon, the launcher
  files, `README.md` and `LICENSE`. The Linux binary finds its library next to itself (`$ORIGIN`
  run path), not through `LD_LIBRARY_PATH`.
- **PKG-3** `wgpu-native` is downloaded at build time from its official release, v29, pinned and
  checked by SHA-256.
- **PKG-4** The README lists the system packages and Vulkan driver a Linux user still needs.
- **PKG-5** Draw an original, simple icon (nested squares in the accent red).
- **PKG-6** If a Windows GUI target cannot be made to work after real effort, leave it out, record
  why in `docs/BLOOD_NOTES.md` and the README, and keep its CI job non-blocking.

## 8. Install scripts and launchers

- **INST-1** `install.sh` and `install.ps1` install `wtdu` as today, then ask
  `Also install the graphical app (wtdu-gui)? [y/N]`. Under `curl | sh`, read the answer from
  `/dev/tty`. With no terminal, skip without prompting. `WTDU_GUI=1` or `WTDU_GUI=0` answers in
  advance.
- **INST-2** If the release has no GUI archive for the platform, say so. A GUI failure never undoes
  or fails the CLI install. Checksums are verified as for the CLI.
- **INST-3** Put the program and its libraries in their own directory
  (`~/.local/lib/wtdu-gui`, or under `/usr/local/lib` as root; `%LOCALAPPDATA%\Programs\wtdu` on
  Windows) and make `wtdu-gui` reachable on `PATH`.
- **INST-4** Launchers: Linux, a `.desktop` file and icon under `~/.local/share` (or
  `/usr/local/share`); macOS, `~/Applications/wtdu.app`; Windows, a Start menu shortcut.
- **INST-5** Running the script again updates in place. The README says how to uninstall.

## 9. Testing

- **GTEST-1** Unit tests for treemap layout (areas proportional, no overlap, inside the parent,
  small-item merging, zero sizes), hierarchy building (outside roots, nested and missing worktrees,
  bare repositories), extension coloring and recent-folder storage.
- **GTEST-2** Headless UI tests with `ui.Scene` and `ui.FakeShell`: selection linking, zoom and
  breadcrumb, filters, search, marks, removal dialogs including declined escalation, removal blocked
  during a scan, shortcuts ignored in text fields.
- **GTEST-3** Removal tests on temporary repositories only, including a check that nothing is ever
  deleted except through `git worktree remove`.
- **GTEST-4** Totals match `wtdu --json` on fixtures.
- **GTEST-5** `ui.lint_layout` is clean at 800x600 and 1920x1080.
- **GTEST-6** Headless PNG renders of the folder screen, main window, zoomed view and a removal
  dialog, built in CI on Linux (a software Vulkan driver is fine) and uploaded as artifacts.
- **GTEST-7** Install script tests: yes, no, no terminal, missing GUI archive, and an old-style
  lookup still selecting the CLI archive.
- All existing `wtdu` tests and parity tests still pass.

## 10. CI and release

- **GCI-1** Extend `build.yml`, `ci.yml` and `release.yml` following CI-1 to CI-4 and REL-1 to REL-6.
- **GCI-2** Windows GUI jobs are `continue-on-error`.
- **GCI-3** `SHA256SUMS.txt` covers the GUI archives. Publishing fails if any of the three required
  GUI archives is missing and succeeds without the Windows ones.
- **GCI-4** Set the version to `0.2.0`. Do not push any tag; the user does.

## 11. Instructions for the implementer

- Work without check-ins. Ask only if DEL-1 to DEL-5 cannot be met, or the GUI cannot be built on
  Linux or macOS at all.
- **First milestone:** a window with one button and one drawn rectangle, built and rendered headless
  by CI for all five targets, with the bundled library found at run time. This is the riskiest part.
- Then: shared-code refactor and file tree; tree list; treemap; actions and removal; folder screen;
  packaging and installers; release workflow; docs.
- Verify double-click, divider dragging, hover and clipboard support in `ui` 0.0.23 early. Where
  something is missing, build it from `v.on_input` events or a small documented FFI call.
- Record Blood bugs and gaps in `docs/BLOOD_NOTES.md`. No `.c` files of our own.
- Look at the rendered PNGs yourself and fix visual problems. Put the screenshots in the pull
  request description.
- Do not install anything system-wide on a developer machine, and do not use every CPU core there.
- Update the README: GUI install, requirements, usage, shortcuts, screenshots, platform status.

## 12. Acceptance criteria

1. Every requirement here is implemented, or its deviation is documented and justified.
2. CI is green for Linux x86-64, Linux aarch64 and macOS, both CLI and GUI.
3. A release dry run produces the required GUI archives next to the CLI ones, with checksums.
4. A clean Ubuntu system with a Vulkan driver and the documented packages can install and start the
   GUI from the launcher.
5. The `wtdu` binary behaves as before and is still static on Linux.
6. No file is ever removed except through `git worktree remove` (uninstalling and the app's own
   recent-folders file aside).

## 13. Assumptions

- Open shell uses the system terminal, not a terminal pane inside the window.
- Folder sizes count worktrees only (TREE-3).
- Colors are not configurable.
- Binaries are unsigned.
- The first release with the GUI is `v0.2.0`.

## 14. Completion and verification

When you believe you are done:

1. **Open a pull request** from your branch to `main`.
2. **Turn on autofix for that pull request** if your environment supports it, so CI failures and the
   user's comments reach you. If it cannot be enabled, say so in the final report.
3. **Start a verification sub-agent with minimal context.** Give it only the location
   `docs/GUI_SPEC.md` and this: "wtdu shows the disk usage of git worktrees and removes leftovers.
   It is written in Blood. wtdu-gui is its new WinDirStat-style desktop window."
4. The sub-agent reads the whole spec (and the parts of `docs/SPEC.md` it refers to), checks every
   requirement against the code and tests, runs the program where it can, and reports a table of
   only the important findings: requirements that are **missing** or **implemented differently**.
   Columns: requirement (with section), status, what it found instead. It leaves out justified,
   documented differences and trivia. An empty table is fine.
5. Fix what the table shows and push to the same pull request.
6. Repeat with a new sub-agent until the table is empty. If a gap cannot be closed, or a difference
   is the better choice, justify it in the documentation and list it in the final report. If the same
   item returns after three rounds, stop and report it.
7. **Final report:** the pull request link, whether autofix is on, how many verification rounds ran,
   and any justified deviations.
