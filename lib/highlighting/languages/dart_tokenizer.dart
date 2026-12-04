import '../token.dart';
import '../tokenizer.dart';

/// Regex-based tokenizer for Dart source code.
///
/// Produces tokens with absolute offsets for a given text range.
class DartTokenizer extends ScanningTokenizer {
  static const _keywords = {
    'abstract',
    'as',
    'assert',
    'async',
    'await',
    'base',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'covariant',
    'default',
    'deferred',
    'do',
    'dynamic',
    'else',
    'enum',
    'export',
    'extends',
    'extension',
    'external',
    'factory',
    'final',
    'finally',
    'for',
    'Function',
    'get',
    'hide',
    'if',
    'implements',
    'import',
    'in',
    'interface',
    'is',
    'late',
    'library',
    'mixin',
    'new',
    'on',
    'operator',
    'part',
    'required',
    'rethrow',
    'return',
    'sealed',
    'set',
    'show',
    'static',
    'super',
    'switch',
    'sync',
    'this',
    'throw',
    'try',
    'typedef',
    'var',
    'void',
    'when',
    'while',
    'with',
    'yield',
  };

  static const _literals = {'true', 'false', 'null'};

  /// Built-in types (lowercase)
  static const _builtinTypes = {
    'int',
    'double',
    'num',
    'bool',
    'String',
    'List',
    'Map',
    'Set',
    'Object',
    'Iterable',
    'Future',
    'Stream',
    'Never',
    'Null',
    'Symbol',
    'Type',
    'Record',
  };

  static final _rawDoubleString = RegExp(r'r"[^"\n]*"');
  static final _rawSingleString = RegExp(r"r'[^'\n]*'");
  static final _doubleString = RegExp(r'"(?:[^"\\\n]|\\.)*"');
  static final _singleString = RegExp(r"'(?:[^'\\\n]|\\.)*'");
  static final _number = RegExp(
    r'\b(?:0x[0-9a-fA-F]+|[0-9]+\.?[0-9]*(?:[eE][+-]?[0-9]+)?)\b',
  );
  static final _identifier = RegExp(r'\b[a-zA-Z_][a-zA-Z0-9_]*\b');
  static final _typePattern = RegExp(r'^[A-Z][a-zA-Z0-9_]*$');

  @override
  TokenMatch? matchToken(
    String text,
    int pos,
    int rangeEnd,
    List<Token> tokens,
  ) {
    // Line comment
    if (matchesAt(text, pos, '//')) {
      return lineComment(text, pos, rangeEnd);
    }

    // Block comment
    if (matchesAt(text, pos, '/*')) {
      final endIdx = text.indexOf('*/', pos + 2);
      if (endIdx == -1) {
        // Unclosed - goes to end of range
        return TokenMatch(Token(.blockComment, pos, rangeEnd), rangeEnd);
      }
      final end = endIdx + 2;
      return TokenMatch(Token(.blockComment, pos, end), end);
    }

    // Raw triple-quoted strings
    if (matchesAt(text, pos, 'r"""')) {
      return _matchTripleString(text, pos, rangeEnd, '"""', raw: true);
    }
    if (matchesAt(text, pos, "r'''")) {
      return _matchTripleString(text, pos, rangeEnd, "'''", raw: true);
    }

    // Triple-quoted strings
    if (matchesAt(text, pos, '"""')) {
      return _matchTripleString(text, pos, rangeEnd, '"""', raw: false);
    }
    if (matchesAt(text, pos, "'''")) {
      return _matchTripleString(text, pos, rangeEnd, "'''", raw: false);
    }

    // Raw single-line strings
    final rawDbl = _rawDoubleString.matchAsPrefix(text, pos);
    if (rawDbl != null) {
      return TokenMatch(Token(.string, pos, rawDbl.end), rawDbl.end);
    }
    final rawSgl = _rawSingleString.matchAsPrefix(text, pos);
    if (rawSgl != null) {
      return TokenMatch(Token(.string, pos, rawSgl.end), rawSgl.end);
    }

    // Regular strings
    final dbl = _doubleString.matchAsPrefix(text, pos);
    if (dbl != null) {
      return TokenMatch(Token(.string, pos, dbl.end), dbl.end);
    }
    final sgl = _singleString.matchAsPrefix(text, pos);
    if (sgl != null) {
      return TokenMatch(Token(.string, pos, sgl.end), sgl.end);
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

  TokenMatch _matchTripleString(
    String text,
    int pos,
    int rangeEnd,
    String delim, {
    required bool raw,
  }) {
    final searchStart = pos + (raw ? 4 : 3);
    final endIdx = _findStringEnd(text, searchStart, delim, raw);

    if (endIdx == -1) {
      // Unclosed - goes to end of range
      return TokenMatch(Token(.string, pos, rangeEnd), rangeEnd);
    }

    final end = endIdx + 3;
    return TokenMatch(Token(.string, pos, end), end);
  }

  int _findStringEnd(String text, int start, String delim, bool raw) {
    var pos = start;
    while (pos <= text.length - delim.length) {
      if (text.startsWith(delim, pos)) {
        return pos;
      }
      if (!raw && pos < text.length - 1 && text[pos] == r'\') {
        pos += 2;
      } else {
        pos++;
      }
    }
    return -1;
  }
}
