import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';
import 'package:vid/popup/buffer_selector.dart';

void main() {
  test('detail is the directory relative to the working directory', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final cwd = e.workingDirectory;
    e.buffers[0] = FileBuffer(absolutePath: '$cwd/lib/a/b.dart', cwd: cwd);
    e.buffers.add(FileBuffer(absolutePath: '$cwd/c.dart', cwd: cwd));
    e.buffers.add(FileBuffer(absolutePath: '/elsewhere/d.dart', cwd: cwd));
    BufferSelector.show(e);
    final items = e.popup!.items;
    expect(items[0].label, contains('b.dart'));
    expect(items[0].detail, 'lib/a');
    expect(items[1].detail, isNull);
    expect(items[2].detail, '/elsewhere');
  });
}
