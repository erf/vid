import 'package:test/test.dart';
import 'package:vid/highlighting/languages/bash_tokenizer.dart';
import 'package:vid/highlighting/languages/c_tokenizer.dart';
import 'package:vid/highlighting/languages/css_tokenizer.dart';
import 'package:vid/highlighting/languages/dart_tokenizer.dart';
import 'package:vid/highlighting/languages/go_tokenizer.dart';
import 'package:vid/highlighting/languages/javascript_tokenizer.dart';
import 'package:vid/highlighting/languages/lua_tokenizer.dart';
import 'package:vid/highlighting/languages/markdown_tokenizer.dart';
import 'package:vid/highlighting/languages/swift_tokenizer.dart';
import 'package:vid/highlighting/languages/xml_tokenizer.dart';
import 'package:vid/highlighting/token.dart';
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
    test('indented <<- delimiter ends the here-doc in the range', () {
      const text = 'cat <<-EOF\n\thello\n\tEOF\necho\n';
      final hello = text.indexOf('\thello');
      final tokens = BashTokenizer().tokenize(text, hello, text.length);
      expect(tokens.first.type, TokenType.string);
      expect(tokens.first.end, text.indexOf('\tEOF'));
      final echo = text.indexOf('echo');
      expect(tokens.any((t) => t.start == echo), true);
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
      expect(LuaTokenizer().coveringTokenStart(text, 7), 4);
      final y = text.indexOf('y');
      expect(LuaTokenizer().coveringTokenStart(text, y), isNull);
    });
    test('[[ in line comment or short string is ignored', () {
      for (final line in ['-- see a[[b', 'x = "[["', "x = '[[' "]) {
        final text = '$line\nnext\n';
        expect(
          LuaTokenizer().coveringTokenStart(text, line.length + 1),
          isNull,
          reason: line,
        );
      }
    });
    test('long comment', () {
      const text = '--[[\nabc\n]]\n';
      expect(typeAt(LuaTokenizer(), text, 5), TokenType.blockComment);
    });
  });

  group('construct open above the range', () {
    test('Dart: /* inside an open triple-quoted string', () {
      const text = 's = """\n/* not a comment\nx\n""";\n';
      final x = text.indexOf('x');
      expect(typeAt(DartTokenizer(), text, x), TokenType.string);
    });
    test('Dart: """ inside an open block comment', () {
      const text = '/*\n """ \nx\n*/\n';
      final x = text.indexOf('x');
      expect(typeAt(DartTokenizer(), text, x), TokenType.blockComment);
    });
    test('JS: backticks inside a block comment', () {
      const text = '/**\n * uses `gh`\n * when available\n */\nx\n';
      final when = text.indexOf('when');
      expect(typeAt(JavaScriptTokenizer(), text, when), TokenType.blockComment);
    });
    test('JS: backtick in a regex literal opens no template literal', () {
      const text = 'f(/A`B/);\nconst x = 1;\n';
      final x = text.indexOf('const');
      expect(typeAt(JavaScriptTokenizer(), text, x), TokenType.keyword);
    });
    test('C: continuation line of a macro', () {
      const text = '#define F(x) \\\n  ((x) << 2)\nint y;\n';
      final cont = text.indexOf('((');
      expect(typeAt(CTokenizer(), text, cont), TokenType.macro);
    });
    test('Markdown: other fence inside an open fence', () {
      const text = '```\n~~~\nx\n';
      final x = text.indexOf('x');
      expect(MarkdownTokenizer().findMultiline(text, x)?.delimiter, '```');
    });
    test('XML: CDATA inside an open comment', () {
      const text = '<!--\n<![CDATA[\nx\n-->\n';
      final x = text.indexOf('x');
      expect(XmlTokenizer().findMultiline(text, x)?.isComment, true);
    });
  });

  test('unclosed quote does not color the next lines', () {
    const text = 'x = "abc\n/* "\nfoo\n';
    for (final tk in [DartTokenizer(), CTokenizer(), JavaScriptTokenizer()]) {
      final strings = tk
          .tokenize(text, 0, text.length)
          .where((t) => t.type == TokenType.string);
      expect(strings, isEmpty, reason: '$tk');
    }
  });

  group('same tokens from every line start', () {
    // Tokenizing from any line start (as when the viewport starts there)
    // must give the whole text's tokens from that line on, also after edits
    // (the tokenizer's memo is kept across them).
    void check(
      ScanningTokenizer tk,
      String text, [
      List<(int, int, String)> edits = const [],
    ]) {
      void compareAll(String t) {
        final full = tk.tokenize(t, 0, t.length);
        for (var i = 0; i < t.length; i++) {
          if (i != 0 && t[i - 1] != '\n') continue;
          expect(
            '${tk.tokenize(t, i, t.length)}',
            '${full.where((x) => x.end > i).toList()}',
            reason: 'offset $i in ${t.replaceAll('\n', r'\n')}',
          );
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
    test('mixed constructs per language', () {
      check(DartTokenizer(), 'a\nr"""\n/*\n"""\n"x\n/*\n*/\nb\n');
      check(CTokenizer(), '#if X \\\n  /* \\\n */\nint a; // */\n"/*"\n');
      check(CssTokenizer(), 'a {\n  /* x\n  */ color: "/*";\n}\n');
      check(GoTokenizer(), 'x := `\n/*\n`\n/* `\n*/\ny\n');
      check(JavaScriptTokenizer(), 'a = `\n\${b}\n/*`;\n/* `x` \n*/\nc\n');
      check(SwiftTokenizer(), '/* a /* b */\nc */\nlet s = """\nd\n"""\n');
      check(LuaTokenizer(), '--[==[\n]]\n]==]\ns = [[\n-- x\n]]\n');
    });
  });
}

/// Type of the token covering [offset] when tokenizing from the start of
/// its line, or null.
TokenType? typeAt(ScanningTokenizer tk, String text, int offset) {
  final lineStart = text.lastIndexOf('\n', offset - 1) + 1;
  for (final t in tk.tokenize(text, lineStart, text.length)) {
    if (t.start <= offset && offset < t.end) return t.type;
  }
  return null;
}
