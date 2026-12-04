import 'package:termio/termio.dart';

import 'mode_bindings.dart';
import 'motion/motion.dart';

import 'action/insert_actions.dart';
import 'action/line_edit_input_actions.dart';
import 'action/popup_actions.dart';
import 'action/replace_actions.dart';
import 'modes.dart';
import 'command.dart';

const normalCommands = <String, Command>{
  'q': ActionCommand(.quit),
  'ZZ': ActionCommand(.writeAndQuit),
  'ZQ': ActionCommand(.forceQuit),
  Keys.ctrlS: ActionCommand(.save),
  'S': AliasCommand('^C'),
  's': AliasCommand('cl'),
  'i': ModeCommand(.insert),
  'a': ActionCommand(.appendCharNext),
  'A': AliasCommand('\$a'),
  'I': AliasCommand('^i'),
  Keys.newline: ActionCommand(.addCursorBelow),
  Keys.ctrlK: ActionCommand(.addCursorAbove),
  'o': ActionCommand(.openLineBelow),
  'O': ActionCommand(.openLineAbove),
  'r': ModeCommand(.replaceSingle),
  'R': ModeCommand(.replace),
  'D': AliasCommand('d\$'),
  'x': AliasCommand('dl'),
  'X': AliasCommand('dh'),
  'p': ActionCommand(.pasteAfter),
  'P': ActionCommand(.pasteBefore),
  'Y': AliasCommand('yy'),
  Keys.ctrlD: ActionCommand(.moveDownHalfPage),
  Keys.ctrlU: ActionCommand(.moveUpHalfPage),
  'J': ActionCommand(.joinLines),
  'C': AliasCommand('c\$'),
  'u': ActionCommand(.undo),
  'U': ActionCommand(.redo),
  '~': ActionCommand(.toggleCaseUnderCursor),
  '.': ActionCommand(.repeat),
  ';': ActionCommand(.repeatFindStr),
  ',': ActionCommand(.repeatFindStrReverse),
  'n': ActionCommand(.repeatFindStr),
  'N': ActionCommand(.repeatFindStrReverse),
  Keys.ctrlA: ActionCommand(.increase),
  Keys.ctrlX: ActionCommand(.decrease),
  ':': ModeCommand(.command),
  '/': ModeCommand(.search),
  '?': ModeCommand(.searchBackward),
  Keys.ctrlW: ActionCommand(.toggleWrap),
  Keys.ctrlP: ActionCommand(.openFilePicker),
  Keys.ctrlF: ActionCommand(.openBufferSelector),
  Keys.ctrlT: ActionCommand(.openThemeSelector),
  Keys.ctrlE: ActionCommand(.openDiagnostics),
  Keys.ctrlH: ActionCommand(.openHelp),
  'zz': ActionCommand(.centerView),
  'zt': ActionCommand(.topView),
  'zb': ActionCommand(.bottomView),
  'zh': ActionCommand(.toggleSyntax),
  // LSP commands
  'gd': ActionCommand(.goToDefinition),
  'gr': ActionCommand(.findReferences),
  'gR': ActionCommand(.lspRename),
  'ga': ActionCommand(.showCodeActions),
  '\x1b.': ActionCommand(.showCodeActions), // Alt+. (map Cmd+. to it)
  'gl': ActionCommand(.showLineDiagnostic),
  'gs': ActionCommand(.showSymbols),
  Keys.ctrlR: ActionCommand(.findReferences),
  'K': ActionCommand(.hover),
  'go': ActionCommand(.jumpBack),
  'gi': ActionCommand(.jumpForward),
  'v': ActionCommand(.enterVisualMode),
  'V': ActionCommand(.enterVisualLineMode),
  // Escape collapses multi-cursor to single cursor
  Keys.escape: ActionCommand(.escape),
  Keys.ctrlC: ActionCommand(.escape),
  // Selection cycling (for multi-cursor) - vim bracket convention
  ']s': ActionCommand(.nextSelection),
  '[s': ActionCommand(.prevSelection),
  Keys.ctrlL: ActionCommand(.removeSelection),
  Keys.tab: ActionCommand(.nextSelection),
  Keys.shiftTab: ActionCommand(.prevSelection),
  // Select word under cursor and enter visual mode
  Keys.ctrlN: ActionCommand(.selectWordUnderCursor),
};

// Cursor keys for modes that type text (insert, replace)
const textMotionCommands = <String, Command>{
  Keys.arrowLeft: MotionCommand(Motion(.charPrev)),
  Keys.arrowRight: MotionCommand(Motion(.charNext)),
  Keys.arrowUp: MotionCommand(Motion(.lineUp, linewise: true)),
  Keys.arrowDown: MotionCommand(Motion(.lineDown, linewise: true)),
  Keys.home: MotionCommand(Motion(.lineStart)),
  Keys.end: MotionCommand(Motion(.lineEnd, inclusive: true)),
  Keys.altArrowLeft: MotionCommand(Motion(.wordPrev)),
  Keys.altArrowRight: MotionCommand(Motion(.wordEndAfter)),
  Keys.ctrlArrowLeft: MotionCommand(Motion(.wordPrev)),
  Keys.ctrlArrowRight: MotionCommand(Motion(.wordEndAfter)),
  // Alt+B / Alt+F: what Ghostty and Terminal.app send for Option+Left/Right
  '\x1bb': MotionCommand(Motion(.wordPrev)),
  '\x1bf': MotionCommand(Motion(.wordEndAfter)),
  // Ctrl+A / Ctrl+E: what Ghostty sends for Cmd+Left/Right
  Keys.ctrlA: MotionCommand(Motion(.lineStart)),
  Keys.ctrlE: MotionCommand(Motion(.lineEnd, inclusive: true)),
  Keys.ctrlHome: MotionCommand(Motion(.textStart)),
  Keys.ctrlEnd: MotionCommand(Motion(.textEnd)),
};

const insertBindings = <String, Command>{
  Keys.backspace: ActionCommand(.insertBackspace),
  Keys.ctrlH: ActionCommand(.insertBackspace),
  Keys.delete: ActionCommand(.insertDelete),
  Keys.ctrlW: ActionCommand(.insertDeleteWord),
  Keys.newline: ActionCommand(.insertEnter),
  Keys.escape: ActionCommand(.insertEscape),
  Keys.ctrlC: ActionCommand(.insertEscape),
  Keys.ctrlN: ActionCommand(.showCompletion),
  Keys.ctrlP: ActionCommand(.showCompletion),
  ...textMotionCommands,
};
const insertFallback = InputCommand(InsertActions.input);

const replaceBindings = <String, Command>{
  Keys.escape: ActionCommand(.replaceEscape),
  Keys.ctrlC: ActionCommand(.replaceEscape),
  Keys.backspace: ActionCommand(.replaceBackspace),
  ...textMotionCommands,
};
const replaceFallback = InputCommand(ReplaceActions.replace);

const replaceSingleBindings = <String, Command>{
  Keys.escape: ModeCommand(.normal),
  Keys.ctrlC: ModeCommand(.normal),
};
const replaceSingleFallback = InputCommand(ReplaceActions.replaceSingle);

const countCommands = <String, Command>{
  '0': CountCommand(0),
  '1': CountCommand(1),
  '2': CountCommand(2),
  '3': CountCommand(3),
  '4': CountCommand(4),
  '5': CountCommand(5),
  '6': CountCommand(6),
  '7': CountCommand(7),
  '8': CountCommand(8),
  '9': CountCommand(9),
};

const motionCommands = <String, Command>{
  'h': MotionCommand(Motion(.charPrev)),
  'l': MotionCommand(Motion(.charNext)),
  ' ': MotionCommand(Motion(.charNext)),
  'k': MotionCommand(Motion(.lineUp, linewise: true)),
  'j': MotionCommand(Motion(.lineDown, linewise: true)),
  'w': MotionCommand(Motion(.wordNext)),
  'W': MotionCommand(Motion(.wordCapNext)),
  'b': MotionCommand(Motion(.wordPrev)),
  Keys.altArrowRight: MotionCommand(Motion(.wordNext)),
  Keys.altArrowLeft: MotionCommand(Motion(.wordPrev)),
  Keys.ctrlArrowRight: MotionCommand(Motion(.wordNext)),
  Keys.ctrlArrowLeft: MotionCommand(Motion(.wordPrev)),
  '\x1bf': MotionCommand(Motion(.wordNext)), // Alt+F / Option+Right
  '\x1bb': MotionCommand(Motion(.wordPrev)), // Alt+B / Option+Left
  Keys.ctrlHome: MotionCommand(Motion(.fileStart, linewise: true)),
  Keys.ctrlEnd: MotionCommand(Motion(.fileEnd, linewise: true)),
  'B': MotionCommand(Motion(.wordCapPrev)),
  'e': MotionCommand(Motion(.wordEnd, inclusive: true)),
  'E': MotionCommand(Motion(.wordCapEnd, inclusive: true)),
  'ge': MotionCommand(Motion(.wordEndPrev, inclusive: true)),
  'gE': MotionCommand(Motion(.wordCapEndPrev, inclusive: true)),
  '#': MotionCommand(Motion(.sameWordPrev)),
  '*': MotionCommand(Motion(.sameWordNext)),
  '^': MotionCommand(Motion(.firstNonBlank)),
  '\$': MotionCommand(Motion(.lineEnd, inclusive: true)),
  'gg': MotionCommand(Motion(.fileStart, linewise: true)),
  'G': MotionCommand(Motion(.fileEnd, linewise: true)),
  'f': MotionCommand(Motion(.findNextChar, inclusive: true)),
  'F': MotionCommand(Motion(.findPrevChar)),
  't': MotionCommand(Motion(.findTillNextChar, inclusive: true)),
  'T': MotionCommand(Motion(.findTillPrevChar)),
  '{': MotionCommand(Motion(.paragraphPrev)),
  '}': MotionCommand(Motion(.paragraphNext)),
  '(': MotionCommand(Motion(.sentencePrev)),
  ')': MotionCommand(Motion(.sentenceNext)),
  '%': MotionCommand(Motion(.matchBracket, inclusive: true)),
};

const operatorCommands = <String, Command>{
  'c': OperatorCommand(.change),
  'd': OperatorCommand(.delete),
  'y': OperatorCommand(.yank),
  'gu': OperatorCommand(.lowerCase),
  'gU': OperatorCommand(.upperCase),
  'g~': OperatorCommand(.toggleCase),
};

const operatorPendingSameCommands = <String, Command>{
  'c': OperatorPendingSameCommand(.change),
  'd': OperatorPendingSameCommand(.delete),
  'y': OperatorPendingSameCommand(.yank),
  'u': OperatorPendingSameCommand(.lowerCase),
  'U': OperatorPendingSameCommand(.upperCase),
  '~': OperatorPendingSameCommand(.toggleCase),
  'gu': OperatorPendingSameCommand(.lowerCase),
  'gU': OperatorPendingSameCommand(.upperCase),
  'g~': OperatorPendingSameCommand(.toggleCase),
};

// Text objects for use in operator-pending mode (di(, da{, ciw, etc.)
const textObjectCommands = <String, Command>{
  // Parentheses
  'i(': TextObjectCommand(.insideParens),
  'i)': TextObjectCommand(.insideParens),
  'ib': TextObjectCommand(.insideParens),
  'a(': TextObjectCommand(.aroundParens),
  'a)': TextObjectCommand(.aroundParens),
  'ab': TextObjectCommand(.aroundParens),
  // Braces
  'i{': TextObjectCommand(.insideBraces),
  'i}': TextObjectCommand(.insideBraces),
  'iB': TextObjectCommand(.insideBraces),
  'a{': TextObjectCommand(.aroundBraces),
  'a}': TextObjectCommand(.aroundBraces),
  'aB': TextObjectCommand(.aroundBraces),
  // Brackets
  'i[': TextObjectCommand(.insideBrackets),
  'i]': TextObjectCommand(.insideBrackets),
  'a[': TextObjectCommand(.aroundBrackets),
  'a]': TextObjectCommand(.aroundBrackets),
  // Angle brackets
  'i<': TextObjectCommand(.insideAngleBrackets),
  'i>': TextObjectCommand(.insideAngleBrackets),
  'a<': TextObjectCommand(.aroundAngleBrackets),
  'a>': TextObjectCommand(.aroundAngleBrackets),
  // Quotes
  'i"': TextObjectCommand(.insideDoubleQuote),
  'a"': TextObjectCommand(.aroundDoubleQuote),
  "i'": TextObjectCommand(.insideSingleQuote),
  "a'": TextObjectCommand(.aroundSingleQuote),
  'i`': TextObjectCommand(.insideBacktick),
  'a`': TextObjectCommand(.aroundBacktick),
  // Word
  'iw': TextObjectCommand(.insideWord),
  'aw': TextObjectCommand(.aroundWord),
  'iW': TextObjectCommand(.insideWORD),
  'aW': TextObjectCommand(.aroundWORD),
  // Sentence
  'is': TextObjectCommand(.insideSentence),
  'as': TextObjectCommand(.aroundSentence),
  // Paragraph
  'ip': TextObjectCommand(.insideParagraph),
  'ap': TextObjectCommand(.aroundParagraph),
};

const lineEditCommands = <String, LineEditCommand>{
  '': LineEditCommand(.noop),
  'q': LineEditCommand(.quit),
  'quit': LineEditCommand(.quit),
  'q!': LineEditCommand(.forceQuit),
  'quit!': LineEditCommand(.forceQuit),
  'o': LineEditCommand(.open),
  'open': LineEditCommand(.open),
  'e': LineEditCommand(.open),
  'edit': LineEditCommand(.open),
  'r': LineEditCommand(.read),
  'read': LineEditCommand(.read),
  'w': LineEditCommand(.write),
  'write': LineEditCommand(.write),
  'w!': LineEditCommand(.forceWrite),
  'write!': LineEditCommand(.forceWrite),
  'wq': LineEditCommand(.writeAndQuit),
  'x': LineEditCommand(.writeAndQuit),
  'exit': LineEditCommand(.writeAndQuit),
  'nowrap': LineEditCommand(.setNoWrap),
  'charwrap': LineEditCommand(.setCharWrap),
  'wordwrap': LineEditCommand(.setWordWrap),
  // Buffer commands
  'bn': LineEditCommand(.nextBuffer),
  'bnext': LineEditCommand(.nextBuffer),
  'bp': LineEditCommand(.prevBuffer),
  'bprev': LineEditCommand(.prevBuffer),
  'bprevious': LineEditCommand(.prevBuffer),
  'b': LineEditCommand(.switchToBuffer),
  'buffer': LineEditCommand(.switchToBuffer),
  'bd': LineEditCommand(.closeBuffer),
  'bdelete': LineEditCommand(.closeBuffer),
  'bd!': LineEditCommand(.forceCloseBuffer),
  'bdelete!': LineEditCommand(.forceCloseBuffer),
  'c': LineEditCommand(.closeBuffer),
  'cl': LineEditCommand(.closeBuffer),
  'close': LineEditCommand(.closeBuffer),
  'c!': LineEditCommand(.forceCloseBuffer),
  'cl!': LineEditCommand(.forceCloseBuffer),
  'close!': LineEditCommand(.forceCloseBuffer),
  'ls': LineEditCommand(.listBuffers),
  'buffers': LineEditCommand(.listBuffers),
  'buf': LineEditCommand(.listBuffers),
  // LSP commands
  'lsp': LineEditCommand(.lsp),
  'diagnostics': LineEditCommand(.diagnostics),
  'd': LineEditCommand(.diagnostics),
  'da': LineEditCommand(.diagnosticsAll),
  'rename': LineEditCommand(.lspRename),
  'format': LineEditCommand(.format),
  'fmt': LineEditCommand(.format),
  'symbols': LineEditCommand(.symbols),
  'sym': LineEditCommand(.symbols),
  // Selection commands
  's': LineEditCommand(.select),
  'sel': LineEditCommand(.select),
  'select': LineEditCommand(.select),
  'selclear': LineEditCommand(.selectClear),
  // Popup commands
  'themes': LineEditCommand(.themes),
  'theme': LineEditCommand(.themes),
  'th': LineEditCommand(.themes),
  'files': LineEditCommand(.files),
  'browse': LineEditCommand(.files),
  'f': LineEditCommand(.files),
  'ref': LineEditCommand(.references),
  'references': LineEditCommand(.references),
  'help': LineEditCommand(.help),
  'h': LineEditCommand(.help),
  'keys': LineEditCommand(.help),
  'bindings': LineEditCommand(.help),
  'keybindings': LineEditCommand(.help),
};

// Editing keys for the command and search lines
const lineEditEditCommands = <String, Command>{
  Keys.escape: ActionCommand(.lineEditEscape),
  Keys.ctrlC: ActionCommand(.lineEditEscape),
  Keys.backspace: ActionCommand(.lineEditBackspace),
  Keys.ctrlH: ActionCommand(.lineEditBackspace),
  Keys.delete: ActionCommand(.lineEditDelete),
  Keys.ctrlW: ActionCommand(.lineEditDeleteWord),
  Keys.arrowUp: ActionCommand(.lineEditHistoryPrev),
  Keys.arrowDown: ActionCommand(.lineEditHistoryNext),
  Keys.ctrlP: ActionCommand(.lineEditHistoryPrev),
  Keys.ctrlN: ActionCommand(.lineEditHistoryNext),
  Keys.arrowLeft: ActionCommand(.lineEditCursorLeft),
  Keys.arrowRight: ActionCommand(.lineEditCursorRight),
  Keys.home: ActionCommand(.lineEditCursorToStart),
  Keys.end: ActionCommand(.lineEditCursorToEnd),
  Keys.ctrlA: ActionCommand(.lineEditCursorToStart),
  Keys.ctrlE: ActionCommand(.lineEditCursorToEnd),
  Keys.altArrowLeft: ActionCommand(.lineEditWordLeft),
  Keys.altArrowRight: ActionCommand(.lineEditWordRight),
  Keys.ctrlArrowLeft: ActionCommand(.lineEditWordLeft),
  Keys.ctrlArrowRight: ActionCommand(.lineEditWordRight),
  '\x1bb': ActionCommand(.lineEditWordLeft),
  '\x1bf': ActionCommand(.lineEditWordRight),
};

const lineEditInputBindings = <String, Command>{
  ...lineEditEditCommands,
  Keys.newline: ActionCommand(.lineEditExecuteCommand),
  Keys.tab: ActionCommand(.lineEditComplete),
};
const lineEditInputFallback = InputCommand(LineEditInputActions.input);

const lineEditSearchBindings = <String, Command>{
  ...lineEditEditCommands,
  Keys.newline: ActionCommand(.lineEditExecuteSearch),
};

const lineEditSearchBackwardBindings = <String, Command>{
  ...lineEditEditCommands,
  Keys.newline: ActionCommand(.lineEditExecuteSearchBackward),
};

const popupBindings = <String, Command>{
  Keys.escape: ActionCommand(.popupCancel),
  Keys.ctrlC: ActionCommand(.popupCancel),
  Keys.newline: ActionCommand(.popupSelect),
  Keys.ctrlN: ActionCommand(.popupMoveDown),
  Keys.ctrlP: ActionCommand(.popupMoveUp),
  Keys.arrowDown: ActionCommand(.popupMoveDown),
  Keys.arrowUp: ActionCommand(.popupMoveUp),
  Keys.tab: ActionCommand(.popupMoveDown),
  Keys.shiftTab: ActionCommand(.popupMoveUp),
  Keys.arrowLeft: ActionCommand(.popupFilterCursorLeft),
  Keys.arrowRight: ActionCommand(.popupFilterCursorRight),
  Keys.home: ActionCommand(.popupFilterCursorToStart),
  Keys.end: ActionCommand(.popupFilterCursorToEnd),
  Keys.ctrlA: ActionCommand(.popupFilterCursorToStart),
  Keys.ctrlE: ActionCommand(.popupFilterCursorToEnd),
  Keys.backspace: ActionCommand(.popupFilterBackspace),
  Keys.ctrlH: ActionCommand(.popupFilterBackspace),
  Keys.delete: ActionCommand(.popupFilterDelete),
  Keys.ctrlW: ActionCommand(.popupFilterDeleteWord),
  Keys.ctrlD: ActionCommand(.popupPageDown),
  Keys.ctrlU: ActionCommand(.popupPageUp),
  Keys.pageDown: ActionCommand(.popupPageDown),
  Keys.pageUp: ActionCommand(.popupPageUp),
};
const popupFallback = InputCommand(PopupActions.filterInput);

// Visual mode bindings - single or multiple selections from cursor
// Supports multi-cursor workflow with Tab/Shift+Tab to cycle selections
const visualCommands = <String, Command>{
  Keys.escape: ActionCommand(.escapeVisual),
  Keys.ctrlC: ActionCommand(.escapeVisual),
  'v': ActionCommand(.escapeVisual), // Exit visual mode
  'o': ActionCommand(.swapEnds), // Swap anchor/cursor
  // Override x to directly delete (normal mode x is 'dl' alias, which causes issues)
  'x': OperatorCommand(.delete),
  's': OperatorCommand(.change), // Substitute selection
  // Replace selection with yank buffer contents
  'p': ActionCommand(.visualPaste),
  'P': ActionCommand(.visualPaste),
  // Selection cycling (for multi-cursor)
  Keys.tab: ActionCommand(.nextSelection),
  Keys.shiftTab: ActionCommand(.prevSelection),
  ']s': ActionCommand(.nextSelection),
  '[s': ActionCommand(.prevSelection),
  Keys.ctrlL: ActionCommand(.removeSelection),
  Keys.ctrlG: ActionCommand(.splitSelectionIntoLines),
  // Select all matches of current selection
  Keys.ctrlA: ActionCommand(.selectAllMatchesOfSelection),
  // Select next match (add selection for next occurrence)
  Keys.ctrlN: ActionCommand(.selectNextMatch),
};

// Visual line mode bindings - linewise selection
const visualLineCommands = <String, Command>{
  Keys.escape: ActionCommand(.escapeVisualLine),
  Keys.ctrlC: ActionCommand(.escapeVisualLine),
  'V': ActionCommand(.escapeVisualLine), // Exit visual line mode
  'o': ActionCommand(.swapEnds), // Swap anchor/cursor
  'x': OperatorCommand(.delete),
  's': OperatorCommand(.change), // Substitute selection
  // Replace selection with yank buffer contents
  'p': ActionCommand(.visualPaste),
  'P': ActionCommand(.visualPaste),
  'I': ActionCommand(.visualLineInsertAtLineStarts),
  'A': ActionCommand(.visualLineInsertAtLineEnds),
  // Selection cycling
  Keys.tab: ActionCommand(.nextSelection),
  Keys.shiftTab: ActionCommand(.prevSelection),
  ']s': ActionCommand(.nextSelection),
  '[s': ActionCommand(.prevSelection),
  Keys.ctrlL: ActionCommand(.removeSelection),
  Keys.ctrlG: ActionCommand(.splitSelectionIntoLines),
  // Select all matches of current selection
  Keys.ctrlA: ActionCommand(.selectAllMatchesOfSelection),
};

// Normal commands in the visual modes, where i and a start text objects
final _visualNormalCommands = {
  for (final MapEntry(:key, :value) in normalCommands.entries)
    if (key != 'i' && key != 'a') key: value,
};

final keyBindings = <Mode, ModeBindings<Command>>{
  .normal: ModeBindings({
    ...countCommands,
    ...normalCommands,
    ...motionCommands,
    ...operatorCommands,
  }),
  .operatorPending: ModeBindings({
    Keys.escape: OperatorEscapeCommand(),
    ...countCommands,
    ...motionCommands,
    ...operatorPendingSameCommands,
    ...textObjectCommands,
  }),
  .insert: ModeBindings(insertBindings, fallback: insertFallback),
  .replace: ModeBindings(replaceBindings, fallback: replaceFallback),
  .replaceSingle: ModeBindings(
    replaceSingleBindings,
    fallback: replaceSingleFallback,
  ),
  .command: ModeBindings(
    lineEditInputBindings,
    fallback: lineEditInputFallback,
  ),
  .search: ModeBindings(
    lineEditSearchBindings,
    fallback: lineEditInputFallback,
  ),
  .searchBackward: ModeBindings(
    lineEditSearchBackwardBindings,
    fallback: lineEditInputFallback,
  ),
  .popup: ModeBindings(popupBindings, fallback: popupFallback),
  .visual: ModeBindings({
    ...countCommands,
    ..._visualNormalCommands, // Normal commands (x, p, u, etc.)
    ...motionCommands,
    ...operatorCommands,
    ...textObjectCommands, // viw, va(, etc.
    ...visualCommands, // Visual-specific overrides LAST (highest priority)
  }),
  .visualLine: ModeBindings({
    ...countCommands,
    ..._visualNormalCommands,
    ...motionCommands,
    ...operatorCommands,
    ...textObjectCommands, // Vip, etc.
    ...visualLineCommands, // Visual line overrides LAST
  }),
};
