import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/lsp/lsp_protocol.dart';
import 'package:vid/lsp/references_popup.dart';

void main() {
  final e = Editor(
    terminal: TestTerminal(width: 80, height: 24),
    redraw: false,
  );
  final cwd = e.workingDirectory;

  LspLocation location(String path) =>
      LspLocation(uri: fileUri(path), line: 0, character: 0);

  test('label has the path relative to the working directory', () {
    final items = buildLocationItems(e, [location('$cwd/lib/a/b.dart')]);
    expect(items.single.label, 'lib/a/b.dart:1');
    expect(items.single.detail, isNull);
  });

  test('directories in the label are muted', () {
    final items = buildLocationItems(e, [location('$cwd/lib/a/b.dart')]);
    expect(items.single.dimLength, 'lib/a/'.length);
  });

  test('label has the absolute path outside the working directory', () {
    final items = buildLocationItems(e, [location('/elsewhere/x/y/z.dart')]);
    expect(items.single.label, '/elsewhere/x/y/z.dart:1');
  });
}
