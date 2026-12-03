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
}
