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
    expect(const FindNextChar('a')(e, f, 0), 3);
    expect(const FindNextChar('b')(e, f, 0), 1);
    expect(const FindNextChar('c')(e, f, 0), 2);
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
    expect(const FindPrevChar('a')(e, f, 2), 0);
    expect(const FindPrevChar('b')(e, f, 2), 1);
    expect(const FindPrevChar('c')(e, f, 2), 2);
  });

  test('till with delete operator', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'this is a test\n';
    f.cursor = 0;
    e.input('dtt');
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
    e.input('dft');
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
    // Direct motion test
    expect(const SearchPrev('foo')(e, f, 16), 8); // From third 'foo' to second
    expect(const SearchPrev('foo')(e, f, 8), 0); // From second 'foo' to first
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
    e.input('dFx');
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
    e.input('dTx');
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

  group('till with repeat and count (as in vim)', () {
    Editor editor(String text, [int cursor = 0]) {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      e.file.text = text;
      e.file.cursor = cursor;
      return e;
    }

    test('t does not move when the target is next to the cursor', () {
      final e = editor('axbxcx\n');
      e.input('tx');
      expect(e.file.cursor, 0);
    });

    test('; after t goes on to the next target', () {
      final e = editor('axbxcx\n');
      e.input('tx;');
      expect(e.file.cursor, 2);
      e.input(';');
      expect(e.file.cursor, 4);
    });

    test('; after T goes on to the previous target', () {
      final e = editor('xbxcd\n', 4);
      e.input('Tx');
      expect(e.file.cursor, 3);
      e.input(';');
      expect(e.file.cursor, 1);
    });

    test(', after t goes back past the target next to the cursor', () {
      final e = editor('xaxbx\n');
      e.input('tx;');
      expect(e.file.cursor, 3);
      e.input(',');
      expect(e.file.cursor, 1);
    });

    test('; stays when there is no further target', () {
      final e = editor('axb\n');
      e.input('tx;');
      expect(e.file.cursor, 0);
    });

    test('count on t stops before the count-th target', () {
      final e = editor('axbxcx\n');
      e.input('2tx');
      expect(e.file.cursor, 2);
    });

    test('count on ; counts the target next to the cursor', () {
      final e = editor('axbxcx\n');
      e.input('tx2;');
      expect(e.file.cursor, 2);
    });

    test('d2t deletes up to the second target', () {
      final e = editor('abxcxd\n');
      e.input('d2tx');
      expect(e.file.text, 'xd\n');
    });
  });

  test('f to the char under the cursor with no later one stays', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\n';
    f.cursor = 0;
    e.input('fa');
    expect(f.cursor, 0);
  });
}
