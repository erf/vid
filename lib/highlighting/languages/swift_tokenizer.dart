import '../token.dart';
import '../tokenizer.dart';

/// Regex-based tokenizer for Swift source code.
///
/// Produces tokens with absolute offsets for a given text range.
class SwiftTokenizer extends ScanningTokenizer {
  static const _keywords = {
    // Declarations
    'associatedtype',
    'class',
    'deinit',
    'enum',
    'extension',
    'fileprivate',
    'func',
    'import',
    'init',
    'inout',
    'internal',
    'let',
    'open',
    'operator',
    'private',
    'precedencegroup',
    'protocol',
    'public',
    'rethrows',
    'static',
    'struct',
    'subscript',
    'typealias',
    'var',
    // Statements
    'break',
    'case',
    'catch',
    'continue',
    'default',
    'defer',
    'do',
    'else',
    'fallthrough',
    'for',
    'guard',
    'if',
    'in',
    'repeat',
    'return',
    'throw',
    'switch',
    'where',
    'while',
    // Expressions and types
    'as',
    'await',
    'is',
    'self',
    'Self',
    'super',
    'throws',
    'try',
    // Pattern matching
    '_',
    // Modifiers
    'async',
    'convenience',
    'dynamic',
    'final',
    'indirect',
    'lazy',
    'mutating',
    'nonmutating',
    'optional',
    'override',
    'required',
    'some',
    'unowned',
    'weak',
    // Macros (Swift 5.9+)
    'macro',
    // Concurrency
    'actor',
    'isolated',
    'nonisolated',
    // Misc
    'get',
    'set',
    'willSet',
    'didSet',
    'consuming',
    'borrowing',
  };

  static const _literals = {'true', 'false', 'nil'};

  static const _builtinTypes = {
    'Int',
    'Int8',
    'Int16',
    'Int32',
    'Int64',
    'UInt',
    'UInt8',
    'UInt16',
    'UInt32',
    'UInt64',
    'Float',
    'Double',
    'Float16',
    'Float80',
    'Bool',
    'String',
    'Character',
    'Array',
    'Dictionary',
    'Set',
    'Optional',
    'Result',
    'Void',
    'Never',
    'Any',
    'AnyObject',
    'AnyClass',
    'Error',
    'Equatable',
    'Hashable',
    'Comparable',
    'Codable',
    'Encodable',
    'Decodable',
    'Identifiable',
    'Sendable',
    'Task',
    'MainActor',
    'Data',
    'URL',
    'Date',
    'UUID',
  };

  static final _doubleString = RegExp(r'"(?:[^"\\\n]|\\.)*"');
  static final _number = RegExp(
    r'\b(?:0x[0-9a-fA-F][0-9a-fA-F_]*|0o[0-7][0-7_]*|0b[01][01_]*|[0-9][0-9_]*\.?[0-9_]*(?:[eE][+-]?[0-9_]+)?)\b',
  );
  static final _identifier = RegExp(r'\b[a-zA-Z_][a-zA-Z0-9_]*\b');
  static final _typePattern = RegExp(r'^[A-Z][a-zA-Z0-9_]*$');
  static final _directive = RegExp(r'#[a-zA-Z_][a-zA-Z0-9_]*');
  static final _attribute = RegExp(r'@[a-zA-Z_][a-zA-Z0-9_]*');

  /// Find end of a nested block comment.
  /// Swift supports nested /* */ comments.
  int _findNestedBlockCommentEnd(String text, int start) {
    var pos = start;
    var depth = 1;

    while (pos < text.length - 1 && depth > 0) {
      if (text.codeUnitAt(pos) == 0x2F /* / */ &&
          text.codeUnitAt(pos + 1) == 0x2A /* * */ ) {
        depth++;
        pos += 2;
      } else if (text.codeUnitAt(pos) == 0x2A /* * */ &&
          text.codeUnitAt(pos + 1) == 0x2F /* / */ ) {
        depth--;
        pos += 2;
      } else {
        pos++;
      }
    }

    return depth == 0 ? pos : -1;
  }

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

    // Block comment (nested)
    if (matchesAt(text, pos, '/*')) {
      final endIdx = _findNestedBlockCommentEnd(text, pos + 2);
      if (endIdx == -1) {
        // Unclosed - goes to end of range
        return TokenMatch(Token(.blockComment, pos, rangeEnd), rangeEnd);
      }
      return TokenMatch(Token(.blockComment, pos, endIdx), endIdx);
    }

    // Multi-line string literals
    if (matchesAt(text, pos, '"""')) {
      return _matchMultilineString(text, pos, rangeEnd, '"""');
    }

    // Regular double-quoted strings
    final dbl = _doubleString.matchAsPrefix(text, pos);
    if (dbl != null) {
      return TokenMatch(Token(.string, pos, dbl.end), dbl.end);
    }

    // Attributes (@main, @available, etc.)
    final attr = _attribute.matchAsPrefix(text, pos);
    if (attr != null) {
      return TokenMatch(Token(.keyword, pos, attr.end), attr.end);
    }

    // Compiler directives (#if, #else, #endif, #available, etc.)
    if (text.codeUnitAt(pos) == 0x23 /* # */ ) {
      final directiveMatch = _directive.matchAsPrefix(text, pos);
      if (directiveMatch != null) {
        return TokenMatch(
          Token(.keyword, pos, directiveMatch.end),
          directiveMatch.end,
        );
      }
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
        member: isMemberName(text, pos) && word != 'self' && word != 'init',
      );
      return TokenMatch(Token(type, pos, ident.end), ident.end);
    }

    return null;
  }

  TokenMatch _matchMultilineString(
    String text,
    int pos,
    int rangeEnd,
    String delim,
  ) {
    final searchStart = pos + 3;
    final endIdx = _findMultilineStringEnd(text, searchStart, delim);

    if (endIdx == -1) {
      // Unclosed - goes to end of range
      return TokenMatch(Token(.string, pos, rangeEnd), rangeEnd);
    }

    final end = endIdx + 3;
    return TokenMatch(Token(.string, pos, end), end);
  }

  int _findMultilineStringEnd(String text, int start, String delim) {
    var pos = start;
    while (pos <= text.length - delim.length) {
      if (text.startsWith(delim, pos)) {
        return pos;
      }
      // Handle escape sequences
      if (pos < text.length - 1 && text[pos] == r'\') {
        pos += 2;
      } else {
        pos++;
      }
    }
    return -1;
  }
}
