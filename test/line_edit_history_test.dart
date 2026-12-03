import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/line_edit/line_edit_history.dart';
import 'package:vid/modes.dart';

Editor editor() {
  final e = Editor(
    terminal: TestTerminal(width: 80, height: 24),
    redraw: false,
  );
  e.file.text = 'foo bar baz\n';
  e.file.cursor = 0;
  return e;
}

/// Run each of [commands] on the command line (unknown ones just fail).
void run(Editor e, List<String> commands) {
  for (final c in commands) {
    e.input(':$c\n');
  }
}

String line(Editor e) => e.file.input.lineEdit;

void main() {
  group('LineEditHistory', () {
    test('adds lines, oldest first, without duplicates or empty lines', () {
      final h = LineEditHistory();
      h.add('a');
      h.add('b');
      h.add('');
      h.add('a');
      expect(h.entries, ['b', 'a']);
    });

    test('keeps at most maxEntries', () {
      final h = LineEditHistory();
      for (var i = 0; i < LineEditHistory.maxEntries + 5; i++) {
        h.add('$i');
      }
      expect(h.entries, hasLength(LineEditHistory.maxEntries));
      expect(h.entries.first, '5');
    });
  });

  group('command line', () {
    test('Up recalls older commands, Down newer, then the typed text', () {
      final e = editor();
      run(e, ['one', 'two', 'three']);
      e.input(':');
      e.input(Keys.arrowUp);
      expect(line(e), 'three');
      e.input(Keys.arrowUp);
      e.input(Keys.arrowUp);
      expect(line(e), 'one');
      e.input(Keys.arrowUp);
      expect(line(e), 'one'); // oldest: stays
      e.input(Keys.arrowDown);
      expect(line(e), 'two');
      e.input(Keys.arrowDown);
      e.input(Keys.arrowDown);
      expect(line(e), '');
      e.input(Keys.arrowDown);
      expect(line(e), '');
    });

    test('only entries starting with the typed text', () {
      final e = editor();
      run(e, ['set a', 'hello', 'set b']);
      e.input(':se');
      e.input(Keys.arrowUp);
      expect(line(e), 'set b');
      e.input(Keys.arrowUp);
      expect(line(e), 'set a');
      e.input(Keys.arrowDown);
      e.input(Keys.arrowDown);
      expect(line(e), 'se');
    });

    test('editing a recalled line starts a new search with its text', () {
      final e = editor();
      run(e, ['ab', 'abc', 'other']);
      e.input(':');
      e.input(Keys.arrowUp);
      e.input(Keys.arrowUp);
      expect(line(e), 'abc');
      e.input(Keys.backspace); // 'ab': browse again, newest first
      e.input(Keys.arrowUp);
      expect(line(e), 'abc');
      e.input(Keys.arrowUp);
      expect(line(e), 'ab');
      e.input(Keys.arrowUp);
      expect(line(e), 'ab'); // 'other' doesn't start with 'ab'
      e.input(Keys.arrowDown);
      e.input(Keys.arrowDown);
      expect(line(e), 'ab'); // back to the typed text
    });

    test('cursor goes to the end of a recalled line', () {
      final e = editor();
      run(e, ['hello']);
      e.input(':');
      e.input(Keys.arrowUp);
      e.input('!');
      expect(line(e), 'hello!');
    });

    test('Ctrl+P and Ctrl+N work like Up and Down', () {
      final e = editor();
      run(e, ['one', 'two']);
      e.input(':');
      e.input(Keys.ctrlP);
      e.input(Keys.ctrlP);
      expect(line(e), 'one');
      e.input(Keys.ctrlN);
      expect(line(e), 'two');
    });

    test('a recalled command runs', () {
      final e = editor();
      run(e, ['help']);
      e.input(Keys.escape);
      e.input(':');
      e.input(Keys.arrowUp);
      e.input(Keys.newline);
      expect(e.popup?.title, 'Keybindings');
    });

    test('repeated commands are not duplicated', () {
      final e = editor();
      run(e, ['one', 'two', 'one']);
      expect(e.commandHistory.entries, ['two', 'one']);
    });

    test('Esc does not add to history', () {
      final e = editor();
      e.input(':abc');
      e.input(Keys.escape);
      expect(e.commandHistory.entries, isEmpty);
    });
  });

  group('search line', () {
    test('/ and ? share search history, apart from commands', () {
      final e = editor();
      e.input('/bar\n');
      e.input('?baz\n');
      run(e, ['help']);
      e.input(Keys.escape);
      expect(e.searchHistory.entries, ['bar', 'baz']);
      expect(e.commandHistory.entries, ['help']);
      e.input('/');
      e.input(Keys.arrowUp);
      expect(line(e), 'baz');
      e.input(Keys.arrowUp);
      expect(line(e), 'bar');
      expect(e.file.mode, Mode.search);
    });

    test('a recalled search runs', () {
      final e = editor();
      e.input('/baz\n');
      e.file.cursor = 0;
      e.input('/');
      e.input(Keys.arrowUp);
      e.input(Keys.newline);
      expect(e.file.cursor, 8);
    });
  });
}
