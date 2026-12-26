# Blood 0.0.23 notes

Gaps and surprises met while porting, with what wtdu does about them. No FFI declarations were
needed for `wtdu`; `wtdu-gui` declares none of its own either.

| Gap or surprise | What wtdu does |
|---|---|
| `std.sys.Stat` has no allocated-block count or inode identity. | `src/disk.blood` uses `std.os.DirFd`, `DirCursor`, `fstatat_bytes` and `std.sys.stat_blocks`/`stat_meta`, which work on every target (on Windows `st_blocks` comes from the NTFS `AllocationSize`). |
| When targeting Windows, a custom layer whose operations call `std.os.DirFd` is refused at `main` (`service_wiring`, "in a non-entry function"), although `blood check` on the host passes. | Measurement is a plain function that `needs { std.os.Libc }`, not a service of its own. |
| `std.sys.Command` captures output and gives children no stdin; `pkg/tui` has no suspend. | The shell key leaves `tui.run`, runs the shell with `std.sys.run_raw_inherit`, and starts the UI again with the same state. The spec expected FFI here; std is enough. |
| `tui.Runtime`'s default theme paints its own background. | The theme is replaced with one that keeps the terminal's colors. |
| Linear values (`Signals` watcher, `Sink`, `Mutex`) cannot be captured by a fork. | Ctrl-C is watched on the main thread while the scan runs in a fork; events go over a borrowed `std.sync.Channel`. |
| A fork started inside a loop cannot take the value that loop iteration received. | A fixed set of scanner workers share the request queue, so a rescan starts while the superseded scan still waits for git. |
| Closures that capture cannot be stored. | Callbacks are passed straight into calls. |
| `setup-blood` supports only macOS arm64 and Linux x86-64. | CI runs Blood's `install.sh` / `install.ps1` (`.github/actions/install-blood`). |
| No compiler release for Windows ARM64. | Cross-compiled on x86-64 Windows, smoke-tested on an ARM runner. |
| `std.r#test.TempDir` is linear, so `?` after `new()` is refused. | Tests `defer` its `close_quiet`. |
| `ui` on Linux names its system libraries with inline assembly (`.deplibs`), but Blood passes `-fno-gnu-inline-asm` for fetched packages, so nothing links. | The compiler wrapper from `scripts/fetch-wgpu.sh` turns that flag around and links with lld. |
| Blood looks for native headers only in a few places; `CPATH` is cleared. | The wrapper is written to `DIR/bin/cc` beside `DIR/include`. |
| `ui` scroll areas cannot be scrolled from the program, and there is no virtualized tree. | The list paints only the rows in view and keeps its own scroll position, so that selecting a square can scroll to its row. Painted rows have no accessibility nodes. |
| All text of a `ui` node draws above all its rectangles, and clipping is to the node. | The list header and rows are separate nodes, and text is shortened to fit by measuring it. |
| A right mouse button does not reach `v.on_input`. | Every action has a button and a key; there is no context menu. |
| `std.sys.Env` has no `set_var`, and a program cannot extend `PATH` for its children. | On macOS the app passes git's Homebrew location to the shared code in an environment map entry. |
| Stored closures cannot capture, and parent namespace items must be written in full. | Callbacks are passed straight into calls; the GUI writes `wtdu.X`. |
| A package needs `ffi: Ffi {}` to use `std.os.Libc`. | `gui/package.blood` declares it, with no sources. |
| `wtdu-gui` does not link for Windows ARM64: `ui` includes `intrin.h`, whose ARM64 half is inline assembly, and Blood passes `-fno-gnu-inline-asm` ("GNU-style inline assembly is disabled"). | CI builds it through `scripts/windows-arm64-cc.c`, a `clang.exe` for `BLOOD_CC` that turns the flag back on. The job stays non-blocking; `install.ps1` installs the x86-64 app where a release has no ARM64 one. |
| `blood test wtdu` also runs the tests of `wtdu.gui`. | CI selects the terminal program's tests by path: `blood test src`, and `blood test gui`. |

Blood's lint treats an empty `catch` arm as a finding; arms state what happens instead
(`continue`, `return`).
