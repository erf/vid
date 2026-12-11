import 'dart:math';

import 'package:termio/termio.dart';

import '../config.dart';
import '../highlighting/highlighter.dart';
import '../string_ext.dart';
import 'popup.dart';

/// Result of a popup hit-test.
sealed class PopupHit {}

/// Click landed outside the popup bounds.
class PopupHitOutside extends PopupHit {}

/// Click landed inside the popup but not on any item (header/filter/empty).
class PopupHitInside extends PopupHit {}

/// Click landed on an item row.
class PopupHitItem extends PopupHit {
  final int itemIndex;
  PopupHitItem(this.itemIndex);
}

/// Renders the popup overlay and answers mouse hit-tests against it.
///
/// Owns its own geometry and row→item map state; updated on each [draw].
class PopupRenderer {
  final TerminalBase terminal;
  final Highlighter highlighter;

  /// Maps popup content row (0-based, relative to first item row) to item
  /// index, or -1 for empty rows. Populated during [draw].
  final List<int> popupRowMap = [];

  /// Popup bounds for mouse click detection.
  var popupLeft = 0;
  var popupTop = 0;
  var popupRight = 0;
  var popupBottom = 0;

  PopupRenderer({required this.terminal, required this.highlighter});

  /// Horizontal margin: ~20% on each side, so the popup takes ~60% width.
  int get _horizontalMargin => (terminal.width * 0.20).round().clamp(6, 40);

  /// Vertical margin: ~12% on top and bottom.
  int get _verticalMargin => (terminal.height * 0.12).round().clamp(3, 12);

  /// Number of item rows [draw] shows for [popup] at the current terminal
  /// size (popup height minus header or borders, and filter row if shown).
  int visibleRows(PopupState popup) {
    if (popup.atCursor) {
      // Fits above or below the cursor row, whichever has more room.
      return ((terminal.height - 2) ~/ 2 - 1).clamp(1, _atCursorMaxRows);
    }
    // Top and bottom border, and the separator and filter row if shown.
    final popupHeight = terminal.height - (_verticalMargin * 2);
    return max(1, popupHeight - (popup.showFilter ? 4 : 2));
  }

  /// Most item rows for a popup drawn at the cursor.
  static const _atCursorMaxRows = 10;

  /// Draw popup menu overlay into [buffer]. [cursorX] and [cursorY] are the
  /// buffer cursor's 1-based screen position, for [PopupState.atCursor].
  ///
  /// A centered popup has a full border with the title and count in its top
  /// edge, a line above the filter row and the scroll marker on its right
  /// edge. A popup at the cursor has an inverse header row and only a faded
  /// left edge, to stay small.
  void draw(
    StringBuffer buffer,
    PopupState popup,
    Config config, {
    int cursorX = 1,
    int cursorY = 1,
  }) {
    popupRowMap.clear();

    final bordered = !popup.atCursor;
    // Columns on each side of the content: the edge or border, and inside a
    // border a space
    final side = bordered ? 2 : 1;
    final items = popup.items;
    final totalItems = popup.allItems.length;
    final countStr = totalItems != items.length
        ? '${items.length}/$totalItems'
        : '${items.length}';
    // Config takes precedence, then popup's own maxWidth
    final maxWidth = config.popupMaxWidth ?? popup.maxWidth;

    final int left, top, popupWidth, maxVisible;
    if (popup.atCursor) {
      // Sized to the items, below the cursor row or else above it.
      maxVisible = min(visibleRows(popup), max(1, items.length));
      final popupHeight = maxVisible + (popup.showFilter ? 2 : 1);
      var widest = _header(popup, countStr).renderLength();
      for (final item in items) {
        widest = max(widest, _rowWidth(item));
      }
      popupWidth = min(
        widest + side * 2,
        min(terminal.width, maxWidth ?? terminal.width),
      );
      final cursorRow = cursorY - 1;
      top = cursorRow + 1 + popupHeight <= terminal.height - 1
          ? cursorRow + 1
          : max(0, cursorRow - popupHeight);
      // Line the item text up with the cursor column.
      left = (cursorX - 1 - side).clamp(0, max(0, terminal.width - popupWidth));
    } else {
      // Calculate popup size with margins
      var width = terminal.width - (_horizontalMargin * 2);
      if (maxWidth != null && width > maxWidth) {
        width = maxWidth;
      }
      popupWidth = width;
      maxVisible = visibleRows(popup);
      // Center the popup
      left = (terminal.width - popupWidth) ~/ 2;
      top = _verticalMargin;
    }
    final contentWidth = max(0, popupWidth - side * 2);
    final innerWidth = popupWidth - 2; // Between the edges
    final pad = ' ' * (side - 1); // Space inside a border

    // Store bounds for mouse detection: the rows drawn, which can be fewer
    // than the popup height
    popupLeft = left;
    popupTop = top;
    popupRight = left + popupWidth;
    popupBottom =
        top +
        1 +
        maxVisible +
        (popup.showFilter ? (bordered ? 2 : 1) : 0) +
        (bordered ? 1 : 0);

    final theme = highlighter.theme;
    final selectionBg = theme.selectionBackground ?? Ansi.bg(Color.brightBlack);
    // Border, or the line marking the edge of a popup at the cursor, faded
    // against the text behind it
    final edgeColor = '${Ansi.dim()}${theme.gutterForeground ?? ''}';
    // Scroll marker and count, stronger than the border
    final markerColor = theme.gutterForeground ?? '';
    void writeMark(String color, String mark) {
      buffer.write('$color$mark');
      theme.resetCode(buffer);
    }

    // Top border with title and count, or header row (contrasting background)
    buffer.write(Ansi.cursor(x: left + 1, y: top + 1));
    if (bordered) {
      _writeTopBorder(
        buffer,
        popup.title,
        countStr,
        innerWidth,
        edgeColor,
        markerColor,
      );
    } else {
      buffer.write(Ansi.inverse(true));
      buffer.write(' ');
      buffer.write(_header(popup, countStr).fitWidth(contentWidth));
      buffer.write(' ');
      buffer.write(Ansi.inverse(false));
    }

    // Draw items (fixed height, fill empty rows)
    final scrollOffset = popup.scrollOffset;
    final leftEdge = bordered ? _vertical : _edge;
    final rightEdge = bordered ? _vertical : ' ';
    final scrollMarker = bordered ? _borderScrollMarker : _scrollMarker;

    // Row of the scroll marker on the right edge, or -1 when all items fit
    final scrollRange = items.length - maxVisible;
    final markerRow = scrollRange > 0
        ? (min(scrollOffset, scrollRange) * (maxVisible - 1) / scrollRange)
              .round()
        : -1;

    for (var i = 0; i < maxVisible; i++) {
      final itemIndex = scrollOffset + i;
      final row = top + 2 + i; // +2 for header row

      buffer.write(Ansi.cursor(x: left + 1, y: row));
      writeMark(edgeColor, leftEdge);

      if (itemIndex < items.length) {
        final item = items[itemIndex];
        final isSelected = itemIndex == popup.selectedIndex;

        // Highlight selected item with theme selection background, across
        // the whole inside of the border
        if (isSelected) {
          buffer.write(selectionBg);
        }

        // Fit content to the width by screen columns
        final content = _rowText(item, contentWidth);
        buffer.write(pad);
        _writeHighlighted(
          buffer,
          content,
          popup.matchPositions(item),
          dimEnd: item.dimLength,
        );
        buffer.write(pad);

        if (isSelected) {
          theme.resetCode(buffer);
        }

        // Map row to item index for mouse clicks
        popupRowMap.add(itemIndex);
      } else {
        // Empty row
        buffer.write(' ' * innerWidth);
        popupRowMap.add(-1);
      }

      if (i == markerRow) {
        writeMark(markerColor, scrollMarker);
      } else if (bordered) {
        writeMark(edgeColor, rightEdge);
      } else {
        buffer.write(rightEdge);
      }
    }

    // Line between the items and the filter row
    var nextRow = top + 2 + maxVisible;
    if (bordered && popup.showFilter) {
      buffer.write(Ansi.cursor(x: left + 1, y: nextRow++));
      writeMark(edgeColor, '├${'─' * innerWidth}┤');
    }

    // Draw the filter input line if shown, scrolled so the cursor stays in
    // the content columns, and put the cursor there
    int? filterX;
    final filterY = nextRow;
    if (popup.showFilter) {
      nextRow++;
      final beforeCursor = popup.filterText.substring(0, popup.filterCursor);
      final cursorCol =
          popup.filterPrompt.renderLength() +
          _printable(beforeCursor).renderLength();
      final scroll = max(0, cursorCol - (contentWidth - 1));
      // The prompt part still in view, in the accent color, then the text
      final prompt = popup.filterPrompt.visibleLine(scroll, contentWidth);
      final promptWidth = prompt.renderLength();
      final text = _printable(popup.filterText).visibleLine(
        max(0, scroll - popup.filterPrompt.renderLength()),
        contentWidth - promptWidth,
      );
      buffer.write(Ansi.cursor(x: left + 1, y: filterY));
      writeMark(edgeColor, leftEdge);
      buffer.write(pad);
      if (prompt.isNotEmpty) {
        writeMark(theme.colorFor(.keyword), prompt);
      }
      buffer.write(text.fitWidth(contentWidth - promptWidth));
      buffer.write(pad);
      if (bordered) {
        writeMark(edgeColor, rightEdge);
      } else {
        buffer.write(rightEdge);
      }
      filterX = left + 1 + side + cursorCol - scroll;
    }

    if (bordered) {
      buffer.write(Ansi.cursor(x: left + 1, y: nextRow));
      writeMark(edgeColor, '╰${'─' * innerWidth}╯');
    }

    // Cursor last, so drawing the bottom border doesn't move it
    if (filterX != null) {
      buffer.write(Ansi.cursorStyle(.steadyBar));
      buffer.write(Ansi.cursor(x: filterX, y: filterY));
    }
  }

  /// Header row of a popup at the cursor: title and item count.
  static String _header(PopupState popup, String countStr) =>
      '${popup.title} ($countStr)';

  /// Write the top border, `╭─ title ───── count ─╮`, [innerWidth] columns
  /// between the corners. The title is cut to fit, and the title and count
  /// are left out when there is no room for them.
  void _writeTopBorder(
    StringBuffer buffer,
    String title,
    String count,
    int innerWidth,
    String edgeColor,
    String countColor,
  ) {
    final theme = highlighter.theme;
    // '─ ' before the title, ' ', at least one '─' and ' ' between title
    // and count, and ' ─' after the count
    final titleRoom = innerWidth - count.renderLength() - 7;
    if (titleRoom < 1) {
      buffer.write('$edgeColor╭${'─' * innerWidth}╮');
      theme.resetCode(buffer);
      return;
    }
    final shownTitle = _printable(title).cutWidth(titleRoom);
    final fill = titleRoom - shownTitle.renderLength() + 1;
    buffer.write('$edgeColor╭─ ');
    theme.resetCode(buffer);
    buffer.write('${Ansi.bold()}$shownTitle');
    theme.resetCode(buffer);
    buffer.write('$edgeColor ${'─' * fill} ');
    theme.resetCode(buffer);
    buffer.write('$countColor$count');
    theme.resetCode(buffer);
    buffer.write('$edgeColor ─╮');
    theme.resetCode(buffer);
  }

  /// Screen columns [item] needs: label, and a space and the detail.
  static int _rowWidth(PopupItem item) {
    final detail = item.detail;
    final labelWidth = _printable(item.label).renderLength();
    if (detail == null) return labelWidth;
    return labelWidth + 1 + _printable(detail).renderLength();
  }

  /// Item label and detail fitted to [width] columns, the detail at the
  /// right end. When both don't fit, the label is cut first, but the detail
  /// gets at most a third of [width]. The label stays at the start, so match
  /// offsets still line up.
  static String _rowText(PopupItem item, int width) {
    final label = _printable(item.label);
    final detail = item.detail;
    if (detail == null) return label.fitWidth(width);
    final shownDetail = _printable(detail);
    final labelWidth = label.renderLength();
    final detailWidth = min(
      shownDetail.renderLength(),
      max(width - labelWidth - 1, width ~/ 3),
    );
    if (detailWidth <= 0) return label.fitWidth(width);
    final labelRoom = width - detailWidth - 1;
    return '${label.fitWidth(labelRoom)} ${shownDetail.fitWidth(detailWidth)}';
  }

  /// [text] with control characters (newlines, tabs, ...) as spaces, so they
  /// can't break the layout. Keeps offsets, for match highlighting.
  static String _printable(String text) => text.replaceAll(_controlChars, ' ');

  static final _controlChars = RegExp(r'[\x00-\x1f\x7f]');

  /// Write [text] with the grapheme clusters containing [positions] (sorted
  /// offsets) underlined, and grapheme clusters starting before [dimEnd]
  /// muted: in the theme's muted color, or faint without one. Leaves the
  /// background as set.
  void _writeHighlighted(
    StringBuffer buffer,
    String text,
    List<int> positions, {
    int dimEnd = 0,
  }) {
    if (positions.isEmpty && dimEnd <= 0) {
      buffer.write(text);
      return;
    }
    final theme = highlighter.theme;
    final dimOn = theme.mutedForeground ?? _dimOn;
    // Back to plain text: not underlined or faint, in the text color
    final styleOff = '$_styleOff${theme.foreground ?? _defaultForeground}';
    var p = 0;
    var style = ''; // Style of the last grapheme cluster: '' for plain
    for (var i = 0; i < text.length;) {
      final next = text.nextGraphemeAt(i);
      while (p < positions.length && positions[p] < i) {
        p++;
      }
      final match = p < positions.length && positions[p] < next;
      final dim = i < dimEnd;
      final newStyle = '${dim ? dimOn : ''}${match ? _matchOn : ''}';
      if (newStyle != style) {
        if (style.isNotEmpty) buffer.write(styleOff);
        buffer.write(newStyle);
        style = newStyle;
      }
      buffer.write(text.substring(i, next));
      i = next;
    }
    if (style.isNotEmpty) buffer.write(styleOff);
  }

  /// Left edge of the item and filter rows of a popup at the cursor.
  static const _edge = '▌';

  /// Scroll position marker of a popup at the cursor, in the right padding
  /// column of the item rows.
  static const _scrollMarker = '▐';

  /// Side of the border.
  static const _vertical = '│';

  /// Scroll position marker on the right side of the border.
  static const _borderScrollMarker = '┃';

  static const _matchOn = '\x1b[4m';
  static const _styleOff = '\x1b[22;24m';
  static const _dimOn = '\x1b[2m';
  static const _defaultForeground = '\x1b[39m';

  /// Hit-test a mouse click at 1-based terminal coordinates [x], [y].
  ///
  /// Must be called after [draw] so popup bounds reflect the latest layout.
  PopupHit hitTest(int x, int y) {
    // Check if click is within popup bounds (1-based coordinates)
    if (x < popupLeft + 1 ||
        x > popupRight ||
        y < popupTop + 1 ||
        y > popupBottom) {
      return PopupHitOutside();
    }

    // Calculate which row was clicked (0-based, relative to popup content)
    final contentRowStart = popupTop + 2; // After title bar
    final clickedRow = y - contentRowStart;

    if (clickedRow >= 0 && clickedRow < popupRowMap.length) {
      final itemIndex = popupRowMap[clickedRow];
      if (itemIndex >= 0) {
        return PopupHitItem(itemIndex);
      }
    }
    return PopupHitInside();
  }
}
