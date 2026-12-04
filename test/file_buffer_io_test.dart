import 'dart:io';

import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';

void main() {
  group('toAbsolutePath', () {
    test('normalizes ../ segments', () {
      final normal = FileBufferIo.toAbsolutePath('/a/b/c/test.txt');
      final withDotDot = FileBufferIo.toAbsolutePath('/a/b/../b/c/test.txt');

      expect(withDotDot, normal);
      expect(withDotDot.contains('..'), isFalse);
    });

    test('normalizes multiple ../ segments', () {
      final normal = FileBufferIo.toAbsolutePath('/a/b/test.txt');
      final withDotDot = FileBufferIo.toAbsolutePath('/a/b/c/d/../../test.txt');

      expect(withDotDot, normal);
    });

    test('normalizes ./ segments', () {
      final normal = FileBufferIo.toAbsolutePath('/a/b/test.txt');
      final withDot = FileBufferIo.toAbsolutePath('/a/./b/./test.txt');

      expect(withDot, normal);
    });

    test(
      'different relative paths to same file produce same absolute path',
      () {
        // Simulates: opening /projects/vid/lib/editor.dart from two directories
        final fromVid = FileBufferIo.toAbsolutePath(
          '/projects/vid/lib/editor.dart',
        );
        final fromProjects = FileBufferIo.toAbsolutePath(
          '/projects/vid/../vid/lib/editor.dart',
        );

        expect(fromProjects, fromVid);
      },
    );
  });

  group('save', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('vid_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test(':w with a new name gives the buffer that name', () async {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      final f = e.file;
      final path = '${dir.resolveSymbolicLinksSync()}/new.txt';
      e.input('ihi\x1b');
      e.input(':w $path\n');
      await pumpEventQueue();
      expect(File(path).readAsStringSync(), 'hi\n');
      expect(f.path, path);
      expect(f.absolutePath, path);
      expect(f.modified, isFalse);
    });

    test('a failed write keeps the name and the changes', () {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      final f = e.file;
      e.input('ihi\x1b');
      final result = f.save(e, '${dir.path}/missing/new.txt');
      expect(result.hasError, isTrue);
      expect(f.path, isNull);
      expect(f.modified, isTrue);
    });
  });

  group('relativePath', () {
    test('is relative inside the working directory', () {
      final f = FileBuffer(absolutePath: '/a/b/c.txt', cwd: '/a');
      expect(f.relativePath, 'b/c.txt');
    });

    test('is absolute in a directory that starts with the same name', () {
      final f = FileBuffer(absolutePath: '/a/bc/file.txt', cwd: '/a/b');
      expect(f.relativePath, '/a/bc/file.txt');
    });

    test('works with / as the working directory', () {
      final f = FileBuffer(absolutePath: '/a/b.txt', cwd: '/');
      expect(f.relativePath, 'a/b.txt');
    });
  });
}
