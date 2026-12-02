import 'dart:math';

import 'package:termio/termio.dart';

import '../selection.dart';
import '../string_ext.dart';

import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import 'action_base.dart';

/// Utility methods for insert mode actions.
class InsertActions {
  /// Typed input (insert mode fallback): insert it, unless it's an unbound
  /// escape sequence or control key (arrows, F-keys, Ctrl-K, ...). Tab is
  /// text.
  static void input(Editor e, FileBuffer f, String s) {
    if (s.codeUnits.any((c) => (c < 0x20 && c != 0x09) || c == 0x7f)) return;
    insert(e, f, s);
  }

  /// Insert character(s) at all cursor positions.
  static void insert(Editor e, FileBuffer f, String s) {
    final items = f.selections
        .map((sel) => CursorEdit.atEnd(TextEdit.insert(sel.cursor, s)))
        .toList();
    f.selections = applyEditsWithCursors(
      f,
      e.config,
      items,
      primaryEditIndex: 0,
    );
  }

  /// Get the leading whitespace of the line containing [offset].
  /// If [fullLine] is false, only returns whitespace up to [offset].
  static String getIndent(FileBuffer f, int offset, {bool fullLine = false}) {
    int lineStart = f.lineStart(offset);
    int end = fullLine ? f.lineEnd(offset) : offset;
    String line = f.text.substring(lineStart, end);
    return RegExp(r'^[ \t]*').stringMatch(line) ?? '';
  }

  /// Get the smart indentation for a new line starting at [offset].
  static String getSmartIndent(
    Editor e,
    FileBuffer f,
    int offset, {
    bool fullLine = false,
  }) {
    String indent = getIndent(f, offset, fullLine: fullLine);

    int lineStart = f.lineStart(offset);
    int end = fullLine ? f.lineEnd(offset) : offset;
    String lineToConsider = f.text.substring(lineStart, end).trimRight();

    if (lineToConsider.endsWith('{') ||
        lineToConsider.endsWith('(') ||
        lineToConsider.endsWith('[')) {
      indent += _getIndentUnit(e, f, offset, indent);
    }
    return indent;
  }

  /// Get one unit of indentation based on existing indent style.
  static String _getIndentUnit(
    Editor e,
    FileBuffer f,
    int offset,
    String currentIndent,
  ) {
    // Tabs: just add one tab
    if (currentIndent.startsWith('\t')) return '\t';

    // Spaces: find step from previous line with less indentation
    int currentLen = currentIndent.length;
    int lineNum = f.lineNumber(offset);

    for (int i = lineNum - 1; i >= 0; i--) {
      String line = f.lineTextAt(i);
      if (line.trim().isEmpty) continue;

      String prevIndent = getIndent(f, f.lineOffset(i), fullLine: true);
      if (prevIndent.startsWith('\t')) break;

      int prevLen = prevIndent.length;
      if (prevLen < currentLen) {
        return ' ' * (currentLen - prevLen);
      }
    }

    // No reference found: use current indent length, or tabWidth as fallback
    return ' ' * (currentLen > 0 ? currentLen : e.config.tabWidth);
  }

  /// Delete the grapheme before each cursor.
  static void backspaceImpl(Editor e, FileBuffer f) =>
      deleteAtCursors(e, f, (c) => (f.prevGrapheme(c), c));

  /// Delete the grapheme after each cursor (not the final newline).
  static void deleteImpl(Editor e, FileBuffer f) =>
      deleteAtCursors(e, f, (c) => (c, f.nextGrapheme(c)));

  /// Delete the word before each cursor (Ctrl-W), within the line; at the
  /// start of a line, join it with the line above.
  static void deleteWordImpl(Editor e, FileBuffer f) =>
      deleteAtCursors(e, f, (c) {
        final lineStart = f.lineStart(c);
        if (c == lineStart) return (f.prevGrapheme(c), c);
        return (f.text.prevWordStartAt(c, lineStart), c);
      });

  /// Delete the range [range] gives for each cursor, leaving each cursor at
  /// the start of its deletion. Ranges that run into another cursor's are
  /// clipped, so cursors deleting towards each other don't overlap.
  static void deleteAtCursors(
    Editor e,
    FileBuffer f,
    (int, int) Function(int cursor) range,
  ) {
    final ranges = [for (final sel in f.selections) range(sel.cursor)];
    final order = [for (var i = 0; i < ranges.length; i++) i]
      ..sort((a, b) => ranges[a].$1.compareTo(ranges[b].$1));
    var prevEnd = 0;
    for (final i in order) {
      final (start, end) = ranges[i];
      ranges[i] = (min(max(start, prevEnd), end), end);
      prevEnd = max(prevEnd, end);
    }
    // Never delete the final newline.
    final last = f.text.length - 1;
    for (var i = 0; i < ranges.length; i++) {
      final (start, end) = ranges[i];
      ranges[i] = (min(start, last), min(end, last));
    }
    if (ranges.every((r) => r.$1 == r.$2)) return;

    f.selections = mergeSelections(
      applyEditsWithCursors(f, e.config, [
        for (final (start, end) in ranges)
          CursorEdit.atStart(TextEdit.delete(start, end)),
      ], primaryEditIndex: 0),
    );
  }
}

/// Insert newline at all cursor positions.
class InsertEnter extends Action {
  const InsertEnter();

  @override
  void call(Editor e, FileBuffer f) {
    final items = <CursorEdit>[];
    for (final sel in f.selections) {
      final indent = e.config.autoIndent
          ? InsertActions.getSmartIndent(e, f, sel.cursor, fullLine: false)
          : '';
      items.add(
        CursorEdit.atEnd(TextEdit.insert(sel.cursor, Keys.newline + indent)),
      );
    }
    f.selections = applyEditsWithCursors(
      f,
      e.config,
      items,
      primaryEditIndex: 0,
    );
    f.clampCursor();
  }
}

/// Exit insert mode and return to normal mode.
/// Moves all cursors back one char (vim behavior), but not past line start.
class InsertEscape extends Action {
  const InsertEscape();

  @override
  void call(Editor e, FileBuffer f) {
    f.setMode(e, .normal);
    final newSelections = <Selection>[];
    for (final sel in f.selections) {
      int lineStart = f.lineStart(sel.cursor);
      int prev = f.prevGrapheme(sel.cursor);
      // Only move back if we won't go before line start
      newSelections.add(
        Selection.collapsed(prev >= lineStart ? prev : sel.cursor),
      );
    }
    f.selections = newSelections;
  }
}

/// Delete character before all cursor positions.
class InsertBackspace extends Action {
  const InsertBackspace();

  @override
  void call(Editor e, FileBuffer f) {
    InsertActions.backspaceImpl(e, f);
  }
}

/// Delete character after cursor (Delete).
class InsertDelete extends Action {
  const InsertDelete();

  @override
  void call(Editor e, FileBuffer f) => InsertActions.deleteImpl(e, f);
}

/// Delete word before cursor (Ctrl-W).
class InsertDeleteWord extends Action {
  const InsertDeleteWord();

  @override
  void call(Editor e, FileBuffer f) => InsertActions.deleteWordImpl(e, f);
}
