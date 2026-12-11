import 'dart:io';

import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/command.dart';
import 'package:vid/config.dart';
import 'package:vid/line_edit/line_edit_actions.dart';
import 'package:vid/editor.dart';

void main() {
  test('substitute should delete the first occurrence of a pattern', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'hello world\n';
    f.cursor = 0;
    const CmdSubstitute()(e, f, ['s/l//']);
    expect(f.text, equals('helo world\n'));
  });

  test('substitute should replace the first occurrence of a pattern', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'hello world\n';
    f.cursor = 0;
    const CmdSubstitute()(e, f, ['s/world/friend/']);
    expect(f.text, equals('hello friend\n'));
  });

  test('substitute should replace multiple occurrences of a pattern', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'this is fun fun fun\n';
    f.cursor = 0;
    const CmdSubstitute()(e, f, ['s/fun/cool/g']);
    expect(f.text, equals('this is cool cool cool\n'));
  });

  test('search should find the first occurrence of a pattern', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'hello world\n';
    f.cursor = 0;
    e.input('/world\n');
    expect(f.cursor, 6); // 'world' starts at offset 6
  });

  test(':s with g and replacement containing pattern terminates', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'a a\n';
    f.cursor = 0;
    e.input(':s/a/ba/g\n');
    expect(f.text, 'ba ba\n');
    e.input('u');
    expect(f.text, 'a a\n');
  });

  test(':s without pattern shows usage and does not throw', () {
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final f = e.file;
    f.text = 'abc\n';
    f.cursor = 0;
    e.input(':s\n');
    expect(f.text, 'abc\n');
  });

  group('tab completion', () {
    Editor editor(String input) {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      e.input(':$input\t');
      return e;
    }

    test('completes unique prefix', () {
      final e = editor('selc');
      expect(e.file.input.lineEdit, 'selclear');
    });

    test('extends to longest common prefix', () {
      final e = editor('se');
      expect(e.file.input.lineEdit, 'sel');
    });

    test('lists matches when prefix cannot be extended', () {
      final e = editor('sel');
      expect(e.file.input.lineEdit, 'sel');
      expect(e.message?.text, '[sel] selclear select');
    });

    test('tab again cycles through matches', () {
      final e = editor('d');
      expect(e.file.input.lineEdit, 'd');
      e.input('\t');
      expect(e.file.input.lineEdit, 'da');
      expect(e.message?.text, 'd [da] diagnostics');
      e.input('\t');
      expect(e.file.input.lineEdit, 'diagnostics');
      e.input('\t');
      expect(e.file.input.lineEdit, 'd');
    });

    test('takes first match when input is not a command', () {
      final e = editor('');
      expect(e.file.input.lineEdit, 'b');
    });

    test('typing after cycling starts a new completion', () {
      final e = editor('d');
      e.input('\t'); // da
      e.input(Keys.backspace); // d
      e.input('i\t');
      expect(e.file.input.lineEdit, 'diagnostics');
    });

    test('reports no match', () {
      final e = editor('zz');
      expect(e.file.input.lineEdit, 'zz');
      expect(e.message?.text, contains('No matching command'));
    });

    test('does not complete arguments', () {
      final e = editor('e fo');
      expect(e.file.input.lineEdit, 'e fo');
    });

    test('completed command executes', () {
      final e = editor('charw');
      e.input('\n');
      expect(e.config.wrapMode, WrapMode.char);
    });
  });

  group('command line arguments', () {
    test('name only', () {
      expect(LineEditCommand.parseArgs('w'), ['w']);
      expect(LineEditCommand.parseArgs('  w  '), ['w']);
    });

    test('rest of the line is one argument', () {
      expect(LineEditCommand.parseArgs('e my file.txt'), ['e', 'my file.txt']);
    });

    test('extra spaces before the argument are skipped', () {
      expect(LineEditCommand.parseArgs('e   file.txt '), ['e', 'file.txt']);
    });

    test(':w writes to a path with spaces', () async {
      final dir = Directory.systemTemp.createTempSync('vid_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/my file.txt';
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      e.file.text = 'abc\n';
      e.input(':w $path');
      e.input(Keys.newline);
      // Saving is async
      final file = File(path);
      for (var i = 0; i < 100 && !file.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(file.readAsStringSync(), 'abc\n');
    });
  });
}
