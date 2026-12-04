import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';

void main() {
  test('move cursor by word 3 times', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc def ghi jkl\n';
    f.cursor = 0;
    e.input('3w');
    expect(f.cursor, 12); // 'jkl' starts at offset 12
  });

  test('delete word 3 times', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc def ghi jkl\n';
    f.cursor = 0;
    e.input('3dw');
    expect(f.cursor, 0);
    expect(f.text, 'jkl\n');
  });

  test('2dj', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\ndef\nghi\njkl\n';
    f.cursor = 0;
    e.input('2dj');
    expect(f.cursor, 0);
    expect(f.text, 'jkl\n');
  });

  test('10w', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc def ghi jkl mno pqr stu vwx yz æøå the end\n';
    f.cursor = 0;
    e.input('10w');
    // 10w from start goes: abc->def->ghi->jkl->mno->pqr->stu->vwx->yz->æøå->the
    // 'the' starts at grapheme column 39 (also offset 39: æøå is 3 code units)
    expect(f.columnInLine(f.cursor), 39);
  });

  test('0 (beginning of line)', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc def ghi jkl mno pqr stu vwx yz æøå the end\n';
    f.cursor = 41; // somewhere in middle
    e.input('0');
    expect(f.cursor, 0);
  });

  test('3dd', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'xxx\nabc yo\ndef\nghi\njkl\n';
    // 'abc yo' line starts at offset 4, 'b' at offset 5
    f.cursor = 5;
    e.input('3dd');
    expect(f.cursor, 4);
    expect(f.text, 'xxx\njkl\n');
  });

  test('3dd with line under longer than above', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'xxx\nabc\ndef ghi\n\ntest\n';
    // 'abc' line starts at offset 4, 'b' at offset 5
    f.cursor = 5;
    e.input('3dd');
    expect(f.cursor, 4);
    expect(f.text, 'xxx\ntest\n');
  });

  test('2dd with cursor at first line at eof', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\ndef\nghi\n';
    // Original test: Position(c: 4, l: 0) - column 4 on line 0, clamped to end of 'abc'
    // As an offset: this should be cursor at position 2 (last char 'c' of 'abc')
    // or position 3 (the newline), depending on clamping behavior
    f.cursor = 2; // On line 0, 'c' position
    e.input('2dd');
    expect(f.cursor, 0);
    expect(f.text, 'ghi\n');
  });

  test('Escape should reset count', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = '\n';
    e.input('123');
    expect(f.edit.count, 123);
    e.input(Keys.escape);
    expect(f.edit.count, null);
  });

  test('count does not leak past an action', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'a\nb\nc\nd\ne\nf\n';
    f.cursor = 0;
    e.input('3zz');
    e.input('j');
    expect(f.lineNumber(f.cursor), 1);
  });

  test('count does not leak past a mode switch', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abcdef\n';
    f.cursor = 0;
    e.input('3i');
    e.input(Keys.arrowRight);
    expect(f.cursor, 1);
  });

  test('3dd counts empty lines', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'a\n\nb\nc\nd\n';
    f.cursor = 0;
    e.input('3dd');
    expect(f.text, 'c\nd\n');
  });

  test('2dd on an empty line deletes 2 lines', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = '\n\nb\nc\n';
    f.cursor = 0;
    e.input('2dd');
    expect(f.text, 'b\nc\n');
  });

  test('a count past the last line deletes to the end', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'a\nb\nc\n';
    f.cursor = 2;
    e.input('5dd');
    expect(f.text, 'a\n');
  });
}
