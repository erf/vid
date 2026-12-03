import 'package:characters/characters.dart';
import 'package:termio/termio.dart';

import 'grapheme/unicode.dart';
import 'regex.dart';

extension StringExt on String {
  /// A [RegExp] that matches this string literally, with all regex
  /// metacharacters escaped. Use for user-provided search strings.
  RegExp get literal => RegExp(RegExp.escape(this));

  /// Index of the [close] bracket matching an [open] bracket just before
  /// [from], scanning forward with nesting; -1 if unmatched.
  int matchForward(int from, String open, String close) {
    var depth = 1;
    for (var pos = from; pos < length; pos++) {
      final c = this[pos];
      if (c == open) {
        depth++;
      } else if (c == close && --depth == 0) {
        return pos;
      }
    }
    return -1;
  }

  /// Index of the [open] bracket matching a [close] bracket just after
  /// [from], scanning backward with nesting; -1 if unmatched.
  int matchBackward(int from, String open, String close) {
    var depth = 1;
    for (var pos = from; pos >= 0; pos--) {
      final c = this[pos];
      if (c == close) {
        depth++;
      } else if (c == open && --depth == 0) {
        return pos;
      }
    }
    return -1;
  }

  /// Offset of the grapheme cluster after the one starting at [offset].
  int nextGraphemeAt(int offset) {
    if (offset >= length) return offset;
    final range = CharacterRange.at(this, offset);
    if (!range.moveNext()) return offset;
    return offset + range.current.length;
  }

  /// Offset of the grapheme cluster before [offset] (0 at start).
  int prevGraphemeAt(int offset) {
    if (offset <= 0) return 0;
    final range = CharacterRange.at(this, offset);
    if (!range.moveBack()) return 0;
    return range.stringBeforeLength;
  }

  /// Whether this typed input is a control key or escape sequence (arrows,
  /// F-keys, Ctrl-K, ...) rather than text. Tab and newline count as text.
  bool get isControlKey =>
      codeUnits.any((c) => (c < 0x20 && c != 0x09 && c != 0x0a) || c == 0x7f);

  /// End of the word under or after [offset], skipping blanks and newlines,
  /// or [length] if there is none.
  int nextWordEndAt(int offset) {
    for (final m in Regex.word.allMatches(this, offset)) {
      if (m.end > offset && m[0] != '\n') return m.end;
    }
    return length;
  }

  /// Start of the word before [offset], as Ctrl-W deletes it: blanks before
  /// [offset], then a run of word characters or a run of other non-blank
  /// characters. Doesn't go before [limit].
  int prevWordStartAt(int offset, [int limit = 0]) {
    var start = offset;
    bool? word;
    while (start > limit) {
      final prev = prevGraphemeAt(start);
      final g = substring(prev, start);
      if (g.trim().isEmpty) {
        if (word != null) break;
      } else {
        final isWord = Regex.wordChar.hasMatch(
          String.fromCharCode(g.runes.first),
        );
        word ??= isWord;
        if (isWord != word) break;
      }
      start = prev;
    }
    return start;
  }

  /// Offset of the last grapheme of a non-empty match ending at [end], or
  /// [start] for an empty match.
  int lastGraphemeIn(int start, int end) =>
      end > start ? prevGraphemeAt(end) : start;

  /// replace all tabs with spaces
  String tabsToSpaces(int tabWidth) => replaceAll(Keys.tab, ' ' * tabWidth);

  /// Try to determine the rendered width of a single character/grapheme
  int charWidth([int tabWidth = 1]) =>
      Unicode.charWidth(this, tabWidth: tabWidth);

  /// Get the rendered width of this string (sum of all grapheme widths).
  /// For simple ASCII, this equals string length.
  /// For unicode with wide chars (CJK, emoji), this accounts for double-width.
  /// Use [tabWidth] if string may contain tabs (default 1).
  int renderLength([int tabWidth = 1]) {
    // Fast path: for simple ASCII (no tabs, no unicode), render width == length
    if (Unicode.isPrintableAscii(this)) return length;
    return characters.fold(0, (prev, curr) => prev + curr.charWidth(tabWidth));
  }

  /// Marks text that was cut short: plain ASCII, so it is the same width in
  /// every terminal (unlike '…', which some show as two columns).
  static const ellipsis = '..';

  /// This string cut or padded with spaces to exactly [width] columns, by
  /// rendered width. Cut text ends with [ellipsis]. Keeps whole grapheme
  /// clusters, and the kept text is a prefix, so offsets into it stay valid.
  String fitWidth(int width) {
    if (width <= 0) return '';
    final w = renderLength();
    if (w <= width) return this + ' ' * (width - w);
    if (width <= ellipsis.length) return visibleLine(0, width).fitWidth(width);
    final cut = visibleLine(0, width - ellipsis.length);
    return '$cut$ellipsis'.fitWidth(width);
  }

  /// This string cut to at most [width] columns, ending with [ellipsis] if
  /// it was cut. Not padded.
  String cutWidth(int width) =>
      renderLength() <= width ? this : fitWidth(width).trimRight();

  /// Get the visible portion of this string for the given viewport.
  /// [scrollOffset] is the number of columns to skip (horizontal scroll).
  /// [viewportWidth] is the maximum columns to display.
  /// Assumes tabs are already converted to spaces.
  ///
  /// If a wide char straddles the left edge (starts before [scrollOffset]
  /// and extends past it), it is replaced by a single space. If a wide char
  /// straddles the right edge, it is dropped entirely (asymmetric with the
  /// left edge, which pads).
  ///
  /// Single-pass implementation: one ASCII scan, one grapheme segmentation,
  /// one substring allocation.
  String visibleLine(int scrollOffset, int viewportWidth) {
    // Fast path: for simple ASCII, render width == string length
    if (Unicode.isPrintableAscii(this)) {
      if (scrollOffset >= length) return '';
      final end = scrollOffset + viewportWidth;
      return end >= length
          ? substring(scrollOffset)
          : substring(scrollOffset, end);
    }

    var col = 0;
    var skipCount = 0;
    var needSpace = false;

    // Phase 1: find start boundary
    if (scrollOffset > 0) {
      for (final char in characters) {
        final w = char.charWidth();
        if (col + w > scrollOffset) {
          // This char crosses the scroll boundary.
          // Split if char starts before offset.
          needSpace = (col < scrollOffset);
          break;
        }
        col += w;
        skipCount++;
      }
    }

    final rest = characters.skip(skipCount + (needSpace ? 1 : 0));

    // Phase 2: take chars within the width budget.
    // The padding space (if any) consumes 1 column of the budget.
    var total = needSpace ? 1 : 0;
    final taken = rest.takeWhile((char) {
      total += char.charWidth();
      return total <= viewportWidth;
    });

    return needSpace ? ' ${taken.string}' : taken.string;
  }
}
