# wtdu in Blood: implementation spec

This file lives at `docs/SPEC.md` in `XenonIsAwesome/wtdu`.

## 1. Summary

`wtdu` (WorkTree Disk Usage) is an ncdu-style terminal browser for git worktrees. It finds every git
repository under one or more directories, lists each repository's worktrees (including ones outside
the scanned directory), measures their disk usage, and lets the user remove leftovers.

Today it is a single Python script (version 1.1). Port it to [Blood](https://github.com/anomalyco/blood),
ship native binaries for five targets, add four features, and set up PR testing and tag releases.

## 2. Background

- The Python script is the behavior reference. It belongs at `tests/reference/wtdu.py`, unmodified.
  If it is missing, stop and ask the user for it. Do not reconstruct it from this spec.
- Where this spec and the script disagree, this spec wins. Where this spec is silent, do what the
  script does.
- Blood is early pre-alpha with no backward compatibility. Pin `toolchain: "0.0.23"`. Read
  `skills/blood/SKILL.md` from the `v0.0.23` tag of the Blood repository before writing any code.
  Do not upgrade the toolchain to fix a problem without documenting why.

## 3. Scope

**In scope:** feature parity; live results; multi-select removal; `--json`; a dirty indicator;
binaries for five targets; tests; a PR workflow; a release workflow; README; MIT license.

**Out of scope:** config files, themes, mouse support, a GUI, package managers (Homebrew, AUR,
winget), auto-update, code signing and notarization, a redesign of the interface, any feature not
listed here.

## 4. Decisions (do not reopen)

| Topic | Decision |
|---|---|
| Language | Blood, pinned to 0.0.23 |
| Scope | Parity plus the four extras in section 6 |
| Targets | Linux x86-64, Linux aarch64, Windows x86-64, Windows aarch64, macOS Apple silicon |
| Windows aarch64 | Attempted and tested, marked experimental, never blocks a release |
| Linux builds | Static musl, generic CPU |
| Platform gaps | Small FFI calls from Blood are allowed. No C source files |
| Parity testing | Keep the Python script as a test reference and compare in CI (Linux, macOS) |
| PR testing | All five targets; Windows aarch64 may fail |
| Versioning | Start at `v0.1.0`; pushing a tag publishes immediately |
| License | MIT |
| Working style | Build everything without check-ins and open one pull request |

## 5. Parity requirements

### 5.1 Command line

- **CLI-1** `wtdu [DIRS...]`, default `.`. `~` in an argument expands to the home directory. Each
  root is made absolute.
- **CLI-2** Flags: `-o`/`--text`, `-e`/`--exclude NAME` (repeatable), `--no-default-excludes`,
  `-f`/`--filter REGEX` (repeatable), `--no-bare`, `--missing`, `--locked`, `--linked`,
  `-h`/`--help`, plus new `--bench`, `-j`/`--jobs` (LIVE-7), `--json` and `--version` (prints `wtdu X.Y.Z`,
  then the Blood compiler version, the OS and the CPU architecture, one per line).
- **CLI-3** A root that is not a directory prints `wtdu: not a directory: <path>` to stderr and exits 1.
  Usage errors exit 2. Ctrl-C in non-interactive mode exits 130.
- **CLI-4** Non-interactive text mode is used with `-o` or when stdout is not a terminal.

### 5.2 Discovery and worktree listing

- **SCAN-1** A directory is a candidate if it contains a `.git` entry, or contains `HEAD`, `objects`
  and `refs` (bare). Do not descend into bare repositories. Do not follow symlinked directories.
- **SCAN-2** Default excluded names: `.git`, `node_modules`, `.cache`, `.venv`, `venv`, `__pycache__`,
  `.npm`, `.cargo`, `.rustup`, `.gradle`, `.m2`, `site-packages`, `.Trash`, `.mozilla`, `.steam`,
  `proc`, `sys`. `-e` adds names. `--no-default-excludes` drops the defaults but still skips `.git`,
  and `-e` names still apply. Excludes apply to discovery only, never to size measurement.
- **SCAN-3** For each candidate run `git -C <dir> worktree list --porcelain` with
  `GIT_OPTIONAL_LOCKS=0`, `GIT_TERMINAL_PROMPT=0` and a 30 s timeout. A failure or timeout yields no
  worktrees and no error.
- **SCAN-4** Parse `worktree`, `HEAD` (first 8 characters), `branch` (strip `refs/heads/`; default
  `(detached)`), `bare`, `locked [reason]`, `prunable`. The first record is the repository's main
  path. De-duplicate worktrees by path.
- **SCAN-5** A worktree is *missing* if it is `prunable` or its path is not a directory.
- **SCAN-6** Run git queries and measurements in parallel (bounded; the script uses 8 workers).
- **SCAN-7** `git` must be on `PATH`. If it is not, print `wtdu: git not found on PATH` and exit 1
  (a deliberate improvement on the script, which reports no worktrees).

### 5.3 Size measurement

- **SIZE-1** Count allocated bytes, like `du`: Unix uses `st_blocks * 512`; Windows uses the file's
  allocation size. Verify what Blood 0.0.23 reports for blocks on Windows; if it is not the
  allocation size, call Win32 through FFI.
- **SIZE-2** Count every file, including hidden and git-ignored ones. Disable any ignore handling in
  `pkg/walk`.
- **SIZE-3** Include the worktree directory itself and every subdirectory. Count symlinks and
  junctions as themselves; never follow them.
- **SIZE-4** Skip other worktrees nested inside the one being measured, so nothing is counted twice.
- **SIZE-5** Count hard-linked files once **per worktree** (by device and file ID), not once globally.
- **SIZE-6** Unreadable entries are skipped silently. A missing worktree has size 0.

### 5.4 Filters, sorting, formatting

- **FMT-1** Sizes: units `B KiB MiB GiB TiB`, factor 1024, formatted as `%7.1f %-3s`.
- **FMT-2** Paths under the home directory are shown with `~`. Home is `HOME`, or `USERPROFILE` on
  Windows. On Windows, normalize separators (git prints `C:/...`) before comparing, de-duplicating,
  excluding nested worktrees or shortening; display native separators.
- **FMT-3** Flag character, first match wins: `B` bare, `!` missing, `*` main checkout, `L` locked,
  space otherwise.
- **FMT-4** Patterns are regular expressions matched against the full path, the `~` path and the
  branch. Case-insensitive unless the pattern has an uppercase letter. An invalid pattern is matched
  literally. A leading `!` negates. All patterns must match. Use the PCRE engine in `pkg/regex`
  (`compile_pcre`) so backreferences and lookaround keep working; document any other difference
  from Python's `re`.
- **FMT-5** Toggle filters: hide bare, only missing, only locked, hide main checkouts.

### 5.5 Text mode

- **TXT-1** stderr: `Scanning <roots joined by ", "> ...`.
- **TXT-2** stdout, one line per filtered worktree, largest first: `<size> <flag> <path>  [<branch>]`.
- **TXT-3** stderr: `Total: <size trimmed>  worktrees: <n>  repos: <n>`.
- **TXT-4** Text output is identical to the script's. It has no dirty marker.

### 5.6 Interactive UI

Build it with `pkg/tui` (or `pkg/terminal` directly if `tui` cannot express it).

Layout: a reverse-video title row (`wtdu X.Y.Z ~ Press h for help`); a `--- <roots> ` rule with
active filter labels in brackets (`no bare`, `missing only`, `locked only`, `linked only`,
`path: <pattern>`); the list; a reverse-video footer with total size, worktree count, hidden count
and repo count, replaced by status messages when there are any.

Colour: the Blood language's red, `#dc1f3a`. The title, footer and selected row are white on red; the
rule, filter and search prompts and popup borders and titles are red. With `NO_COLOR` set, the bars
are plain reverse video.

Row: `<size> [<10-char # bar relative to the largest>] <flag> <path>  [<branch>]`. The selected row
is reverse video; rows matching the current search are bold.

Empty states: `No worktrees match the filters (press F to clear them).` and `No git worktrees found.`

| Key | Action |
|---|---|
| Up/Down, `j`/`k` | Move |
| PgUp/PgDn; Ctrl-D/Ctrl-U | Page; half page |
| `g`/`G`, Home/End | First; last |
| Enter, `i`, `l`, Right | Details popup |
| `/`, `?` | Search forward, backward (wraps, with a message) |
| `n`, `N` | Next, previous match |
| `f` | Filter prompt, prefilled with the current patterns; replaces them with one pattern; empty clears |
| `B` `!` `L` `*` | Toggle filters (FMT-5) |
| `F` | Clear all filters |
| `s` / `o` / `p` | Sort by size / path / repository; pressing the active key reverses |
| `b` | Shell in the selected worktree |
| `d` | Remove |
| `r` | Rescan |
| `h`, F1 | Help popup |
| `q`, `Q` | Quit |

- **UI-1** Default sort: size, descending. `s` sorts by (size, path); `o` by lower-cased path,
  ascending first; `p` by (repo, main first, path), ascending first.
- **UI-2** Prompts: Enter accepts, Esc cancels, Backspace on an empty line cancels, Ctrl-U clears,
  Ctrl-W deletes a word. Esc must respond without a noticeable delay.
- **UI-3** Details popup: path, repo (noting if this is the main checkout), branch, HEAD, size, lock
  reason if locked; if missing, `Missing: directory does not exist (prunable)`; otherwise the count
  of modified or untracked files (or `clean`, or `?`) and the last commit (`git log -1 --format=%cr: %s`).
- **UI-4** Keep the script's help text, extended with the new keys.
- **UI-5** Handle terminal resize. Restore the terminal on every exit path, including errors.
- **UI-6** `b` runs `$SHELL` in the worktree with the terminal's stdin, stdout and stderr, then
  returns to the UI with selection, sort and filters preserved. Fallback: `/bin/sh` on Unix,
  `%COMSPEC%` (then `cmd.exe`) on Windows. Ignored for missing worktrees. Blood's `std.sys.Command`
  captures output and gives children no stdin, and `pkg/tui` has no suspend, so you will need to
  leave the UI, spawn through FFI, and start the UI again with saved state.

### 5.7 Removal (safety-critical)

- **DEL-1** Refuse main checkouts and bare repositories:
  `Refusing to remove the main checkout / bare repo.`
- **DEL-2** Ask `Remove worktree?` with the path and `(git worktree remove)`. Only `y`/`Y` confirms.
- **DEL-3** If the directory exists, first run `git worktree repair <path>` in the repository.
- **DEL-4** Run `git worktree remove <path>`. On failure, ask before escalating to `-f`
  (dirty or untracked files: `Force removal (-f, discards changes)?`) or `-f -f` (locked:
  `Unlock and remove anyway (git worktree remove -f -f)?`, showing the lock reason). Show git's
  first error line. If escalation cannot help, show the full error and stop.
- **DEL-5** Remove worktrees **only** through `git worktree remove`. Never delete files or
  directories with Blood or OS calls.

## 6. New features

### 6.1 Live results

- **LIVE-1** The list view appears immediately. There is no separate loading screen.
- **LIVE-2** Git queries run while discovery is still walking, and rows appear as they return. The footer shows the phase and progress
  (directories and repos found while scanning; done/total while measuring).
- **LIVE-7** Discovery reads directories on several threads. It first reads 256 directories on
  one; if at least two are then still waiting, it runs as many threads as are waiting, up to four
  per CPU and 16 in all. `-j N` / `--jobs N` (1 to 32) sets the number instead. `--bench` scans as
  the interactive browser does and prints the machine, the number of threads, the counts and the
  timings instead of showing it (`--json` for one JSON object).
- **LIVE-3** Measuring starts only after discovery has finished, so nested worktrees are excluded
  correctly. Unmeasured rows show `...` instead of a size and have no bar. Rows re-sort as sizes
  arrive; unmeasured rows sort last under size sort.
- **LIVE-4** The selection follows the selected worktree, not the row number.
- **LIVE-5** Navigation, search, filters and details work during a scan. `d` is refused with a
  message until discovery and that row's measurement have finished. `q` cancels and quits promptly.
  `r` cancels and restarts.
- **LIVE-6** Text and JSON modes wait for complete results.

### 6.2 Multi-select removal

- **SEL-1** Space toggles a mark on the selected row and moves down. `u` clears all marks. Marked
  rows are visibly distinct, and the footer shows the marked count and total size.
- **SEL-2** Main checkouts and bare repositories cannot be marked; show the DEL-1 reason.
- **SEL-3** With marks present, `d` acts on the marked rows that are visible under the current
  filters; hidden marked rows are left alone, and the confirmation says how many.
- **SEL-4** One confirmation lists all targets. Each forced removal (`-f`, `-f -f`) is still
  confirmed separately; declining skips that one and continues. Esc at a force prompt aborts the rest.
- **SEL-5** Finish with a summary of removed, skipped and failed. Removed rows leave the list.

### 6.3 Dirty indicator

- **DIRTY-1** The TUI shows a column after the flag: `M` if `git status --porcelain` reports
  anything, `?` if it failed or has not finished, space if clean, missing or bare.
- **DIRTY-2** Computed in the background with `GIT_OPTIONAL_LOCKS=0`; it never blocks input.
- **DIRTY-3** Explain `M` and `?` in the help popup.

### 6.4 JSON output

- **JSON-1** `--json` runs non-interactively, applies the filters, and prints one JSON object to
  stdout. Progress goes to stderr. Order: largest first, then path.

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

- **JSON-2** `branch` is `null` when detached. `dirty` is `null` when unknown, missing or bare.

## 7. Architecture and platforms

- One Blood package named `wtdu`, entry `wtdu.main`, with `package.lock` committed.
- Separate modules for discovery, git porcelain parsing, measurement, filtering and sorting,
  formatting, TUI, and platform FFI. Keep logic testable behind Blood services (`std.sys.Fs`,
  `std.sys.Process`) so tests can replace them.
- Likely packages: `walk`, `tui`, `terminal`, `regex`, and `std.cli` / `std` JSON. Declare only the
  capabilities needed.
- Keep FFI small, in one place, and documented with the reason. No `.c` files.

| Artifact suffix | Blood target | CPU | Notes |
|---|---|---|---|
| `linux-x86_64` | `x86_64-unknown-linux-musl` | `BLOOD_CPU=generic` | Needs `musl-dev` or `BLOOD_MUSL_SYSROOT` |
| `linux-aarch64` | `aarch64-unknown-linux-musl` | `BLOOD_CPU=generic` | Build on an ARM Linux runner |
| `windows-x86_64` | `windows-x64` | `BLOOD_CPU=x86-64` | Blood's Windows support is experimental |
| `windows-aarch64` | `windows-arm64` | `BLOOD_CPU=generic` | Cross-compiled; experimental |
| `macos-arm64` | `macos-arm64` | default | macOS 15+ (Blood's floor) |

**musl fallback:** if static musl cannot be made to work for a Linux target after real effort, build
with a generic CPU against glibc inside an old-distribution container instead, and state the
deviation and the minimum glibc version in the README and the PR.

## 8. Testing

- **TEST-1** Blood unit tests for porcelain parsing, filtering (smartcase, negation, invalid regex),
  sorting, size formatting, path shortening including Windows forms, and JSON output.
- **TEST-2** Integration tests on real temporary git repositories covering: linked worktrees inside
  and outside the root, nested worktrees, bare repo, detached HEAD, locked with reason, prunable,
  hard links, symlinks, ignored files, excludes.
- **TEST-3** Removal tests: refusal for main and bare, plain removal, dirty needing `-f`, locked
  needing `-f -f`, declined escalation, multi-select with a mix.
- **TEST-4** TUI tests with `pkg/tui`'s headless harness: navigation, sort, filters, search, marks,
  live updates keeping the selection, removal blocked during scan.
- **TEST-5** Parity (Linux and macOS): build fixtures, run `tests/reference/wtdu.py -o` and `wtdu -o`
  with the same arguments and filters, and compare stdout and the `Total:` line. Use a temporary
  `HOME` and an isolated git config. The script orders equal sizes by thread timing, so compare
  lines sorted, and check size ordering separately. Exclude `--help` and `--version`.
- **TEST-6** Every bug found while porting gets a test.
- On Windows aarch64, if the Blood test suite cannot run, run a smoke test of the built binary
  (`--version`, `-o` and `--json` on a fixture) and say so in the README.

## 9. CI and releases

- **CI-1** `build.yml`, a reusable workflow, builds, packages and smoke-tests all five targets.
  `ci.yml` calls it for pull requests only.
- **CI-2** `ci.yml` runs on pull requests and pushes to `main`: `blood check`, `blood lint`,
  `blood test` on each target's native runner and the parity tests; on pull requests also
  `build.yml`. Windows aarch64 is `continue-on-error`. Cross-compile it on an x86-64 Windows runner
  (with the MSVC ARM64 tools) and test it on a Windows ARM runner.
- **CI-3** Install the pinned compiler with Blood's `tools/install/install.sh --version 0.0.23`, or
  `install.ps1 -Version 0.0.23` on Windows. Blood's `setup-blood` action at this version covers only
  macOS arm64 and Linux x86-64. Blood has no Windows ARM64 compiler release.
- **CI-4** Confirm current GitHub-hosted runner labels before writing the matrix. Pin third-party
  actions to commit SHAs. Give workflows the least permissions they need.
- **REL-1** `release.yml` runs on tags `v*` and, by `workflow_dispatch`, as a dry run without
  publishing. It neither builds nor smoke-tests: it takes the archives of the latest finished pull
  request run for the same source, whatever its result, and fails if the tagged files differ from
  what that run built.
- **REL-2** Fail if the tag does not match the version the program reports. A tag `v<version>-<text>`
  matches too, and publishes a pre-release for testing.
- **REL-3** Assets: `wtdu-<version>-<suffix>.tar.gz` (`.zip` on Windows), each holding the binary,
  `README.md` and `LICENSE`, plus `SHA256SUMS.txt`.
- **REL-4** Smoke-tested archives are preferred; one the run built but did not pass is published
  too, and the release notes name it. The smoke test also verifies the Linux binaries are statically
  linked (unless the musl fallback applies).
- **REL-5** A missing archive is a warning; the publish job fails only when there is none.
  It publishes the release immediately, with notes giving the install commands for Linux,
  macOS and Windows, followed by generated notes.
- **REL-6** Do not push any tag. The user pushes `v0.1.0`.

## 10. Documentation

README: what it does; install from a release (including macOS quarantine for unsigned binaries);
usage, flags and keys; JSON schema; platform support and experimental status; differences from the
script; building from source. Add an MIT `LICENSE`.

## 11. Instructions for the implementer

- Work without check-ins. Ask only if the reference script is missing, or a requirement in DEL-1 to
  DEL-5 cannot be met.
- **First milestone, before porting:** a tiny program using the TUI, parallel tasks and a `git`
  subprocess, built by CI for all five targets. Static musl and Windows aarch64 are the riskiest
  assumptions, so find out early.
- Then: core logic and text mode with parity tests, TUI parity, the four extras, release workflow, docs.
- If Blood lacks something, use a small FFI call. Record Blood bugs or gaps you hit in
  `docs/BLOOD_NOTES.md`, with the workaround.
- Do not install anything system-wide on a developer machine; use containers or per-user directories.
  Do not use every CPU core on a developer machine.
- Test removal only on temporary fixture repositories, never on real ones.

## 12. Acceptance criteria

1. Every requirement ID in this spec is implemented, or its deviation is documented and justified.
2. `ci.yml` is green on the pull request for the four required targets.
3. A release dry run produces the four required archives (five if Windows aarch64 works) and checksums.
4. Parity tests pass on Linux and macOS.
5. No file is ever removed except through `git worktree remove`.

## 13. Assumptions

- "Verbatim" parity applies to behavior and text output, not pixel-exact curses rendering.
- The key choices Space and `u`, and the `M`/`?` dirty markers, are free in the original key map.
- Binaries are unsigned.

## 14. Completion and verification

When you believe you are done:

1. **Open a pull request** from your branch to `main`.
2. **Turn on autofix for that pull request** if your environment supports it, so CI failures and the
   user's comments reach you. If it cannot be enabled, say so in the final report.
3. **Start a verification sub-agent with minimal context.** Give it only this, and the location
   `docs/SPEC.md`: "wtdu is a terminal browser for git worktree disk usage, ported from Python to
   Blood. It ships binaries for five targets with PR tests and a tag release workflow."
4. The sub-agent reads the whole spec, checks every requirement against the code and tests, runs the
   program where it can, and reports a table of only the important findings: requirements that are
   **missing** or **implemented differently**. Columns: requirement (with section), status, what it
   found instead. It leaves out justified, documented differences and trivia. An empty table is fine.
5. Fix what the table shows and push to the same pull request.
6. Repeat with a new sub-agent until the table is empty. If a gap cannot be closed, or a difference
   is the better choice, justify it in the documentation and list it in the final report. If the same
   item returns after three rounds, stop and report it.
7. **Final report:** the pull request link, whether autofix is on, how many verification rounds ran,
   and any justified deviations.
