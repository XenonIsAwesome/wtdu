# Blood 0.0.23 notes

Gaps and surprises met while porting, with what wtdu does about them. No FFI declarations were
needed.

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

Blood's lint treats an empty `catch` arm as a finding; arms state what happens instead
(`continue`, `return`).
