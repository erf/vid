import 'dart:collection';

import 'token.dart';

/// State for tracking position inside a multiline construct.
class Multiline {
  final String?
  delimiter; // e.g. a here-doc word or code fence, null for comment
  final bool isRaw;

  const Multiline(this.delimiter, {this.isRaw = false});

  bool get isComment => delimiter == null;

  static const blockComment = Multiline(null);
}

/// Results of a left-to-right scan of one text, memoized per line start.
///
/// A null result means the line start is outside any multiline construct;
/// scanning from such a line start gives the same results as scanning from
/// 0. A later lookup resumes from the nearest earlier one, and after an edit
/// only results past the unchanged prefix are dropped. This keeps redraws
/// near the end of large files from rescanning the whole file every frame.
class LineStartMemo<T extends Object> {
  static const _maxEntries = 512;

  final _results = SplayTreeMap<int, T?>();
  String? _text;

  /// The result at [start] in [text]. On a miss, [scan] computes it from
  /// `from`: 0 or a line start outside any construct.
  T? lookup(String text, int start, T? Function(int from) scan) {
    _sync(text);
    if (_results.containsKey(start)) return _results[start];

    var from = _results.lastKeyBefore(start);
    while (from != null && _results[from] != null) {
      from = _results.lastKeyBefore(from);
    }
    final result = scan(from ?? 0);

    if (start == 0 || text.codeUnitAt(start - 1) == 0x0A) {
      if (_results.length >= _maxEntries) _results.remove(_results.firstKey());
      _results[start] = result;
    }
    return result;
  }

  /// Drop results that may depend on text that changed.
  void _sync(String text) {
    final previous = _text;
    if (identical(previous, text)) return;
    _text = text;
    if (previous == null) return;
    final unchanged = _commonPrefixLength(previous, text);
    _results.removeWhere((offset, _) => offset > unchanged);
  }

  static int _commonPrefixLength(String a, String b) {
    final n = a.length < b.length ? a.length : b.length;
    var i = 0;
    while (i < n && a.codeUnitAt(i) == b.codeUnitAt(i)) {
      i++;
    }
    return i;
  }
}

/// Base class for language tokenizers.
abstract class Tokenizer {
  /// Tokenize a range of text, returning tokens with absolute offsets.
  ///
  /// [text] is the full document text.
  /// [start] and [end] define the range to tokenize. The first token may
  /// begin before [start] when it covers it (e.g. a block comment).
  List<Token> tokenize(String text, int start, int end);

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
  int findLineEnd(String text, int pos, int end) {
    final nlPos = text.indexOf('\n', pos);
    return (nlPos == -1 || nlPos > end) ? end : nlPos;
  }
}

/// Base for tokenizers that track multiline constructs (here-docs, code
/// fences, ...) with their own [scanMultiline].
abstract class MultilineTokenizer extends Tokenizer {
  /// The multiline construct (block comment, code fence, ...) open at
  /// [start], scanning [text] from [from].
  ///
  /// [from] is 0 or a line start where no construct is open; scanning from
  /// there gives the same result as scanning from 0.
  Multiline? scanMultiline(String text, int from, int start);

  final _memo = LineStartMemo<Multiline>();

  /// The multiline construct open at [start] in [text], or null (memoized).
  Multiline? findMultiline(String text, int start) =>
      _memo.lookup(text, start, (from) => scanMultiline(text, from, start));
}

/// A matched token and the position to continue scanning from.
class TokenMatch {
  final Token token;
  final int nextPos;

  const TokenMatch(this.token, this.nextPos);
}

/// Base for tokenizers that scan left to right one token at a time.
///
/// [tokenize] calls [matchToken] at each non-whitespace position. A token
/// that spans lines (block comment, multiline string, ...) and covers the
/// start of the range is found by the same [matchToken] scan from an earlier
/// line, so highlighting doesn't depend on where the range starts.
abstract class ScanningTokenizer extends Tokenizer {
  /// Match a token at [pos], or return null to skip one character.
  /// [tokens] holds the tokens before [pos] (at least the last one, for
  /// context-sensitive rules). An unclosed construct ends at [end].
  TokenMatch? matchToken(String text, int pos, int end, List<Token> tokens);

  /// Line start → start of the token that covers it.
  final _memo = LineStartMemo<int>();

  @override
  List<Token> tokenize(String text, int start, int end) {
    final tokens = <Token>[];
    var pos = coveringTokenStart(text, start) ?? start;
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

  /// Start of the token that begins before [start] and runs past it, or
  /// null if [start] is between tokens.
  int? coveringTokenStart(String text, int start) =>
      _memo.lookup(text, start, (from) => _scanCovering(text, from, start));

  int? _scanCovering(String text, int from, int start) {
    final last = <Token>[]; // the context matchToken needs
    var pos = from;
    while (pos < start) {
      if (isWhitespace(text, pos)) {
        pos++;
        continue;
      }
      final match = matchToken(text, pos, text.length, last);
      if (match == null) {
        pos++;
        continue;
      }
      if (match.nextPos > start) return pos;
      last
        ..clear()
        ..add(match.token);
      pos = match.nextPos;
    }
    return null;
  }

  /// A line comment from [pos] to the end of the line.
  TokenMatch lineComment(String text, int pos, int end) {
    final lineEnd = findLineEnd(text, pos, end);
    return TokenMatch(Token(TokenType.lineComment, pos, lineEnd), lineEnd);
  }

  /// A `/* */` comment from [pos] to the first `*/`, or to [end] if it is
  /// unclosed.
  TokenMatch blockComment(String text, int pos, int end) {
    final close = text.indexOf('*/', pos + 2);
    final tokenEnd = close == -1 ? end : close + 2;
    return TokenMatch(Token(TokenType.blockComment, pos, tokenEnd), tokenEnd);
  }

  /// Offset after the `}` that closes an interpolation whose body starts at
  /// [pos] (just after `${`), or -1 if it isn't closed before [limit].
  ///
  /// Braces nest. [stringEnd] gives the end of a string literal starting at
  /// an offset (-1 if it is unclosed), or null if none starts there.
  int interpolationEnd(
    String text,
    int pos,
    int limit,
    int? Function(int pos) stringEnd,
  ) {
    var depth = 1;
    while (pos < limit) {
      final end = stringEnd(pos);
      if (end != null) {
        if (end == -1) return -1;
        pos = end;
        continue;
      }
      final c = text.codeUnitAt(pos);
      if (c == 0x7B /* { */ ) {
        depth++;
      } else if (c == 0x7D /* } */ && --depth == 0) {
        return pos + 1;
      }
      pos++;
    }
    return -1;
  }

  /// Whether the word at [pos] is a member name: right after `.` or `..`
  /// (`a.b`, `a?.b`, a Dart cascade `..b`), but not after a spread `...`.
  bool isMemberName(String text, int pos) {
    var dots = 0;
    while (dots < 3 &&
        pos - dots > 0 &&
        text.codeUnitAt(pos - dots - 1) == 0x2E /* . */ ) {
      dots++;
    }
    return dots == 1 || dots == 2;
  }

  /// Classify an identifier as keyword, literal, type or plain. A [member]
  /// name (see [isMemberName]) is never a keyword: `map.get`, `.catch`.
  TokenType classifyWord(
    String word, {
    required Set<String> keywords,
    Set<String> literals = const {},
    Set<String> types = const {},
    RegExp? typePattern,
    bool member = false,
  }) {
    if (!member && keywords.contains(word)) return TokenType.keyword;
    if (literals.contains(word)) return TokenType.literal;
    if (types.contains(word)) return TokenType.type;
    if (typePattern != null && typePattern.hasMatch(word)) {
      return TokenType.type;
    }
    return TokenType.plain;
  }
}
