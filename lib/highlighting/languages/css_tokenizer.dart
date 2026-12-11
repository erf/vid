import '../token.dart';
import '../tokenizer.dart';

/// Regex-based tokenizer for CSS files.
///
/// Produces tokens with absolute offsets for a given text range.
class CssTokenizer extends ScanningTokenizer {
  /// At-rules (@media, @import, @keyframes, etc.)
  static final _atRule = RegExp(r'@[a-zA-Z-]+');

  /// Class selector (.class-name)
  static final _classSelector = RegExp(r'\.[a-zA-Z_][a-zA-Z0-9_-]*');

  /// ID selector (#id-name)
  static final _idSelector = RegExp(r'#[a-zA-Z_][a-zA-Z0-9_-]*');

  /// Pseudo-class and pseudo-element (::before, :hover)
  static final _pseudo = RegExp(r'::?[a-zA-Z-]+(?:\([^)]*\))?');

  /// Double-quoted string
  static final _doubleString = RegExp(r'"(?:[^"\\\n]|\\.)*"');

  /// Single-quoted string
  static final _singleString = RegExp(r"'(?:[^'\\\n]|\\.)*'");

  /// Numbers with optional units (10px, 1.5em, 100%, etc.)
  static final _number = RegExp(
    r'-?(?:\d+\.?\d*|\.\d+)(?:px|em|rem|%|vh|vw|vmin|vmax|ch|ex|cm|mm|in|pt|pc|deg|rad|grad|turn|s|ms|Hz|kHz|dpi|dpcm|dppx|fr)?',
  );

  /// Color hex values (#fff, #ffffff, #rrggbbaa)
  static final _hexColor = RegExp(r'#[0-9a-fA-F]{3,8}\b');

  /// CSS keywords/values
  static const _keywords = {
    'important',
    'inherit',
    'initial',
    'unset',
    'revert',
    'auto',
    'none',
    'normal',
    'bold',
    'italic',
    'underline',
    'solid',
    'dashed',
    'dotted',
    'hidden',
    'visible',
    'block',
    'inline',
    'inline-block',
    'flex',
    'grid',
    'absolute',
    'relative',
    'fixed',
    'sticky',
    'static',
    'center',
    'left',
    'right',
    'top',
    'bottom',
    'transparent',
    'currentcolor',
  };

  /// Named colors (common ones)
  static const _namedColors = {
    'black',
    'white',
    'red',
    'green',
    'blue',
    'yellow',
    'orange',
    'purple',
    'pink',
    'gray',
    'grey',
    'aqua',
    'cyan',
    'magenta',
    'lime',
    'navy',
    'teal',
    'olive',
    'maroon',
    'silver',
    'fuchsia',
  };

  static final _identifier = RegExp(r'[a-zA-Z_][a-zA-Z0-9_-]*');

  @override
  TokenMatch? matchToken(String text, int pos, int end, List<Token> tokens) {
    // Block comment /* */
    if (matchesAt(text, pos, '/*')) {
      return blockComment(text, pos, end);
    }

    // At-rule (@media, @import, etc.)
    if (text[pos] == '@') {
      final match = _atRule.matchAsPrefix(text, pos);
      if (match != null) {
        return TokenMatch(Token(TokenType.keyword, pos, match.end), match.end);
      }
    }

    // Hex color (#fff, #ffffff)
    if (text[pos] == '#') {
      final hexMatch = _hexColor.matchAsPrefix(text, pos);
      if (hexMatch != null) {
        return TokenMatch(
          Token(TokenType.number, pos, hexMatch.end),
          hexMatch.end,
        );
      }
      // ID selector (#id)
      final idMatch = _idSelector.matchAsPrefix(text, pos);
      if (idMatch != null) {
        return TokenMatch(Token(TokenType.type, pos, idMatch.end), idMatch.end);
      }
    }

    // Class selector (.class)
    if (text[pos] == '.') {
      final match = _classSelector.matchAsPrefix(text, pos);
      if (match != null) {
        return TokenMatch(Token(TokenType.type, pos, match.end), match.end);
      }
    }

    // Pseudo-class/element (:hover, ::before)
    if (text[pos] == ':' && _isPseudoColon(text, pos)) {
      final match = _pseudo.matchAsPrefix(text, pos);
      if (match != null) {
        return TokenMatch(Token(TokenType.keyword, pos, match.end), match.end);
      }
    }

    // Double-quoted string
    if (text[pos] == '"') {
      final match = _doubleString.matchAsPrefix(text, pos);
      if (match != null) {
        return TokenMatch(Token(TokenType.string, pos, match.end), match.end);
      }
    }

    // Single-quoted string
    if (text[pos] == "'") {
      final match = _singleString.matchAsPrefix(text, pos);
      if (match != null) {
        return TokenMatch(Token(TokenType.string, pos, match.end), match.end);
      }
    }

    // Number with optional unit
    final c = text.codeUnitAt(pos);
    if (c == 0x2D /* - */ ||
        c == 0x2E /* . */ ||
        (c >= 0x30 && c <= 0x39) /* 0-9 */ ) {
      final match = _number.matchAsPrefix(text, pos);
      if (match != null && match.end > pos) {
        return TokenMatch(Token(TokenType.number, pos, match.end), match.end);
      }
    }

    // Identifier (property name, keyword, function, etc.)
    final idMatch = _identifier.matchAsPrefix(text, pos);
    if (idMatch != null) {
      final word = idMatch.group(0)!;

      // Check if it's a function call (followed by open paren)
      if (idMatch.end < text.length && text[idMatch.end] == '(') {
        return TokenMatch(
          Token(TokenType.function, pos, idMatch.end),
          idMatch.end,
        );
      }

      // Check if it's a property name (followed by colon)
      var lookAhead = idMatch.end;
      while (lookAhead < text.length && isWhitespace(text, lookAhead)) {
        lookAhead++;
      }
      if (lookAhead < text.length &&
          text[lookAhead] == ':' &&
          !_isPseudoColon(text, lookAhead)) {
        return TokenMatch(
          Token(TokenType.property, pos, idMatch.end),
          idMatch.end,
        );
      }

      // Named color
      if (_namedColors.contains(word.toLowerCase())) {
        return TokenMatch(
          Token(TokenType.number, pos, idMatch.end),
          idMatch.end,
        );
      }

      // Keyword
      if (_keywords.contains(word.toLowerCase())) {
        return TokenMatch(
          Token(TokenType.keyword, pos, idMatch.end),
          idMatch.end,
        );
      }

      // Plain identifier (element selector, etc.)
      return TokenMatch(Token(TokenType.plain, pos, idMatch.end), idMatch.end);
    }

    // !important - just the exclamation mark if followed by 'important'
    if (text[pos] == '!' && matchesAt(text, pos + 1, 'important')) {
      return TokenMatch(Token(TokenType.keyword, pos, pos + 10), pos + 10);
    }

    return null;
  }

  static final _pseudoStart = RegExp(r'[a-zA-Z:-]');

  /// Whether the `:` at [pos] starts a pseudo-class or pseudo-element
  /// (`a:hover {`) rather than separating a property from its value
  /// (`color:red;`): it is followed by a name, and a `{` comes before the
  /// next `;` or `}`.
  bool _isPseudoColon(String text, int pos) {
    if (pos + 1 >= text.length || !_pseudoStart.hasMatch(text[pos + 1])) {
      return false;
    }
    for (var i = pos + 1; i < text.length; i++) {
      switch (text.codeUnitAt(i)) {
        case 0x7B: // {
          return true;
        case 0x3B || 0x7D: // ; }
          return false;
      }
    }
    return false;
  }
}
