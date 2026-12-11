import 'package:test/test.dart';
import 'package:vid/highlighting/languages/bash_tokenizer.dart';
import 'package:vid/highlighting/languages/c_tokenizer.dart';
import 'package:vid/highlighting/languages/css_tokenizer.dart';
import 'package:vid/highlighting/languages/dart_tokenizer.dart';
import 'package:vid/highlighting/languages/go_tokenizer.dart';
import 'package:vid/highlighting/languages/javascript_tokenizer.dart';
import 'package:vid/highlighting/languages/json_tokenizer.dart';
import 'package:vid/highlighting/languages/markdown_tokenizer.dart';
import 'package:vid/highlighting/languages/swift_tokenizer.dart';
import 'package:vid/highlighting/languages/typescript_tokenizer.dart';
import 'package:vid/highlighting/languages/xml_tokenizer.dart';
import 'package:vid/highlighting/languages/yaml_tokenizer.dart';
import 'package:vid/highlighting/token.dart';
import 'package:vid/highlighting/tokenizer.dart';

import 'tokenizer_helpers.dart';

/// Type of the token covering the first [word] in [text] (or its
/// [nth] occurrence), tokenizing from that line's start.
TokenType? typeOf(Tokenizer tk, String text, String word, [int nth = 0]) {
  var offset = -1;
  for (var i = 0; i <= nth; i++) {
    offset = text.indexOf(word, offset + 1);
  }
  expect(offset, isNot(-1), reason: '$word in $text');
  return typeAt(tk, text, offset);
}

/// The token starting at the first [word] in [text], tokenizing it all.
Token? tokenAt(Tokenizer tk, String text, String word) {
  final offset = text.indexOf(word);
  for (final t in tk.tokenize(text, 0, text.length)) {
    if (t.start == offset) return t;
  }
  return null;
}

void main() {
  group('Swift', () {
    test('true, false and nil are literals; Any is a type', () {
      const text = 'let a: Any = true || false ?? nil\n';
      final tk = SwiftTokenizer();
      expect(typeOf(tk, text, 'true'), TokenType.literal);
      expect(typeOf(tk, text, 'false'), TokenType.literal);
      expect(typeOf(tk, text, 'nil'), TokenType.literal);
      expect(typeOf(tk, text, 'Any'), TokenType.type);
    });
    test('member names are no keywords, except self and init', () {
      const text = 'q.default; T.self; T.init()\n';
      final tk = SwiftTokenizer();
      expect(typeOf(tk, text, 'default'), TokenType.plain);
      expect(typeOf(tk, text, 'self'), TokenType.keyword);
      expect(typeOf(tk, text, 'init'), TokenType.keyword);
    });
  });

  group('JavaScript', () {
    test('nested template literal ends where it should', () {
      const text =
          "const s = `\${xs.map((x) => `<li>\${x}</li>`).join('')}`;\n"
          'const y = 1;\n';
      final tk = JavaScriptTokenizer();
      final template = tokenAt(tk, text, '`');
      expect(template?.end, text.indexOf(';'));
      expect(typeOf(tk, text, 'const', 1), TokenType.keyword);
    });
    test('regex flags', () {
      const text = 'x = /a/dv;\n';
      final regex = tokenAt(JavaScriptTokenizer(), text, '/a');
      expect(regex?.type, TokenType.regexp);
      expect(regex?.end, text.indexOf(';'));
    });
    test('member names are no keywords', () {
      const text = 'map.get(k); p?.catch(f); m.delete(k); f(...this.a)\n';
      final tk = JavaScriptTokenizer();
      expect(typeOf(tk, text, 'get'), TokenType.plain);
      expect(typeOf(tk, text, 'catch'), TokenType.plain);
      expect(typeOf(tk, text, 'delete'), TokenType.plain);
      expect(typeOf(tk, text, 'this'), TokenType.keyword);
    });
  });

  test('TypeScript: never and unknown are types', () {
    const text = 'let a: never; let b: unknown;\n';
    final tk = TypeScriptTokenizer();
    expect(typeOf(tk, text, 'never'), TokenType.type);
    expect(typeOf(tk, text, 'unknown'), TokenType.type);
  });

  group('Dart', () {
    test('interpolation with the same quote is one string', () {
      const text =
          "final p = '\${c ? '> ' : '  '}\${i + 1}. ';\nfinal y = 1;\n";
      final tk = DartTokenizer();
      final string = tokenAt(tk, text, "'");
      expect(string?.type, TokenType.string);
      expect(string?.end, text.indexOf(';'));
      expect(typeOf(tk, text, 'final', 1), TokenType.keyword);
    });
    test('map lookup in interpolation, raw and triple-quoted strings', () {
      final tk = DartTokenizer();
      for (final s in [
        "'\${m['k']}'",
        r"r'\'",
        '"""a "b" \${"""c"""}"""',
        "'''it's'''",
      ]) {
        final text = 'x = $s;\n';
        final string = tokenAt(tk, text, s);
        expect(string?.end, text.indexOf(';'), reason: s);
      }
    });
    test('member names are no keywords', () {
      const text = "import 'a.dart' show b;\nd.show(); x..show();\n";
      final tk = DartTokenizer();
      expect(typeOf(tk, text, 'show'), TokenType.keyword);
      expect(typeOf(tk, text, 'show', 1), TokenType.plain);
      expect(typeOf(tk, text, 'show', 2), TokenType.plain);
    });
  });

  group('YAML', () {
    final tk = YamlTokenizer();
    test('an apostrophe in a plain value starts no string', () {
      const text = "description: it's a thing\nname: 'x'\n";
      expect(typeOf(tk, text, 's a thing'), isNull);
      expect(typeOf(tk, text, 'name'), TokenType.keyword);
      expect(typeOf(tk, text, "'x'"), TokenType.string);
    });
    test('quotes in quoted strings', () {
      const text = "a: 'it''s'\nb: \"x\\\"y\"\n";
      expect(tokenAt(tk, text, "'it")?.end, text.indexOf('\nb'));
      expect(tokenAt(tk, text, '"x')?.end, text.length - 1);
    });
    test('# inside a word starts no comment', () {
      const text = 'url: http://x/#a # c\n';
      expect(typeOf(tk, text, '#a'), isNull);
      expect(typeOf(tk, text, 'http'), isNull);
      expect(typeOf(tk, text, '# c'), TokenType.lineComment);
    });
    test('keys with - and .', () {
      const text = 'runs-on: x\na.b: y\n';
      expect(tokenAt(tk, text, 'runs')?.end, text.indexOf(':'));
      expect(tokenAt(tk, text, 'a.b')?.end, text.indexOf(': y'));
    });
    test('~ is null; no in no-cache is no literal', () {
      const text = 'a: ~\nb: no-cache\nc: no\n';
      expect(typeOf(tk, text, '~'), TokenType.literal);
      expect(typeOf(tk, text, 'no-'), isNull);
      expect(typeOf(tk, text, 'no\n'), TokenType.literal);
    });
  });

  group('Bash', () {
    final tk = BashTokenizer();
    test('multi-line string', () {
      const text = 'echo "a\nb\n" x\nls\n';
      expect(typeOf(tk, text, 'b'), TokenType.string);
      expect(typeOf(tk, text, 'x'), TokenType.plain);
      expect(typeOf(tk, text, 'ls'), TokenType.type);
    });
    test('here-doc body when the range starts above it', () {
      const text = 'cat <<EOF | sort\nhello\nEOF\necho\n';
      final tokens = tk.tokenize(text, 0, text.length);
      bool covered(String word, TokenType type) {
        final offset = text.indexOf(word);
        return tokens.any(
          (t) => t.type == type && t.start <= offset && offset < t.end,
        );
      }

      expect(covered('sort', TokenType.type), true);
      expect(covered('hello', TokenType.string), true);
      expect(covered('echo', TokenType.type), true);
    });
    test('<<EOF in a multi-line string is no here-doc', () {
      const text = 'echo "x\ncat <<EOF y"\nnext\n';
      expect(tk.findMultiline(text, text.indexOf('next')), isNull);
    });
    test('# inside a word, escaped quote', () {
      const text = 'curl http://x/#a; echo \\"hi\n';
      expect(typeOf(tk, text, '#a'), isNull);
      expect(typeOf(tk, text, '"hi'), isNull);
    });
    test('same types from every line start', () {
      expectSameTypesFromEveryLineStart(
        tk,
        "a=\"1\n2\" b='3\n4'\ncat <<-EOF\n\tx \"\n\tEOF\necho \$'5\n6'\nz\n",
      );
    });
  });

  group('CSS', () {
    final tk = CssTokenizer();
    test('selector with pseudo-class vs declaration without space', () {
      const text = 'a:hover {\n  color:red;\n  fill: currentColor;\n}\n';
      expect(typeOf(tk, text, 'a:'), TokenType.plain);
      expect(typeOf(tk, text, ':hover'), TokenType.keyword);
      expect(typeOf(tk, text, 'color'), TokenType.property);
      expect(typeOf(tk, text, ':red'), isNull);
      expect(typeOf(tk, text, 'red'), TokenType.number);
      expect(typeOf(tk, text, 'currentColor'), TokenType.keyword);
    });
  });

  group('C and Go', () {
    test('C: 0.5 is one number', () {
      const text = 'x = 0.5f + 0755;\n';
      expect(tokenAt(CTokenizer(), text, '0.5')?.end, text.indexOf(' +'));
      expect(typeOf(CTokenizer(), text, '0755'), TokenType.number);
    });
    test('C: character escapes', () {
      for (final c in [r"'\x41'", r"'\101'", r"'\n'", "'a'"]) {
        final text = 'c = $c;\n';
        expect(tokenAt(CTokenizer(), text, c)?.end, text.indexOf(';'));
      }
    });
    test('Go: rune escapes', () {
      for (final c in [r"'\u00e9'", r"'\U0001F600'", r"'\101'", "'😀'"]) {
        final text = 'r := $c\n';
        expect(tokenAt(GoTokenizer(), text, c)?.end, text.length - 1);
      }
    });
  });

  group('Markdown', () {
    final tk = MarkdownTokenizer();
    test('indented code fence', () {
      const text = '1. a\n   ```sh\n   # x\n   ```\nafter\n';
      expect(typeOf(tk, text, '# x'), TokenType.blockComment);
      expect(tk.findMultiline(text, text.indexOf('   # x')), isNotNull);
      expect(tk.findMultiline(text, text.indexOf('after')), isNull);
    });
    test('bold does not span lines', () {
      const text = '**a\nb**\n';
      expect(
        tk.tokenize(text, 0, text.length).where((t) => t.type == .literal),
        isEmpty,
      );
    });
    test('same types from every line start', () {
      expectSameTypesFromEveryLineStart(
        tk,
        '# t\n```\n# x\n```\n  ~~~~\n  a\n  ~~~~\n- **b**\n',
      );
    });
  });

  group('XML', () {
    final tk = XmlTokenizer();
    test('attributes of a multi-line tag', () {
      const text = '<a\n  href="x"\n  b=\'y\'>\ntext\n';
      expect(typeOf(tk, text, 'href'), TokenType.type);
      expect(typeOf(tk, text, 'b='), TokenType.type);
      expect(typeOf(tk, text, "'y'"), TokenType.string);
      expect(tk.findMultiline(text, text.indexOf('text')), isNull);
    });
    test('multi-line attribute value', () {
      const text = '<a t="1\n2">\n<b/>\n';
      expect(typeOf(tk, text, '2'), TokenType.string);
      expect(typeOf(tk, text, '<b'), TokenType.keyword);
    });
    test('same types from every line start', () {
      expectSameTypesFromEveryLineStart(
        tk,
        '<?xml v="1"?>\n<a\n x="1\n2"\n y>\n<!--\n<b\n-->\n<c/>\n',
      );
    });
  });

  test('JSON: keys and values', () {
    const text = '{"k" : "v", "n": 1}\n';
    final tk = JsonTokenizer();
    expect(typeOf(tk, text, '"k"'), TokenType.keyword);
    expect(typeOf(tk, text, '"v"'), TokenType.string);
    expect(typeOf(tk, text, '"n"'), TokenType.keyword);
  });
}
