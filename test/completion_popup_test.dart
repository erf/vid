import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/action/completion_actions.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';
import 'package:vid/modes.dart';
import 'package:vid/popup/popup.dart';

/// Editor in insert mode on [text], with the cursor at `|`, and the
/// completion popup open.
Editor complete(
  String text, [
  List<String> labels = const ['print', 'printError', 'private'],
]) {
  final e = Editor(
    terminal: TestTerminal(width: 80, height: 24),
    redraw: false,
  );
  final f = e.file;
  f.text = text.replaceFirst('|', '');
  f.cursor = text.indexOf('|');
  f.setMode(e, .insert);
  const ShowCompletion().showCompletionPopup(e, f, [
    for (final l in labels) PopupItem(label: l, value: l),
  ]);
  return e;
}

List<String> labels(Editor e) => e.popup!.items.map((i) => i.label).toList();

/// Last cursor position written to the terminal, as (x, y).
(int, int) lastCursor(Editor e) {
  final output = (e.terminal as TestTerminal).output.toString();
  final m = RegExp(r'\x1b\[(\d+);(\d+)H').allMatches(output).last;
  return (int.parse(m.group(2)!), int.parse(m.group(1)!));
}

void main() {
  test('opens filtered by the word before the cursor', () {
    final e = complete('pri|\n', ['print', 'private', 'other']);
    expect(e.file.mode, Mode.popup);
    expect(labels(e), ['print', 'private']);
  });

  test('keeps server items when the word matches none of them', () {
    final e = complete('xyz|\n', ['print', 'private']);
    expect(labels(e), ['print', 'private']);
  });

  test('typing word characters goes into the buffer and narrows', () {
    final e = complete('pri|\n');
    e.input('n');
    expect(e.file.text, 'prin\n');
    expect(e.file.cursor, 4);
    expect(labels(e), ['print', 'printError']);
    e.input('tE');
    expect(e.file.text, 'printE\n');
    expect(labels(e), ['printError']);
  });

  test('Enter replaces the word with the selected item', () {
    final e = complete('x pri|\n');
    e.input('n');
    e.input(Keys.tab);
    e.input(Keys.newline);
    expect(e.file.text, 'x printError\n');
    expect(e.file.cursor, 12);
    expect(e.popup, isNull);
    expect(e.file.mode, Mode.insert);
  });

  test('Backspace deletes from the buffer and widens', () {
    final e = complete('prin|\n');
    expect(labels(e), ['print', 'printError']);
    e.input(Keys.backspace);
    expect(e.file.text, 'pri\n');
    expect(labels(e), ['print', 'printError', 'private']);
  });

  test('Backspace with no word before cursor closes and deletes', () {
    final e = complete('a.|\n');
    e.input(Keys.backspace);
    expect(e.popup, isNull);
    expect(e.file.mode, Mode.insert);
    expect(e.file.text, 'a\n');
  });

  test('other text closes the popup and is inserted', () {
    final e = complete('pri|\n');
    e.input('(');
    expect(e.popup, isNull);
    expect(e.file.mode, Mode.insert);
    expect(e.file.text, 'pri(\n');
  });

  test('typing a word with no matches closes the popup', () {
    final e = complete('pri|\n');
    e.input('x');
    expect(e.popup, isNull);
    expect(e.file.mode, Mode.insert);
    expect(e.file.text, 'prix\n');
  });

  test('Esc closes and keeps what was typed', () {
    final e = complete('pri|\n');
    e.input('n');
    e.input(Keys.escape);
    expect(e.popup, isNull);
    expect(e.file.mode, Mode.insert);
    expect(e.file.text, 'prin\n');
  });

  test('editing keys close the popup and act as in insert mode', () {
    for (final (key, after) in [
      (Keys.arrowLeft, 'pr|i\n'),
      (Keys.ctrlA, '|pri\n'),
      (Keys.delete, 'pri|\n'),
      (Keys.ctrlW, '|\n'),
    ]) {
      final e = complete('pri|\n');
      e.input(key);
      expect(e.popup, isNull, reason: after);
      expect(e.file.mode, Mode.insert);
      final f = e.file;
      expect(f.text.replaceRange(f.cursor, f.cursor, '|'), after);
    }
  });

  test('paste closes the popup and goes into the buffer', () {
    final e = complete('pri|\n');
    e.input('\x1b[200~nt(x)\x1b[201~');
    expect(e.popup, isNull);
    expect(e.file.text, 'print(x)\n');
  });

  test('popup is drawn below the cursor, sized to the items', () {
    final e = complete('pri|\n');
    e.draw();
    final r = e.renderer.popupRenderer;
    expect(r.popupTop, 1); // row below the cursor (0-based)
    expect(r.popupBottom - r.popupTop, 4); // header + 3 items
    expect(r.popupRight - r.popupLeft, lessThan(30));
  });

  test('popup is drawn above the cursor near the bottom', () {
    final e = complete('${'x\n' * 20}pri|\n${'x\n' * 10}');
    e.draw();
    final r = e.renderer.popupRenderer;
    final (_, y) = lastCursor(e);
    expect(y, 21);
    expect(r.popupBottom, y - 1); // ends on the row above the cursor
  });

  test('buffer cursor stays visible while the popup is open', () {
    final e = complete('pri|\n');
    e.closePopup();
    e.draw();
    final withoutPopup = lastCursor(e);
    const ShowCompletion().showCompletionPopup(e, e.file, [
      const PopupItem(label: 'print', value: 'print'),
    ]);
    e.draw();
    expect(lastCursor(e), withoutPopup);
  });
}
