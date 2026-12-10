// Barrel file - exports all file_buffer extensions
import 'package:termio/termio.dart';

import '../pending_edit.dart';
import '../input_state.dart';
import '../selection.dart';

import '../line_info.dart';
import '../modes.dart';
import '../motion/motion.dart';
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
    return workingDir != null ? pathRelativeTo(abs, workingDir) : abs;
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

  /// The edit being typed (operator, count, motion)
  var edit = PendingEdit();

  /// input state for command matching
  var input = InputState();

  /// The last find-like motion (f/t, search, * and #), repeated by ; , n N.
  Motion? lastFind;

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
      // The saved state, if it was this group, is gone.
      if (savepoint == undoList.length) savepoint = -1;
      open.ops.addAll(group.ops);
      redoList.clear();
      return;
    }
    // The saved state, if it was on the redo list, is gone.
    if (savepoint > undoList.length) savepoint = -1;
    undoList.add(group);
    if (undoList.length > maxNumUndo) {
      final removed = undoList.length - maxNumUndo;
      undoList.removeRange(0, removed);
      // Keep the savepoint on the same group; if it was dropped, no undo
      // gets back to the saved state.
      savepoint = savepoint < removed ? -1 : savepoint - removed;
    }
    redoList.clear();
    if (_undoGroupOpen) _openUndoGroup = group;
  }

  /// The length of [undoList] at the saved state, or -1 if undo and redo can
  /// no longer get back to it.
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

  /// Replace [start, end) with [newText] and update the line index.
  ///
  /// Only the lines the edit touches are rescanned. The lines after them hold
  /// the same text as before, so they are shifted by the change in length
  /// instead of being scanned again. The cost is the lines touched plus one
  /// pass over the line list, not a scan of the rest of the text.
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

    // Everything from tailStart on (in the new text) is old text from end on,
    // moved by delta.
    final delta = newText.length - (end - start);
    final tailStart = start + newText.length;

    // Scan from the start of the edited line up to the first newline in the
    // unchanged tail. That newline ends an old line; every old line after it
    // is unchanged. Without one, the edit reaches the end of the text and
    // all lines from startLine are rescanned.
    final fresh = <LineInfo>[];
    var lastOldLine = lines.length - 1;
    var from = lines[startLine].start;
    var idx = _text.indexOf(Keys.newline, from);
    while (idx != -1) {
      fresh.add(LineInfo(from, idx));
      from = idx + 1;
      if (idx >= tailStart) {
        // lines still holds the old index here
        lastOldLine = lineNumber(idx - delta);
        break;
      }
      idx = _text.indexOf(Keys.newline, from);
    }

    // Shift the unchanged lines, then swap the touched lines for fresh ones.
    if (delta != 0) {
      for (var i = lastOldLine + 1; i < lines.length; i++) {
        final line = lines[i];
        line.start += delta;
        line.end += delta;
      }
    }
    lines.replaceRange(startLine, lastOldLine + 1, fresh);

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

/// [path] relative to directory [dir], or [path] itself if it is not inside
/// [dir].
String pathRelativeTo(String path, String dir) {
  // Only a whole directory: /a/b is not a prefix of /a/bc/file.
  final prefix = dir.endsWith('/') ? dir : '$dir/';
  return path.startsWith(prefix) ? path.substring(prefix.length) : path;
}
