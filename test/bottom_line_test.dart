import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/message.dart';
import 'package:vid/string_ext.dart';

final _escape = RegExp(r'\x1b(\[[0-9;?]*[A-Za-z]|\][^\x07]*\x07)');
final _cursorTo = RegExp(r'\x1b\[(\d+);(\d+)H');

void main() {
  Editor editor({int width = 10}) {
    final e = Editor(
      terminal: TestTerminal(width: width, height: 6),
      redraw: false,
    );
    e.file.text = 'x\n';
    return e;
  }

  String draw(Editor e) {
    e.draw();
    return (e.terminal as TestTerminal).takeOutput();
  }

  /// Text written after each cursor move to column 1 of row [row].
  List<String> textAt(String out, int row) => [
    for (final m in RegExp(
      '\\x1b\\[$row;1H((?:[^\\x1b]|\\x1b\\[[0-9;]*m)*)',
    ).allMatches(out))
      m[1]!.replaceAll(_escape, ''),
  ];

  test('message lines wrap by rendered width', () {
    final e = editor();
    e.showMessage(Message.info('你好世界你好世界你好'));
    final out = draw(e);
    // 10 wide chars = 20 columns, 8 columns per line plus padding.
    expect(textAt(out, 3), [' 你好世界 ']);
    expect(textAt(out, 4), [' 你好世界 ']);
    expect(textAt(out, 5), [' 你好 ']);
  });

  test('message lines prefer to break at a space', () {
    final e = editor();
    e.showMessage(Message.info('abcde fghijk'));
    final out = draw(e);
    expect(textAt(out, 4), [' abcde ']);
    expect(textAt(out, 5), [' fghijk ']);
  });

  test('long command line scrolls to keep the cursor on screen', () {
    final e = editor();
    e.input(':${'a' * 20}');
    final out = draw(e);
    final bottom = textAt(out, 6).last;
    expect(bottom.renderLength(), lessThan(10));
    expect(bottom, 'a' * 8);
    final cursor = _cursorTo.allMatches(out).last;
    expect((cursor[1], cursor[2]), ('6', '9'));
  });
}
