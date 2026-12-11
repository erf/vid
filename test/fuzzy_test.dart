import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/config.dart';
import 'package:vid/highlighting/highlighter.dart';
import 'package:vid/popup/fuzzy.dart';
import 'package:vid/popup/popup.dart';
import 'package:vid/popup/popup_renderer.dart';

List<String> filter(List<String> labels, String query) => fuzzyFilter([
  for (final l in labels) PopupItem(label: l, value: l),
], query).map((i) => i.label).toList();

void main() {
  group('fuzzyScore', () {
    test('matches subsequence', () {
      expect(fuzzyScore('file_browser', 'fbr'), isNotNull);
    });

    test('rejects out of order or missing chars', () {
      expect(fuzzyScore('file_browser', 'bf'), isNull);
      expect(fuzzyScore('file_browser', 'x'), isNull);
    });

    test('empty pattern matches', () {
      expect(fuzzyScore('abc', ''), 0);
    });

    test('is case-insensitive for lowercase pattern', () {
      expect(fuzzyScore('OpenThemeSelector', 'ots'), isNotNull);
    });

    test('is case-sensitive when pattern has uppercase (smart case)', () {
      expect(fuzzyScore('editor', 'Ed'), isNull);
      expect(fuzzyScore('Editor', 'Ed'), isNotNull);
    });

    test('consecutive beats scattered', () {
      expect(
        fuzzyScore('xabcx', 'abc')!,
        greaterThan(fuzzyScore('xaxbxcx', 'abc')!),
      );
    });

    test('word starts beat mid-word', () {
      expect(
        fuzzyScore('popup_filter_test', 'pft')!,
        greaterThan(fuzzyScore('lsp_feature_plan', 'pft')!),
      );
    });

    test('camelCase humps count as word starts', () {
      expect(
        fuzzyScore('openThemeSelector', 'ots')!,
        greaterThan(fuzzyScore('openthemeselector', 'ots')!),
      );
    });

    test('finds best alignment, not the first one', () {
      // Greedy would take the 'p' in 'lsp'; the best match uses 'popup'.
      expect(
        fuzzyScore('lsp/popup_filter', 'pf')!,
        fuzzyScore('popup_filter', 'pf')!,
      );
    });

    test('long gaps still match', () {
      expect(fuzzyScore('a${'x' * 200}b', 'ab'), isNotNull);
    });
  });

  group('fuzzyFilter', () {
    test('empty filter keeps all items in order', () {
      expect(filter(['b', 'a'], ''), ['b', 'a']);
      expect(filter(['b', 'a'], '  '), ['b', 'a']);
    });

    test('ranks better matches first', () {
      expect(
        filter([
          'docs/LSP_FEATURE_PLAN.md',
          'test/popup_filter_test.dart',
          'lib/other.dart',
        ], 'pft'),
        ['test/popup_filter_test.dart', 'docs/LSP_FEATURE_PLAN.md'],
      );
    });

    test('all space separated terms must match', () {
      expect(filter(['open theme selector', 'open file picker'], 'open sel'), [
        'open theme selector',
      ]);
    });

    test('ties prefer shorter labels', () {
      expect(filter(['lib/mode_bindings.dart', 'lib/bindings.dart'], 'bind'), [
        'lib/bindings.dart',
        'lib/mode_bindings.dart',
      ]);
    });

    test('ties of equal length keep original order', () {
      expect(filter(['a.dart:20', 'a.dart:10'], 'a'), [
        'a.dart:20',
        'a.dart:10',
      ]);
    });

    test('keepOrder ranks ties in item order', () {
      final items = [
        for (final l in ['printError', 'print']) PopupItem(label: l, value: l),
      ];
      expect(fuzzyFilter(items, 'pr', keepOrder: true).map((i) => i.label), [
        'printError',
        'print',
      ]);
    });

    test('keeps items whose score is negative', () {
      expect(filter(['a${'x' * 200}b'], 'ab'), hasLength(1));
    });
  });

  test('PopupState uses fuzzy filter by default', () {
    final items = [
      for (final l in ['buffer_selector', 'file_browser'])
        PopupItem(label: l, value: l),
    ];
    final p = PopupState.create(title: 't', items: items).setFilter('fb');
    expect(p.items.map((i) => i.label), ['file_browser']);
  });

  group('fuzzyPositions', () {
    test('returns offsets of the best alignment', () {
      // Word starts, not the first 'p' in 'lsp'.
      expect(fuzzyPositions('lsp/popup_filter', 'pf'), [4, 10]);
    });

    test('prefers consecutive run', () {
      expect(fuzzyPositions('a_abc', 'abc'), [2, 3, 4]);
    });

    test('combines terms, sorted and without duplicates', () {
      expect(fuzzyPositions('open theme', 'the op'), [0, 1, 5, 6, 7]);
      expect(fuzzyPositions('abc', 'a a'), [0]);
    });

    test('empty when a term does not match', () {
      expect(fuzzyPositions('abc', 'a x'), isEmpty);
    });

    test('empty filter has no positions', () {
      expect(fuzzyPositions('abc', ''), isEmpty);
    });
  });

  group('match highlighting', () {
    const on = '\x1b[4m';
    const off = '\x1b[22;24m\x1b[39m';

    String draw(PopupState<String> popup) {
      final r = PopupRenderer(
        terminal: TestTerminal(width: 80, height: 24),
        highlighter: Highlighter(),
      );
      final buffer = StringBuffer();
      r.draw(buffer, popup, Config());
      return buffer.toString();
    }

    PopupState<String> popup(List<String> labels) => PopupState.create(
      title: 't',
      items: [for (final l in labels) PopupItem(label: l, value: l)],
    );

    test('wraps matched characters', () {
      final out = draw(popup(['file_browser']).setFilter('fbr'));
      expect(out, contains('${on}f${off}ile_${on}br${off}owser'));
    });

    test('no highlight without filter', () {
      final out = draw(popup(['file_browser']));
      expect(out, isNot(contains(on)));
    });

    test('no highlight with custom filter', () {
      final p = PopupState<String>(
        title: 't',
        allItems: [const PopupItem(label: 'abc', value: 'abc')],
        items: [const PopupItem(label: 'abc', value: 'abc')],
        customFilter: (items, _) => items,
      ).setFilter('a');
      expect(draw(p), isNot(contains(on)));
    });

    test('highlights whole grapheme, not half an emoji', () {
      final out = draw(popup(['x😀y']).setFilter('😀'));
      expect(out, contains('x$on😀${off}y'));
    });
  });
}
