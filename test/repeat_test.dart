import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/modes.dart';

void main() {
  Editor editor(String text) {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    e.file.text = text;
    e.file.cursor = 0;
    return e;
  }

  test('repeat text object delete', () {
    final e = editor('foo bar baz\n');
    e.input('diw');
    e.input('w');
    e.input('.');
    expect(e.file.text, '  baz\n');
  });

  test('repeat change repeats the inserted text', () {
    final e = editor('foo bar\n');
    e.input('ciwX');
    e.input(Keys.escape);
    e.input('w');
    e.input('.');
    expect(e.file.text, 'X X\n');
    expect(e.file.mode, Mode.normal);
  });

  test('repeat insert', () {
    final e = editor('ab\n');
    e.input('iX');
    e.input(Keys.escape);
    e.input('.');
    expect(e.file.text, 'XXab\n');
  });

  test('repeat alias with its count', () {
    final e = editor('abcdef\n');
    e.input('2x');
    e.input('.');
    expect(e.file.text, 'ef\n');
  });

  test('a count on . replaces the count of the change', () {
    final e = editor('abcdef\n');
    e.input('2x');
    e.input('3.');
    expect(e.file.text, 'f\n');
  });

  test('repeat find with typed target', () {
    final e = editor('a1x2x3x\n');
    e.input('dfx');
    e.input('.');
    expect(e.file.text, '3x\n');
  });

  test('repeat paste', () {
    final e = editor('ab\n');
    e.input('ylp');
    e.input('.');
    expect(e.file.text, 'aaab\n');
  });

  test('repeat replace char', () {
    final e = editor('abc\n');
    e.input('rx');
    e.input('l');
    e.input('.');
    expect(e.file.text, 'xxc\n');
  });

  test('repeat visual delete', () {
    final e = editor('abcdef\n');
    e.input('vld');
    e.input('.');
    expect(e.file.text, 'ef\n');
  });

  test('undo, yank and motions do not replace the last change', () {
    final e = editor('a b c d\n');
    e.input('dw');
    e.input('u');
    e.input('yw');
    e.input('w');
    e.input('.');
    expect(e.file.text, 'a c d\n');
  });

  test('repeat is not replaced by .', () {
    final e = editor('abcd\n');
    e.input('x');
    e.input('..');
    expect(e.file.text, 'd\n');
  });

  test('; after an operator with find only moves', () {
    final e = editor('axbxcx\n');
    e.input('dfx');
    e.input(';');
    expect(e.file.text, 'bxcx\n');
    expect(e.file.cursor, 1);
  });

  test('nothing to repeat before the first change', () {
    final e = editor('abc\n');
    e.input('.');
    expect(e.file.text, 'abc\n');
  });
}
