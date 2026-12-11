import '../token.dart';
import '../tokenizer.dart';

/// Regex-based tokenizer for JSON files.
///
/// Produces tokens with absolute offsets for a given text range.
class JsonTokenizer extends Tokenizer {
  /// Double-quoted strings (JSON only supports double quotes)
  static final _string = RegExp(r'"(?:[^"\\\n]|\\.)*"');

  /// Numbers (integers, floats, negative, exponents)
  static final _number = RegExp(r'-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?');

  /// Boolean and null literals
  static final _literal = RegExp(r'\b(?:true|false|null)\b');

  /// A colon after a string makes it a key
  static final _colon = RegExp(r'\s*:');

  @override
  List<Token> tokenize(String text, int start, int end) {
    final tokens = <Token>[];
    var pos = start;

    while (pos < end) {
      // Skip whitespace
      if (isWhitespace(text, pos)) {
        pos++;
        continue;
      }

      // Skip structural characters (braces, brackets, colons, commas)
      final char = text[pos];
      if (char == '{' ||
          char == '}' ||
          char == '[' ||
          char == ']' ||
          char == ':' ||
          char == ',') {
        pos++;
        continue;
      }

      // Double-quoted string: a key if a colon follows, else a value
      if (char == '"') {
        final stringMatch = _string.matchAsPrefix(text, pos);
        if (stringMatch != null) {
          final isKey = _colon.matchAsPrefix(text, stringMatch.end) != null;
          tokens.add(Token(isKey ? .keyword : .string, pos, stringMatch.end));
          pos = stringMatch.end;
          continue;
        }
      }

      // Literal (boolean, null)
      final literalMatch = _literal.matchAsPrefix(text, pos);
      if (literalMatch != null) {
        tokens.add(Token(.literal, pos, literalMatch.end));
        pos = literalMatch.end;
        continue;
      }

      // Number
      if (char == '-' ||
          (char.codeUnitAt(0) >= 0x30 && char.codeUnitAt(0) <= 0x39)) {
        final numMatch = _number.matchAsPrefix(text, pos);
        if (numMatch != null) {
          tokens.add(Token(.number, pos, numMatch.end));
          pos = numMatch.end;
          continue;
        }
      }

      pos++;
    }

    return tokens;
  }
}
