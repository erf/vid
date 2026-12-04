import 'dart:math' as math;

import 'package:characters/characters.dart';
import 'package:termio/termio.dart';

import '../selection.dart';
import '../string_ext.dart';

import '../editor.dart';
import '../modes.dart';
import '../range.dart';
import 'file_buffer.dart';

/// How [FileBufferNav.offsetAtVisualColumn] clamps positions past the
/// last grapheme of a line.
enum ColumnClamp {
  /// Clamp to the last grapheme of the line.
  lastChar,

  /// Allow a position one past the last grapheme (line end). Motions use
  /// this for "end of line" sticky columns.
  lineEnd,
}

/// Navigation helpers for offset-based cursor/viewport operations
extension FileBufferNav on FileBuffer {
  /// Get the text of line n (excluding \n) - O(1)
  String lineTextAt(int lineNum) {
    if (lineNum < 0 || lineNum >= lines.length) return '';
    return text.substring(lines[lineNum].start, lines[lineNum].end);
  }

  /// Find offset of line start - O(log n) lookup
  int lineStart(int offset) {
    int lineNum = lineNumber(offset);
    return lines[lineNum].start;
  }

  /// Find offset of line end (the \n character, or text.length) - O(log n)
  int lineEnd(int offset) {
    int lineNum = lineNumber(offset);
    return lines[lineNum].end;
  }

  /// Get the text of the line containing offset (excluding \n) - O(log n)
  String lineText(int offset) {
    int lineNum = lineNumber(offset);
    return lineTextAt(lineNum);
  }

  /// Get column position within line (in grapheme clusters, 0-based)
  int columnInLine(int offset) {
    int start = lineStart(offset);
    if (offset <= start) return 0;
    // Fast path: for simple ASCII, column == offset difference
    final len = offset - start;
    var isAscii = true;
    for (var i = start; i < offset; i++) {
      if (text.codeUnitAt(i) < 0x20 || text.codeUnitAt(i) > 0x7E) {
        isAscii = false;
        break;
      }
    }
    if (isAscii) return len;
    return text.substring(start, offset).characters.length;
  }

  /// Get visual (rendered) column of [offset], accounting for tabs and
  /// wide graphemes.
  int visualColumn(int offset, int tabWidth) {
    final start = lineStart(offset);
    final beforeCursor = text.substring(start, offset);
    return beforeCursor.renderLength(tabWidth);
  }

  /// Get offset at visual [column] on [line], clamped
  /// according to [clamp].
  int offsetAtVisualColumn({
    required int line,
    required int column,
    required int tabWidth,
    ColumnClamp clamp = .lastChar,
  }) {
    final targetLineStart = lines[line].start;
    final targetLineEnd = lines[line].end;
    final targetLineText = text.substring(targetLineStart, targetLineEnd);

    // Find position in target line with similar visual column
    var nextLen = 0;
    final chars = targetLineText.characters.takeWhile((c) {
      nextLen += c.charWidth(tabWidth);
      return nextLen <= column;
    });

    // Clamp to valid position in target line
    final targetCharLen = targetLineText.characters.length;
    final maxIndex = clamp == .lastChar
        ? math.max<int>(0, targetCharLen - 1)
        : targetCharLen;
    final charIndex = chars.length.clamp(0, maxIndex);

    // Convert char index to offset
    return targetLineStart +
        targetLineText.characters.take(charIndex).string.length;
  }

  /// Move to next grapheme cluster, returns new offset
  /// Returns same offset if already at end of text
  int nextGrapheme(int offset) => text.nextGraphemeAt(offset);

  /// Move to previous grapheme cluster, returns new offset
  /// Returns 0 if already at start
  int prevGrapheme(int offset) => text.prevGraphemeAt(offset);

  /// Clamp cursor to valid position in text.
  /// Ensures cursor is at start of a grapheme cluster and not on a newline (in normal mode)
  void clampCursor() {
    // Clamp all selections
    selections = selections.map((sel) => _clampSelection(sel)).toList();
  }

  /// Clamp a single selection's cursor to valid position.
  Selection _clampSelection(Selection sel) {
    final maxPos = math.max(0, text.length - 1);

    // Clamp both anchor and cursor to text bounds
    int anchor = sel.anchor.clamp(0, maxPos);
    int cursor = sel.cursor.clamp(0, maxPos);

    // For visual selections (non-collapsed), the cursor can be at the newline
    // position since selection end is exclusive
    if (!sel.isCollapsed) {
      // Allow cursor up to text.length for selections (exclusive end)
      cursor = sel.cursor.clamp(0, text.length);
      anchor = sel.anchor.clamp(0, text.length);
      return Selection(anchor, cursor);
    }

    // In insert/replace mode, cursor can be on newline (inserting before it)
    if (mode == .insert || mode == .replace) {
      return Selection.collapsed(cursor);
    }

    // In normal mode, cursor can now be on newline (for newline visualization)
    // No need to move cursor away from newline position

    // For collapsed selections, always return collapsed to prevent
    // anchor/cursor divergence during clamping
    return Selection.collapsed(cursor);
  }

  /// Clamp viewport so cursor is visible
  /// Returns the (possibly clamped) viewportLine for reuse
  int clampViewport(
    TerminalBase term,
    int cursorRenderCol,
    int cursorLine,
    int viewportLine,
  ) {
    // Vertical: ensure cursor line is visible
    var maxViewLine = cursorLine;
    int minViewLine = cursorLine - term.height + 2;
    viewportLine = viewportLine.clamp(minViewLine, maxViewLine);

    // Update viewport to start of that line - O(1) lookup
    viewport = lineOffset(math.max(0, viewportLine));

    // Note: horizontal scrolling is handled at render time based on cursorRenderCol
    return viewportLine;
  }

  /// Center viewport on cursor
  void centerViewport(TerminalBase term) {
    int targetLine = lineNumber(cursor) - (term.height - 2) ~/ 2;
    targetLine = math.max(0, targetLine);
    viewport = lineOffset(targetLine);
  }

  /// Move viewport so cursor line is at top
  void topViewport() {
    int targetLine = lineNumber(cursor);
    viewport = lineOffset(targetLine);
  }

  /// Move viewport so cursor line is at bottom
  void bottomViewport(TerminalBase term) {
    int cursorLine = lineNumber(cursor);
    int visibleLines = term.height - 2; // status bar + command line
    int targetLine = math.max(0, cursorLine - visibleLines + 1);
    viewport = lineOffset(targetLine);
  }

  /// Set editor mode and update cursor style
  void setMode(Editor e, Mode mode) {
    // When entering or staying in normal mode, collapse all selections to prevent
    // lingering non-collapsed state from affecting subsequent motions
    if (mode == Mode.normal) {
      selections = selections.map((s) => s.collapse()).toList();
      endUndoGroup();
    }
    // An insert/replace session is a single undo step.
    if (mode == Mode.insert || mode == Mode.replace) {
      beginUndoGroup();
    }
    if (this.mode == mode) {
      return;
    }
    switch (mode) {
      case .normal:
      case .visual:
      case .visualLine:
        e.terminal.write(Ansi.cursorStyle(.steadyBlock));
      case .insert:
        e.terminal.write(Ansi.cursorStyle(.steadyBar));
      default:
        break;
    }
    this.mode = mode;
  }

  /// Offset of the character covering render column [screenCol] of a line
  /// (any cell of a wide char or tab), or the line end past it.
  int screenColToOffset(int lineNum, int screenCol, int tabWidth) {
    final lineText = lineTextAt(lineNum);
    final lineStart = lineOffset(lineNum);
    if (lineText.isEmpty) return lineStart;

    var renderCol = 0;
    var offsetInLine = 0;

    for (final char in lineText.characters) {
      final width = char.charWidth(tabWidth);
      if (renderCol + width > screenCol) break;
      renderCol += width;
      offsetInLine += char.length;
    }

    return lineStart + offsetInLine;
  }

  /// Expand a selection to cover full lines, with the cursor on the last
  /// character of the cursor's line (or line start for empty lines).
  ///
  /// Direction is preserved relative to the selection's anchor and cursor:
  /// - Forward / collapsed (`cursor >= anchor`): anchor at start of anchor
  ///   line, cursor at last-char of cursor line.
  /// - Backward (`cursor < anchor`): anchor at last-char of anchor line,
  ///   cursor at start of cursor line.
  ///
  /// Used by visual-line mode entry, visual-line motions, and similar
  /// linewise operations.
  Selection expandSelectionToLines(Selection sel) {
    final anchorLine = lineNumber(sel.anchor);
    final cursorLine = lineNumber(sel.cursor);
    if (sel.isCollapsed || sel.cursor >= sel.anchor) {
      // Forward or collapsed
      final anchorPos = lines[anchorLine].start;
      final cursorPos = lastCharOf(cursorLine);
      return Selection(anchorPos, cursorPos);
    } else {
      // Backward
      final anchorPos = lastCharOf(anchorLine);
      final cursorPos = lines[cursorLine].start;
      return Selection(anchorPos, cursorPos);
    }
  }

  /// Position of the last grapheme on [lineNum], or line start for empty
  /// lines. Grapheme-aware (uses [prevGrapheme] from the line's newline
  /// position).
  int lastCharOf(int lineNum) {
    final line = lines[lineNum];
    return line.end > line.start ? prevGrapheme(line.end) : line.start;
  }

  /// The range covering every full line touched by offsets [a] and [b]
  /// (in either order), including the trailing newline of the last line.
  Range lineRangeOf(int a, int b) {
    final first = lineNumber(math.min(a, b));
    final last = lineNumber(math.max(a, b));
    return Range(
      lines[first].start,
      math.min(lines[last].end + 1, text.length),
    );
  }
}
