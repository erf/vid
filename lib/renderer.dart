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
    String? lspName,
    List<SemanticToken>? semanticTokens,
    GutterSigns? gutterSigns,
  }) {
    file.clampCursor();

    final cursorLine = file.lineNumber(file.cursor);

    // Calculate cursor render position (column width on screen)
    final lineTextToCursor = file.text.substring(
      file.lines[cursorLine].start,
      file.cursor,
    );
    final cursorRenderCol = lineTextToCursor.renderLength(config.tabWidth);

    file.clampViewport(terminal, cursorLine);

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

    if (message != null) messageRenderer.draw(buffer, message);
    if (file.mode case .command || .search || .searchBackward) {
      statusBar.drawLineEdit(buffer, file);
    } else {
      statusBar.draw(
        buffer,
        file,
        config,
        cursorLine,
        bufferIndex,
        bufferCount,
        diagnosticCount,
        lspName,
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
    final numLines = terminal.height - 1;

    _RenderResult? layout({int skipRows = 0}) => _layoutLines(
      file: file,
      config: config,
      viewportCol: viewportCol,
      cursorLine: cursorLine,
      cursorRenderCol: cursorRenderCol,
      numLines: numLines,
      skipRows: skipRows,
    );

    // Try layout from current viewport
    var result = layout();

    // In wrap mode, if cursor not found, scroll viewport down until visible
    if (result == null && config.wrapMode != .none) {
      var viewportLine = file.lineNumber(file.viewport);
      while (result == null && viewportLine < cursorLine) {
        viewportLine++;
        file.viewport = file.lineOffset(viewportLine);
        result = layout();
      }

      // The cursor line alone is taller than the screen: skip its first rows
      // so the cursor's row is the last one.
      if (result == null) {
        final rowsToCursor = _wrapChunks(
          file.lineTextAt(cursorLine).tabsToSpaces(config.tabWidth),
          config,
        ).takeWhile((c) => c.col <= cursorRenderCol).length;
        result = layout(skipRows: max(0, rowsToCursor - numLines));
      }
    }

    return result ??
        _RenderResult(cursorScreenRow: 1, cursorWrapCol: 0, rows: const []);
  }

  /// Calculate layout for visible lines, producing one [_RowPlan] per screen
  /// row, leaving out the first [skipRows] wrap rows of the first line.
  /// Returns null if the cursor is not on screen (wrap mode retry).
  _RenderResult? _layoutLines({
    required FileBuffer file,
    required Config config,
    required int viewportCol,
    required int cursorLine,
    required int cursorRenderCol,
    required int numLines,
    int skipRows = 0,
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
          config: config,
          lineNum: lineNum,
          numLines: numLines,
          isCursorLine: isCursorLine,
          cursorRenderCol: cursorRenderCol,
          skipRows: rows.isEmpty ? skipRows : 0,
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

  /// Layout a wrapped line, appending one row plan per screen row until the
  /// screen is full, leaving out its first [skipRows] rows. The layout is the
  /// single source of truth for what [_emitRows] draws.
  ///
  /// The cursor's screen row is null when it is in a row that isn't drawn.
  ({int? cursorScreenRow, int cursorWrapCol}) _layoutLineWrapped({
    required FileBuffer file,
    required Config config,
    required int lineNum,
    required int numLines,
    required bool isCursorLine,
    required int cursorRenderCol,
    required int skipRows,
    required List<_RowPlan> rows,
  }) {
    final line = file.lines[lineNum];
    final original = file.text.substring(line.start, line.end);
    final rendered = original.tabsToSpaces(config.tabWidth);

    int? cursorScreenRow;
    var cursorWrapCol = 0;
    _RowPlan? lastRow;
    var isLineEndShown = true;
    var index = skipRows;
    for (final c in _wrapChunks(rendered, config).skip(skipRows)) {
      if (rows.length >= numLines) {
        isLineEndShown = false;
        break;
      }

      var offsetInLine = 0;
      var raw = '';
      var padLeft = 0;
      if (c.chunk.isNotEmpty) {
        final slice = _renderedToOriginalSlice(
          original,
          c.col,
          c.col + c.width,
          config.tabWidth,
        );
        offsetInLine = slice.offsetInLine;
        raw = slice.slice;
        padLeft = slice.padLeft;
      }

      lastRow = _RowPlan(
        lineNum: lineNum,
        lineStart: line.start,
        lineLength: line.end - line.start,
        offsetInLine: offsetInLine,
        chunk: c.chunk,
        raw: raw,
        padLeft: padLeft,
        wrapCol: c.col,
        isFirstWrap: index++ == 0,
      );
      rows.add(lastRow);

      if (isCursorLine &&
          cursorRenderCol >= c.col &&
          cursorRenderCol < c.col + c.width) {
        cursorScreenRow = rows.length;
        cursorWrapCol = c.col;
      }
    }

    // The newline symbol is drawn after the last row of the line, if it is on
    // screen. A cursor at the end of the line is on that row too.
    if (isLineEndShown && lastRow != null) {
      lastRow.drawNewline = true;
      if (isCursorLine && cursorScreenRow == null) {
        cursorScreenRow = rows.length;
        cursorWrapCol = lastRow.wrapCol;
      }
    }

    return (cursorScreenRow: cursorScreenRow, cursorWrapCol: cursorWrapCol);
  }

  /// The rows a line wraps into, lazily: each row's text (tab-expanded), the
  /// render column it starts at and its width. The last row leaves room for
  /// the newline symbol. An empty line has one empty row.
  Iterable<({String chunk, int col, int width})> _wrapChunks(
    String rendered,
    Config config,
  ) sync* {
    final tabWidth = config.tabWidth;
    final breakat = config.wrapMode == .word ? config.breakat : null;
    final newlineWidth = config.newlineSymbol.renderLength(tabWidth);
    final totalWidth = rendered.renderLength(tabWidth);
    var col = 0;
    do {
      final isLastChunk = totalWidth - col <= contentWidth;
      final budget = isLastChunk ? contentWidth - newlineWidth : contentWidth;
      final (chunk, :end, :width) = _nextWrapChunk(
        rendered,
        col,
        budget,
        totalWidth,
        tabWidth,
        breakat,
      );
      yield (chunk: chunk, col: col, width: width);
      // No room for even one char (a zero-width one first): stop, not hang
      if (end == col) break;
      col = end;
    } while (col < totalWidth);
  }

  /// Compute the next wrap chunk starting at render column [wrapCol].
  ///
  /// Returns the chunk string and its rendered width. The chunk never exceeds
  /// [budget] columns and never splits a grapheme cluster. If a wide char
  /// cannot fit the budget it is emitted anyway (overflowing by one column)
  /// to make progress; only a zero-width cluster with no budget left gives
  /// width 0 before [totalWidth].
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
    // A cursor's range covers the grapheme at the cursor.
    (int, int) cursorRange(Selection s) =>
        (s.cursor, file.nextGrapheme(s.cursor));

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
      final ranges = file.selections
          .where((s) => !s.isCollapsed)
          .map((s) => (s.start, file.nextGrapheme(s.end)))
          .toList();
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
    // Apply the theme cursor color via OSC 12, or reset it to the terminal
    // default (OSC 112) when switching to a theme without one
    final color = highlighter.theme.cursorColor;
    if (color != _lastCursorColor) {
      buffer.write(color ?? Ansi.resetCursorColor());
      _lastCursorColor = color;
    }

    buffer.write(Ansi.cursor(x: screenCol, y: cursorScreenRow));
  }
}
