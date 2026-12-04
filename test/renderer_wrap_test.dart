import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/config.dart';
import 'package:vid/editor.dart';
import 'package:vid/string_ext.dart';

/// Config with no gutter, so contentWidth == terminal width.
const _charConfig = Config(
  wrapMode: WrapMode.char,
  syntaxHighlighting: false,
  showLineNumbers: false,
  showDiagnosticSigns: false,
);
const _wordConfig = Config(
  wrapMode: WrapMode.word,
  syntaxHighlighting: false,
  showLineNumbers: false,
  showDiagnosticSigns: false,
);

final _ansi = RegExp(r'\x1b\[[0-9;?]*[A-Za-z]');

String _strip(String s) => s.replaceAll(_ansi, '');

void main() {
  Editor editorWith(
    Config config,
    String text, {
    int width = 10,
    int height = 10,
  }) {
    final e = Editor(
      terminal: TestTerminal(width: width, height: height),
      redraw: false,
      config: config,
    );
    e.file.text = text;
    return e;
  }

  /// Draw and return content screen rows with ANSI escapes stripped.
  List<String> drawRows(Editor e) {
    e.draw();
    final out = (e.terminal as TestTerminal).takeOutput();
    return out.split('\x1b[2J').last.split('\n').map(_strip).toList();
  }

  group('char wrap', () {
    test('CJK chunks stay within content width and reassemble the line', () {
      const line = '你好世界你'; // 5 wide chars = 10 cols
      final e = editorWith(_charConfig, '$line\n', width: 5);
      final rows = drawRows(e);

      expect(rows[0], '你好'); // 4 cols
      expect(rows[1], '世界'); // 4 cols
      expect(rows[2], startsWith('你')); // 2 cols + newline symbol
      for (final row in rows.take(2)) {
        expect(row.renderLength(), lessThanOrEqualTo(5));
      }
    });

    test('emoji chunks never split a cluster or exceed width', () {
      const line = '😀😀😀'; // 3 emoji = 6 cols
      final e = editorWith(_charConfig, '$line\n', width: 5);
      final rows = drawRows(e);

      expect(rows[0], '😀😀'); // 4 cols; third would straddle, deferred
      expect(rows[1], startsWith('😀'));
      expect(rows[0].renderLength(), lessThanOrEqualTo(5));
    });

    test('layout wrap positions use render columns', () {
      const line = '你好世界你'; // 10 cols, wraps into 3 rows at width 5
      final e = editorWith(_charConfig, '$line\n', width: 5);
      e.file.cursor = 8; // last 你 (UTF-16: 2 units per char)
      drawRows(e);
      final rowMap = e.renderer.screenRowMap;

      // wrapCol is a render-column offset, not a UTF-16 index.
      expect(rowMap[0].wrapCol, 0);
      expect(rowMap[1].wrapCol, 4);
      expect(rowMap[2].wrapCol, 8);
    });

    test('ASCII wrap is unchanged', () {
      const line = 'abcdefghij'; // 10 cols
      final e = editorWith(_charConfig, '$line\n', width: 4);
      final rows = drawRows(e);

      expect(rows[0], 'abcd');
      expect(rows[1], 'efgh');
      expect(rows[2], startsWith('ij'));
    });
  });

  group('word wrap', () {
    test('breaks at spaces with wide chars, within width', () {
      const line = '你好 世界 你好'; // 4-col words separated by spaces
      final e = editorWith(_wordConfig, '$line\n', width: 7);
      final rows = drawRows(e);

      expect(rows[0], '你好 '); // breaks after space (5 cols)
      expect(rows[1], '世界 ');
      expect(rows[2], startsWith('你好'));
      expect('${rows[0]}${rows[1]}你好', line);
      for (final row in rows.take(3)) {
        expect(row.renderLength(), lessThanOrEqualTo(7));
      }
    });

    test('word wrap never splits a grapheme cluster', () {
      const line = 'ab 😀😀 cd';
      final e = editorWith(_wordConfig, '$line\n', width: 6);
      final rows = drawRows(e);

      // Row 1: 'ab 😀' fills 5 cols; the space (col 2) is not in the latter
      // half, so no break. Row 2: '😀 cd ' breaks after the space at col 8.
      // Both emoji stay intact; clusters are never split.
      expect(rows[0], 'ab 😀');
      expect(rows[1], '😀 cd ');
      expect(rows[0] + rows[1].trimRight(), line);
      for (final row in rows.take(2)) {
        expect(row.renderLength(), lessThanOrEqualTo(6));
      }
    });
  });

  group('no-wrap rendering (renderedToOriginalSlice)', () {
    const config = Config(
      wrapMode: WrapMode.none,
      syntaxHighlighting: false,
      showLineNumbers: false,
      showDiagnosticSigns: false,
    );

    test('wide chars render at full width within content columns', () {
      // 😀(2)+abcd(4)=6 cols fits width 6 with no newline symbol space needed.
      const line = '😀abcd';
      final e = editorWith(config, '$line\n', width: 6);
      final rows = drawRows(e);
      expect(rows[0], '😀abcd');
      expect(rows[0].renderLength(), 6);
    });

    test('tab expands to tabWidth columns', () {
      // \t(4)+xy(2)=6 cols at default tabWidth 4.
      const line = '\txy';
      final e = editorWith(config, '$line\n', width: 6);
      final rows = drawRows(e);
      expect(rows[0], '    xy');
      expect(rows[0].renderLength(), 6);
    });

    test('CJK and ASCII mix keeps columns aligned', () {
      // 你(2)好(2)a(1)b(1)=6 cols.
      const line = '你好ab';
      final e = editorWith(config, '$line\n', width: 6);
      final rows = drawRows(e);
      expect(rows[0], '你好ab');
      expect(rows[0].renderLength(), 6);
    });
  });

  group('cursor placement in wrap mode', () {
    final cursorRe = RegExp(r'\x1b\[(\d+);(\d+)H');

    /// Draw and return the last (row, col) cursor position escape.
    (int, int) cursorPos(Editor e) {
      e.draw();
      final out = (e.terminal as TestTerminal).takeOutput();
      final m = cursorRe.allMatches(out).last;
      return (int.parse(m.group(1)!), int.parse(m.group(2)!));
    }

    test('cursor on first wrap row', () {
      final e = editorWith(_charConfig, 'abcdefghij\n', width: 5);
      e.file.cursor = 2;
      expect(cursorPos(e), (1, 3));
    });

    test('cursor on later wrap row', () {
      final e = editorWith(_charConfig, 'abcdefghij\n', width: 5);
      e.file.cursor = 7; // 'h'
      expect(cursorPos(e), (2, 3));
    });

    test('end-of-line cursor rests on newline symbol, not a phantom row', () {
      // 'abcdefghij' at width 5 wraps as abcde / fghi / j(symbol), reserving
      // one column for the newline symbol on the last chunk.
      final e = editorWith(_charConfig, 'abcdefghij\n', width: 5);
      e.file.cursor = 10; // end of line
      expect(cursorPos(e), (3, 2)); // right after 'j', on the symbol
    });

    test('scrolls when the cursor is in a row cut off at the bottom', () {
      // Line 2 wraps into rows at col 0, 5, 10, ...; the screen has 3 rows, so
      // with line 1 on top the cursor's row (col 10) is cut off.
      final e = editorWith(
        _charConfig,
        'a\n${'x' * 20}\n',
        width: 5,
        height: 4,
      );
      e.file.cursor = e.file.lineOffset(1) + 10;
      expect(cursorPos(e), (3, 1));
      expect(e.file.lineNumber(e.file.viewport), 1);
    });

    test('line taller than the screen shows the cursor row at the bottom', () {
      // 40 cols at width 5 is 9 rows; the screen has 3. Rows of 5 columns
      // start at col 0, 5, ...; the cursor (col 35) is on row 8 (0-based 7).
      final e = editorWith(
        _charConfig,
        '${'abcdefghij' * 4}\n',
        width: 5,
        height: 4,
      );
      e.file.cursor = 35;
      expect(cursorPos(e), (3, 1));
      final rows = drawRows(e);
      expect(rows.take(2), ['fghij', 'abcde']);
      expect(rows[2], startsWith('fghi'));
    });

    test('no room for a zero-width char does not hang', () {
      // Width 1 minus the newline symbol leaves no room on the last row, and
      // the zero-width char takes none. Without the guard in _wrapChunks this
      // loops forever (a test timeout can't stop a synchronous loop).
      final e = editorWith(_charConfig, '\u200Ba\n', width: 1, height: 4);
      e.file.cursor = 2;
      cursorPos(e);
    });

    test('no newline symbol on a line that continues below the screen', () {
      final e = editorWith(
        _charConfig.copyWith(newlineSymbol: r'$'),
        '${'x' * 20}\n',
        width: 5,
        height: 4,
      );
      final rows = drawRows(e);
      // The status bar follows the last row in the output.
      expect(rows[2], startsWith('xxxxx'));
      expect(rows[2], isNot(contains(r'$')));
    });

    test('end-of-line cursor on short wrapped line', () {
      final e = editorWith(_charConfig, 'abcdef\n', width: 5);
      e.file.cursor = 6;
      expect(cursorPos(e), (2, 2)); // after 'f', on the symbol
    });
  });
}
