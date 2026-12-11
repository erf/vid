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
      // 40 wide terminal: popup 60% of width, minus border and padding.
      final out = draw(r, popup(['日本語' * 20]));
      // The selected row's text runs up to the padding before the border.
      final row = RegExp('(日[^\x1b ]*)').firstMatch(out)!.group(1)!;
      expect(row, contains('..'));
      final contentWidth = r.popupRight - r.popupLeft - 4;
      expect(row.renderLength(), contentWidth);
    });

    test('control characters in labels and details are drawn as spaces', () {
      final p = PopupState<String>.create(
        title: 't',
        items: [const PopupItem(label: 'a\tb', detail: 'x\ny', value: '')],
      );
      final out = draw(renderer(), p);
      expect(out, contains('a b'));
      expect(out, contains('x y'));
      expect(out, isNot(contains('x\ny')));
    });

    test('details are drawn at the right end of the row', () {
      final r = renderer();
      final p = PopupState<String>.create(
        title: 't',
        items: [const PopupItem(label: 'msg', detail: 'file.dart', value: '')],
      );
      final out = draw(r, p);
      final contentWidth = r.popupRight - r.popupLeft - 4;
      final gap = ' ' * (contentWidth - 'msg'.length - 'file.dart'.length);
      expect(out, contains('msg${gap}file.dart'));
    });

    test('long labels are cut first, keeping the detail', () {
      final r = renderer();
      final p = PopupState<String>.create(
        title: 't',
        items: [PopupItem(label: 'x' * 60, detail: 'f.dart', value: '')],
      );
      final out = draw(r, p);
      expect(out, contains('.. f.dart'));
    });

    test('long details get at most a third of the row', () {
      final r = renderer();
      final p = PopupState<String>.create(
        title: 't',
        items: [PopupItem(label: 'x' * 60, detail: 'y' * 60, value: '')],
      );
      final out = draw(r, p);
      final contentWidth = r.popupRight - r.popupLeft - 4;
      final detail = RegExp('y+\\.\\.').firstMatch(out)!.group(0)!;
      expect(detail.length, contentWidth ~/ 3);
    });

    test('popup at cursor is as wide as its widest row on screen', () {
      final r = renderer();
      draw(r, popup(['日本語', 'ab'], atCursor: true));
      // '日本語' is 6 columns, plus one padding column on each side.
      expect(r.popupRight - r.popupLeft, 8);
    });

    test('highlights still line up after control characters', () {
      final out = draw(renderer(), popup(['a\tbc']).setFilter('bc'));
      expect(out, contains('a \x1b[4mbc\x1b[22;24m'));
    });

    PopupState<String> pathPopup(String path) => PopupState.create(
      title: 't',
      items: [
        PopupItem(
          label: path,
          value: path,
          dimLength: path.lastIndexOf('/') + 1,
        ),
      ],
    );

    // End of faint and underline
    const off = '\x1b[22;24m';

    test('the start of the label up to dimLength is faint', () {
      final out = draw(renderer(), pathPopup('lib/a/b.dart'));
      expect(out, contains('\x1b[2mlib/a/${off}b.dart'));
    });

    test('matches in the faint part stay faint', () {
      final out = draw(renderer(), pathPopup('lib/a/b.dart').setFilter('ab'));
      expect(
        out,
        contains(
          '\x1b[2mlib/$off\x1b[2m\x1b[4ma$off'
          '\x1b[2m/$off\x1b[4mb$off.dart',
        ),
      );
    });

    test('a cut label does not underline matches on the detail', () {
      // The match is at an offset that, once the label is cut, is in the
      // detail
      final p = PopupState<String>.create(
        title: 't',
        items: [
          PopupItem(
            label: '${'x' * 14}q${'x' * 45}',
            detail: 'f.dart',
            value: '',
          ),
        ],
      ).setFilter('q');
      final out = draw(renderer(), p);
      expect(out, contains('.. f.dart'));
      expect(out, isNot(contains('\x1b[4m')));
    });

    test('a cut label stays faint only up to its end', () {
      final p = PopupState<String>.create(
        title: 't',
        items: [
          PopupItem(
            label: '${'a/' * 30}b',
            detail: 'f.dart',
            value: '',
            dimLength: 60,
          ),
        ],
      );
      expect(draw(renderer(), p), contains('..$off f.dart'));
    });

    test('filter cursor is placed by screen width', () {
      final r = renderer();
      final p = popup(['日本']).setFilter('日');
      final out = draw(r, p);
      final m = RegExp(r'\x1b\[(\d+);(\d+)H').allMatches(out).last;
      // left + 1 (1-based) + border and padding + '> ' + wide char.
      expect(int.parse(m.group(2)!), r.popupLeft + 1 + 2 + 2 + 2);
    });

    test('long filter scrolls to keep the cursor in the popup', () {
      final r = renderer();
      final out = draw(r, popup(['x']).setFilter('a' * 40));
      final m = RegExp(r'\x1b\[(\d+);(\d+)H').allMatches(out).last;
      // The cursor is in the last content column, before padding and border.
      expect(int.parse(m.group(2)!), r.popupRight - 2);
      final filterRow = RegExp(
        '\x1b\\[${m.group(1)};\\d+H(.*?)\x1b\\[\\d+;\\d+H',
      );
      final text = filterRow
          .firstMatch(out)!
          .group(1)!
          .replaceAll(RegExp(r'\x1b\[[\d;]*m'), '');
      expect(text, startsWith('│'));
      expect(text, endsWith('│'));
      // The content width minus the column for the cursor.
      final contentWidth = r.popupRight - r.popupLeft - 4;
      expect(
        text.substring(1, text.length - 1).trim(),
        'a' * (contentWidth - 1),
      );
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
      expect(draw(renderer(), popup(['a', 'b'])), isNot(contains('┃')));
    });

    test('scroll marker follows the scroll position', () {
      final r = renderer();
      final p = popup([for (var i = 0; i < 50; i++) '$i']);
      final rows = r.visibleRows(p);
      // Screen row of the marker: the row of the last cursor move before it.
      int markerRow(String out) {
        final at = out.indexOf('┃');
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
      expect(
        out.replaceAll(RegExp(r'\x1b\[[\d;]*m'), ''),
        contains('New name: ab'),
      );
      final m = RegExp(r'\x1b\[(\d+);(\d+)H').allMatches(out).last;
      expect(int.parse(m.group(2)!), r.popupLeft + 1 + 2 + 10 + 2);
    });
  });

  group('filter prompt', () {
    test('is drawn in the accent color', () {
      final r = renderer();
      final out = draw(r, popup(['a']).setFilter('ab'));
      final accent = r.highlighter.theme.colorFor(.keyword);
      expect(out, contains('$accent> '));
    });

    test('scrolled out of view is not drawn', () {
      final out = draw(renderer(), popup(['x']).setFilter('a' * 40));
      expect(out, isNot(contains('> ')));
    });
  });

  group('popup border', () {
    /// Drawn rows of [out] by screen row, without colors.
    Map<int, String> rows(String out) {
      final plain = out.replaceAll(RegExp(r'\x1b\[[\d;]*m|\x1b\[\d+ q'), '');
      return {
        for (final m in RegExp(r'\x1b\[(\d+);\d+H([^\x1b]*)').allMatches(plain))
          if (m.group(2)!.isNotEmpty) int.parse(m.group(1)!): m.group(2)!,
      };
    }

    test('frames the title, items, filter row and count', () {
      final r = renderer();
      final p = popup(['a', 'b']).copyWith(title: 'Files').setFilter('x');
      final drawn = rows(draw(r, p.copyWith(allItems: p.allItems)));
      final width = r.popupRight - r.popupLeft;
      final lines = [
        for (final row in drawn.keys.toList()..sort()) drawn[row]!,
      ];
      for (final line in lines) {
        expect(line.renderLength(), width, reason: line);
      }
      expect(lines.first, startsWith('╭─ Files ─'));
      expect(lines.first, endsWith('─ 0/2 ─╮'));
      expect(lines[1], startsWith('│ '));
      expect(lines[lines.length - 3], startsWith('├─'));
      expect(lines[lines.length - 2], startsWith('│ > x'));
      expect(lines.last, startsWith('╰─'));
      expect(drawn.keys.reduce(max), r.popupBottom);
    });

    test('a long title is cut to keep the count', () {
      final r = renderer();
      final p = popup(['a']).copyWith(title: 'x' * 60);
      final top = rows(draw(r, p))[r.popupTop + 1]!;
      expect(top.renderLength(), r.popupRight - r.popupLeft);
      expect(top, contains('.. ─ 1 ─╮'));
    });

    test('popup at the cursor has no border', () {
      final out = draw(renderer(), popup(['a'], atCursor: true));
      expect(out, contains('▌'));
      expect(out, isNot(contains('╭')));
    });
  });
}
