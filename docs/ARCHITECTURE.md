# Architecture

## Overview

The core text engine stores file contents as a single `String` for simplicity.
This works well enough thanks to Dart's runtime, and avoids the complexity of
rope or piece-table data structures that would complicate everything else. The
cursor and viewport are offsets into the text. Most text operations
within a range use regex, funneling through a minimal `replace` API. Undo
operations are recorded on each replace, and a line index with start/end
positions is rebuilt after every change.

All offsets are Dart `String` offsets (UTF-16 code units), and the cursor
is always snapped to grapheme cluster boundaries. This means emoji, wide
CJK characters, and combining marks are handled correctly throughout —
display width is computed per-grapheme for rendering.

Editing follows the vim model: modes (normal, operator-pending, insert,
replace, visual, visual-line, command line, search and popup), motions, operators, and text objects. Motions move
cursors, operators act on ranges defined by motions or text objects, and the
mode determines how input is interpreted. Undo and redo operate as a linear
history of replace operations, with each undo step restoring both text and
cursor position.

Unlike vim, which works line by line, vid treats the text as one stream of
characters, and a newline is a character like any other: the cursor can rest
on it, and motions cross it (`h`/`l`, `f`/`t`, `w`). An operator acts on the
range its motion covers, newlines included (`dw` on the last word of a line
joins the lines). A motion that cannot go all the way goes as far as it can,
and its operator still applies. Only linewise motions (`j`, `k`, `dd`,
visual-line mode) work on whole lines. New motions should follow this;
`docs/KEYBINDINGS.md` lists the differences users notice.

Beyond the core engine, vid supports multiple buffers, multiple selections
(in the style of [vis](https://github.com/martanne/vis): vim's verb-object
grammar applied to many cursors at once), built-in tokenizers for syntax
highlighting across various
file types, and LSP integration (go to definition, find references, semantic
tokens, diagnostics, and more). Each buffer maintains a list of `Selection`
objects (anchor + cursor pairs) that motions and operators apply to
simultaneously, with automatic merging of overlapping selections. Interactive
popup menus provide file browsing, buffer switching, theme selection,
diagnostics lists, and reference navigation.

Configuration is loaded from YAML files, checked in order: local project
dotfiles, then `$XDG_CONFIG_HOME/vid/` (default `~/.config/vid/`).
Separate files configure editor settings and LSP servers.

## Core data model

- **`FileBuffer`** (`lib/file_buffer/file_buffer.dart`) — owns the text of one
  open file. Holds the canonical `_text` string, the rebuilt-on-change
  `lines` index (`List<LineInfo>` with start/end offsets), the
  `selections` list (always non-empty; first entry is the "main" selection),
  the `viewport` offset, undo history, and a `PendingEdit` used to
  accumulate the in-progress edit. Mixed-in operations are split by concern
  across `file_buffer_io.dart`, `file_buffer_nav.dart`, `file_buffer_text.dart`,
  and `file_buffer_edits.dart`.

- **`LineInfo`** (`lib/line_info.dart`) — two offsets per line:
  `start` (line start) and `end` (the `\n`, or `text.length` for the last
  line). `length => end - start` excludes the newline. `FileBuffer.lines`
  is a `List<LineInfo>` rebuilt on every text change.

- **`Selection`** (`lib/selection.dart`) — `(anchor, cursor)` offset pair.
  `isCollapsed` when anchor == cursor (a bare cursor); otherwise a visual
  range. Multiple selections drive vis-style multi-cursor editing: in normal
  mode they are bare cursors, and they become ranges in visual mode;
  overlapping selections are merged automatically.

- **`Editor`** (`lib/editor.dart`) — top-level coordinator. Owns the open
  buffers and the current one, `Config`, `Renderer`, `Highlighter`, `Lsp`,
  cursor positions, the popup state, the jump list, and yank buffer.
  Routes input through `bindings.dart` and records changes for `.` with a
  `ChangeRecorder` (`lib/change_recorder.dart`).

- **`PendingEdit`** (`lib/pending_edit.dart`) — the edit being typed:
  optional `op` (operator) and `count`, built up key by key in
  `FileBuffer.edit` until a `motion` completes it. A `Motion` carries its own
  argument in `findStr`: the f/t character, the search pattern or the
  `*`/`#` word. `commitEdit` (same file) runs it and routes to operator
  application, multi-selection motion, or single-cursor motion.

- **`Config`** (`lib/config.dart`) — immutable settings, mutated only via
  `copyWith`. Loaded from YAML by `ConfigLoader` (`lib/config_loader.dart`).

## Input → edit pipeline

From key press to screen, all in `Editor` (`lib/editor.dart`) unless noted:

1. **Read.** `terminal.input` → `onInput` → `input(str)`. Untimed messages
   from the previous input are cleared.
2. **Paste.** `BracketedPasteHandler` splits pasted text from typed input.
   Pasted text is inserted in one go (or goes to the popup filter); it does
   not go through bindings.
3. **Parse.** `_processInputEvents` runs termio's `InputParser`, which yields
   key and mouse events. Mouse events go to `handleMouse`
   (`lib/mouse_handler.dart`). A lone Esc followed by a key in the same read
   is taken as one Alt key (`\x1bb`) if the mode binds it, else as Esc then
   the key.
4. **Match.** Each key is appended to `InputState.cmdKey` and matched against
   `keyBindings[mode]` (`ModeBindings.match` in `mode_bindings.dart`):
   - **match** — execute the command and clear `cmdKey`. An exact match
     wins over a longer binding with the same prefix, so no key may be a
     prefix of another in the same mode (checked by a test).
   - **partial** — wait for more keys (`g`, `z`, `]`, `i(`...).
   - **none** — clear `cmdKey` and any pending count or operator.
   - Text-entry modes (insert, replace, command line, popup) have a
     `fallback` command that takes any unbound key as text.
5. **Execute.** A binding is a `Command` (`lib/command.dart`):
   - `ActionCommand` → `ActionType` enum → `ActionTypeExt.fn` → a const
     `Action` class in `lib/action/*`. `ModeCommand` switches mode. Both
     reset `FileBuffer.edit` afterwards, so a count applies to one command.
   - `CountCommand`, `OperatorCommand` build up `FileBuffer.edit` (a
     `PendingEdit`); `MotionCommand` completes it and calls `commitEdit`.
     In visual modes `OperatorCommand` acts on the selections at once.
   - `OperatorPendingSameCommand` handles a doubled operator (`dd`, `gUU`)
     as a linewise motion; `OperatorEscapeCommand` cancels the operator.
   - `TextObjectCommand` applies the pending operator to the object's range,
     or in visual modes selects the object.
   - `AliasCommand` feeds other keys (`x` → `dl`), keeping the count.
   - `InputCommand` is the fallback: it gets the typed key.
   - `LineEditCommand` runs a `:` command with the command name and the rest
     of the line as arguments.
6. **Commit.** `commitEdit` (`lib/pending_edit.dart`) runs the motion with
   `Motion.run` (`count` times) and takes one of these paths:
   - **Operator + motion:** apply operator to the range each motion produces,
     across all selections.
   - **Visual / visual-line, no operator:** apply motion to each selection's
     cursor, preserving anchors.
   - **Multi-cursor normal/operator-pending, no operator:** apply motion to
     each cursor, collapsing selections.
   - **Single cursor, no operator:** move the cursor.

   It then saves find-like motions (f/t, search, `*`, `#`) as
   `FileBuffer.lastFind` for `;` `,` `n` `N` (after `*`/`#`, a search for the
   word), clears `desiredColumn` for non-vertical motions, and resets the
   edit builder.
7. **Notify.** Any text change is published to listeners via
   `FileBuffer.addListener`, which `Editor` forwards to `Lsp.onTextChange`.
8. **Draw.** `input()` draws once at the end, however many keys it handled.
   Changes from outside input (LSP replies, message timers) call
   `requestDraw()`, which coalesces into one draw per event-loop turn.

**Pending state.** A partly typed command lives in the buffer's
`InputState.cmdKey` (key prefix), `InputState.pendingChar` (a key waiting
for its argument) and `FileBuffer.edit` (count, operator). The keys typed so
far are kept in `InputState.pendingKeys` and shown in the status bar, like
vim's `showcmd`.

**Key arguments.** Motions that need the next key as their argument
(f/F/t/T) set `InputState.pendingChar`; `Editor` hands it the next key
instead of matching bindings, and the motion runs with that key as its
`findStr`. A control key cancels. `r` does the same with a mode
(`replaceSingle`) whose fallback takes the key.

**Nested keys.** Keys fed while a command runs (an alias, the `.` replay)
are dispatched directly: they are not recorded for `.` and do not trigger a
draw of their own.

**Till motions.** `Motion.run` starts each step of t/T after the first one
character on, past the target the previous step stopped at, and so does a
repeat with `;` or `,` without a count, as in vim.

## Repeat (`.`)

`ChangeRecorder` (`lib/change_recorder.dart`) records the keys of each
change, fed by `Editor`: from the first key typed in idle normal mode (no
pending count, operator or key) until normal mode is idle again. If the text
of the same buffer changed, the keys become the last change, unless they went
through undo, redo, `.`, the command line, search or a popup. `.` replays
them; a count on `.` replaces a leading count. Keys fed by a running command
(aliases, the replay itself) are not recorded. Bracketed paste and mouse
clicks are not recorded.

## Undo history

- **`TextOp`** (`lib/text_op.dart`) records one replace: `start`, `prevText`,
  `newText`, plus the selections and mode from before the edit.
- **`UndoGroup`** is one undo step: a list of `TextOp`s in the order they were
  applied. `undo()` replays them in reverse (restoring `prevText`); `redo()`
  replays them forward. Each op's offsets are relative to the text at the time
  it was applied, so replaying in order is always correct, whatever mix of
  inserts, deletes and multi-cursor edits the group holds.
- **`FileBuffer.pushUndo`** appends a group to `undoList`, caps it at
  `maxNumUndo`, and clears `redoList`. `applyEdits` pushes one group per call,
  so a multi-cursor edit is already a single step.
- **Insert sessions** are a single undo step, as in vim. `setMode(.insert)` (or
  `.replace`) calls `beginUndoGroup()`, and `setMode(.normal)` calls
  `endUndoGroup()`. While a group is open, `pushUndo` appends each new group's
  ops to the open group instead of pushing a new entry. Each keystroke is still
  applied and recorded immediately; only the grouping changes. Actions that edit
  *before* entering insert mode (`Change` for `c`/`s`/`C`/`S`, `o`/`O`) call
  `beginUndoGroup()` before their edit, so the delete or new line undoes
  together with the typed text. The insert → popup → insert round-trip of
  completion keeps the group open. `setSavepoint()`, `undo()` and `redo()`
  close any open group.

## Rendering

Rendering is split across focused modules so each concern is isolated:

- `lib/renderer.dart` — top-level frame composition; owns the
  layout pipeline, line wrapping (`_wrapChunks`, which breaks at `breakat`
  for word wrap), and scroll/viewport math. A wrapped line taller than the
  screen is drawn from the row that puts the cursor on the bottom row.
- `lib/gutter.dart` — `GutterRenderer`, `GutterSign(s)`. Owns gutter width,
  gutter-cell rendering, and end-of-line newline-symbol rendering.
  `GutterSigns.fromLsp` builds the signs from LSP diagnostics and code
  actions.
- `lib/status_bar.dart` — status line and command-line input row.
- `lib/message_renderer.dart` — transient message overlay.
- `lib/popup/popup_renderer.dart` — popup window rendering and a
  `PopupHit` sealed type returned by `hitTest()` for mouse routing.
- `lib/highlighting/` — `Highlighter` picks a tokenizer by file extension
  and overlays LSP semantic tokens; themes in `theme.dart` (colored themes
  are built with `Theme.palette`). Most tokenizers extend
  `ScanningTokenizer`, which owns the scan loop and only needs `matchToken`:
  a token that covers the start of the range (block comment, multiline
  string) is found by the same `matchToken` scan from an earlier line, so
  colors don't depend on where the viewport starts. Bash, Markdown and XML
  extend `MultilineTokenizer` and track their constructs with
  `scanMultiline`. Both memoize per line start (`LineStartMemo`), so redraws
  don't rescan the file.

## LSP and cursor positions

`Editor.init` creates `editor.lsp` (`Lsp`) and the private
`CursorPositions`, and `Editor` calls them directly on buffer open, switch,
close, save, text change and quit. Both stay null in tests that construct an
`Editor` without calling `init`, so check `editor.lsp` for null.

`CursorPositions` (`lib/cursor_positions.dart`) remembers the cursor per file
in `$XDG_STATE_HOME/vid/cursor_positions`, one `path,offset` line per file.

`Lsp` (`lib/lsp/lsp.dart`) manages multiple LSP clients keyed by server
config. Per-URI caches live in `lib/lsp/lsp_caches.dart`:

- `LspDiagnosticsCache` — diagnostics per file.
- `LspSemanticTokensCache` — current + previous tokens, debounce timers,
  and the line-shift invalidation logic for incremental edits.
- `LspCodeActionsCache` — lines-with-code-actions + per-URI debounce timers.
- `LspDocumentTracker` — open-document → server map and version counter.

The status bar shows the short name of the connected server for the current
file (`Lsp.connectedServerName`), next to the cursor position.

LSP requests about the cursor start from `lspTarget(editor, file)`, which
resolves the server and position (or shows why LSP can't be used). Build
file URIs with `fileUri(path)`, convert edits with `lspEditsToTextEdits` /
`applyWorkspaceEdit`, and navigate with `jumpToPosition`
(`lib/lsp/lsp_position.dart`). `LspProtocol` requests throw
`LspException` on server errors.

## Critical invariants

1. **Text always ends with `\n`** — enforced by `FileBuffer`. All edits must
   preserve this; tests that set `f.text` must include the trailing newline.
2. **String offsets, not char indices** — `cursor`, `viewport`, line `start`/`end`
   are offsets into the Dart `String` (UTF-16 code units, which is also what
   LSP positions use), not character or grapheme indices. Use the
   `string_ext.dart` helpers for tab expansion and grapheme stepping
   (`nextGraphemeAt`/`prevGraphemeAt`). Convert
   between offsets and (line, column) via `FileBuffer`:
   - `lineNumber(offset)` — binary search, O(log n).
   - `lineOffset(lineNum)` — `lines[lineNum].start`, O(1).
   - `lineStart(offset)` / `lineEnd(offset)` — bounds of the line at offset.
   - `lineText(offset)` / `lineTextAt(lineNum)` — line content (excludes `\n`).
   - `columnInLine(offset)` — grapheme-cluster column within the line.

   To iterate a single line's characters, slice the buffer with
   `text.substring(line.start, line.end)` and walk it via the `characters`
   package (e.g. `lineText(offset).characters`).
3. **Cursor at grapheme boundaries** — never position the cursor mid-grapheme.
   Width and movement use grapheme-aware utilities in `lib/grapheme/`.
4. **`lines` is rebuilt on every change** — don't cache `LineInfo` across
   edits; always go through `lines[i]` or `lineNumber(...)`.
5. **Bindings are fixed** — the per-mode maps in `bindings.dart` are
   `const`; `keyBindings` combines them as `final`, because later entries
   override earlier ones (visual over normal). Don't mutate at runtime.
6. **The buffer list is never empty during normal operation** — the
   constructor seeds one buffer; the only drain path (`Editor.closeBuffer`)
   quits instead of removing the last one. Accessing `editor.file` on
   an empty list intentionally throws.
7. **Selections list is non-empty** — the first entry is always the primary
   selection; collapsed entries are bare cursors.

## Extension points

- **New action** — implement `Action` (`lib/action/action_base.dart`), add an
  `ActionType` value and its case in `ActionTypeExt.fn`, and bind
  `ActionCommand(.yourAction)` in `bindings.dart`. The help popup shows the
  enum name.
- **New motion** — implement `MotionAction` (`lib/motion/motion_base.dart`),
  add a `MotionType` value and its case in `MotionTypeExt.fn` (and
  `reversed` if it has an opposite), and bind a `Motion` in `bindings.dart`.
- **New operator** — implement `OperatorAction`
  (`lib/operator/operator_base.dart`), add an `OperatorType` value and its
  case in `OperatorTypeExt.fn`, and bind it in `bindings.dart`.
- **New text object** — implement `TextObjectAction`
  (`lib/text_object/text_object_base.dart`), add a `TextObjectType` value and
  its case in `TextObjectTypeExt.fn`, and bind it in `bindings.dart`.
- **New ex-command** — implement `LineEditAction`
  (`lib/line_edit/line_edit_base.dart`), add a `LineEditType` value and its
  case in `LineEditTypeExt.fn`, and add the name(s) to `lineEditCommands` in
  `bindings.dart`.
- **New language tokenizer** — add under `lib/highlighting/languages/`
  (usually extending `ScanningTokenizer`) and register its extensions in
  `Highlighter._tokenizers`.

## Conventions

- Single-letter test vars: `e` = `Editor`, `f` = `FileBuffer`.
- Actions are small `const` classes (`Paste(.after)`, `Undo()`) reached
  through their type enum; shared helpers live in static classes
  (`OperatorActions`, `InsertActions`).
- Single quotes for strings: `'string'`.
- Import order: `dart:`, packages, `package:vid/`, relative.
- Tests are `*_test.dart` files in a flat `test/` folder.
- `ErrorOr<T>` (`lib/error_or.dart`) for fallible sync operations that the
  caller should handle (e.g. file load).

## Related docs

- `docs/GUIDE.md` — getting started.
- `docs/KEYBINDINGS.md` — complete keybinding reference.
- `config.example.yaml` — all editor config keys with comments.
- `lsp_servers.example.yaml` — LSP server config with the built-in servers.
