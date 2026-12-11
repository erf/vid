import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';
import 'package:vid/modes.dart';
import 'package:vid/popup/buffer_selector.dart';
import 'package:vid/popup/popup.dart';

void main() {
  test('label is the path relative to the working directory', () {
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
    expect(items[0].label, '> 1. lib/a/b.dart');
    expect(items[1].label, '  2. c.dart');
    expect(items[2].label, '  3. /elsewhere/d.dart');
    // The number and directories are muted
    expect(items[0].dimLength, '> 1. lib/a/'.length);
    expect(items[1].dimLength, '  2. '.length);
  });

  test('closing a popup shown over the selector goes back to normal mode', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    BufferSelector.show(e);
    // E.g. an LSP reply that arrives while the selector is open
    e.showPopup(
      PopupState.create(
        title: 'References',
        items: [PopupItem(label: 'a', value: 1)],
      ),
    );
    e.closePopup();
    expect(e.popup, isNull);
    expect(e.file.mode, Mode.normal);
  });
}
