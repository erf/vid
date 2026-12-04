import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/config.dart';
import 'package:vid/editor.dart';

void main() {
  Editor editorWith(Config config, String text, {int width = 10}) {
    final e = Editor(
      terminal: TestTerminal(width: width, height: 6),
      redraw: false,
      config: config,
    );
    e.file.text = text;
    e.draw();
    return e;
  }

  /// Left click at 1-based terminal [col], [row] (SGR mouse report).
  void click(Editor e, int col, int row) => e.input('\x1b[<0;$col;${row}M');

  const noGutter = Config(showLineNumbers: false, showDiagnosticSigns: false);

  test('click past the end of a word-wrapped row stays on that row', () {
    final e = editorWith(
      noGutter.copyWith(wrapMode: WrapMode.word),
      'hello world\n',
      width: 8,
    );
    // Row 1 is 'hello ' (6 columns), row 2 is 'world'.
    click(e, 8, 1);
    expect(e.file.cursor, 5); // the space at the end of row 1
  });

  test('click on the second cell of a wide char selects it', () {
    final e = editorWith(noGutter, 'a中b\n');
    click(e, 3, 1); // 中 covers columns 2-3
    expect(e.file.cursor, 1);
  });

  test('click inside a tab selects the tab', () {
    final e = editorWith(noGutter.copyWith(tabWidth: 4), '\tx\n');
    click(e, 3, 1);
    expect(e.file.cursor, 0);
  });
}
