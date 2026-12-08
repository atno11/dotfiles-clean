# Neovim hybrid autosave

The tracked configuration saves eligible buffers automatically only after a Normal-mode text edit has been idle for 30 seconds. Leaving Insert does not save. The final implementation follows the behavior in commit `71b7983`; the intermediate InsertLeave-save behavior in `6b7dad4` is not used.

`TextChanged` starts or resets a per-buffer timer. `InsertLeave` cancels that buffer's timer and records its changedtick. A late `TextChanged` for the same Insert edit is ignored; a subsequent Normal edit has a new changedtick and starts a fresh timer. `TextChangedI` does not schedule a save. If a timer expires while Insert, Replace, command-line, or popup completion is active, it is canceled without writing. There is no deferred save on mode exit.

The timer uses `:silent update`, so unchanged buffers are not rewritten and explicit user writes remain on Neovim's normal write path. During autosave, a buffer-local flag skips Conform format-on-save, Go and TypeScript/JavaScript format hooks, and trim.nvim cleanup. Explicit `:w`, `:update`, and the existing save keymap continue to format and trim as configured. The timer is canceled after a write, buffer unload/wipe, and before exit; a `writing` guard prevents recursive scheduling.

Eligibility excludes invalid/unloaded/unlisted buffers, special buffer types, unmodifiable or read-only buffers, unnamed/remote targets, and existing files that are not writable. Failed update calls clear the guard and report a warning; the buffer remains available for explicit retry.

## Validation record

The source branch's final-change report records PTY checks against Neovim 0.12.6 for Normal debounce/reset, Insert preservation, explicit saves, formatting/trim separation, multiple buffers, read-only/unnamed buffers, and failure handling. Those results describe the source branch's tested configuration. This integration was checked with Lua parsing, diff whitespace checks, and a headless smoke harness for the timer/autocmd behavior. The full user configuration was not started; functional behavior should be rechecked with the installed Conform/Go/TypeScript/trim plugins, especially when a timer expires during Insert.

The [Relatório histórico de validação](nvim-insert-autosave-removal.md) documents the requirement change that removed autosaving on Insert/Append exit. It records tests run against the tracked configuration on the historical `feature/nvim-hybrid-autosave` branch; those results describe that environment and are not a new validation of the current `main`. The original report preserves the full IA-01–IA-12 matrix, results, and harness limitations.
