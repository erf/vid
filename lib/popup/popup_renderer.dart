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

  /// Horizontal margin: ~12% on each side, so the popup takes ~76% width.
  int get _horizontalMargin => (terminal.width * 0.12).round().clamp(6, 24);

  /// Vertical margin: ~12% on top and bottom.
  int get _verticalMargin => (terminal.height * 0.12).round().clamp(3, 12);

  /// Number of item rows [draw] shows for [popup] at the current terminal
  /// size (popup height minus header, and filter row if shown).
  int visibleRows(PopupState popup) {
    if (popup.atCursor) {
      // Fits above or below the cursor row, whichever has more room.
      return ((terminal.height - 2) ~/ 2 - 1).clamp(1, _atCursorMaxRows);
    }
    final popupHeight = terminal.height - (_verticalMargin * 2);
    return max(1, popupHeight - (popup.showFilter ? 3 : 2));
  }

  /// Most item rows for a popup drawn at the cursor.
  static const _atCursorMaxRows = 10;

  /// Draw popup menu overlay into [buffer]. [cursorX] and [cursorY] are the
  /// buffer cursor's 1-based screen position, for [PopupState.atCursor].
  void draw(
    StringBuffer buffer,
    PopupState popup,
    Config config, {
    int cursorX = 1,
    int cursorY = 1,
  }) {
    popupRowMap.clear();

    const innerPadding = 1; // Space inside popup on left and right
    final items = popup.items;
    final totalItems = popup.allItems.length;
    final countStr = totalItems != items.length
        ? '${items.length}/$totalItems'
        : '${items.length}';
    var header = '${popup.title} ($countStr)';
    // Config takes precedence, then popup's own maxWidth
    final maxWidth = config.popupMaxWidth ?? popup.maxWidth;

    final int left, top, popupWidth, popupHeight, maxVisible;
    if (popup.atCursor) {
      // Sized to the items, below the cursor row or else above it.
      maxVisible = min(visibleRows(popup), max(1, items.length));
      popupHeight = maxVisible + (popup.showFilter ? 2 : 1);
      var widest = header.renderLength();
      for (final item in items) {
        widest = max(widest, _rowText(item).renderLength());
      }
      popupWidth = min(
        widest + innerPadding * 2,
        min(terminal.width, maxWidth ?? terminal.width),
      );
      final cursorRow = cursorY - 1;
      top = cursorRow + 1 + popupHeight <= terminal.height - 1
          ? cursorRow + 1
          : max(0, cursorRow - popupHeight);
      // Line the item text up with the cursor column.
      left = (cursorX - 1 - innerPadding).clamp(
        0,
        max(0, terminal.width - popupWidth),
      );
    } else {
      final verticalMargin = _verticalMargin;
      // Calculate popup size with margins
      var width = terminal.width - (_horizontalMargin * 2);
      if (maxWidth != null && width > maxWidth) {
        width = maxWidth;
      }
      popupWidth = width;
      popupHeight = terminal.height - (verticalMargin * 2);
      maxVisible = visibleRows(popup);
      // Center the popup
      left = (terminal.width - popupWidth) ~/ 2;
      top = verticalMargin;
    }
    final contentWidth = popupWidth - (innerPadding * 2);

    // Store bounds for mouse detection: the rows drawn (header, items and
    // filter line), which can be fewer than popupHeight
    popupLeft = left;
    popupTop = top;
    popupRight = left + popupWidth;
    popupBottom = top + 1 + maxVisible + (popup.showFilter ? 1 : 0);

    // Draw header with title and count (contrasting background)
    buffer.write(Ansi.cursor(x: left + 1, y: top + 1));
    buffer.write(Ansi.inverse(true));
    buffer.write(' ' * innerPadding);
    buffer.write(header.fitWidth(contentWidth));
    buffer.write(' ' * innerPadding);
    buffer.write(Ansi.inverse(false));

    // Draw items (fixed height, fill empty rows)
    final scrollOffset = popup.scrollOffset;
    final theme = highlighter.theme;
    final selectionBg = theme.selectionBackground ?? Ansi.bg(Color.brightBlack);
    // Line in the left padding column marking the popup's edge against the
    // text behind it
    final edgeColor = '${Ansi.dim()}${theme.gutterForeground ?? ''}';
    // Scroll marker, stronger than the edge
    final markerColor = theme.gutterForeground ?? '';
    void writeMark(String color, String mark) {
      buffer.write('$color$mark');
      theme.resetCode(buffer);
    }

    // Row of the scroll marker in the right padding column, or -1 when all
    // items fit
    final scrollRange = items.length - maxVisible;
    final markerRow = scrollRange > 0
        ? (min(scrollOffset, scrollRange) * (maxVisible - 1) / scrollRange)
              .round()
        : -1;

    for (var i = 0; i < maxVisible; i++) {
      final itemIndex = scrollOffset + i;
      final row = top + 2 + i; // +2 for header row

      buffer.write(Ansi.cursor(x: left + 1, y: row));
      writeMark(edgeColor, _edge); // Left padding

      if (itemIndex < items.length) {
        final item = items[itemIndex];
        final isSelected = itemIndex == popup.selectedIndex;

        // Highlight selected item with theme selection background
        if (isSelected) {
          buffer.write(selectionBg);
        }

        // Fit content to the width by screen columns
        final content = _rowText(item).fitWidth(contentWidth);
        _writeHighlighted(buffer, content, popup.matchPositions(item));

        if (isSelected) {
          theme.resetCode(buffer);
        }

        // Map row to item index for mouse clicks
        popupRowMap.add(itemIndex);
      } else {
        // Empty row
        buffer.write(' ' * contentWidth);
        popupRowMap.add(-1);
      }

      // Right padding, with the scroll marker
      if (i == markerRow) {
        writeMark(markerColor, _scrollMarker);
      } else {
        buffer.write(' ' * innerPadding);
      }
    }

    // Draw the filter input line if shown, scrolled so the cursor stays in
    // the content columns, and put the cursor there
    if (popup.showFilter) {
      final filterY = top + 2 + maxVisible;
      final beforeCursor = popup.filterText.substring(0, popup.filterCursor);
      final cursorCol =
          popup.filterPrompt.renderLength() +
          _printable(beforeCursor).renderLength();
      final scroll = max(0, cursorCol - (contentWidth - 1));
      final filterContent =
          '${popup.filterPrompt}${_printable(popup.filterText)}';
      buffer.write(Ansi.cursor(x: left + 1, y: filterY));
      writeMark(edgeColor, _edge);
      buffer.write(
        filterContent.visibleLine(scroll, contentWidth).fitWidth(contentWidth),
      );
      buffer.write(' ' * innerPadding);

      final filterX = left + 1 + innerPadding + cursorCol - scroll;
      buffer.write(Ansi.cursorStyle(.steadyBar));
      buffer.write(Ansi.cursor(x: filterX, y: filterY));
    }
  }

  /// Item label and detail as drawn in a row.
  static String _rowText(PopupItem item) {
    final detail = item.detail;
    return _printable(detail != null ? '${item.label} $detail' : item.label);
  }

  /// [text] with control characters (newlines, tabs, ...) as spaces, so they
  /// can't break the layout. Keeps offsets, for match highlighting.
  static String _printable(String text) => text.replaceAll(_controlChars, ' ');

  static final _controlChars = RegExp(r'[\x00-\x1f\x7f]');

  /// Write [text] with the grapheme clusters containing [positions] (sorted
  /// offsets) in bold and underline, leaving colors and background as set.
  void _writeHighlighted(
    StringBuffer buffer,
    String text,
    List<int> positions,
  ) {
    if (positions.isEmpty) {
      buffer.write(text);
      return;
    }
    var p = 0;
    var on = false;
    for (var i = 0; i < text.length;) {
      final next = text.nextGraphemeAt(i);
      while (p < positions.length && positions[p] < i) {
        p++;
      }
      final match = p < positions.length && positions[p] < next;
      if (match != on) {
        buffer.write(match ? _matchOn : _matchOff);
        on = match;
      }
      buffer.write(text.substring(i, next));
      i = next;
    }
    if (on) buffer.write(_matchOff);
  }

  /// Left edge of the item and filter rows, in the left padding column.
  static const _edge = '▌';

  /// Scroll position marker, in the right padding column of the item rows.
  static const _scrollMarker = '▐';

  static const _matchOn = '\x1b[1;4m';
  static const _matchOff = '\x1b[22;24m';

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
