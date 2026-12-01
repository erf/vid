import 'dart:io';

import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/cursor_positions.dart';
import 'package:vid/file_buffer/file_buffer.dart';

void main() {
  late Directory tmp;
  late String path;
  final terminal = TestTerminal(width: 80, height: 24);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('vid_cursor_positions_test');
    path = '${tmp.path}/cache/cursor_positions';
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  FileBuffer buffer(String absolutePath) =>
      FileBuffer(text: 'abc\ndef\n', absolutePath: absolutePath);

  test('round-trips positions, including paths with commas', () {
    final c = CursorPositions(path);
    c.remember(buffer('/a.txt')..cursor = 2);
    c.remember(buffer('/x,y.txt')..cursor = 5);
    c.save();

    final loaded = CursorPositions(path)..load();
    final a = buffer('/a.txt');
    final xy = buffer('/x,y.txt');
    loaded.restore(a, terminal);
    loaded.restore(xy, terminal);

    expect(a.cursor, 2);
    expect(xy.cursor, 5);
  });

  test('skips malformed lines instead of dropping everything', () {
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('garbage\n/a.txt,nope\n,3\n/b.txt,4\n');

    final c = CursorPositions(path)..load();
    final b = buffer('/b.txt');
    c.restore(b, terminal);

    expect(b.cursor, 4);
  });

  test('cursor at 0 forgets the file', () {
    final c = CursorPositions(path);
    c.remember(buffer('/a.txt')..cursor = 2);
    c.remember(buffer('/a.txt'));
    c.save();

    expect(File(path).readAsStringSync(), '');
  });

  test('missing file loads as empty', () {
    final c = CursorPositions(path)..load();
    final a = buffer('/a.txt');
    c.restore(a, terminal);

    expect(a.cursor, 0);
  });
}
