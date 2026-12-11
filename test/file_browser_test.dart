import 'dart:io';

import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/popup/file_browser.dart';

void main() {
  test('labels are paths relative to the scanned directory', () async {
    final dir = Directory.systemTemp.createTempSync('vid_browser');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/b.txt').writeAsStringSync('b\n');
    Directory('${dir.path}/sub').createSync();
    File('${dir.path}/sub/a.txt').writeAsStringSync('a\n');

    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    FileBrowser.show(e, dir.path);
    while (e.popup?.title != 'Files') {
      await Future<void>.delayed(Duration.zero);
    }
    final items = e.popup!.items;
    expect([for (final i in items) i.label], ['sub/a.txt', 'b.txt']);
    // The directory is muted
    expect(items[0].dimLength, 'sub/'.length);
  });
}
