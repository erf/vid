import '../token.dart';
import '../tokenizer.dart';

export '../tokenizer.dart' show Multiline;

/// Regex-based tokenizer for Lua source code.
///
/// Produces tokens with absolute byte positions for a given text range.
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

  static final _doubleString = RegExp(r'"(?:[^"\\]|\\.)*"');
  static final _singleString = RegExp(r"'(?:[^'\\]|\\.)*'");
  static final _number = RegExp(
    r'\b(?:0[xX][0-9a-fA-F]+|[0-9]+\.?[0-9]*(?:[eE][+-]?[0-9]+)?)\b',
  );
  static final _identifier = RegExp(r'\b[a-zA-Z_][a-zA-Z0-9_]*\b');

  /// Lua marks long comments with isRaw=true (strings use isRaw=false).
  @override
  TokenType multilineType(Multiline state) =>
      state.isRaw ? TokenType.blockComment : TokenType.string;

  @override
  Multiline? scanMultiline(String text, int from, int startByte) {
    // Scan code from the start, skipping short strings and line comments,
    // and report an unclosed long comment/string that spans startByte.
    var pos = from;
    while (pos < startByte && pos < text.length) {
      final c = text.codeUnitAt(pos);

      // Comments: long --[[ ... ]] / --[=[ ... ]=], or line -- ...
      if (matchesAt(text, pos, '--')) {
        final level = _matchLongBracketOpen(text, pos + 2);
        if (level != null) {
          final delimiter = _longBracketClose(level);
          final closePos = text.indexOf(delimiter, pos + 2 + level.length);
          if (closePos == -1 || closePos >= startByte) {
            // isRaw=true marks a block comment (Lua-specific convention)
            return Multiline(delimiter, isRaw: true);
          }
          pos = closePos + delimiter.length;
          continue;
        }
        final lineEnd = text.indexOf('\n', pos);
        if (lineEnd == -1) return null;
        pos = lineEnd + 1;
        continue;
      }

      // Short strings '...' / "..." (single line, backslash escapes)
      if (c == 0x22 || c == 0x27) {
        pos++;
        while (pos < text.length) {
          final d = text.codeUnitAt(pos);
          if (d == 0x5C) {
            pos += 2;
            continue;
          }
          pos++;
          if (d == c || d == 0x0A) break;
        }
        continue;
      }

      // Long strings [[ ... ]] / [=[ ... ]=]
      if (c == 0x5B) {
        final level = _matchLongBracketOpen(text, pos);
        if (level != null) {
          final delimiter = _longBracketClose(level);
          final closePos = text.indexOf(delimiter, pos + level.length);
          if (closePos == -1 || closePos >= startByte) {
            return Multiline(delimiter);
          }
          pos = closePos + delimiter.length;
          continue;
        }
      }

      pos++;
    }
    return null;
  }

  @override
  TokenMatch? matchToken(
    String text,
    int pos,
    int endByte,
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
            // Use isRaw=true to indicate block comment
            return TokenMatch(Token(.blockComment, pos, endByte), endByte);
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
          return TokenMatch(Token(.string, pos, endByte), endByte);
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

  @override
  int multilineEnd(String text, int pos, int endByte, Multiline state) {
    // For Lua, we store the actual delimiter for both strings and comments
    // isRaw=true indicates block comment, isRaw=false indicates string
    final delimiter = state.delimiter;
    if (delimiter == null) {
      // Fallback for legacy null delimiter (simple block comment)
      final closePos = text.indexOf(']]', pos);
      if (closePos == -1 || closePos >= endByte) return endByte;
      return closePos + 2;
    }
    final closePos = text.indexOf(delimiter, pos);
    if (closePos == -1 || closePos >= endByte) return endByte;
    return closePos + delimiter.length;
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
