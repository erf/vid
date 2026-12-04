import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/config.dart';
import 'package:vid/editor.dart';

/// No gutter, so contentWidth == terminal width. Syntax highlighting is on so
/// rows go through the styled path (highlighter.style on the raw text).
const _noWrap = Config(
  wrapMode: WrapMode.none,
  tabWidth: 4,
  scrollMargin: 0,
  showLineNumbers: false,
  showDiagnosticSigns: false,
);

final _escape = RegExp(r'\x1b(\[[0-9;?]*[A-Za-z]|\][^\x07]*\x07)');

void main() {
  Editor editorWith(Config config, String text, {required int width}) {
    final e = Editor(
      terminal: TestTerminal(width: width, height: 10),
      redraw: false,
      config: config,
    );
    e.file.text = text;
    return e;
  }

  /// Draw and return content screen rows with escapes stripped.
  List<String> drawRows(Editor e) {
    e.draw();
    final out = (e.terminal as TestTerminal).takeOutput();
    return out.replaceAll(_escape, '').split('\n');
  }

  /// Draw the cursor line scrolled right to [viewportCol], with the cursor
  /// at [cursor].
  List<String> drawScrolled(Editor e, int viewportCol, int cursor) {
    final f = e.file;
    f.lastCursorLine = f.lineNumber(cursor);
    f.viewportCol = viewportCol;
    f.cursor = cursor;
    return drawRows(e);
  }

  group('horizontal scroll', () {
    test('wide char split by the left edge is drawn as one space', () {
      final e = editorWith(_noWrap, 'a中bcdefghij\n', width: 6);
      // 中 covers cols 1-2; scrolled to col 2, cursor on 'c' (col 4).
      final rows = drawScrolled(e, 2, 4);
      expect(rows[0], ' bcdef');
    });

    test('tab split by the left edge is drawn as its remaining columns', () {
      final e = editorWith(_noWrap, '\tabcdefgh\n', width: 6);
      // Tab covers cols 0-3; scrolled to col 2, cursor on 'b' (col 5).
      final rows = drawScrolled(e, 2, 2);
      expect(rows[0], '  abcd');
    });

    test('no newline symbol on a line that ends left of the window', () {
      const config = Config(
        wrapMode: WrapMode.none,
        newlineSymbol: r'$',
        scrollMargin: 0,
        showLineNumbers: false,
        showDiagnosticSigns: false,
      );
      final e = editorWith(config, 'ab\nabcdefghij\n', width: 6);
      // Cursor at the end of line 2 (col 10) scrolls the window to col 5.
      final rows = drawScrolled(e, 5, e.file.lineOffset(1) + 10);
      expect(rows[0], isEmpty);
      expect(rows[1], r'fghij$');
    });

    test('cursor stays on screen when moving to a long line', () {
      final e = editorWith(_noWrap, 'short\n${'x' * 30}\n', width: 10);
      final f = e.file;
      drawRows(e);
      f.cursor = f.lineOffset(1) + 25;
      e.draw();
      final out = (e.terminal as TestTerminal).takeOutput();
      final pos = RegExp(r'\x1b\[(\d+);(\d+)H').allMatches(out).last;
      expect(pos[1], '2');
      expect(int.parse(pos[2]!), lessThanOrEqualTo(10));
    });
  });

  test('tab split by a wrap boundary continues on the next row', () {
    const config = Config(
      wrapMode: WrapMode.char,
      tabWidth: 4,
      showLineNumbers: false,
      showDiagnosticSigns: false,
    );
    // 'ab' + tab = 6 cols; the tab is split at col 4.
    final e = editorWith(config, 'ab\tc\n', width: 4);
    final rows = drawRows(e);
    expect(rows[0], startsWith('ab'));
    expect(rows[1], startsWith('  c'));
  });
}
