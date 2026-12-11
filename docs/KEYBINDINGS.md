# Vid Keybindings Reference

A comprehensive reference of all keybindings in vid, the minimal vim-like text editor.

Inside vid, press `Ctrl+H` or run `:help` for a searchable list generated from the
actual bindings.

`Ctrl+C` works like `Escape` in every mode.

## Differences from vim

vid treats the text as one stream, not as separate lines. Motions cross line ends, and a newline is a character like any other:

- `h`, `l` and `Space` move over line ends, and the cursor can rest on a newline. `x`, `X`, `dl` and `dh` at a line end or start join the lines.
- `f`, `t`, `F`, `T` (and `;`, `,`) search the whole text, not only the current line.
- `dw` on the last word of a line deletes up to the next word, newline included. `cw` is `c` followed by `w` (vim treats it as `ce`).
- `J` deletes the newline only (vim's `gJ`), and a count repeats it: `2J` is `J` twice.
- `{` and `}` stop at every empty line, and go to the start or end of the text when there is no paragraph left.
- A motion that cannot go all the way goes as far as it can, and an operator still applies: `dj` on the last line deletes that line (vim does nothing).
- `*` and `#` match the word as plain text, also inside longer words. Searches do not wrap around the end of the text.
- `:s/old/new/` replaces the first `old` in the whole text, and with `g` every one, as plain text (not a regex, not only on the current line).

## Normal Mode

### Navigation

| Key | Action |
|-----|--------|
| `h` | Move cursor left |
| `l` / `Space` | Move cursor right |
| `k` | Move cursor up |
| `j` | Move cursor down |
| `w` / `Alt+→` / `Ctrl+→` | Move to next word |
| `W` | Move to next WORD (whitespace-delimited) |
| `b` / `Alt+←` / `Ctrl+←` | Move to previous word |
| `B` | Move to previous WORD |
| `e` | Move to end of word |
| `E` | Move to end of WORD |
| `ge` | Move to end of previous word |
| `gE` | Move to end of previous WORD |
| `0` | Move to start of line |
| `^` | Move to first non-blank character |
| `$` | Move to end of line |
| `gg` / `Ctrl+Home` | Move to start of file |
| `G` / `Ctrl+End` | Move to end of file |
| `{` | Move to previous paragraph |
| `}` | Move to next paragraph |
| `(` | Move to previous sentence |
| `)` | Move to next sentence |
| `%` | Jump to matching bracket |
| `Ctrl+D` | Move down half page |
| `Ctrl+U` | Move up half page |

### Find Characters

| Key | Action |
|-----|--------|
| `f{char}` | Find next occurrence of character |
| `F{char}` | Find previous occurrence of character |
| `t{char}` | Move till (before) next character |
| `T{char}` | Move till (after) previous character |
| `;` | Repeat last find |
| `,` | Repeat last find in reverse |

### Search

| Key | Action |
|-----|--------|
| `/` | Search forward |
| `?` | Search backward |
| `n` | Repeat search |
| `N` | Repeat search in reverse |
| `*` | Search for word under cursor (forward) |
| `#` | Search for word under cursor (backward) |

### Editing

| Key | Action |
|-----|--------|
| `i` | Enter insert mode |
| `a` | Append after cursor |
| `A` | Append at end of line (alias for `$a`) |
| `I` | Insert at first non-blank (alias for `^i`) |
| `o` | Open line below |
| `O` | Open line above |
| `r` | Replace single character |
| `R` | Enter replace mode |
| `s` | Substitute character (alias for `cl`) |
| `S` | Substitute line (alias for `^C`) |
| `x` | Delete character under cursor (alias for `dl`) |
| `X` | Delete character before cursor (alias for `dh`) |
| `D` | Delete to end of line (alias for `d$`) |
| `C` | Change to end of line (alias for `c$`) |
| `J` | Join lines |
| `~` | Toggle case of character under cursor |
| `p` | Paste after cursor |
| `P` | Paste before cursor |
| `Y` | Yank line (alias for `yy`) |
| `u` | Undo |
| `U` | Redo |
| `.` | Repeat last change |
| `Ctrl+A` | Increment number under cursor |
| `Ctrl+X` | Decrement number under cursor |

### Operators

Operators can be combined with motions or text objects (e.g., `dw` deletes a word, `ci(` changes inside parentheses).

| Key | Action |
|-----|--------|
| `d` | Delete |
| `c` | Change (delete and enter insert mode) |
| `y` | Yank (copy) |
| `gu` | Convert to lowercase |
| `gU` | Convert to uppercase |
| `g~` | Toggle case |

Double an operator to apply to the whole line: `dd` (delete line), `cc` (change line), `yy` (yank line), `guu` or `gugu` (lowercase line), `gUU` or `gUgU` (uppercase line), `g~~` or `g~g~` (toggle case of line).

### View Control

| Key | Action |
|-----|--------|
| `zz` | Center view on cursor |
| `zt` | Scroll cursor to top of view |
| `zb` | Scroll cursor to bottom of view |
| `zh` | Toggle syntax highlighting |
| `Ctrl+W` | Toggle word wrap |

### Visual Mode

| Key | Action |
|-----|--------|
| `v` | Enter visual (character) mode |
| `V` | Enter visual line mode |
| `Escape` | Exit visual mode / collapse multi-cursor |

### Multi-Cursor

| Key | Action |
|-----|--------|
| `Enter` | Add cursor below |
| `Ctrl+K` | Add cursor above |
| `Ctrl+N` | Select word under cursor (enters visual mode) |
| `Tab` / `]s` | Cycle to next selection |
| `Shift+Tab` / `[s` | Cycle to previous selection |
| `Ctrl+L` | Remove primary selection |
| `Escape` | Collapse to a single cursor |

### LSP Commands

| Key | Action |
|-----|--------|
| `gd` | Go to definition |
| `gr` | Find references |
| `gR` | LSP rename symbol |
| `ga` / `Alt+.` | Show code actions |
| `gl` | Show line diagnostic |
| `gs` | Show symbols |
| `Ctrl+R` | Find references |
| `K` | Show hover information |
| `go` | Jump back |
| `gi` | Jump forward |

### File & Buffer Management

| Key | Action |
|-----|--------|
| `q` | Quit |
| `Ctrl+S` | Save |
| `ZZ` | Write and quit |
| `ZQ` | Force quit (discard changes) |
| `Ctrl+P` | Open file picker |
| `Ctrl+F` | Open buffer selector |
| `Ctrl+T` | Open theme selector |
| `Ctrl+E` | Open diagnostics |
| `Ctrl+H` | Show keybindings help |

---

## Text Objects

Text objects are used with operators in the form `{operator}{a|i}{object}`,
or in visual mode to select the object (`viw`, `va(`, `Vip`).
- `a` = "around" (includes delimiters/whitespace)
- `i` = "inside" (excludes delimiters)

### Brackets & Quotes

| Object | Inside | Around |
|--------|--------|--------|
| Parentheses `()` | `i(`, `i)`, `ib` | `a(`, `a)`, `ab` |
| Braces `{}` | `i{`, `i}`, `iB` | `a{`, `a}`, `aB` |
| Brackets `[]` | `i[`, `i]` | `a[`, `a]` |
| Angle brackets `<>` | `i<`, `i>` | `a<`, `a>` |
| Double quotes `"` | `i"` | `a"` |
| Single quotes `'` | `i'` | `a'` |
| Backticks `` ` `` | `` i` `` | `` a` `` |

### Other Text Objects

| Object | Inside | Around |
|--------|--------|--------|
| Word | `iw` | `aw` |
| WORD | `iW` | `aW` |
| Sentence | `is` | `as` |
| Paragraph | `ip` | `ap` |

**Examples:**
- `di(` — delete inside parentheses
- `ca"` — change around double quotes
- `yiw` — yank inside word

---

## Insert Mode

| Key | Action |
|-----|--------|
| `Escape` | Return to normal mode |
| `Backspace` / `Ctrl+H` | Delete character before cursor |
| `Delete` | Delete character after cursor |
| `Ctrl+W` | Delete word before cursor |
| `Enter` | Insert newline |
| `Ctrl+N` / `Ctrl+P` | Show completion |

Any other key inserts the typed character.

### Cursor keys (insert and replace mode)

| Key | Action |
|-----|--------|
| `←` `→` `↑` `↓` | Move cursor |
| `Home` / `Ctrl+A` | Start of line |
| `End` / `Ctrl+E` | End of line |
| `Alt+←` / `Ctrl+←` / `Alt+B` | Previous word |
| `Alt+→` / `Ctrl+→` / `Alt+F` | After end of word |
| `Ctrl+Home` / `Ctrl+End` | Start / end of file |

---

## Replace Mode

| Key | Action |
|-----|--------|
| `Escape` | Return to normal mode |
| `Backspace` | Undo last replacement |

Any other key replaces the character under cursor. The cursor keys are the
same as in insert mode.

---

## Visual Mode

In visual mode, motions extend the selection. Operators act on the selection.
Text objects (`iw`, `a(`, ...) select the object at each cursor.

| Key | Action |
|-----|--------|
| `Escape` | Exit visual mode |
| `v` | Exit visual mode |
| `o` | Swap selection anchor and cursor |
| `x` | Delete selection |
| `s` | Substitute (change) selection |
| `p` / `P` | Replace selection with yanked text |
| `Tab` / `]s` | Cycle to next selection |
| `Shift+Tab` / `[s` | Cycle to previous selection |
| `Ctrl+L` | Remove primary selection |
| `Ctrl+G` | Split selection into per-line selections |
| `Ctrl+A` | Select all matches of current selection |
| `Ctrl+N` | Select next match of selection |

---

## Visual Line Mode

| Key | Action |
|-----|--------|
| `Escape` / `V` | Back to visual mode, keeping the selections |
| `o` | Swap selection anchor and cursor |
| `x` | Delete selected lines |
| `s` | Substitute selected lines |
| `p` / `P` | Replace selected lines with yanked text |
| `I` | Insert at start of each selected line |
| `A` | Append at end of each selected line |
| `Tab` / `]s` | Cycle to next selection |
| `Shift+Tab` / `[s` | Cycle to previous selection |
| `Ctrl+L` | Remove primary selection |
| `Ctrl+G` | Split selection into per-line selections |
| `Ctrl+A` | Select all matches of current selection |

---

## Command Mode

Enter command mode with `:`.

### File Commands

| Command | Action |
|---------|--------|
| `:q` / `:quit` | Quit |
| `:q!` / `:quit!` | Force quit |
| `:w` / `:write` | Write (save) file |
| `:w!` / `:write!` | Force write |
| `:wq` / `:x` / `:exit` | Write and quit |
| `:e {file}` / `:edit {file}` | Edit/open file (a new file is created on write) |
| `:o {file}` / `:open {file}` | Open file |
| `:new` | New empty buffer |
| `:new {file}` | Same as `:e {file}` |
| `:r {file}` / `:read {file}` | Read file into buffer |

### Buffer Commands

| Command | Action |
|---------|--------|
| `:bn` / `:bnext` | Next buffer |
| `:bp` / `:bprev` / `:bprevious` | Previous buffer |
| `:b {n}` / `:buffer {n}` | Switch to buffer number n |
| `:bd` / `:bdelete` / `:c` / `:cl` / `:close` | Close buffer (quits if it is the last one) |
| `:bd!` / `:bdelete!` / `:c!` / `:cl!` / `:close!` | Force close buffer |
| `:b` / `:buffer` / `:ls` | Open buffer selector |

### LSP Commands

| Command | Action |
|---------|--------|
| `:lsp` | LSP status/info |
| `:d` / `:diagnostics` | Show diagnostics |
| `:da` | Show diagnostics of all open buffers |
| `:rename` | LSP rename |
| `:fmt` / `:format` | Format document |
| `:sym` / `:symbols` | Show symbols |
| `:ref` / `:references` | Find references |

### View Commands

| Command | Action |
|---------|--------|
| `:nowrap` | Disable line wrapping |
| `:charwrap` | Enable character wrapping |
| `:wordwrap` | Enable word wrapping |

### Edit Commands

| Command | Action |
|---------|--------|
| `:s/{old}/{new}/` | Replace the first `old` in the text with `new` |
| `:s/{old}/{new}/g` | Replace every `old` |

### Selection Commands

| Command | Action |
|---------|--------|
| `:s` / `:sel` / `:select` | Select pattern |
| `:selclear` | Clear selections |

### UI Commands

| Command | Action |
|---------|--------|
| `:themes` | Open theme picker |
| `:f` / `:files` | Open file browser |
| `:h` / `:help` / `:keys` | Show keybindings help |

### Command Line Editing

These keys work on the `:` command line and in `/` and `?` search.

| Key | Action |
|-----|--------|
| `Enter` | Run command / search |
| `Escape` | Cancel |
| `Tab` | Complete command name (`:` only) |
| `↑` / `Ctrl+P` | Previous history entry |
| `↓` / `Ctrl+N` | Next history entry |
| `←` / `→` | Move cursor |
| `Home` / `Ctrl+A` | Cursor to start |
| `End` / `Ctrl+E` | Cursor to end |
| `Alt+←` / `Ctrl+←` / `Alt+B` | Word left |
| `Alt+→` / `Ctrl+→` / `Alt+F` | Word right |
| `Backspace` / `Ctrl+H` | Delete character before cursor |
| `Delete` | Delete character after cursor |
| `Ctrl+W` | Delete word before cursor |

---

## Popup/Picker Mode

When a popup (file picker, completion, etc.) is open:

| Key | Action |
|-----|--------|
| `Escape` | Cancel/close popup |
| `Enter` | Select item |
| `Ctrl+N` / `↓` / `Tab` | Move down |
| `Ctrl+P` / `↑` / `Shift+Tab` | Move up |
| `Ctrl+D` / `Page Down` | Page down |
| `Ctrl+U` / `Page Up` | Page up |
| `←` | Filter cursor left |
| `→` | Filter cursor right |
| `Home` / `Ctrl+A` | Filter cursor to start |
| `End` / `Ctrl+E` | Filter cursor to end |
| `Backspace` / `Ctrl+H` | Delete filter character |
| `Delete` | Delete filter character after cursor |
| `Ctrl+W` | Delete filter word |

Any other key adds to the filter.

---

## Count Prefixes

Most commands accept a numeric prefix to repeat the action:

- `5j` — move down 5 lines
- `3dw` — delete 3 words
- `10x` — delete 10 characters

Numbers `0-9` can be used as count prefixes in normal, operator-pending, and visual modes.
Note: `0` alone moves to start of line; use it as a count prefix only after other digits.
