// Barrel file - exports all file_buffer extensions
import 'package:termio/termio.dart';

import '../edit_builder.dart';
import '../edit_operation.dart';
import '../input_state.dart';
import '../selection.dart';

import '../line_info.dart';
import '../modes.dart';
import '../text_op.dart';
import '../error_or.dart';
import 'file_buffer_io.dart';

export 'file_buffer_edits.dart';
export 'file_buffer_io.dart';
export 'file_buffer_nav.dart';
export 'file_buffer_text.dart';

/// Callback for text changes in a [FileBuffer].
typedef TextChangeListener = void Function(
  FileBuffer buffer,
  int start,
  int end,
  String newText,
  String oldText,
);

/// A file buffer that maintains text with a trailing newline invariant.
///
/// The [text] field always ends with a newline character. This invariant
/// is enforced by [FileBufferIo.load] on file read and [FileBufferText.replace]
/// on text modifications.
class FileBuffer {
  FileBuffer({
    String text = Keys.newline,
    this.path,
    this.absolutePath,
    this.cwd,
  }) : _text = text {
    assert(text.endsWith(Keys.newline), 'Text must end with newline');
    _buildLineIndex();
  }

  /// the text of the file (use setter to rebuild line index)
  String _text;

  /// line metadata: lines[i] contains start/end offsets for line i
  final List<LineInfo> lines = [];

  String? path;

  String? absolutePath;

  /// the current working directory (for relativePath calculation)
  String? cwd;

  /// Get the path relative to current working directory.
  /// Returns null if no path is set, or the absolute path if outside cwd.
  String? get relativePath {
    final abs = absolutePath;
    if (abs == null) return null;
    final workingDir = cwd;
    if (workingDir != null && abs.startsWith(workingDir)) {
      final rel = abs.substring(workingDir.length);
      return rel.startsWith('/') ? rel.substring(1) : rel;
    }
    return abs;
  }

  /// list of selections (always at least one; first is "main" selection)
  var selections = <Selection>[Selection.collapsed(0)];

  /// the cursor position (offset, always at grapheme cluster boundary)
  /// This is a convenience getter/setter for the primary cursor.
  int get cursor => selections.first.cursor;
  set cursor(int value) {
    // Only update the first selection's cursor position
    selections[0] = selections.first.isCollapsed
        ? Selection.collapsed(value)
        : selections.first.withCursor(value);
  }

  /// whether we have multiple cursors (collapsed selections)
  bool get hasMultipleCursors =>
      selections.length > 1 && selections.every((s) => s.isCollapsed);

  /// Collapse all selections to their cursor positions (multi-cursor mode).
  void collapseSelections() {
    selections = selections.map((s) => s.collapse()).toList();
  }

  /// Collapse to single cursor at first selection's cursor.
  void collapseToPrimaryCursor() {
    selections = [Selection.collapsed(selections.first.cursor)];
  }

  /// the main selection (first in list)
  Selection get selection => selections.first;
  set selection(Selection value) => selections[0] = value;

  /// whether any selection is non-collapsed (visual selection)
  bool get hasVisualSelection => selections.any((s) => !s.isCollapsed);

  /// the viewport position (offset of first visible character)
  var viewport = 0;

  /// the horizontal viewport position (column offset for horizontal scrolling)
  var viewportCol = 0;

  /// track the last cursor line to reset viewportCol on line changes
  int? lastCursorLine;

  Mode mode = .normal;

  /// the current edit builder (accumulates input)
  var edit = EditBuilder();

  /// input state for command matching
  var input = InputState();

  /// The last find-like motion (f/t, search, * and #), repeated by ; , n N.
  EditOperation? lastFind;

  /// The desired visual column for vertical cursor movements.
  /// Used to implement vim-like sticky column behavior where j/k preserve
  /// horizontal position through short lines. null means compute from cursor.
  int? desiredColumn;

  /// list of undo operations (each entry is a group of TextOps)
  List<UndoGroup> undoList = [];

  List<UndoGroup> redoList = [];

  /// Whether edits are being coalesced into one undo group (e.g. an insert
  /// session), and the group they are being appended to.
  var _undoGroupOpen = false;
  UndoGroup? _openUndoGroup;

  /// Start coalescing subsequent undo groups into one. Idempotent.
  void beginUndoGroup() {
    if (_undoGroupOpen) return;
    _undoGroupOpen = true;
    _openUndoGroup = null;
  }

  /// Stop coalescing undo groups.
  void endUndoGroup() {
    _undoGroupOpen = false;
    _openUndoGroup = null;
  }

  /// Add an undo group, cap the list to [maxNumUndo], and clear redo history.
  ///
  /// While an undo group is open, ops are appended to the open group instead.
  /// Ops stay in chronological order, so undo/redo replay them correctly.
  void pushUndo(UndoGroup group, int maxNumUndo) {
    final open = _openUndoGroup;
    if (open != null && identical(undoList.lastOrNull, open)) {
      open.ops.addAll(group.ops);
      redoList.clear();
      return;
    }
    undoList.add(group);
    if (undoList.length > maxNumUndo) {
      undoList.removeRange(0, undoList.length - maxNumUndo);
    }
    redoList.clear();
    if (_undoGroupOpen) _openUndoGroup = group;
  }

  /// the savepoint for undo operations
  var savepoint = 0;

  final List<TextChangeListener> _listeners = [];

  void addListener(TextChangeListener listener) => _listeners.add(listener);

  String get text => _text;

  set text(String value) {
    assert(value.endsWith(Keys.newline), 'Text must end with newline');
    _text = value;
    _buildLineIndex();
  }

  int get totalLines => lines.length;

  /// if the file has been modified (not saved)
  bool get modified => undoList.length != savepoint;

  /// Whether this buffer is untouched (no path, not modified, empty content).
  /// Used to determine if the buffer should be replaced when opening a file.
  bool get isUntouched => path == null && !modified && _text == Keys.newline;

  /// build line index by scanning for newlines - O(n)
  void _buildLineIndex() {
    lines.clear();
    var start = 0;
    int idx = _text.indexOf(Keys.newline);
    while (idx != -1) {
      lines.add(LineInfo(start, idx));
      start = idx + 1;
      idx = _text.indexOf(Keys.newline, start);
    }
    // Handle text without trailing newline (shouldn't happen, but be safe)
    if (start < _text.length) {
      lines.add(LineInfo(start, _text.length));
    }
  }

  /// update text and partially rebuild line index from edit point
  void updateText(int start, int end, String newText) {
    assert(start >= 0, 'start must be non-negative');
    assert(end >= start, 'end must be >= start');
    assert(end <= _text.length, 'end must be within text bounds');

    // Find line containing start offset before modifying text
    final startLine = lineNumber(start);

    // Capture old text before modification for LSP sync
    final oldText = _text.substring(start, end);

    _text = _text.replaceRange(start, end, newText);

    assert(
      _text.endsWith(Keys.newline),
      'Text must end with newline after update',
    );

    // Truncate lines list and rebuild only from edit point
    lines.length = startLine;
    int scanFrom = (startLine > 0) ? lines[startLine - 1].end + 1 : 0;

    int idx = _text.indexOf(Keys.newline, scanFrom);
    while (idx != -1) {
      lines.add(LineInfo(scanFrom, idx));
      scanFrom = idx + 1;
      idx = _text.indexOf(Keys.newline, scanFrom);
    }

    // Notify listeners of text change
    for (final listener in _listeners) {
      listener(this, start, end, newText, oldText);
    }
  }

  /// get line number for offset using binary search - O(log n)
  int lineNumber(int offset) {
    if (lines.isEmpty) return 0;
    var low = 0;
    int high = lines.length - 1;
    while (low < high) {
      int mid = (low + high + 1) ~/ 2;
      if (lines[mid].start <= offset) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }

  /// get offset for line number - O(1)
  int lineOffset(int lineNum) {
    if (lineNum < 0) return 0;
    if (lineNum >= lines.length) return _text.length;
    return lines[lineNum].start;
  }

  void setSavepoint() {
    endUndoGroup();
    savepoint = undoList.length;
  }

  /// Load a file from disk.
  static ErrorOr<FileBuffer> load(
    String path, {
    bool createIfNotExists = false,
    String? cwd,
  }) {
    return FileBufferIo.load(
      path,
      createIfNotExists: createIfNotExists,
      cwd: cwd,
    );
  }
}
