import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';

void main() {
  Editor editor() {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    e.file.text = 'abc def\n';
    e.file.cursor = 0;
    return e;
  }

  test('keys of a partly typed command are pending', () {
    final e = editor();
    e.input('2');
    expect(e.file.input.pendingKeys, '2');
    e.input('d');
    expect(e.file.input.pendingKeys, '2d');
    e.input('i');
    expect(e.file.input.pendingKeys, '2di');
    e.input('w');
    expect(e.file.input.pendingKeys, '');
  });

  test('a find waiting for its target is pending', () {
    final e = editor();
    e.input('f');
    expect(e.file.input.pendingKeys, 'f');
    e.input('d');
    expect(e.file.input.pendingKeys, '');
  });

  test('escape clears pending keys', () {
    final e = editor();
    e.input('d');
    e.input(Keys.escape);
    expect(e.file.input.pendingKeys, '');
  });

  test('insert mode has no pending keys', () {
    final e = editor();
    e.input('ixy');
    expect(e.file.input.pendingKeys, '');
  });

  test('status bar shows pending keys', () {
    final e = editor();
    e.input('2d');
    e.draw();
    final out = (e.terminal as TestTerminal).takeOutput();
    expect(out, contains(' 2d  1, 1 '));
  });

  test('status bar shows the LSP server for the file', () {
    final e = editor();
    e.input('2d');
    e.renderer.draw(file: e.file, config: e.config, lspName: 'dart');
    final out = (e.terminal as TestTerminal).takeOutput();
    expect(out, contains(' 2d  dart  1, 1 '));
  });

  test('status bar shows no LSP server when there is none', () {
    final e = editor();
    e.renderer.draw(file: e.file, config: e.config);
    final out = (e.terminal as TestTerminal).takeOutput();
    expect(out, isNot(contains('dart')));
    expect(out, contains(' 1, 1 '));
  });
}
