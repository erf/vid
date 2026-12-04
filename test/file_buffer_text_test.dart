import 'dart:io';
import 'dart:math';

import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/action/history_actions.dart';
import 'package:vid/config.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';
import 'package:vid/modes.dart';
import 'package:vid/range.dart';

void main() {
  _lineIndexTests();

  test('replaceAt', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\ndef\n';
    f.replaceAt(0, 'X', config: e.config);
    expect(f.text, 'Xbc\ndef\n');
    final op = f.undoList.last.ops.first;
    expect(op.prevText, 'a');
    expect(op.newText, 'X');
    expect(op.start, 0);
  });

  test('deleteRange', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\ndef\n';
    // Range from start (0) to 'd' at offset 5 (exclusive end)
    f.deleteRange(Range(0, 5), config: e.config);
    expect(f.text, 'ef\n');
    final op = f.undoList.last.ops.first;
    expect(op.prevText, 'abc\nd');
    expect(op.start, 0);
    // Note: deleteRange does not auto-yank anymore - operators handle yank explicitly
  });

  test('insertAt', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\ndef\n';
    // Insert at start of 'def' line (offset 4)
    f.insertAt(4, 'X', config: e.config);
    expect(f.text, 'abc\nXdef\n');
    final op = f.undoList.last.ops.first;
    expect(op.prevText, '');
    expect(op.newText, 'X');
    expect(op.start, 4);
  });

  test('deleteAt', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\ndef\n';
    // Delete at start of 'def' line (offset 4)
    f.deleteAt(4, config: e.config);
    expect(f.text, 'abc\nef\n');
    final op = f.undoList.last.ops.first;
    expect(op.prevText, 'd');
    expect(op.newText, '');
    expect(op.start, 4);
  });

  test('deleteAt last on line', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\ndef\nghi\n';
    // 'ghi' line starts at offset 8
    f.deleteAt(8); // delete 'g'
    f.deleteAt(8); // delete 'h'
    f.deleteAt(8); // delete 'i'
    expect(f.text, 'abc\ndef\n\n');
  });

  test('deleteAt with emoji', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'ab🪼de\n';
    // 'ab' is 2 code units, then emoji at offset 2
    f.deleteAt(2);
    expect(f.text, 'abde\n');
  });

  test('replaceAt with emoji', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'ab🪼de\n';
    // 'ab' is 2 code units, then emoji at offset 2
    f.replaceAt(2, 'X');
    expect(f.text, 'abXde\n');
  });

  test('multiple undo', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    e.buffers[0] = FileBuffer(text: 'abc\nd👩‍👩‍👦‍👦f\nghi\n');
    final f = e.file;
    // Delete range from 0 to start of second line content ('d')
    // 'abc\n' is 4 code units, so offset 4 is 'd'
    f.deleteRange(Range(0, 4), config: e.config); // removes 'abc\n'
    f.deleteAt(0, config: e.config); // removes 'd'
    f.deleteAt(0, config: e.config); // removes emoji (👩‍👩‍👦‍👦)
    f.replaceAt(0, 'X', config: e.config); // replaces 'f'
    expect(f.text, 'X\nghi\n');
    const Undo()(e, f);
    expect(f.text, 'f\nghi\n');
    const Undo()(e, f);
    expect(f.text, '👩‍👩‍👦‍👦f\nghi\n');
    const Undo()(e, f);
    expect(f.text, 'd👩‍👩‍👦‍👦f\nghi\n');
    const Undo()(e, f);
    expect(f.text, 'abc\nd👩‍👩‍👦‍👦f\nghi\n');
  });

  test('redo', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'hello world\n123\n';
    e.input('dw');
    expect(f.text, 'world\n123\n');
    e.input('u');
    expect(f.text, 'hello world\n123\n');
    e.input('U');
    expect(f.text, 'world\n123\n');
    e.input('dd');
    expect(f.text, '123\n');
    e.input('u');
    expect(f.text, 'world\n123\n');
    e.input('U');
    expect(f.text, '123\n');
  });

  test('undo restores visual mode and selection', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'hello world\n';
    f.cursor = 0;

    // Enter visual mode and select 'hello'
    e.input('v'); // enter visual mode
    expect(f.mode, Mode.visual);
    e.input('llll'); // extend selection to cover 'hello'

    // Selection should now span 'hello' (0 to 4)
    expect(f.selection.start, 0);
    expect(f.selection.end, 4);

    // Delete selection
    e.input('d');
    expect(f.text, ' world\n');
    expect(f.mode, Mode.normal);

    // Undo should restore visual mode and selection
    e.input('u');
    expect(f.text, 'hello world\n');
    expect(f.mode, Mode.visual);
    expect(f.selection.start, 0);
    expect(f.selection.end, 4);
  });

  test('undo from normal mode operator stays in normal mode', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'hello world\n';
    f.cursor = 0;

    // Delete word using operator+motion (normal mode)
    e.input('dw');
    expect(f.text, 'world\n');
    expect(f.mode, Mode.normal);

    // Undo should stay in normal mode
    e.input('u');
    expect(f.text, 'hello world\n');
    expect(f.mode, Mode.normal);
  });

  test('delete last newline undo should not create extra newline', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'a\n';
    f.cursor = 0; // at 'a' - normal mode cursor can't be on newline
    e.input('xu');
    expect(f.text, 'a\n');
    expect(f.cursor, 0);
  });

  test('delete newline at end of file', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\ndef\n\n';
    // Empty line starts at offset 8
    f.cursor = 8;
    e.input('dd');
    expect(f.text, 'abc\ndef\n');
    expect(f.lineNumber(f.cursor), 1);
  });

  group('modified', () {
    test('after undo past the save and a different edit', () {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      final f = e.file;
      f.text = 'abc\n';
      e.input('x');
      f.setSavepoint();
      e.input('u');
      e.input('lx');
      expect(f.text, 'ac\n');
      expect(f.modified, isTrue);
      // The saved state is gone from redo too.
      e.input('u');
      expect(f.modified, isTrue);
    });

    test('after an edit that drops the oldest undo step', () {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
        config: const Config(maxNumUndo: 2),
      );
      final f = e.file;
      f.text = 'abcdef\n';
      e.input('xx');
      f.setSavepoint();
      e.input('x');
      expect(f.modified, isTrue);
      e.input('u');
      expect(f.modified, isFalse);
    });

    test('once undo can no longer reach the saved state', () {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
        config: const Config(maxNumUndo: 2),
      );
      final f = e.file;
      f.text = 'abcdef\n';
      e.input('x');
      f.setSavepoint();
      e.input('xxx');
      e.input('uu');
      expect(f.text, 'cdef\n');
      expect(f.modified, isTrue);
    });

    test('undo and redo back to the save', () {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      final f = e.file;
      f.text = 'abc\n';
      e.input('x');
      f.setSavepoint();
      e.input('u');
      expect(f.modified, isTrue);
      e.input('U');
      expect(f.modified, isFalse);
    });
  });

  group('insertFile', () {
    test('reports a file that is not UTF-8 instead of throwing', () {
      final dir = Directory.systemTemp.createTempSync('vid_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/binary';
      File(path).writeAsBytesSync([0xff, 0xfe, 0xc3]);
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      final f = e.file;
      f.text = 'abc\n';
      final result = f.insertFile(e, path);
      expect(result.hasError, isTrue);
      expect(f.text, 'abc\n');
    });

    test('undo restores the text and the cursor', () {
      final dir = Directory.systemTemp.createTempSync('vid_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/part';
      File(path).writeAsStringSync('xyz\n');
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      final f = e.file;
      f.text = 'abc\ndef\n';
      f.cursor = 4;
      f.insertFile(e, path);
      expect(f.text, 'abc\nxyz\ndef\n');
      e.input('u');
      expect(f.text, 'abc\ndef\n');
      expect(f.cursor, 4);
    });
  });
}

/// Line index of [f] as (start, end) pairs.
List<(int, int)> _index(FileBuffer f) => [
  for (final line in f.lines) (line.start, line.end),
];

/// Line index built from scratch for [text].
List<(int, int)> _fullIndex(String text) => _index(FileBuffer(text: text));

void _expectIndexAfter(String text, int start, int end, String newText) {
  final f = FileBuffer(text: text);
  f.replace(start, end, newText, undo: false);
  expect(
    _index(f),
    _fullIndex(f.text),
    reason:
        'replace($start, $end, ${newText.replaceAll('\n', r'\n')}) '
        'in ${text.replaceAll('\n', r'\n')}',
  );
}

void _lineIndexTests() {
  group('updateText keeps the line index', () {
    const text = 'ab\ncd\n\nef\n';
    test('insert inside a line', () => _expectIndexAfter(text, 1, 1, 'X'));
    test('insert a newline', () => _expectIndexAfter(text, 1, 1, '\n'));
    test('insert at a line start', () => _expectIndexAfter(text, 3, 3, 'X'));
    test(
      'insert lines at a line start',
      () => _expectIndexAfter(text, 3, 3, 'X\nY\n'),
    );
    test(
      'insert before the final newline',
      () => _expectIndexAfter(text, 9, 9, 'X'),
    );
    test(
      'insert after the final newline',
      () => _expectIndexAfter(text, 10, 10, 'X\n'),
    );
    test(
      'delete a newline (join lines)',
      () => _expectIndexAfter(text, 2, 3, ''),
    );
    test('delete an empty line', () => _expectIndexAfter(text, 6, 7, ''));
    test('delete across lines', () => _expectIndexAfter(text, 1, 8, ''));
    test(
      'replace across lines with lines',
      () => _expectIndexAfter(text, 1, 8, '1\n2\n3'),
    );
    test('delete the last line', () => _expectIndexAfter(text, 7, 10, ''));
    test('delete everything', () => _expectIndexAfter(text, 0, 10, ''));
    test('replace everything', () => _expectIndexAfter(text, 0, 10, 'z\n'));

    test('random edits', () {
      final random = Random(42);
      const pieces = ['', 'a', 'bc', '\n', 'x\n', '\n\n', 'y\nz', 'é😀\n'];
      final f = FileBuffer(text: 'one\ntwo\n\nthree\n');
      for (var i = 0; i < 2000; i++) {
        // before the final newline, where the cursor can be
        final start = random.nextInt(f.text.length);
        final end = start + random.nextInt(f.text.length - start + 1);
        final newText = pieces[random.nextInt(pieces.length)];
        f.replace(start, end, newText, undo: false);
        expect(_index(f), _fullIndex(f.text), reason: 'edit $i');
      }
    });
  });
}
