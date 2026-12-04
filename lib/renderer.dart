import 'dart:math';

import 'package:characters/characters.dart';
import 'package:termio/termio.dart';

import 'config.dart';
import 'file_buffer/file_buffer.dart';
import 'gutter.dart';
import 'highlighting/highlighter.dart';
import 'lsp/lsp_protocol.dart';
import 'message.dart';
import 'message_renderer.dart';
import 'popup/popup.dart';
import 'popup/popup_renderer.dart';
import 'selection.dart';
import 'status_bar.dart';
import 'string_ext.dart';

/// Map a render-column window `[startCol, endCol)` over the tab-expanded form
/// of [original] back to the raw text.
///
/// Returns the offset where the raw text starts, the raw substring whose
/// tab-expansion fills the window, and [padLeft]: the number of columns
/// before it, to draw as spaces. Tabs count as [tabWidth] columns; wide
/// chars (CJK, emoji) count as their terminal width; never splits a grapheme
/// cluster. A cluster straddling the left edge is left out of the slice and
/// its visible columns become [padLeft] (visibleLine draws a split wide char
/// as one space, a split tab as its remaining spaces). One straddling the
/// right edge is left out too (visibleLine drops it), so offset ranges line
/// up with what is actually drawn.
({int offsetInLine, String slice, int padLeft}) _renderedToOriginalSlice(
  String original,
  int startCol,
  int endCol,
  int tabWidth,
) {
  var col = 0;
  var offsetInLine = 0;

  // Skip the clusters that end at or before startCol, and one straddling it.
  for (final char in original.characters) {
    if (col >= startCol) break;
    col += char == '\t' ? tabWidth : char.charWidth(tabWidth);
    offsetInLine += char.length;
  }
  final padLeft = max(0, col - startCol);

  // Collect clusters that fit before endCol, starting at offsetInLine.
  final buf = StringBuffer();
  for (final char in original.substring(offsetInLine).characters) {
    final w = char == '\t' ? tabWidth : char.charWidth(tabWidth);
    if (col + w > endCol) break;
    buf.write(char);
    col += w;
  }

  return (offsetInLine: offsetInLine, slice: buf.toString(), padLeft: padLeft);
}

/// A single planned screen row, produced by the layout pass and drawn
/// verbatim by the emit pass. Layout is the single source of truth for
/// chunking (wrap offsets, newline-symbol width reservation), so what is
/// drawn always matches what [Renderer.screenRowMap] reports.
class _RowPlan {
  /// The logical line number (0-based), -1 for past-end-of-file '~' rows.
  final int lineNum;

  /// Offset of the start of the logical line.
  final int lineStart;

  /// Length of the logical line (excluding the newline).
  final int lineLength;

  /// Offset within the line where this row's content starts.
  final int offsetInLine;

  /// Display text for this row (tab-expanded); empty for '~' rows and
  /// empty lines. In no-wrap mode this is the horizontally scrolled window.
  final String chunk;

  /// Raw (tab-containing) text corresponding to [chunk], used for styling
  /// so tokens/selections resolve by offset.
  final String raw;

  /// Columns of a cluster split by the left edge, drawn as spaces before
  /// [raw] when styling ([chunk] already starts with them).
  final int padLeft;

  /// Render column offset of this row within the line (wrap offset, or
  /// viewportCol in no-wrap mode).
  final int wrapCol;

  /// Whether this is the first row of a (possibly wrapped) line.
  final bool isFirstWrap;

  /// Whether to draw the newline symbol after this row.
  bool drawNewline;

  _RowPlan({
    required this.lineNum,
    required this.lineStart,
    this.lineLength = 0,
    this.offsetInLine = 0,
    this.chunk = '',
    this.raw = '',
    this.padLeft = 0,
    this.wrapCol = 0,
    this.isFirstWrap = true,
    this.drawNewline = false,
  });
}

/// Result of the layout pass for all visible lines
class _RenderResult {
  final int cursorScreenRow;
  final int cursorWrapCol;
  final List<_RowPlan> rows;

  _RenderResult({
    required this.cursorScreenRow,
    required this.cursorWrapCol,
    required this.rows,
  });
}

/// Info about what logical position a screen row maps to
class ScreenRowInfo {
  /// The logical line number (0-based)
  final int lineNum;

  /// The render column offset within the line (for wrapped lines)
  final int wrapCol;

  /// The offset of the start of this line
  final int lineStart;

  const ScreenRowInfo({
    required this.lineNum,
    required this.wrapCol,
    required this.lineStart,
  });
}

class Renderer {
  final buffer = StringBuffer();

  final TerminalBase terminal;
  final Highlighter highlighter;

  /// Maps screen row (0-based) to logical line info. Populated during draw().
  /// Used for mouse click -> cursor position mapping.
  final List<ScreenRowInfo> screenRowMap = [];

  /// Renders the popup overlay; owns its own bounds + row map state.
  late final popupRenderer = PopupRenderer(
    terminal: terminal,
    highlighter: highlighter,
  );

  /// Renders the bottom status bar and command/search input line.
  late final statusBar = StatusBar(
    terminal: terminal,
    highlighter: highlighter,
  );

  /// Renders transient messages above the status bar.
  late final messageRenderer = MessageRenderer(
    terminal: terminal,
    highlighter: highlighter,
  );

  /// Renders gutter (line numbers + signs) and end-of-line newline symbol.
  late final gutterRenderer = GutterRenderer(highlighter: highlighter);

  /// Current gutter width in characters (0 if gutter is disabled).
  /// Updated each draw() call based on total line count.
  int get gutterWidth => gutterRenderer.width;

  Renderer({required this.terminal, required this.highlighter});

  void draw({
    required FileBuffer file,
    required Config config,
    Message? message,
    int bufferIndex = 0,
    int bufferCount = 1,
    PopupState? popup,
    int diagnosticCount = 0,
    List<SemanticToken>? semanticTokens,
    GutterSigns? gutterSigns,
  }) {
    file.clampCursor();

    // Compute cursorLine and viewportLine from offsets
    int cursorLine = file.lineNumber(file.cursor);
    int viewportLine = file.lineNumber(file.viewport);

    // Calculate cursor render position (column width on screen)
    String lineTextToCursor = file.text.substring(
      file.lines[cursorLine].start,
      file.cursor,
    );
    int cursorRenderCol = lineTextToCursor.renderLength(config.tabWidth);

    viewportLine = file.clampViewport(
      terminal,
      cursorRenderCol,
      cursorLine,
      viewportLine,
    );

    // Calculate gutter width early (needed for horizontal scroll calculation)
    // Always reserve sign column space when showDiagnosticSigns is enabled
    // to prevent view shifting when diagnostics appear
    gutterRenderer.calculateWidth(
      file.totalLines,
      config.showLineNumbers,
      config.showDiagnosticSigns,
    );

    // Horizontal scrolling (disabled when word wrap is on)
    if (config.wrapMode != .none) {
      file.viewportCol = 0;
    } else {
      // Start from the left edge on a new line, then scroll to the cursor
      if (file.lastCursorLine != cursorLine) {
        file.viewportCol = 0;
        file.lastCursorLine = cursorLine;
      }
      // Adjust viewportCol to keep cursor visible with scrollMargin, at most
      // half the width so the two margins don't overlap
      final margin = min(config.scrollMargin, (contentWidth - 1) ~/ 2);
      // Scroll right when cursor approaches right edge
      if (cursorRenderCol >= file.viewportCol + contentWidth - margin) {
        file.viewportCol = cursorRenderCol - contentWidth + margin + 1;
      }
      // Scroll left when cursor approaches left edge
      else if (cursorRenderCol < file.viewportCol + margin) {
        file.viewportCol = max(0, cursorRenderCol - margin);
      }
      // Otherwise viewportCol stays where it is
    }
    final viewportCol = file.viewportCol;

    // Pass 1: Calculate layout and find cursor position
    // This may adjust viewport if cursor is not visible (wrap mode)
    final layout = _calculateLayout(
      file: file,
      config: config,
      viewportCol: viewportCol,
      cursorLine: cursorLine,
      cursorRenderCol: cursorRenderCol,
    );

    // Tokenize visible range for syntax highlighting
    if (config.syntaxHighlighting) {
      final start = file.viewport;
      final endLine = file.lineNumber(file.viewport) + terminal.height;
      final end = endLine < file.lines.length
          ? file.lines[endLine].end
          : file.text.length;
      highlighter.tokenizeRange(
        file.text,
        start,
        end,
        file.absolutePath,
        lines: file.lines,
        semanticTokens: semanticTokens,
      );
    }

    // Pass 2: Render using the calculated layout
    buffer.clear();

    // Begin a synchronized update and hide the cursor while drawing, so the
    // terminal never shows a half-drawn frame or the cursor jumping around.
    // Rows are overwritten in place (erased per line) instead of clearing the
    // whole screen first, so even terminals without synchronized output don't
    // flash a blank frame.
    buffer.write(Ansi.synchronizedOutput(true));
    buffer.write(Ansi.cursorVisible(false));
    final theme = highlighter.theme;
    theme.resetCode(buffer);
    buffer.write(Ansi.cursorHome());
    if (layout.rows.length < terminal.height - 1) {
      buffer.write(Ansi.eraseBelow());
    }

    final (selectionRanges, secondaryCursorRanges) = _computeSelectionRanges(
      file,
    );
    _emitRows(
      layout.rows,
      file: file,
      config: config,
      cursorLine: cursorLine,
      selectionRanges: selectionRanges,
      secondaryCursorRanges: secondaryCursorRanges,
      gutterSigns: gutterSigns,
    );

    // Erase the bottom line before drawing the status bar / line edit.
    buffer.write(Ansi.cursor(x: 1, y: terminal.height));
    theme.resetCode(buffer);
    buffer.write(Ansi.eraseLine());

    if (file.mode case .command || .search || .searchBackward) {
      if (message != null) messageRenderer.draw(buffer, message);
      statusBar.drawLineEdit(buffer, file);
    } else {
      if (message != null) messageRenderer.draw(buffer, message);
      statusBar.draw(
        buffer,
        file,
        config,
        cursorLine,
        bufferIndex,
        bufferCount,
        diagnosticCount,
      );
      final cursorCol = _cursorScreenCol(
        config,
        cursorRenderCol,
        viewportCol,
        layout.cursorWrapCol,
      );
      if (file.mode == .popup && popup != null) {
        popupRenderer.draw(
          buffer,
          popup,
          config,
          cursorX: cursorCol,
          cursorY: layout.cursorScreenRow,
        );
      }
      // A popup without a filter line leaves the cursor in the buffer.
      if (file.mode != .popup || popup == null || !popup.showFilter) {
        _drawCursor(cursorCol, layout.cursorScreenRow);
      }
    }
    buffer.write(Ansi.cursorVisible(true));
    buffer.write(Ansi.synchronizedOutput(false));
    terminal.write(buffer);
  }

  /// Last cursor color sent via OSC 12, to avoid resending it every frame.
  String? _lastCursorColor;

  /// Get the available content width (terminal width minus gutter).
  int get contentWidth => terminal.width - gutterWidth;

  /// Pass 1: Calculate screen layout without rendering.
  /// Builds screenRowMap and finds cursor position.
  /// Adjusts file.viewport if cursor would be off-screen in wrap mode.
  _RenderResult _calculateLayout({
    required FileBuffer file,
    required Config config,
    required int viewportCol,
    required int cursorLine,
    required int cursorRenderCol,
  }) {
    int numLines = terminal.height - 1;

    // Try layout from current viewport
    var result = _layoutLines(
      file: file,
      config: config,
      viewportCol: viewportCol,
      cursorLine: cursorLine,
      cursorRenderCol: cursorRenderCol,
      numLines: numLines,
    );

    // In wrap mode, if cursor not found, scroll viewport down until visible
    if (result == null && config.wrapMode != .none) {
      int viewportLine = file.lineNumber(file.viewport);
      while (result == null && viewportLine < cursorLine) {
        viewportLine++;
        file.viewport = file.lineOffset(viewportLine);
        result = _layoutLines(
          file: file,
          config: config,
          viewportCol: viewportCol,
          cursorLine: cursorLine,
          cursorRenderCol: cursorRenderCol,
          numLines: numLines,
        );
      }
    }

    return result ??
        _RenderResult(cursorScreenRow: 1, cursorWrapCol: 0, rows: const []);
  }

  /// Calculate layout for visible lines, producing one [_RowPlan] per screen
  /// row. Returns null if the cursor is not on screen (wrap mode retry).
  _RenderResult? _layoutLines({
    required FileBuffer file,
    required Config config,
    required int viewportCol,
    required int cursorLine,
    required int cursorRenderCol,
    required int numLines,
  }) {
    final rows = <_RowPlan>[];
    int? cursorScreenRow;
    var cursorWrapCol = 0;
    int lineNum = file.lineNumber(file.viewport);

    screenRowMap.clear();

    while (rows.length < numLines) {
      // Past end of file: '~' row
      if (lineNum >= file.lines.length) {
        rows.add(_RowPlan(lineNum: -1, lineStart: file.text.length));
        continue;
      }

      final isCursorLine = lineNum == cursorLine;

      final result = switch (config.wrapMode) {
        .none => _layoutLineNoWrap(
          file: file,
          lineNum: lineNum,
          viewportCol: viewportCol,
          screenRow: rows.length,
          isCursorLine: isCursorLine,
          tabWidth: config.tabWidth,
          newlineSymbol: config.newlineSymbol,
          rows: rows,
        ),
        _ => _layoutLineWrapped(
          file: file,
          lineNum: lineNum,
          screenRow: rows.length,
          numLines: numLines,
          isCursorLine: isCursorLine,
          cursorRenderCol: cursorRenderCol,
          tabWidth: config.tabWidth,
          breakat: config.wrapMode == .word ? config.breakat : null,
          newlineSymbol: config.newlineSymbol,
          rows: rows,
        ),
      };

      if (result.cursorScreenRow != null) {
        cursorScreenRow = result.cursorScreenRow;
        cursorWrapCol = result.cursorWrapCol;
      }

      lineNum++;
    }

    // Populate screenRowMap from the plans (single source of truth).
    for (final row in rows) {
      screenRowMap.add(
        ScreenRowInfo(
          lineNum: row.lineNum,
          wrapCol: row.wrapCol,
          lineStart: row.lineStart,
        ),
      );
    }

    if (cursorScreenRow == null) return null;
    return _RenderResult(
      cursorScreenRow: cursorScreenRow,
      cursorWrapCol: cursorWrapCol,
      rows: rows,
    );
  }

  /// Layout a line without wrapping, appending one row plan.
  ({int? cursorScreenRow, int cursorWrapCol}) _layoutLineNoWrap({
    required FileBuffer file,
    required int lineNum,
    required int viewportCol,
    required int screenRow,
    required bool isCursorLine,
    required int tabWidth,
    required String newlineSymbol,
    required List<_RowPlan> rows,
  }) {
    final line = file.lines[lineNum];
    final original = file.text.substring(line.start, line.end);
    final rendered = original.tabsToSpaces(tabWidth);
    final lineStart = line.start;
    final lineLength = line.end - line.start;

    var chunk = '';
    var raw = '';
    var offsetInLine = 0;
    var padLeft = 0;
    if (rendered.isNotEmpty) {
      chunk = rendered.visibleLine(viewportCol, contentWidth);
      final endCol = viewportCol + chunk.renderLength(tabWidth);
      final slice = _renderedToOriginalSlice(
        original,
        viewportCol,
        endCol,
        tabWidth,
      );
      offsetInLine = slice.offsetInLine;
      raw = slice.slice;
      padLeft = slice.padLeft;
    }

    // Draw the newline symbol only where the line ends: not on lines that end
    // left of the window, and only if the whole symbol fits.
    final lineRenderLength = rendered.renderLength(tabWidth);
    final drawNewline =
        lineRenderLength >= viewportCol &&
        lineRenderLength + newlineSymbol.renderLength(tabWidth) <=
            viewportCol + contentWidth;

    rows.add(
      _RowPlan(
        lineNum: lineNum,
        lineStart: lineStart,
        lineLength: lineLength,
        offsetInLine: offsetInLine,
        chunk: chunk,
        raw: raw,
        padLeft: padLeft,
        wrapCol: viewportCol,
        isFirstWrap: true,
        drawNewline: drawNewline,
      ),
    );

    return (
      cursorScreenRow: isCursorLine ? screenRow + 1 : null,
      cursorWrapCol: 0,
    );
  }

  /// Layout a wrapped line, appending one row plan per screen row. When
  /// [breakat] is null, uses character wrap; otherwise attempts to break at
  /// characters in [breakat] (word wrap). All wrap positions are tracked in
  /// render columns (see [_nextWrapChunk]); the layout is the single source
  /// of truth for what [_emitRows] draws.
  ({int? cursorScreenRow, int cursorWrapCol}) _layoutLineWrapped({
    required FileBuffer file,
    required int lineNum,
    required int screenRow,
    required int numLines,
    required bool isCursorLine,
    required int cursorRenderCol,
    required int tabWidth,
    required String? breakat,
    required String newlineSymbol,
    required List<_RowPlan> rows,
  }) {
    final line = file.lines[lineNum];
    final original = file.text.substring(line.start, line.end);
    final rendered = original.tabsToSpaces(tabWidth);
    final lineStart = line.start;
    final lineLength = line.end - line.start;

    int? cursorScreenRow;
    var cursorWrapCol = 0;
    var wrapCol = 0;
    var firstWrap = true;
    var lastScreenRow = screenRow;
    var lastWrapCol = 0;
    final totalWidth = rendered.renderLength(tabWidth);
    final newlineWidth = newlineSymbol.renderLength(tabWidth);

    _RowPlan? lastRow;
    while (wrapCol < totalWidth || firstWrap) {
      if (screenRow >= numLines) break;

      final isLastChunk = totalWidth - wrapCol <= contentWidth;
      final budget = isLastChunk ? contentWidth - newlineWidth : contentWidth;

      final chunkInfo = _nextWrapChunk(
        rendered,
        wrapCol,
        budget,
        totalWidth,
        tabWidth,
        breakat,
      );
      final chunk = chunkInfo.$1;
      final chunkEnd = chunkInfo.end;
      final chunkWidth = chunkInfo.width;

      var offsetInLine = 0;
      var raw = '';
      var padLeft = 0;
      if (chunk.isNotEmpty) {
        final slice = _renderedToOriginalSlice(
          original,
          wrapCol,
          wrapCol + chunkWidth,
          tabWidth,
        );
        offsetInLine = slice.offsetInLine;
        raw = slice.slice;
        padLeft = slice.padLeft;
      }

      final row = _RowPlan(
        lineNum: lineNum,
        lineStart: lineStart,
        lineLength: lineLength,
        offsetInLine: offsetInLine,
        chunk: chunk,
        raw: raw,
        padLeft: padLeft,
        wrapCol: wrapCol,
        isFirstWrap: firstWrap,
      );
      rows.add(row);
      lastRow = row;

      if (isCursorLine) {
        if (cursorRenderCol >= wrapCol && cursorRenderCol < chunkEnd) {
          cursorScreenRow = screenRow + 1;
          cursorWrapCol = wrapCol;
        }
        lastScreenRow = screenRow + 1;
        lastWrapCol = wrapCol;
      }

      wrapCol = chunkEnd;
      screenRow++;
      firstWrap = false;

      if (rendered.isEmpty) break;
    }

    // Newline symbol is drawn after the last wrap row of this line.
    lastRow?.drawNewline = true;

    if (isCursorLine && cursorScreenRow == null) {
      cursorScreenRow = lastScreenRow;
      cursorWrapCol = lastWrapCol;
    }

    return (cursorScreenRow: cursorScreenRow, cursorWrapCol: cursorWrapCol);
  }

  /// Compute the next wrap chunk starting at render column [wrapCol].
  ///
  /// Returns the chunk string and its rendered width. The chunk never exceeds
  /// [budget] columns and never splits a grapheme cluster. The returned width
  /// is always > 0 when [wrapCol] < [totalWidth]: if a wide char cannot fit
  /// the budget it is emitted anyway (overflowing by one column) to guarantee
  /// forward progress.
  ///
  /// Word wrap ([breakat] non-null): break after the last breakat char in the
  /// chunk, but only when the pre-break portion is more than half of [budget];
  /// otherwise the full chunk is used.
  (String chunk, {int end, int width}) _nextWrapChunk(
    String rendered,
    int wrapCol,
    int budget,
    int totalWidth,
    int tabWidth,
    String? breakat,
  ) {
    String chunk = rendered.visibleLine(wrapCol, budget);
    int width = chunk.renderLength(tabWidth);
    if (width == 0 && wrapCol < totalWidth) {
      // Wide char wider than the budget: emit it alone (overflows the budget
      // by at most one column) to guarantee forward progress.
      chunk = rendered
          .visibleLine(wrapCol, totalWidth - wrapCol)
          .characters
          .first;
      width = chunk.renderLength(tabWidth);
    }

    if (breakat != null && wrapCol + width < totalWidth) {
      var breakIndex = -1;
      for (int i = chunk.length - 1; i > 0; i--) {
        if (breakat.contains(chunk[i])) {
          breakIndex = i;
          break;
        }
      }
      if (breakIndex != -1) {
        final preBreak = chunk.substring(0, breakIndex + 1);
        final preBreakWidth = preBreak.renderLength(tabWidth);
        if (preBreakWidth > budget ~/ 2) {
          chunk = preBreak;
          width = preBreakWidth;
        }
      }
    }

    return (chunk, end: wrapCol + width, width: width);
  }

  /// Compute selection and secondary-cursor offset ranges for rendering.
  /// In visual line mode, selections are expanded to full lines.
  (List<(int, int)>, List<(int, int)>) _computeSelectionRanges(
    FileBuffer file,
  ) {
    // Extend a cursor-based range end to include the grapheme at [pos].
    (int, int) cursorRange(Selection s) {
      var end = s.cursor < file.text.length
          ? file.nextGrapheme(s.cursor)
          : s.cursor;
      // Ensure we always have a visible highlight (at least 1 code unit)
      if (end == s.cursor && s.cursor < file.text.length) {
        end = s.cursor + 1;
      }
      return (s.cursor, end);
    }

    if (file.mode == .visualLine) {
      final ranges = file.selections.map((s) {
        final r = file.lineRangeOf(s.start, s.end);
        return (r.start, r.end);
      }).toList();
      final secondary = file.selections.length > 1
          ? file.selections.skip(1).map(cursorRange).toList()
          : <(int, int)>[];
      return (ranges, secondary);
    }

    if (file.hasVisualSelection) {
      // Visual mode selections are cursor-based: end is the cursor position
      // (last char). Extend by 1 to include the cursor character.
      final ranges = file.selections.where((s) => !s.isCollapsed).map((s) {
        final end = s.end < file.text.length ? file.nextGrapheme(s.end) : s.end;
        return (s.start, end);
      }).toList();
      final secondary = file.selections.length > 1
          ? file.selections.skip(1).map(cursorRange).toList()
          : <(int, int)>[];
      return (ranges, secondary);
    }

    if (file.hasMultipleCursors) {
      // Show secondary cursors as single-character highlights. The primary
      // cursor is the terminal cursor, but on a tab it is also highlighted so
      // it spans the full tab width like secondary cursors do.
      final primary = file.selections.first.cursor;
      final onTab =
          primary < file.text.length && file.text[primary] == Keys.tab;
      return (
        [
          if (onTab) (primary, primary + 1),
          ...file.selections.skip(1).map(cursorRange),
        ],
        const <(int, int)>[],
      );
    }

    return (const <(int, int)>[], const <(int, int)>[]);
  }

  /// Pass 2: emit the planned rows to the buffer. This is a dumb emitter —
  /// all chunking decisions were made by the layout pass.
  void _emitRows(
    List<_RowPlan> rows, {
    required FileBuffer file,
    required Config config,
    required int cursorLine,
    required List<(int, int)> selectionRanges,
    required List<(int, int)> secondaryCursorRanges,
    GutterSigns? gutterSigns,
  }) {
    final showSigns = config.showDiagnosticSigns;
    final showLineNumbers = config.showLineNumbers;
    final totalLines = file.totalLines;
    final needsStyling =
        config.syntaxHighlighting ||
        selectionRanges.isNotEmpty ||
        secondaryCursorRanges.isNotEmpty;

    for (var i = 0; i < rows.length; i++) {
      if (i > 0) buffer.write(Keys.newline);
      final row = rows[i];

      // Erase the row with the theme background before drawing it (replaces
      // a full clear screen, which can flash).
      highlighter.theme.resetCode(buffer);
      buffer.write(Ansi.eraseLine());

      final GutterSign? sign = row.lineNum >= 0 && gutterSigns != null
          ? gutterSigns[row.lineNum]
          : null;
      gutterRenderer.render(
        buffer,
        row.lineNum,
        cursorLine,
        totalLines,
        isFirstWrap: row.isFirstWrap,
        sign: sign,
        showSigns: showSigns,
        showLineNumbers: showLineNumbers,
      );

      if (row.lineNum < 0) {
        buffer.write('~');
        continue;
      }

      if (row.chunk.isNotEmpty) {
        if (needsStyling) {
          buffer.write(' ' * row.padLeft);
          highlighter.style(
            buffer,
            row.raw,
            row.lineStart + row.offsetInLine,
            tabWidth: config.tabWidth,
            selectionRanges: selectionRanges,
            secondaryCursorRanges: secondaryCursorRanges,
          );
        } else {
          buffer.write(row.chunk);
        }
      }

      if (row.drawNewline) {
        gutterRenderer.renderNewlineSymbol(
          buffer,
          newlineSymbol: config.newlineSymbol,
          lineStart: row.lineStart,
          originalLength: row.lineLength,
          selectionRanges: selectionRanges,
          secondaryCursorRanges: secondaryCursorRanges,
        );
      }
    }
  }

  /// Screen column (1-based) of the cursor.
  int _cursorScreenCol(
    Config config,
    int cursorRenderCol,
    int viewportCol,
    int cursorWrapCol,
  ) {
    int screenCol;

    if (config.wrapMode == .none) {
      // No wrap - adjust for horizontal scroll
      screenCol = cursorRenderCol - viewportCol + 1;
    } else {
      // Wrap mode - adjust for wrap column offset
      screenCol = cursorRenderCol - cursorWrapCol + 1;
    }

    // Offset by gutter width
    return screenCol + gutterWidth;
  }

  void _drawCursor(int screenCol, int cursorScreenRow) {
    // Apply theme cursor color via OSC 12 if set
    final theme = highlighter.theme;
    if (theme.cursorColor != null && theme.cursorColor != _lastCursorColor) {
      buffer.write(theme.cursorColor);
      _lastCursorColor = theme.cursorColor;
    }

    buffer.write(Ansi.cursor(x: screenCol, y: cursorScreenRow));
  }
}
