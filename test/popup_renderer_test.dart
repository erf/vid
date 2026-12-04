import 'dart:math';

import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/config.dart';
import 'package:vid/highlighting/highlighter.dart';
import 'package:vid/popup/popup.dart';
import 'package:vid/popup/popup_renderer.dart';
import 'package:vid/string_ext.dart';

PopupRenderer renderer() => PopupRenderer(
  terminal: TestTerminal(width: 40, height: 20),
  highlighter: Highlighter(),
);

PopupState<String> popup(List<String> labels, {bool atCursor = false}) =>
    PopupState.create(
      title: 't',
      items: [for (final l in labels) PopupItem(label: l, value: l)],
      atCursor: atCursor,
    );

String draw(PopupRenderer r, PopupState<String> p) {
  final buffer = StringBuffer();
  r.draw(buffer, p, Config(), cursorX: 5, cursorY: 2);
  return buffer.toString();
}

void main() {
  group('fitWidth', () {
    test('pads short text', () {
      expect('ab'.fitWidth(4), 'ab  ');
    });

    test('cuts long text with an ellipsis', () {
      expect('abcdef'.fitWidth(4), 'ab..');
    });

    test('counts wide characters as two columns', () {
      expect('日本'.fitWidth(5), '日本 ');
      expect('日本語x'.fitWidth(6), '日本..');
    });

    test('pads when a wide character does not fit before the ellipsis', () {
      final fitted = '日本語'.fitWidth(5);
      expect(fitted, '日.. ');
      expect(fitted.renderLength(), 5);
    });

    test('keeps emoji whole', () {
      final fitted = 'a😀bc'.fitWidth(4);
      expect(fitted, 'a.. ');
      expect('a😀b'.fitWidth(4), 'a😀b');
    });

    test('widths too narrow for the ellipsis just cut', () {
      expect('abc'.fitWidth(0), '');
      expect('abc'.fitWidth(1), 'a');
      expect('abc'.fitWidth(2), 'ab');
      expect('日本'.fitWidth(1), ' ');
    });

    test('cutWidth cuts without padding', () {
      expect('abc'.cutWidth(5), 'abc');
      expect('abcdef'.cutWidth(5), 'abc..');
      expect('日本語'.cutWidth(5), '日..');
    });
  });

  group('popup rows', () {
    test('wide labels are cut by screen width', () {
      final r = renderer();
      // 40 wide terminal: popup 76% of width, minus padding.
      final out = draw(r, popup(['日本語' * 20]));
      // The selected row's text runs up to the escape that resets its colors.
      final row = RegExp('(日[^\x1b]*)').firstMatch(out)!.group(1)!;
      expect(row, contains('..'));
      final contentWidth = r.popupRight - r.popupLeft - 2;
      expect(row.renderLength(), contentWidth);
    });

    test('control characters in labels and details are drawn as spaces', () {
      final p = PopupState<String>.create(
        title: 't',
        items: [const PopupItem(label: 'a\tb', detail: 'x\ny', value: '')],
      );
      final out = draw(renderer(), p);
      expect(out, contains('a b x y'));
      expect(out, isNot(contains('x\ny')));
    });

    test('popup at cursor is as wide as its widest row on screen', () {
      final r = renderer();
      draw(r, popup(['日本語', 'ab'], atCursor: true));
      // '日本語' is 6 columns, plus one padding column on each side.
      expect(r.popupRight - r.popupLeft, 8);
    });

    test('highlights still line up after control characters', () {
      final out = draw(renderer(), popup(['a\tbc']).setFilter('bc'));
      expect(out, contains('a \x1b[1;4mbc\x1b[22;24m'));
    });

    test('filter cursor is placed by screen width', () {
      final r = renderer();
      final p = popup(['日本']).setFilter('日');
      final out = draw(r, p);
      final m = RegExp(r'\x1b\[(\d+);(\d+)H').allMatches(out).last;
      // left + 1 (1-based) + 1 padding + '> ' + wide char.
      expect(int.parse(m.group(2)!), r.popupLeft + 1 + 1 + 2 + 2);
    });

    test('long filter scrolls to keep the cursor in the popup', () {
      final r = renderer();
      final out = draw(r, popup(['x']).setFilter('a' * 40));
      final m = RegExp(r'\x1b\[(\d+);(\d+)H').allMatches(out).last;
      // The cursor is in the last content column, before the right padding.
      expect(int.parse(m.group(2)!), r.popupRight - 1);
      final filterRow = RegExp('\x1b\\[${m.group(1)};\\d+H(.*?)\x1b\\[\\d+ q');
      final text = filterRow
          .firstMatch(out)!
          .group(1)!
          .replaceAll(RegExp(r'\x1b\[[\d;]*m'), '');
      expect(text, startsWith('▌'));
      expect(text.substring(1).trim(), 'a' * 25);
    });

    test('a click below the last drawn row is outside', () {
      final r = renderer();
      final out = draw(r, popup(['x']));
      final rows = RegExp(r'\x1b\[(\d+);\d+H')
          .allMatches(out)
          .map((m) => int.parse(m.group(1)!));
      final x = r.popupLeft + 1;
      expect(r.hitTest(x, rows.reduce(max)), isA<PopupHitInside>());
      expect(r.hitTest(x, rows.reduce(max) + 1), isA<PopupHitOutside>());
    });

    test('no scroll marker when all items fit', () {
      expect(draw(renderer(), popup(['a', 'b'])), isNot(contains('▐')));
    });

    test('scroll marker follows the scroll position', () {
      final r = renderer();
      final p = popup([for (var i = 0; i < 50; i++) '$i']);
      final rows = r.visibleRows(p);
      // Screen row of the marker: the row of the last cursor move before it.
      int markerRow(String out) {
        final at = out.indexOf('▐');
        final moves = RegExp(r'\x1b\[(\d+);\d+H')
            .allMatches(out.substring(0, at));
        return int.parse(moves.last.group(1)!);
      }

      expect(markerRow(draw(r, p)), r.popupTop + 2);
      final end = p.copyWith(scrollOffset: 50 - rows);
      expect(markerRow(draw(r, end)), r.popupTop + 1 + rows);
    });

    test('filter prompt is drawn and cursor placed after it', () {
      final r = renderer();
      final p = popup(['a']).copyWith(filterPrompt: 'New name: ');
      final out = draw(r, p.setFilter('ab'));
      expect(out, contains('New name: ab'));
      final m = RegExp(r'\x1b\[(\d+);(\d+)H').allMatches(out).last;
      expect(int.parse(m.group(2)!), r.popupLeft + 1 + 1 + 10 + 2);
    });
  });
}
