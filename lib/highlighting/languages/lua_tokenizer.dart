import '../token.dart';
import '../tokenizer.dart';

/// Regex-based tokenizer for Lua source code.
///
/// Produces tokens with absolute offsets for a given text range.
class LuaTokenizer extends ScanningTokenizer {
  static const _keywords = {
    'and',
    'break',
    'do',
    'else',
    'elseif',
    'end',
    'for',
    'function',
    'goto',
    'if',
    'in',
    'local',
    'not',
    'or',
    'repeat',
    'return',
    'then',
    'until',
    'while',
  };

  static const _literals = {'true', 'false', 'nil'};

  /// Lua standard library types/globals
  static const _builtinTypes = {
    'string',
    'table',
    'math',
    'io',
    'os',
    'coroutine',
    'package',
    'debug',
    'utf8',
  };

  static final _doubleString = RegExp(r'"(?:[^"\\\n]|\\.)*"');
  static final _singleString = RegExp(r"'(?:[^'\\\n]|\\.)*'");
  static final _number = RegExp(
    r'\b(?:0[xX][0-9a-fA-F]+|[0-9]+\.?[0-9]*(?:[eE][+-]?[0-9]+)?)\b',
  );
  static final _identifier = RegExp(r'\b[a-zA-Z_][a-zA-Z0-9_]*\b');

  @override
  TokenMatch? matchToken(
    String text,
    int pos,
    int rangeEnd,
    List<Token> tokens,
  ) {
    // Single-line comment: --
    if (matchesAt(text, pos, '--')) {
      // Check for long comment --[[ or --[=[
      if (pos + 2 < text.length && text.codeUnitAt(pos + 2) == 0x5B) {
        final level = _matchLongBracketOpen(text, pos + 2);
        if (level != null) {
          final delimiter = _longBracketClose(level);
          final closePos = text.indexOf(delimiter, pos + 2 + level.length);
          if (closePos == -1) {
            // Unclosed block comment - extends to end
            return TokenMatch(Token(.blockComment, pos, rangeEnd), rangeEnd);
          }
          final tokenEnd = closePos + delimiter.length;
          return TokenMatch(Token(.blockComment, pos, tokenEnd), tokenEnd);
        }
      }
      // Regular line comment
      final lineEnd = findLineEnd(text, pos, text.length);
      return TokenMatch(Token(.lineComment, pos, lineEnd), lineEnd);
    }

    // Long bracket string [[ or [=[
    if (text.codeUnitAt(pos) == 0x5B) {
      final level = _matchLongBracketOpen(text, pos);
      if (level != null) {
        final delimiter = _longBracketClose(level);
        final closePos = text.indexOf(delimiter, pos + level.length);
        if (closePos == -1) {
          // Unclosed - extends to end
          return TokenMatch(Token(.string, pos, rangeEnd), rangeEnd);
        }
        final tokenEnd = closePos + delimiter.length;
        return TokenMatch(Token(.string, pos, tokenEnd), tokenEnd);
      }
    }

    // Double-quoted string
    final dMatch = _doubleString.matchAsPrefix(text, pos);
    if (dMatch != null) {
      return TokenMatch(Token(.string, dMatch.start, dMatch.end), dMatch.end);
    }

    // Single-quoted string
    final sMatch = _singleString.matchAsPrefix(text, pos);
    if (sMatch != null) {
      return TokenMatch(Token(.string, sMatch.start, sMatch.end), sMatch.end);
    }

    // Number
    final numMatch = _number.matchAsPrefix(text, pos);
    if (numMatch != null) {
      return TokenMatch(
        Token(.number, numMatch.start, numMatch.end),
        numMatch.end,
      );
    }

    // Identifier (keyword, literal, type, or plain)
    final idMatch = _identifier.matchAsPrefix(text, pos);
    if (idMatch != null) {
      final word = idMatch.group(0)!;
      final type = classifyWord(
        word,
        keywords: _keywords,
        literals: _literals,
        types: _builtinTypes,
      );
      return TokenMatch(Token(type, idMatch.start, idMatch.end), idMatch.end);
    }

    return null;
  }

  /// Match long bracket opening [[ or [=[ etc.
  /// Returns the opening bracket string or null.
  String? _matchLongBracketOpen(String text, int pos) {
    if (pos >= text.length || text.codeUnitAt(pos) != 0x5B) return null; // '['

    var eqCount = 0;
    var i = pos + 1;
    while (i < text.length && text.codeUnitAt(i) == 0x3D) {
      // '='
      eqCount++;
      i++;
    }
    if (i < text.length && text.codeUnitAt(i) == 0x5B) {
      // Second '['
      return '[${'=' * eqCount}[';
    }
    return null;
  }

  /// Generate closing bracket for a given level.
  String _longBracketClose(String open) {
    final eqCount = open.length - 2;
    return ']${'=' * eqCount}]';
  }
}
