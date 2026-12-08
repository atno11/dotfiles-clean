> **Nota histórica:** Este documento registra a implementação intermediária do Hybrid Autosave. Naquele comportamento, alterações em Insert/Append podiam ser salvas ao sair do modo. Esse comportamento foi posteriormente removido. A política vigente está documentada em [nvim-hybrid-autosave.md](nvim-hybrid-autosave.md). Este relatório é preservado exclusivamente como evidência histórica e não representa o comportamento atual.

# Hybrid Neovim autosave

Baseline: `d466827` on `audit/nvim-save-format-lifecycle`; implementation branch `feature/nvim-hybrid-autosave`. The save lifecycle diagnosis is in [nvim-keymap-audit.md](nvim-keymap-audit.md#save-and-formatting-lifecycle-audit). The tracked configuration is separate from `~/.config/nvim`; the live configuration and untracked `nvim.log` were left untouched.

## Behavior

`lua/config/autosave.lua` saves a modified writable file on `InsertLeave`. A `TextChanged` event outside Insert starts a 30,000 ms per-buffer timer; another Normal-mode edit replaces that timer. `TextChangedI` and `TextChangedP` do not schedule writes. A pending timer that fires while Insert, Replace, command-line, or popup completion is active defers its write until that mode ends. `BufWritePost`, buffer unload/wipe, and exit close timers. A write failure clears the buffer-local autosave flag and leaves the buffer modified for retry.

Autosave calls `:silent update`, preserving normal write protections and other write autocommands. The buffer-local flag skips only Conform format-on-save, the independent Go and TypeScript/JavaScript format hooks, and trim.nvim cleanup. Explicit Ctrl+S and `:w` continue through those hooks. Manual Conform and Trim commands are unchanged. No live configuration was copied or overwritten.

## Fixed HY checklist

All tests used disposable files. PTY tests used Neovim 0.12.6 with a local RPC socket to capture the actual mode, modified flag, buffer and disk text, nanosecond mtime, and cursor. The disposable config omitted its startup-only `go-toolchain.lua` to avoid dependency installation; its save hooks remained present. FileType events were suppressed after startup in the PTY fixtures to avoid parser downloads, and filetypes were set explicitly for formatter tests.

| ID | Result | Evidence and limits |
|---|---|---|
| HY-01 | PASS | Insert `Anew` left JSON modified; Escape saved it immediately, clearing `modified`. Disk contained the unformatted inserted text. |
| HY-02 | PASS | Append on a text fixture left disk unchanged while active; Escape saved `start   more` without trimming. |
| HY-03 | PASS | RPC measured mode `i` before and after a 31-second pause. Buffer stayed modified; disk text and nanosecond mtime, cursor `[1,13]`, and buffer contents were unchanged. In a second cross-buffer test, both an Insert edit and a due Normal edit in a hidden buffer stayed unwritten during the 31-second Insert pause. |
| HY-04 | PASS | Normal-mode `x` changed `hello   ` to `ello   `; after 31 seconds disk held `ello   ` and `modified=false`. Cursor remained `[1,0]`; trailing spaces remained. |
| HY-05 | PASS | A second Normal `x` after 18 seconds left disk unchanged at another 18 seconds; 31 seconds after the second edit, disk held `llo   `. |
| HY-06 | PASS | Insert/Append and Normal autosaves preserved trailing spaces. TypeScript autosave kept `const x:number=1   ;`; Go autosave kept unformatted `func main(){println("x")}   `. Cursor coordinates were unchanged by autosave (apart from the normal Escape position adjustment). Their subsequent explicit saves formatted and trimmed. |
| HY-07 | PASS | Normal Ctrl+S saved a manually formatted JSON fixture and cleared `modified`. Explicit `:w` formatted TypeScript (`const x: number = 1;`) and Go (`func main() { println("x") }`), and trimmed whitespace. Prior Insert/Visual Ctrl+S tests remain valid; those mappings were not changed. |
| HY-08 | PASS | Direct `conform.format({async=false})` reformatted a temporary JSON buffer while leaving disk unchanged and `modified=true`; a later Ctrl+S wrote it. Manual formatting keymaps and Trim commands were not changed. |
| HY-09 | PASS | A readonly file stayed modified and unwritten after an InsertLeave event. An unnamed buffer stayed modified and unnamed after InsertLeave. A `nofile` buffer named for a nonexistent path did not create a file. Eligibility also checks loaded/listed/modifiable, regular `buftype`, nonempty local name, and existing-file writability. |
| HY-10 | PASS | `BufWritePost`, unload/wipe, and exit cancel/close per-buffer timers. In a controlled save-call failure, disk stayed `hello`, buffer stayed modified (`hello!`), and the temporary flag was absent; restoring the call let manual `:w` save. A due hidden-buffer write deferred during Insert completed after InsertLeave. |
| HY-11 | PASS | Two modified buffers saved independently after 31 seconds. InsertLeave writes had the same nanosecond mtime at process exit after a later 31-second wait, showing no delayed duplicate. After autosaving `abcdef`, undo restored `abc` in the buffer without writing; redo restored `abcdef`. Disk text and nanosecond mtime stayed unchanged through both commands. |
| HY-12 | PASS | The disposable tracked config started in a real PTY; all changed Lua files passed `loadfile`, and `git diff --check` passed. No repo test script applies to this configuration. |

The first write-error fixture used a failing `BufWritePre` callback; Neovim still completed that write, so it was discarded as failure-path evidence. The controlled `nvim_buf_call` failure above tested flag restoration and retry. Physical key delivery was already established in the keymap audit; this phase injected Ctrl+S through a PTY and did not repeat a physical keyboard test.
