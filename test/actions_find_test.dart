import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/modes.dart';
import 'package:vid/motion/motion_actions.dart';

void main() {
  test('motionFindNextChar', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abca\ndef\n';
    // 'abca\ndef\n' - cursor at 0
    // Looking for 'a' from offset 0 -> next 'a' is at offset 3
    // Looking for 'b' from offset 0 -> 'b' is at offset 1
    // Looking for 'c' from offset 0 -> 'c' is at offset 2
    f.edit.findStr = 'a';
    expect(const FindNextChar()(e, f, 0), 3);
    f.edit.findStr = 'b';
    expect(const FindNextChar()(e, f, 0), 1);
    f.edit.findStr = 'c';
    expect(const FindNextChar()(e, f, 0), 2);
  });

  test('motionFindPrevChar', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\ndef\n';
    // 'abc\ndef\n' - cursor at offset 2 (char 'c')
    // Looking for 'a' from offset 2 -> 'a' is at offset 0
    // Looking for 'b' from offset 2 -> 'b' is at offset 1
    // Looking for 'c' from offset 2 -> 'c' is at offset 2 (itself)
    f.edit.findStr = 'a';
    expect(const FindPrevChar()(e, f, 2), 0);
    f.edit.findStr = 'b';
    expect(const FindPrevChar()(e, f, 2), 1);
    f.edit.findStr = 'c';
    expect(const FindPrevChar()(e, f, 2), 2);
  });

  test('till with delete operator', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'this is a test\n';
    f.cursor = 0;
    f.edit.findStr = 't';
    e.input('dt');
    expect(f.text, 'test\n');
  });

  test('find with delete operator', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'this is a test\n';
    f.cursor = 0;
    f.edit.findStr = 't';
    e.input('df');
    expect(f.text, 'est\n');
  });

  test('searchNext (n) finds next match', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'foo bar foo baz foo\n';
    f.cursor = 0;
    // Search for 'foo', then use n to find next
    e.input('/foo\n');
    expect(f.cursor, 8); // Second 'foo'
    e.input('n');
    expect(f.cursor, 16); // Third 'foo'
  });

  test('searchPrev motion finds previous match', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'foo bar foo baz foo\n';
    f.edit.findStr = 'foo';
    // Direct motion test
    expect(const SearchPrev()(e, f, 16), 8); // From third 'foo' to second
    expect(const SearchPrev()(e, f, 8), 0); // From second 'foo' to first
  });

  test('N reverses search direction', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'aaa bbb aaa ccc aaa\n';
    f.cursor = 8; // Start at second 'aaa'
    // Search forward for 'aaa' first to set up prevEdit
    e.input('/aaa\n');
    expect(f.cursor, 16); // Third 'aaa'
    // N should go back to second 'aaa'
    e.input('N');
    expect(f.cursor, 8); // Second 'aaa'
    // n should go forward again
    e.input('n');
    expect(f.cursor, 16); // Third 'aaa'
  });

  test('dF deletes back to and including the char (exclusive of cursor)', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abxcdef\n';
    f.cursor = 5;
    f.edit.findStr = 'x';
    e.input('dF');
    expect(f.text, 'abef\n');
  });

  test('dT deletes back to after the char', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abxcdef\n';
    f.cursor = 5;
    f.edit.findStr = 'x';
    e.input('dT');
    expect(f.text, 'abxef\n');
  });

  group('find target key from input', () {
    Editor editor(String text) {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      e.file.text = text;
      e.file.cursor = 0;
      return e;
    }

    test('f and target in one input', () {
      final e = editor('abcxdef\n');
      e.input('fx');
      expect(e.file.cursor, 3);
      expect(e.file.text, 'abcxdef\n');
    });

    test('f and target in separate inputs', () {
      final e = editor('abcxdef\n');
      e.input('f');
      expect(e.file.cursor, 0);
      e.input('x');
      expect(e.file.cursor, 3);
    });

    test('keys after the target run as commands', () {
      final e = editor('abcxdef\n');
      e.input('fxx');
      expect(e.file.text, 'abcdef\n');
    });

    test('dt with target deletes till char', () {
      final e = editor('abcxdef\n');
      e.input('dtx');
      expect(e.file.text, 'xdef\n');
      expect(e.file.mode, Mode.normal);
    });

    test('count applies to find', () {
      final e = editor('axbxcx\n');
      e.input('2fx');
      expect(e.file.cursor, 3);
    });

    test('Esc cancels a pending find', () {
      final e = editor('abcxdef\n');
      e.input('f');
      e.input(Keys.escape);
      e.input('x');
      expect(e.file.text, 'bcxdef\n');
    });

    test('Esc cancels a pending find after an operator', () {
      final e = editor('abcxdef\n');
      e.input('dt');
      e.input(Keys.escape);
      expect(e.file.mode, Mode.normal);
      expect(e.file.text, 'abcxdef\n');
    });

    test('; repeats a typed find', () {
      final e = editor('axbxcx\n');
      e.input('fx;');
      expect(e.file.cursor, 3);
    });
  });
}
