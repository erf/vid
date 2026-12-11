import 'package:test/test.dart';
import 'package:vid/highlighting/token.dart';
import 'package:vid/highlighting/tokenizer.dart';

/// Type of the token covering [offset] when tokenizing from the start of
/// its line, or null.
TokenType? typeAt(Tokenizer tk, String text, int offset) {
  final lineStart = offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
  return _typeIn(tk.tokenize(text, lineStart, text.length), offset);
}

/// Tokenizing from any line start (as when the viewport starts there) gives
/// every offset from there on the same type as tokenizing the whole text.
void expectSameTypesFromEveryLineStart(Tokenizer tk, String text) {
  final full = tk.tokenize(text, 0, text.length);
  for (var i = 0; i < text.length; i++) {
    if (i != 0 && text[i - 1] != '\n') continue;
    final part = tk.tokenize(text, i, text.length);
    for (var offset = i; offset < text.length; offset++) {
      expect(
        _typeIn(part, offset),
        _typeIn(full, offset),
        reason:
            'offset $offset from line start $i in '
            '${text.replaceAll('\n', r'\n')}',
      );
    }
  }
}

TokenType? _typeIn(List<Token> tokens, int offset) {
  for (final t in tokens) {
    if (t.start <= offset && offset < t.end) return t.type;
  }
  return null;
}
