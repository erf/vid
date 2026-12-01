import '../token.dart';
import '../tokenizer.dart';

export '../tokenizer.dart' show Multiline;

/// Regex-based tokenizer for C source code.
///
/// Produces tokens with absolute byte positions for a given text range.
class CTokenizer extends ScanningTokenizer {
  static const _keywords = {
    'auto',
    'break',
    'case',
    'const',
    'continue',
    'default',
    'do',
    'else',
    'enum',
    'extern',
    'for',
    'goto',
    'if',
    'inline',
    'register',
    'restrict',
    'return',
    'sizeof',
    'static',
    'struct',
    'switch',
    'typedef',
    'union',
    'volatile',
    'while',
    // C99/C11 additions
    '_Alignas',
    '_Alignof',
    '_Atomic',
    '_Bool',
    '_Complex',
    '_Generic',
    '_Imaginary',
    '_Noreturn',
    '_Static_assert',
    '_Thread_local',
  };

  static const _literals = {'true', 'false', 'NULL'};

  static const _builtinTypes = {
    'char',
    'double',
    'float',
    'int',
    'long',
    'short',
    'signed',
    'unsigned',
    'void',
    // stdint.h types
    'int8_t',
    'int16_t',
    'int32_t',
    'int64_t',
    'uint8_t',
    'uint16_t',
    'uint32_t',
    'uint64_t',
    'size_t',
    'ptrdiff_t',
    'intptr_t',
    'uintptr_t',
    // stdbool.h
    'bool',
  };

  static final _doubleString = RegExp(r'"(?:[^"\\]|\\.)*"');
  static final _charLiteral = RegExp(r"'(?:[^'\\]|\\.)'");
  static final _number = RegExp(
    r'\b(?:0[xX][0-9a-fA-F]+[uUlL]*|0[bB][01]+[uUlL]*|0[0-7]*[uUlL]*|[0-9]+\.?[0-9]*(?:[eE][+-]?[0-9]+)?[fFlLuU]*)\b',
  );
  static final _identifier = RegExp(r'\b[a-zA-Z_][a-zA-Z0-9_]*\b');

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

      // Skip preprocessor directives with line continuation
      if (text.codeUnitAt(pos) == 0x23 /* # */ && isLineStart(text, pos)) {
        while (pos < startByte) {
          final nlPos = text.indexOf('\n', pos);
          if (nlPos == -1) {
            pos = startByte;
            break;
          }
          // Check for line continuation
          if (nlPos > 0 && text.codeUnitAt(nlPos - 1) == 0x5C /* \ */ ) {
            pos = nlPos + 1;
          } else {
            pos = nlPos + 1;
            break;
          }
        }
        continue;
      }

      // Skip strings
      final dbl = _doubleString.matchAsPrefix(text, pos);
      if (dbl != null) {
        pos = dbl.end;
        continue;
      }
      final chr = _charLiteral.matchAsPrefix(text, pos);
      if (chr != null) {
        pos = chr.end;
        continue;
      }

      pos++;
    }

    return state;
  }

  @override
  int multilineEnd(String text, int pos, int endByte, Multiline state) {
    final endIdx = text.indexOf('*/', pos);
    if (endIdx == -1 || endIdx + 2 > endByte) {
      return endByte;
    }
    return endIdx + 2;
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

    // Preprocessor directive
    if (text.codeUnitAt(pos) == 0x23 /* # */ && isLineStart(text, pos)) {
      var end = pos;
      while (end < endByte) {
        final nlPos = text.indexOf('\n', end);
        if (nlPos == -1) {
          end = endByte;
          break;
        }
        // Check for line continuation
        if (nlPos > 0 && text.codeUnitAt(nlPos - 1) == 0x5C /* \ */ ) {
          end = nlPos + 1;
        } else {
          end = nlPos;
          break;
        }
      }
      return TokenMatch(Token(.macro, pos, end), end);
    }

    // String literal
    final str = _doubleString.matchAsPrefix(text, pos);
    if (str != null) {
      return TokenMatch(Token(.string, pos, str.end), str.end);
    }

    // Character literal
    final chr = _charLiteral.matchAsPrefix(text, pos);
    if (chr != null) {
      return TokenMatch(Token(.string, pos, chr.end), chr.end);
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
      );
      return TokenMatch(Token(type, pos, ident.end), ident.end);
    }

    return null;
  }
}
