import 'dart:io';

import '../config.dart';
import '../modes.dart';
import '../selection.dart';

import '../editor.dart';
import '../error_or.dart';
import '../range.dart';
import '../text_op.dart';
import 'file_buffer.dart';

/// text operations on the FileBuffer 'text' field
extension FileBufferText on FileBuffer {
  /// replace text in the buffer, add undo operation
  void replace(
    int start,
    int end,
    String newText, {
    bool undo = true,
    Config? config,
  }) {
    assert(start <= end, 'start must be <= end');
    assert(start >= 0, 'start must be non-negative');
    assert(start <= text.length, 'start must be within text bounds');

    final actualEnd = protectedEnd(start, end, newText);

    // no-op: empty range with empty replacement
    if (start == actualEnd && newText.isEmpty) return;

    if (undo && config != null) {
      addUndo(start: start, end: actualEnd, newText: newText, config: config);
    }

    updateText(start, actualEnd, newText);
  }

  /// The end offset [replace] actually uses to replace up to [end] with
  /// [newText].
  ///
  /// When the range reaches the end of the text, the final newline is kept
  /// unless the text still ends with a newline without it: [newText] ends
  /// with one, or is empty and the newline before [start] becomes the final
  /// newline.
  int protectedEnd(int start, int end, String newText) {
    final len = text.length;
    if (end < len || start == len) return end;
    final endsWithNewline = newText.isEmpty
        ? start > 0 && text[start - 1] == '\n'
        : newText.endsWith('\n');
    return endsWithNewline ? end : len - 1;
  }

  /// add an undo operation (wraps single TextOp in a list for unified undo)
  void addUndo({
    required int start,
    required int end,
    required String newText,
    required Config config,
  }) {
    // For undo restoration, only visual modes should be restored.
    // Other modes (insert, operatorPending, etc.) should return to normal.
    final restoreMode = (mode == .visual || mode == .visualLine)
        ? mode
        : Mode.normal;
    // text operation
    final textOp = TextOp(
      newText: newText,
      prevText: text.substring(start, end),
      start: start,
      selections: List.unmodifiable(selections),
      mode: restoreMode,
    );

    pushUndo(UndoGroup([textOp]), config.maxNumUndo);
    // Note: yankBuffer is set explicitly by operators (delete/yank) with linewise info,
    // so we don't auto-yank here anymore.
  }

  void replaceRange(Range range, String newText, {Config? config}) {
    final Range r = range.norm;
    replace(r.start, r.end, newText, config: config);
  }

  void deleteRange(Range range, {Config? config}) {
    replaceRange(range, '', config: config);
  }

  void insertAt(int offset, String str, {bool undo = true, Config? config}) {
    replace(offset, offset, str, undo: undo, config: config);
  }

  /// Replace one grapheme at offset.
  /// Note: if offset is the trailing newline, this degenerates to an insert
  /// before the newline (the newline itself is protected by [replace]).
  void replaceAt(int offset, String str, {Config? config}) {
    int nextOffset = nextGrapheme(offset);
    replace(offset, nextOffset, str, config: config);
  }

  /// Delete one grapheme at offset.
  /// Note: if offset is the trailing newline, this is a no-op.
  void deleteAt(int offset, {Config? config}) {
    int nextOffset = nextGrapheme(offset);
    replace(offset, nextOffset, '', config: config);
  }

  TextOp? undo() {
    endUndoGroup();
    if (undoList.isEmpty) return null;
    final group = undoList.removeLast();

    // Capture current state (the "after" state) for redo
    group.selectionsAfter = List<Selection>.of(selections);
    group.modeAfter = mode;

    // Apply ops in reverse order (from lowest position to highest)
    // since they're stored in descending position order
    for (final op in group.ops.reversed) {
      updateText(op.start, op.endNew, op.prevText);
    }

    redoList.add(group);

    // Restore selections and mode from the first op
    final firstOp = group.ops.firstOrNull;
    if (firstOp != null) {
      selections = firstOp.selections.toList();
      final restoreMode = firstOp.mode;
      if (restoreMode != null) {
        // Restore the mode that was active when the edit was made
        mode = restoreMode;
      }
      // Collapse selections only if we're staying in normal mode
      if (mode == Mode.normal) {
        selections = selections.map((s) => s.collapse()).toList();
      }
      clampCursor();
    }

    // Return the first op for compatibility (most callers just check non-null)
    return firstOp;
  }

  TextOp? redo() {
    endUndoGroup();
    if (redoList.isEmpty) return null;
    final group = redoList.removeLast();

    // Apply ops in forward order (from highest position to lowest)
    for (final op in group.ops) {
      updateText(op.start, op.endPrev, op.newText);
    }

    undoList.add(group);

    // Restore selections and mode from the group's after-state
    if (group.selectionsAfter != null) {
      selections = group.selectionsAfter!.toList();
      clampCursor();
    }
    if (group.modeAfter != null) {
      mode = group.modeAfter!;
    }

    // Return the first op for compatibility
    return group.ops.firstOrNull;
  }

  /// Insert file contents at cursor position
  ErrorOr<bool> insertFile(Editor e, String path) {
    final file = File(path);
    if (!file.existsSync()) {
      return ErrorOr.error('File not found: \'$path\'');
    }
    final String str;
    try {
      str = file.readAsStringSync();
    } on FileSystemException catch (error) {
      final reason = error.osError?.message ?? error.message;
      return ErrorOr.error('Error reading file \'$path\': $reason');
    }
    insertChunk(e, str);
    return ErrorOr.value(true);
  }

  /// Insert a chunk of text at cursor position as a single undo operation.
  void insertChunk(Editor e, String str) {
    final start = cursor;
    insertAt(start, str, config: e.config);
    cursor = start + str.length;
  }
}
