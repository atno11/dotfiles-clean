# InsertLeave autosave removal

The requirements changed after the hybrid autosave in `6b7dad4`: leaving Insert or Append must keep edits unsaved. The original [HY report](nvim-hybrid-autosave-history.md) remains historical evidence for that earlier behavior.

The tracked `lua/config/autosave.lua` now records the buffer change tick on `InsertLeave` without writing. It also cancels a pending timer for that buffer, so a prior Normal edit cannot write newer Insert changes after Escape. If Neovim emits `TextChanged` for that same edit after Escape, the callback ignores it. A later Normal-mode edit has a new change tick and starts the existing 30,000 ms debounce. A timer that expires during Insert closes without writing; the removed deferred flush cannot save on a subsequent command-line event. Explicit writes and their formatting guards are unchanged.

## IA validation

Tests ran against the tracked configuration in a real Neovim 0.12.6 PTY, using disposable files under `/tmp/ia-check-*`. A local Neovim RPC socket recorded mode, `modified`, buffer text, disk text, nanosecond mtime, and cursor. The observed disk and timestamp transitions show when a timer was armed or reset; the timer table itself was not instrumented. The separate live `~/.config/nvim` was not modified. Startup used installed plugins and did not install dependencies.

| ID | Result | Evidence |
|---|---|---|
| IA-01 | PASS | After `Anew` and Escape: mode `n`, `modified=1`, disk `base   `, unchanged mtime. |
| IA-02 | PASS | After `Amore` and Escape: mode `n`, `modified=1`, disk `start   `, unchanged mtime. |
| IA-03 | PASS | After 31 seconds in mode `i`: `modified=1`, disk and nanosecond mtime unchanged, cursor `[1,11]`. |
| IA-04 | PASS | After Escape and another 31 seconds with no Normal edit: `modified=1`, disk and mtime unchanged, cursor `[1,10]`. A separate PTY test started a Normal timer, entered Insert, then exited; after 31 seconds the combined edit was still modified and disk and mtime were unchanged. |
| IA-05 | PASS | Normal `x` changed the buffer; after the configured delay the disk contained `base   n`, `modified=0`. |
| IA-06 | PASS | A second Normal `x` after 18 seconds left disk unchanged after another 18 seconds; 31 seconds after the second edit, disk updated. |
| IA-07 | PASS | With `confirm` enabled, `:qa` presented the unsaved-changes prompt. Choosing Cancel kept Neovim running, `modified=1`, and disk `base`. |
| IA-08 | PASS | In a separate modified-buffer PTY, `:qa!` exited with code 0; disk remained `base`. |
| IA-09 | PASS | Ctrl+S wrote `base   new`; later `:w` wrote `base   new more`. Both cleared `modified`. |
| IA-10 | PASS | Explicit saves trimmed trailing whitespace in the text fixture. Explicit `:w` formatted a TypeScript fixture from `const x:number=1   ; //edit` to `const x: number = 1; //edit`. |
| IA-11 | PASS | The Normal autosave retained trailing spaces in `base   n`; cursor stayed `[1,8]` across the write. |
| IA-12 | PASS | Tracked config started in the PTY without startup errors. Changed Lua passed `loadfile`; `git diff --check` passed. No repository test script applies to this configuration. |

The existing `confirm=true` setting means `:qa` asks about unsaved changes; Cancel refuses to exit. The PTY recorded no direct timer-table state, so timer reset is established by disk and mtime at the timed checkpoints.
