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
      return blockComment(text, pos, rangeEnd);
    }

    // Strings (an unclosed single-line string is no token)
    final stringEnd = _stringEnd(text, pos);
    if (stringEnd != null && stringEnd != -1) {
      return TokenMatch(Token(.string, pos, stringEnd), stringEnd);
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
        member: isMemberName(text, pos),
      );
      return TokenMatch(Token(type, pos, ident.end), ident.end);
    }

    return null;
  }

  /// End of the string literal at [pos], or null if none starts there.
  ///
  /// Handles raw (`r'...'`) and triple-quoted strings, escapes, and `${...}`
  /// interpolations that contain strings of their own. A single-line string
  /// must close on its line (-1 if it doesn't); an unclosed triple-quoted
  /// string runs to the end of [text].
  int? _stringEnd(String text, int pos) {
    var p = pos;
    final raw = matchesAt(text, p, 'r');
    if (raw) p++;
    if (p >= text.length) return null;
    final q = text.codeUnitAt(p);
    if (q != 0x22 /* " */ && q != 0x27 /* ' */ ) return null;
    final quote = text[p];
    final triple = matchesAt(text, p, quote * 3);
    final delim = triple ? quote * 3 : quote;
    p += delim.length;
    final limit = triple ? text.length : findLineEnd(text, p, text.length);
    while (p < limit) {
      if (text.startsWith(delim, p)) return p + delim.length;
      final c = text.codeUnitAt(p);
      if (!raw && c == 0x5C /* \ */ ) {
        p += 2;
      } else if (!raw && c == 0x24 /* $ */ && matchesAt(text, p + 1, '{')) {
        p = interpolationEnd(text, p + 2, limit, (i) => _stringEnd(text, i));
        if (p == -1) return triple ? text.length : -1;
      } else {
        p++;
      }
    }
    return triple ? text.length : -1;
  }
}
