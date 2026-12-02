import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';
import 'package:vid/modes.dart';
import 'package:vid/selection.dart';
import 'package:vid/string_ext.dart';

/// Editor in insert mode on [text], with a cursor at each `|`.
Editor insert(String text) {
  final e = Editor(
    terminal: TestTerminal(width: 80, height: 24),
    redraw: false,
  );
  final f = e.file;
  final parts = text.split('|');
  var plain = parts.first;
  final cursors = <int>[];
  for (final part in parts.skip(1)) {
    cursors.add(plain.length);
    plain += part;
  }
  f.text = plain;
  f.selections = [for (final c in cursors) Selection.collapsed(c)];
  f.setMode(e, .insert);
  return e;
}

/// The text with a `|` at each cursor, for comparing.
String show(Editor e) {
  final f = e.file;
  final cursors = f.selections.map((s) => s.cursor).toList()..sort();
  var out = f.text;
  for (final c in cursors.reversed) {
    out = out.replaceRange(c, c, '|');
  }
  return out;
}

void main() {
  group('arrows', () {
    test('Left and Right move by grapheme and typing goes there', () {
      final e = insert('a😀b|\n');
      e.input(Keys.arrowLeft);
      e.input(Keys.arrowLeft);
      expect(show(e), 'a|😀b\n');
      e.input(Keys.arrowRight);
      e.input('X');
      expect(show(e), 'a😀X|b\n');
      expect(e.file.mode, Mode.insert);
    });

    test('Right moves past the end of the line onto the next', () {
      final e = insert('ab|\ncd\n');
      e.input(Keys.arrowRight);
      expect(show(e), 'ab\n|cd\n');
    });

    test('Right stays at the end of the text', () {
      final e = insert('ab|\n');
      e.input(Keys.arrowRight);
      expect(show(e), 'ab|\n');
    });

    test('Up and Down keep the column and may land at line end', () {
      final e = insert('abcdef\nab\nabcd|\n');
      e.input(Keys.arrowUp);
      expect(show(e), 'abcdef\nab|\nabcd\n');
      e.input(Keys.arrowUp);
      expect(show(e), 'abcd|ef\nab\nabcd\n');
      e.input(Keys.arrowDown);
      e.input(Keys.arrowDown);
      expect(show(e), 'abcdef\nab\nabcd|\n');
    });

    test('Home and End go to line start and end', () {
      final e = insert('x\n  ab|c\ny\n');
      e.input(Keys.home);
      expect(show(e), 'x\n|  abc\ny\n');
      e.input(Keys.end);
      expect(show(e), 'x\n  abc|\ny\n');
      e.input('!');
      expect(e.file.text, 'x\n  abc!\ny\n');
    });

    test('arrows move every cursor', () {
      final e = insert('ab|\ncd|\n');
      e.input(Keys.arrowLeft);
      expect(show(e), 'a|b\nc|d\n');
      e.input('X');
      expect(show(e), 'aX|b\ncX|d\n');
    });
  });

  group('Alt/Ctrl+arrows', () {
    test('Alt+Right goes to the end of the word', () {
      final e = insert('|foo bar\n');
      e.input(Keys.altArrowRight);
      expect(show(e), 'foo| bar\n');
      e.input(Keys.altArrowRight);
      expect(show(e), 'foo bar|\n');
    });

    test('Alt+Right inside a word goes to its end', () {
      final e = insert('fo|o bar\n');
      e.input(Keys.altArrowRight);
      expect(show(e), 'foo| bar\n');
    });

    test('Alt+Right stops at punctuation', () {
      final e = insert('|foo.bar\n');
      e.input(Keys.altArrowRight);
      expect(show(e), 'foo|.bar\n');
      e.input(Keys.altArrowRight);
      expect(show(e), 'foo.|bar\n');
    });

    test('Alt+Right at line end goes to the next line, past empty lines', () {
      final e = insert('ab|\n\n  cd ef\n');
      e.input(Keys.altArrowRight);
      expect(show(e), 'ab\n\n  cd| ef\n');
    });

    test('Alt+Right stays at the end of the text', () {
      final e = insert('ab|\n');
      e.input(Keys.altArrowRight);
      expect(show(e), 'ab|\n');
    });

    test('Alt+Left goes to the start of the word', () {
      final e = insert('foo bar|\n');
      e.input(Keys.altArrowLeft);
      expect(show(e), 'foo |bar\n');
      e.input(Keys.altArrowLeft);
      expect(show(e), '|foo bar\n');
    });

    test('Alt+Left at line start goes to the previous line', () {
      final e = insert('ab cd\n|ef\n');
      e.input(Keys.altArrowLeft);
      expect(show(e), 'ab |cd\nef\n');
    });

    test('Ctrl+arrows work the same', () {
      final e = insert('|foo bar\n');
      e.input(Keys.ctrlArrowRight);
      expect(show(e), 'foo| bar\n');
      e.input(Keys.ctrlArrowLeft);
      expect(show(e), '|foo bar\n');
    });

    test('move every cursor', () {
      final e = insert('|ab cd\n|ef gh\n');
      e.input(Keys.altArrowRight);
      expect(show(e), 'ab| cd\nef| gh\n');
    });

    test('in normal mode work like w and b', () {
      final e = insert('|foo bar\n');
      e.input(Keys.escape);
      e.input(Keys.altArrowRight);
      expect(show(e), 'foo |bar\n');
      e.input(Keys.altArrowLeft);
      expect(show(e), '|foo bar\n');
    });

    test('Option+arrows as ESC b / ESC f (Ghostty, Terminal.app)', () {
      final e = insert('|foo bar\n');
      e.input('\x1bf');
      expect(show(e), 'foo| bar\n');
      e.input('\x1bf');
      e.input('\x1bb');
      expect(show(e), 'foo |bar\n');
      expect(e.file.mode, Mode.insert);
    });

    test('ESC b / ESC f in normal mode work like w and b', () {
      final e = insert('|foo bar\n');
      e.input(Keys.escape);
      e.input('\x1bf');
      expect(show(e), 'foo |bar\n');
      e.input('\x1bb');
      expect(show(e), '|foo bar\n');
    });

    test('Esc then b in separate reads still leaves insert mode', () {
      final e = insert('foo bar|\n');
      e.input(Keys.escape);
      e.input('b');
      expect(e.file.mode, Mode.normal);
      expect(show(e), 'foo |bar\n');
    });

    test('ESC with an unbound key in one read is Esc then the key', () {
      final e = insert('ab|c\n');
      e.input('\x1bx');
      expect(e.file.mode, Mode.normal);
      expect(e.file.text, 'ac\n');
    });

    test('in normal mode work with operators', () {
      final e = insert('|foo bar\n');
      e.input(Keys.escape);
      e.input('d${Keys.altArrowRight}');
      expect(e.file.text, 'bar\n');
    });
  });

  group('line and text start/end', () {
    test('Ctrl+A and Ctrl+E (Cmd+Left/Right in Ghostty)', () {
      final e = insert('x\n  ab|c\ny\n');
      e.input(Keys.ctrlA);
      expect(show(e), 'x\n|  abc\ny\n');
      e.input(Keys.ctrlE);
      expect(show(e), 'x\n  abc|\ny\n');
      expect(e.file.mode, Mode.insert);
    });

    test('Ctrl+Home and Ctrl+End go to start and end of text', () {
      final e = insert('  ab\ncd|\nef\n');
      e.input(Keys.ctrlEnd);
      expect(show(e), '  ab\ncd\nef|\n');
      e.input(Keys.ctrlHome);
      expect(show(e), '|  ab\ncd\nef\n');
    });

    test('Ctrl+Home and Ctrl+End in normal mode work like gg and G', () {
      final e = insert('  ab\ncd|\n  ef\n');
      e.input(Keys.escape);
      e.input(Keys.ctrlEnd);
      expect(show(e), '  ab\ncd\n  |ef\n');
      e.input(Keys.ctrlHome);
      expect(show(e), '  |ab\ncd\n  ef\n');
    });
  });

  group('Delete', () {
    test('deletes the grapheme after the cursor', () {
      final e = insert('a|😀b\n');
      e.input(Keys.delete);
      expect(show(e), 'a|b\n');
    });

    test('at line end joins the next line', () {
      final e = insert('ab|\ncd\n');
      e.input(Keys.delete);
      expect(show(e), 'ab|cd\n');
    });

    test('keeps the final newline', () {
      final e = insert('ab|\n');
      e.input(Keys.delete);
      expect(show(e), 'ab|\n');
    });

    test('at every cursor, shifting later cursors', () {
      final e = insert('|abc|\n');
      e.input(Keys.delete);
      expect(show(e), '|bc|\n');
    });
  });

  group('Ctrl+W', () {
    test('deletes the word before the cursor', () {
      final e = insert('foo bar|\n');
      e.input(Keys.ctrlW);
      expect(show(e), 'foo |\n');
    });

    test('deletes trailing blanks with the word', () {
      final e = insert('foo bar  |\n');
      e.input(Keys.ctrlW);
      expect(show(e), 'foo |\n');
    });

    test('stops at punctuation', () {
      final e = insert('foo.bar|\n');
      e.input(Keys.ctrlW);
      expect(show(e), 'foo.|\n');
      e.input(Keys.ctrlW);
      expect(show(e), 'foo|\n');
    });

    test('stays within the line', () {
      final e = insert('ab\n  cd|\n');
      e.input(Keys.ctrlW);
      expect(show(e), 'ab\n  |\n');
      e.input(Keys.ctrlW);
      expect(show(e), 'ab\n|\n');
    });

    test('at line start joins the line above', () {
      final e = insert('ab\n|cd\n');
      e.input(Keys.ctrlW);
      expect(show(e), 'ab|cd\n');
    });

    test('at the start of the text does nothing', () {
      final e = insert('|ab\n');
      e.input(Keys.ctrlW);
      expect(show(e), '|ab\n');
    });

    test('at every cursor', () {
      final e = insert('a foo|\nb bar|\n');
      e.input(Keys.ctrlW);
      expect(show(e), 'a |\nb |\n');
    });

    test('cursors in the same word do not overlap', () {
      final e = insert('x ab|cd|\n');
      e.input(Keys.ctrlW);
      expect(e.file.text, 'x \n');
    });
  });

  test('Ctrl+H deletes like Backspace', () {
    final e = insert('ab|\n');
    e.input(Keys.ctrlH);
    expect(show(e), 'a|\n');
  });

  test('Backspace at the start of the text with another cursor', () {
    final e = insert('|ab|\n');
    e.input(Keys.backspace);
    expect(show(e), '|a|\n');
  });

  test('unbound keys are not inserted', () {
    final e = insert('ab|\n');
    for (final key in [
      Keys.f1,
      Keys.f5,
      Keys.insert,
      Keys.pageUp,
      Keys.shiftTab,
      Keys.altArrowUp,
      Keys.ctrlK,
      Keys.ctrlT,
    ]) {
      e.input(key);
    }
    expect(show(e), 'ab|\n');
  });

  test('Tab is still inserted', () {
    final e = insert('ab|\n');
    e.input(Keys.tab);
    expect(e.file.text, 'ab\t\n');
  });

  test('prevWordStartAt', () {
    expect('foo bar'.prevWordStartAt(7), 4);
    expect('foo bar  '.prevWordStartAt(9), 4);
    expect('a.b'.prevWordStartAt(2), 1);
    expect('ab cd'.prevWordStartAt(5, 4), 4);
    // Combining accents stay with their letters.
    expect('a e\u0301e\u0301'.prevWordStartAt(6), 2);
  });
}
