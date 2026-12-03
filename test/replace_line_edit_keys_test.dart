import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/modes.dart';
import 'package:vid/string_ext.dart';

Editor editor(String text, [int cursor = 0]) {
  final e = Editor(
    terminal: TestTerminal(width: 80, height: 24),
    redraw: false,
  );
  e.file.text = text;
  e.file.cursor = cursor;
  return e;
}

const controlKeys = [
  Keys.f1,
  Keys.insert,
  Keys.pageUp,
  Keys.shiftTab,
  Keys.ctrlK,
  Keys.ctrlT,
];

void main() {
  group('replace mode', () {
    test('arrows move without writing escape codes', () {
      final e = editor('abcdef\n');
      e.input('R');
      e.input('x');
      e.input(Keys.arrowLeft);
      e.input('y');
      expect(e.file.text, 'ybcdef\n');
      expect(e.file.mode, Mode.replace);
    });

    test('Home, End and word jumps move, then typing replaces', () {
      final e = editor('abc def\n', 2);
      e.input('R');
      e.input(Keys.home);
      e.input('X');
      expect(e.file.text, 'Xbc def\n');
      e.input(Keys.altArrowRight);
      e.input('Y');
      expect(e.file.text, 'XbcYdef\n');
      e.input(Keys.end);
      e.input('!');
      expect(e.file.text, 'XbcYdef!\n');
    });

    test('unbound control keys are not written', () {
      final e = editor('abc\n');
      e.input('R');
      for (final key in controlKeys) {
        e.input(key);
      }
      expect(e.file.text, 'abc\n');
      expect(e.file.cursor, 0);
    });
  });

  group('r', () {
    test('r with an arrow cancels', () {
      final e = editor('abc\n');
      e.input('r');
      e.input(Keys.arrowLeft);
      expect(e.file.text, 'abc\n');
      expect(e.file.mode, Mode.normal);
    });

    test('r with a character still replaces', () {
      final e = editor('abc\n');
      e.input('rx');
      expect(e.file.text, 'xbc\n');
    });
  });

  group('command and search line', () {
    test('arrows and control keys are not typed', () {
      final e = editor('abc\n');
      e.input(':');
      e.input('hel');
      e.input(Keys.arrowLeft);
      for (final key in controlKeys) {
        e.input(key);
      }
      expect(e.file.input.lineEdit, 'hel');
    });

    test('Esc discards what was typed', () {
      final e = editor('abc\n');
      e.input(':');
      e.input('hel');
      e.input(Keys.escape);
      expect(e.file.mode, Mode.normal);
      expect(e.file.input.lineEdit, '');
      e.input('/');
      expect(e.file.input.lineEdit, '');
    });

    test('Ctrl+C leaves search and discards what was typed', () {
      final e = editor('abc\n');
      e.input('/');
      e.input('b');
      e.input(Keys.arrowUp);
      expect(e.file.input.lineEdit, 'b');
      e.input(Keys.ctrlC);
      expect(e.file.mode, Mode.normal);
      expect(e.file.input.lineEdit, '');
    });

    test('backward search Esc also discards', () {
      final e = editor('abc\n');
      e.input('?');
      e.input('b');
      e.input(Keys.escape);
      expect(e.file.input.lineEdit, '');
    });
  });

  test('isControlKey', () {
    expect('a'.isControlKey, isFalse);
    expect('😀'.isControlKey, isFalse);
    expect('\t'.isControlKey, isFalse);
    expect('\n'.isControlKey, isFalse);
    expect(Keys.arrowLeft.isControlKey, isTrue);
    expect(Keys.ctrlK.isControlKey, isTrue);
    expect(Keys.backspace.isControlKey, isTrue);
  });

  group('command line cursor', () {
    Editor typed(String text) {
      final e = editor('abc\n');
      e.input(':');
      e.input(text);
      return e;
    }

    String show(Editor e) {
      final input = e.file.input;
      final c = input.lineEditCursor;
      return input.lineEdit.replaceRange(c, c, '|');
    }

    test('Left and Right move, typing goes at the cursor', () {
      final e = typed('hlp');
      e.input(Keys.arrowLeft);
      e.input(Keys.arrowLeft);
      e.input('e');
      expect(show(e), 'he|lp');
      e.input(Keys.arrowRight);
      expect(show(e), 'hel|p');
      e.input(Keys.arrowRight);
      e.input(Keys.arrowRight);
      expect(show(e), 'help|');
    });

    test('the edited command runs', () {
      final e = typed('hlp');
      e.input(Keys.arrowLeft);
      e.input(Keys.arrowLeft);
      e.input('e');
      e.input(Keys.newline);
      expect(e.popup?.title, 'Keybindings');
    });

    test('Home, End, Ctrl+A and Ctrl+E', () {
      final e = typed('abc');
      e.input(Keys.home);
      expect(show(e), '|abc');
      e.input(Keys.end);
      expect(show(e), 'abc|');
      e.input(Keys.ctrlA);
      expect(show(e), '|abc');
      e.input(Keys.ctrlE);
      expect(show(e), 'abc|');
    });

    test('Backspace and Delete at the cursor', () {
      final e = typed('abcd');
      e.input(Keys.arrowLeft);
      e.input(Keys.arrowLeft);
      e.input(Keys.backspace);
      expect(show(e), 'a|cd');
      e.input(Keys.delete);
      expect(show(e), 'a|d');
      e.input(Keys.end);
      e.input(Keys.delete);
      expect(show(e), 'ad|');
    });

    test('Backspace at the start of non-empty text does nothing', () {
      final e = typed('ab');
      e.input(Keys.home);
      e.input(Keys.backspace);
      expect(show(e), '|ab');
      expect(e.file.mode, Mode.command);
    });

    test('Ctrl+W deletes the word before the cursor', () {
      final e = typed('s/foo bar/x');
      e.input(Keys.altArrowLeft);
      expect(show(e), 's/foo bar/|x');
      e.input(Keys.altArrowLeft); // '/' is a word of its own
      expect(show(e), 's/foo bar|/x');
      e.input(Keys.altArrowLeft);
      expect(show(e), 's/foo |bar/x');
      e.input(Keys.ctrlW);
      expect(show(e), 's/|bar/x');
    });

    test('word jumps with Alt/Ctrl+arrows and ESC b / ESC f', () {
      final e = typed('foo bar');
      e.input('\x1bb');
      expect(show(e), 'foo |bar');
      e.input(Keys.ctrlArrowLeft);
      expect(show(e), '|foo bar');
      e.input('\x1bf');
      expect(show(e), 'foo| bar');
      e.input(Keys.altArrowRight);
      expect(show(e), 'foo bar|');
      expect(e.file.mode, Mode.command);
    });

    test('moves over emoji as one character', () {
      final e = typed('a😀b');
      e.input(Keys.arrowLeft);
      e.input(Keys.arrowLeft);
      expect(show(e), 'a|😀b');
      e.input(Keys.delete);
      expect(show(e), 'a|b');
    });

    test('Tab completion puts the cursor at the end', () {
      final e = typed('selc');
      e.input(Keys.arrowLeft);
      e.input(Keys.tab);
      expect(show(e), 'selclear|');
    });

    test('works on the search line too', () {
      final e = editor('abc\n');
      e.input('/');
      e.input('bc');
      e.input(Keys.home);
      e.input('a');
      expect(show(e), 'a|bc');
      e.input(Keys.newline);
      expect(e.file.mode, Mode.normal);
    });

    test('terminal cursor is drawn at the line cursor, by screen width', () {
      final e = typed('a😀b');
      e.input(Keys.arrowLeft);
      e.draw();
      final out = (e.terminal as TestTerminal).output.toString();
      final m = RegExp(r'\x1b\[(\d+);(\d+)H').allMatches(out).last;
      // ':' + 'a' + wide emoji, then the cursor: column 5.
      expect(int.parse(m.group(2)!), 5);
      expect(int.parse(m.group(1)!), 24);
    });
  });

  test('nextWordEndAt', () {
    expect('foo bar'.nextWordEndAt(0), 3);
    expect('foo bar'.nextWordEndAt(3), 7);
    expect('foo.bar'.nextWordEndAt(3), 4);
    expect('foo  '.nextWordEndAt(3), 5);
  });
}
