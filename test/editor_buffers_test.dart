import 'dart:io';

import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';
import 'package:vid/text_op.dart';

void makeModified(FileBuffer f) {
  f.text = 'changed\n';
  f.pushUndo(UndoGroup([]), 100);
}

void main() {
  late Editor e;

  setUp(() {
    e = Editor(terminal: TestTerminal(width: 80, height: 24), redraw: false);
    e.file.text = 'initial\n';
  });

  test('starts with one buffer, current is first', () {
    expect(e.bufferCount, 1);
    expect(e.file.text, 'initial\n');
    expect(e.currentBufferIndex, 0);
  });

  test('switchBuffer changes current', () {
    e.buffers.add(FileBuffer(text: 'second\n'));
    e.switchBuffer(1);
    expect(e.currentBufferIndex, 1);
    expect(e.file.text, 'second\n');
  });

  test('switchBuffer ignores out-of-range index', () {
    e.switchBuffer(5);
    expect(e.currentBufferIndex, 0);
  });

  test('nextBuffer and prevBuffer wrap around', () {
    e.buffers.add(FileBuffer(text: 'b\n'));
    e.buffers.add(FileBuffer(text: 'c\n'));
    e.nextBuffer();
    expect(e.currentBufferIndex, 1);
    e.nextBuffer();
    expect(e.currentBufferIndex, 2);
    e.nextBuffer(); // wraps to 0
    expect(e.currentBufferIndex, 0);
    e.prevBuffer(); // wraps to last
    expect(e.currentBufferIndex, 2);
  });

  test('nextBuffer and prevBuffer are no-ops with a single buffer', () {
    e.nextBuffer();
    e.prevBuffer();
    expect(e.currentBufferIndex, 0);
  });

  test('closeBuffer refuses modified buffer without force', () {
    e.buffers.add(FileBuffer(text: 'b\n'));
    makeModified(e.file);
    e.closeBuffer(0);
    expect(e.bufferCount, 2);
    expect(e.message?.text, contains('unsaved changes'));
    e.closeBuffer(0, force: true);
    expect(e.bufferCount, 1);
  });

  test('closeBuffer adjusts current index when closing earlier buffer', () {
    e.buffers.add(FileBuffer(text: 'b\n'));
    e.buffers.add(FileBuffer(text: 'c\n'));
    e.switchBuffer(2);
    e.closeBuffer(0);
    expect(e.currentBufferIndex, 1); // shifted down
    expect(e.file.text, 'c\n');
  });

  test('closeBuffer clamps current index when closing last in list', () {
    e.buffers.add(FileBuffer(text: 'b\n'));
    e.switchBuffer(1);
    e.closeBuffer(1);
    expect(e.currentBufferIndex, 0);
    expect(e.file.text, 'initial\n');
  });

  test('unsavedBufferCount tracks modified buffers', () {
    expect(e.unsavedBufferCount, 0);
    makeModified(e.file);
    expect(e.unsavedBufferCount, 1);
  });

  group('loadFile', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('vid_editor_buffers_test');
      e = Editor(terminal: TestTerminal(width: 80, height: 24), redraw: false);
      File('${tmp.path}/a.txt').writeAsStringSync('hello\n');
    });

    tearDown(() {
      tmp.deleteSync(recursive: true);
    });

    test('replaces untouched buffer', () {
      final result = e.loadFile('${tmp.path}/a.txt');
      expect(result.hasError, isFalse);
      expect(e.bufferCount, 1); // replaced, not added
      expect(e.file.text, 'hello\n');
    });

    test('loading same file twice returns existing buffer', () {
      final first = e.loadFile('${tmp.path}/a.txt').value!;
      e.buffers.add(FileBuffer(text: 'other\n'));
      e.switchBuffer(1);
      final second = e.loadFile('${tmp.path}/a.txt').value!;
      expect(identical(first, second), isTrue);
      expect(e.currentBufferIndex, 0);
    });

    test('adds new buffer when current is modified', () {
      makeModified(e.file);
      e.loadFile('${tmp.path}/a.txt');
      expect(e.bufferCount, 2);
      expect(e.currentBufferIndex, 1); // switched to new buffer
    });

    test('switchTo: false keeps current buffer', () {
      makeModified(e.file);
      e.loadFile('${tmp.path}/a.txt', switchTo: false);
      expect(e.currentBufferIndex, 0);
      expect(e.bufferCount, 2);
    });

    test('returns error for missing file', () {
      final result = e.loadFile('${tmp.path}/nope.txt');
      expect(result.hasError, isTrue);
    });

    test('createIfNotExists opens missing file without creating it', () {
      final path = '${tmp.path}/new.txt';
      final result = e.loadFile(path, createIfNotExists: true);
      expect(result.hasError, isFalse);
      expect(e.file.path, path);
      expect(e.file.text, '\n');
      expect(File(path).existsSync(), isFalse);
    });

    test(':e on missing file opens it and :w creates it', () async {
      final path = '${tmp.path}/new.txt';
      e.input(':e $path\n');
      expect(e.file.path, path);
      e.input('ihi\x1b:w\n');
      await Future<void>.delayed(Duration.zero);
      expect(File(path).readAsStringSync(), 'hi\n');
    });
  });

  group(':new', () {
    test('adds an empty buffer and switches to it', () {
      e.input(':new\n');
      expect(e.bufferCount, 2);
      expect(e.currentBufferIndex, 1);
      expect(e.file.path, isNull);
      expect(e.file.text, '\n');
      expect(e.buffers[0].text, 'initial\n');
    });

    test('with a file works like :e', () {
      final tmp = Directory.systemTemp.createTempSync('vid_new_test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final path = '${tmp.path}/b.txt';
      File(path).writeAsStringSync('b\n');
      makeModified(e.file);
      e.input(':new $path\n');
      expect(e.bufferCount, 2);
      expect(e.file.text, 'b\n');
    });
  });
}
