import 'token.dart';

/// State for tracking position inside a multiline construct.
class Multiline {
  final String? delimiter; // '"""', "'''", '```', or null for block comment
  final bool isRaw;

  const Multiline(this.delimiter, {this.isRaw = false});

  bool get isComment => delimiter == null;

  static const blockComment = Multiline(null);
}

/// Base class for language tokenizers.
abstract class Tokenizer {
  /// Tokenize a range of text, returning tokens with absolute byte positions.
  ///
  /// [text] is the full document text.
  /// [start] and [end] define the range to tokenize.
  List<Token> tokenize(String text, int start, int end);

  /// Scan backwards from [start] to find if we're inside a multiline construct.
  Multiline? findMultiline(String text, int start);

  // Common utility methods

  /// Check if [pattern] matches at [pos] in [text].
  bool matchesAt(String text, int pos, String pattern) =>
      pos >= 0 && pos <= text.length && text.startsWith(pattern, pos);

  /// Check if position is whitespace.
  bool isWhitespace(String text, int pos) {
    if (pos >= text.length) return false;
    final c = text.codeUnitAt(pos);
    return c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D;
  }

  /// Check if position is at start of line.
  bool isLineStart(String text, int pos) {
    return pos == 0 || (pos > 0 && text.codeUnitAt(pos - 1) == 0x0A);
  }

  /// Find end of line from position.
  int findLineEnd(String text, int pos, int endByte) {
    final nlPos = text.indexOf('\n', pos);
    return (nlPos == -1 || nlPos > endByte) ? endByte : nlPos;
  }
}

/// A matched token and the position to continue scanning from.
class TokenMatch {
  final Token token;
  final int nextPos;

  const TokenMatch(this.token, this.nextPos);
}

/// Base for tokenizers that scan left to right one token at a time.
///
/// [tokenize] first finishes any multiline construct (block comment,
/// multiline string) that is open at the start of the range, then calls
/// [matchToken] at each non-whitespace position.
abstract class ScanningTokenizer extends Tokenizer {
  /// Match a token at [pos], or return null to skip one character.
  /// [tokens] holds the tokens emitted so far (for context-sensitive rules).
  TokenMatch? matchToken(String text, int pos, int end, List<Token> tokens);

  /// End of the multiline construct [state] that is open at [pos], clamped
  /// to [end].
  int multilineEnd(String text, int pos, int end, Multiline state);

  /// Token type for an open multiline construct.
  TokenType multilineType(Multiline state) =>
      state.isComment ? TokenType.blockComment : TokenType.string;

  @override
  List<Token> tokenize(String text, int start, int end) {
    final tokens = <Token>[];
    var pos = start;

    final state = findMultiline(text, start);
    if (state != null) {
      final endPos = multilineEnd(text, pos, end, state);
      tokens.add(Token(multilineType(state), pos, endPos));
      pos = endPos;
    }

    while (pos < end) {
      if (isWhitespace(text, pos)) {
        pos++;
        continue;
      }
      final match = matchToken(text, pos, end, tokens);
      if (match != null) {
        tokens.add(match.token);
        pos = match.nextPos;
      } else {
        pos++;
      }
    }
    return tokens;
  }

  /// A line comment from [pos] to the end of the line.
  TokenMatch lineComment(String text, int pos, int end) {
    final lineEnd = findLineEnd(text, pos, end);
    return TokenMatch(Token(TokenType.lineComment, pos, lineEnd), lineEnd);
  }

  /// Classify an identifier as keyword, literal, type or plain.
  TokenType classifyWord(
    String word, {
    required Set<String> keywords,
    Set<String> literals = const {},
    Set<String> types = const {},
    RegExp? typePattern,
  }) {
    if (keywords.contains(word)) return TokenType.keyword;
    if (literals.contains(word)) return TokenType.literal;
    if (types.contains(word)) return TokenType.type;
    if (typePattern != null && typePattern.hasMatch(word)) {
      return TokenType.type;
    }
    return TokenType.plain;
  }
}
