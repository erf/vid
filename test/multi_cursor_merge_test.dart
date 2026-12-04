import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/line_edit/line_edit_actions.dart';
import 'package:vid/editor.dart';
import 'package:vid/modes.dart';
import 'package:vid/selection.dart';

void main() {
  test(
    'dd after :sel should merge cursors when they end up at same position',
    () {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      final f = e.file;
      f.text = 'hello\nhello\ngoodbye\n';

      // Select both "hello" occurrences
      const CmdSelect()(e, f, ['sel', 'hello']);

      expect(f.selections.length, 2);
      expect(f.mode, Mode.visual);

      // Delete the selections with 'd' - deletes the selected text
      e.input('d');

      expect(f.mode, Mode.normal);
      expect(f.text, '\n\ngoodbye\n');
      expect(f.selections.length, 2, reason: 'Should have 2 cursors');

      // Now delete the empty lines with dd
      e.input('dd');

      expect(f.mode, Mode.normal);
      expect(f.text, 'goodbye\n');
      // Both empty lines deleted, cursors should merge at position 0
      expect(
        f.selections.length,
        1,
        reason: 'Cursors at same position should merge',
      );
    },
  );

  test('dd with visual line selections merges cursors at same position', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'hello\nhello\ngoodbye\n';

    // Select both "hello" lines
    const CmdSelect()(e, f, ['sel', 'hello']);

    expect(f.selections.length, 2);
    expect(f.mode, Mode.visual);

    // Switch to visual line mode
    e.input('V');
    expect(f.mode, Mode.visualLine);

    // Delete the lines
    e.input('d');

    expect(f.mode, Mode.normal);
    expect(f.text, 'goodbye\n');
    // Both lines deleted, cursors should be at same position
    expect(
      f.selections.length,
      1,
      reason: 'Cursors at same position should merge',
    );
  });

  group('cursors whose operator ranges overlap', () {
    Editor editor(String text, List<int> cursors) {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      e.file.text = text;
      e.file.selections = [for (final c in cursors) Selection.collapsed(c)];
      return e;
    }

    test('gUw changes the word once', () {
      final e = editor('hello world\n', [0, 2]);
      e.input('gUw');
      expect(e.file.text, 'HELLO world\n');
      expect(e.file.selections, [Selection.collapsed(0)]);
    });

    test('dw deletes the word once and leaves one cursor', () {
      final e = editor('hello world\n', [2, 0]);
      e.input('dw');
      expect(e.file.text, 'world\n');
      expect(e.file.selections, [Selection.collapsed(0)]);
    });

    test('cc on one line leaves one empty line', () {
      final e = editor('one\ntwo\n', [0, 2]);
      e.input('cc');
      expect(e.file.text, '\ntwo\n');
      expect(e.file.selections, [Selection.collapsed(0)]);
      e.input('x\x1bu');
      expect(e.file.text, 'one\ntwo\n');
    });

    test('ranges that only touch stay apart', () {
      final e = editor('ab\n', [0, 1]);
      e.input('yl');
      expect(e.yankBuffer!.pieces, ['a', 'b']);
    });
  });
}
