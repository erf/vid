import '../token.dart';
import '../tokenizer.dart';

export '../tokenizer.dart' show Multiline;

/// Regex-based tokenizer for Go source code.
///
/// Produces tokens with absolute byte positions for a given text range.
class GoTokenizer extends ScanningTokenizer {
  static const _keywords = {
    'break',
    'case',
    'chan',
    'const',
    'continue',
    'default',
    'defer',
    'else',
    'fallthrough',
    'for',
    'func',
    'go',
    'goto',
    'if',
    'import',
    'interface',
    'map',
    'package',
    'range',
    'return',
    'select',
    'struct',
    'switch',
    'type',
    'var',
  };

  static const _literals = {'true', 'false', 'nil', 'iota'};

  static const _builtinTypes = {
    'any',
    'bool',
    'byte',
    'comparable',
    'complex64',
    'complex128',
    'error',
    'float32',
    'float64',
    'int',
    'int8',
    'int16',
    'int32',
    'int64',
    'rune',
    'string',
    'uint',
    'uint8',
    'uint16',
    'uint32',
    'uint64',
    'uintptr',
  };

  /// Backtick raw strings can span multiple lines and contain no escapes.
  static final _rawString = RegExp(r'`[^`]*`', dotAll: true);
  static final _doubleString = RegExp(r'"(?:[^"\\\n]|\\.)*"');
  static final _runeLiteral = RegExp(r"'(?:[^'\\]|\\(?:[^\n]|x[0-9a-fA-F]+))'");
  static final _number = RegExp(
    r'\b(?:'
    r'0[xX][0-9a-fA-F_]+(?:\.[0-9a-fA-F_]*)?(?:[pP][+-]?[0-9_]+)?i?'
    r'|0[oO]?[0-7_]+i?'
    r'|0[bB][01_]+i?'
    r'|[0-9][0-9_]*(?:\.[0-9_]*)?(?:[eE][+-]?[0-9_]+)?i?'
    r'|\.[0-9][0-9_]*(?:[eE][+-]?[0-9_]+)?i?'
    r')\b',
  );
  static final _identifier = RegExp(r'\b[a-zA-Z_][a-zA-Z0-9_]*\b');
  static final _typePattern = RegExp(r'^[A-Z][a-zA-Z0-9_]*$');

  @override
  Multiline? scanMultiline(String text, int from, int startByte) {
    var pos = from;
    Multiline? state;

    while (pos < startByte) {
      if (isWhitespace(text, pos)) {
        pos++;
        continue;
      }

      // Line comment - skip to end of line
      if (matchesAt(text, pos, '//')) {
        final nlPos = text.indexOf('\n', pos);
        pos = nlPos == -1 ? startByte : nlPos + 1;
        continue;
      }

      // Block comment
      if (matchesAt(text, pos, '/*')) {
        final endPos = text.indexOf('*/', pos + 2);
        if (endPos == -1 || endPos >= startByte) {
          state = Multiline.blockComment;
          pos += 2;
        } else {
          pos = endPos + 2;
          state = null;
        }
        continue;
      }

      // Raw (backtick) string - can span multiple lines
      if (text.codeUnitAt(pos) == 0x60 /* ` */ ) {
        final endPos = text.indexOf('`', pos + 1);
        if (endPos == -1 || endPos >= startByte) {
          state = const Multiline('`', isRaw: true);
          pos += 1;
        } else {
          pos = endPos + 1;
          state = null;
        }
        continue;
      }

      // Single-line strings - skip them
      final dbl = _doubleString.matchAsPrefix(text, pos);
      if (dbl != null) {
        pos = dbl.end;
        continue;
      }
      final rn = _runeLiteral.matchAsPrefix(text, pos);
      if (rn != null) {
        pos = rn.end;
        continue;
      }

      pos++;
    }

    return state;
  }

  @override
  TokenMatch? matchToken(
    String text,
    int pos,
    int endByte,
    List<Token> tokens,
  ) {
    // Line comment
    if (matchesAt(text, pos, '//')) {
      return lineComment(text, pos, endByte);
    }

    // Block comment
    if (matchesAt(text, pos, '/*')) {
      final endIdx = text.indexOf('*/', pos + 2);
      if (endIdx == -1) {
        return TokenMatch(Token(.blockComment, pos, endByte), endByte);
      }
      final end = endIdx + 2;
      return TokenMatch(Token(.blockComment, pos, end), end);
    }

    // Raw (backtick) string
    if (text.codeUnitAt(pos) == 0x60 /* ` */ ) {
      final raw = _rawString.matchAsPrefix(text, pos);
      if (raw != null) {
        return TokenMatch(Token(.string, pos, raw.end), raw.end);
      }
      // Unclosed raw string - extend to end of range
      return TokenMatch(Token(.string, pos, endByte), endByte);
    }

    // Interpreted string
    final dbl = _doubleString.matchAsPrefix(text, pos);
    if (dbl != null) {
      return TokenMatch(Token(.string, pos, dbl.end), dbl.end);
    }

    // Rune literal
    final rn = _runeLiteral.matchAsPrefix(text, pos);
    if (rn != null) {
      return TokenMatch(Token(.string, pos, rn.end), rn.end);
    }

    // Numbers
    final num = _number.matchAsPrefix(text, pos);
    if (num != null) {
      return TokenMatch(Token(.number, pos, num.end), num.end);
    }

    // Identifiers (keywords, literals, types)
    final ident = _identifier.matchAsPrefix(text, pos);
    if (ident != null) {
      final word = ident.group(0)!;
      final type = classifyWord(
        word,
        keywords: _keywords,
        literals: _literals,
        types: _builtinTypes,
        typePattern: _typePattern,
      );
      return TokenMatch(Token(type, pos, ident.end), ident.end);
    }

    return null;
  }

  @override
  int multilineEnd(String text, int pos, int endByte, Multiline state) {
    if (state.isComment) {
      final idx = text.indexOf('*/', pos);
      if (idx == -1) return endByte;
      return idx + 2 > endByte ? endByte : idx + 2;
    } else {
      // Backtick raw string
      final idx = text.indexOf('`', pos);
      if (idx == -1) return endByte;
      return idx + 1 > endByte ? endByte : idx + 1;
    }
  }
}
