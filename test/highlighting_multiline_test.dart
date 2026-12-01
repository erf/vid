import 'package:test/test.dart';
import 'package:vid/highlighting/languages/bash_tokenizer.dart';
import 'package:vid/highlighting/languages/c_tokenizer.dart';
import 'package:vid/highlighting/languages/dart_tokenizer.dart';
import 'package:vid/highlighting/languages/lua_tokenizer.dart';
import 'package:vid/highlighting/languages/markdown_tokenizer.dart';
import 'package:vid/highlighting/tokenizer.dart';

void main() {
  test('line right after closing fence is outside code block', () {
    const text = '```\ncode\n```\nafter\n';
    final start = text.indexOf('after');
    expect(MarkdownTokenizer().findMultiline(text, start), isNull);
  });
  test('line inside fence is inside code block', () {
    const text = '```\ncode\n```\nafter\n';
    expect(MarkdownTokenizer().findMultiline(text, 4), isNotNull);
  });

  group('bash heredoc', () {
    test('real heredoc', () {
      const text = 'cat <<EOF\nhello\nEOF\necho\n';
      expect(BashTokenizer().findMultiline(text, 10)?.delimiter, 'EOF');
      expect(BashTokenizer().findMultiline(text, text.indexOf('echo')), isNull);
    });
    test('quoted delimiter', () {
      const text = 'cat <<"END"\nhello\nEND\n';
      expect(BashTokenizer().findMultiline(text, 12)?.delimiter, 'END');
    });
    test(
      'arithmetic shift / here-string / comment / string are not heredocs',
      () {
        for (final line in [
          r'x=$((1<<2))',
          'cat <<<word',
          '# see <<EOF',
          'echo "<<EOF"',
        ]) {
          final text = '$line\nnext\n';
          expect(
            BashTokenizer().findMultiline(text, line.length + 1),
            isNull,
            reason: line,
          );
        }
      },
    );
  });
  group('lua long strings', () {
    test('real long string', () {
      const text = 'x = [[\nabc\n]]\ny\n';
      expect(LuaTokenizer().findMultiline(text, 7)?.delimiter, ']]');
      expect(LuaTokenizer().findMultiline(text, text.indexOf('y')), isNull);
    });
    test('[[ in line comment or short string is ignored', () {
      for (final line in ['-- see a[[b', 'x = "[["', "x = '[[' "]) {
        final text = '$line\nnext\n';
        expect(
          LuaTokenizer().findMultiline(text, line.length + 1),
          isNull,
          reason: line,
        );
      }
    });
    test('long comment', () {
      const text = '--[[\nabc\n]]\n';
      final m = LuaTokenizer().findMultiline(text, 5);
      expect(m?.isRaw, true);
    });
  });
  group('findMultiline memo', () {
    // After each edit, the memoized result must equal a full scan from 0
    // at every line start.
    void check(Tokenizer tk, String text, List<(int, int, String)> edits) {
      void compareAll(String t) {
        for (var i = 0; i < t.length; i++) {
          if (i != 0 && t[i - 1] != '\n') continue;
          final memo = tk.findMultiline(t, i);
          final full = tk.scanMultiline(t, 0, i);
          final reason = 'offset $i in ${t.replaceAll('\n', r'\n')}';
          expect(memo?.delimiter, full?.delimiter, reason: reason);
          expect(memo?.isComment, full?.isComment, reason: reason);
        }
      }

      var t = text;
      compareAll(t);
      for (final (start, end, insert) in edits) {
        t = t.replaceRange(start, end, insert);
        compareAll(t);
      }
    }

    test('C block comments opened and closed by edits', () {
      const text = 'a\n/* x\ny */\nb\nc\n"s"\nd\n';
      check(CTokenizer(), text, [
        (9, 11, ''), // remove '*/': comment now runs to the end
        (0, 0, '/*\n'), // open a comment at the top
        (0, 3, ''), // and remove it again
        (9, 9, '*/'), // close the comment again
      ]);
    });

    test('Dart triple-quoted strings', () {
      const text = "x\nvar s = '''\nabc\n''';\ny\nz\n";
      check(DartTokenizer(), text, [(14, 18, ''), (2, 2, '/*\n'), (2, 5, '')]);
    });
  });
}
