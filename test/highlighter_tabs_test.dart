import 'package:test/test.dart';
import 'package:vid/highlighting/highlighter.dart';

void main() {
  final h = Highlighter(themeType: .rosePine);
  final theme = h.theme;

  test('secondary cursor after tab highlights the right character', () {
    final buf = StringBuffer();
    h.style(buf, '\tfoo\n', 0, tabWidth: 4, secondaryCursorRanges: [(1, 2)]);
    expect(
      buf.toString(),
      startsWith('    ${theme.secondaryCursorBackground}f'),
    );
  });

  test('secondary cursor on tab highlights whole expanded tab', () {
    final buf = StringBuffer();
    h.style(buf, 'a\tb\n', 0, tabWidth: 4, secondaryCursorRanges: [(1, 2)]);
    expect(
      buf.toString(),
      startsWith('a${theme.secondaryCursorBackground}    '),
    );
  });

  test('selection after tab highlights the right characters', () {
    final buf = StringBuffer();
    h.style(buf, '\tfoo bar\n', 0, tabWidth: 4, selectionRanges: [(1, 4)]);
    expect(buf.toString(), startsWith('    ${theme.selectionBackground}foo'));
  });
}
