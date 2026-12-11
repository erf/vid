import '../token.dart';
import '../tokenizer.dart';

/// Regex-based tokenizer for XML/HTML files.
///
/// Produces tokens with absolute offsets for a given text range.
class XmlTokenizer extends MultilineTokenizer {
  /// DOCTYPE <!DOCTYPE ...>
  static final _doctypeStart = RegExp(r'<!DOCTYPE\b', caseSensitive: false);

  /// Tag name after < or </
  static final _tagStart = RegExp(r'</?');
  static final _tagName = RegExp(r'[a-zA-Z_:][\w:.-]*');

  /// Attribute name
  static final _attrName = RegExp(r'[a-zA-Z_:][\w:.-]*');

  /// Entity reference &...; or &#...;
  static final _entityRef = RegExp(
    r'&(?:#[xX]?[0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);',
  );

  @override
  List<Token> tokenize(String text, int start, int end) {
    final tokens = <Token>[];
    var pos = start;

    // If starting inside a comment, CDATA or tag, finish it first
    final open = findMultiline(text, start);
    if (open != null) {
      if (open.isComment) {
        final endPos = _findCommentEnd(text, pos, end);
        tokens.add(Token(.blockComment, pos, endPos));
        pos = endPos;
      } else if (open.delimiter == 'CDATA') {
        final endPos = _findCdataEnd(text, pos, end);
        tokens.add(Token(.string, pos, endPos));
        pos = endPos;
      } else {
        final quote = open.delimiter == 'TAG' ? null : open.delimiter;
        pos = _scanTag(text, pos, end, tokens, quote: quote).$1;
      }
    }

    while (pos < end) {
      // Skip whitespace
      if (isWhitespace(text, pos)) {
        pos++;
        continue;
      }

      // XML comment <!--
      if (matchesAt(text, pos, '<!--')) {
        final endPos = _findCommentEnd(text, pos + 4, end);
        tokens.add(Token(.blockComment, pos, endPos));
        pos = endPos;
        continue;
      }

      // CDATA section
      if (matchesAt(text, pos, '<![CDATA[')) {
        final endPos = _findCdataEnd(text, pos + 9, end);
        tokens.add(Token(.string, pos, endPos));
        pos = endPos;
        continue;
      }

      // Processing instruction <?xml ... ?>
      if (matchesAt(text, pos, '<?')) {
        final endPos = _findPiEnd(text, pos + 2, end);
        tokens.add(Token(.keyword, pos, endPos));
        pos = endPos;
        continue;
      }

      // DOCTYPE
      final doctypeMatch = _doctypeStart.matchAsPrefix(text, pos);
      if (doctypeMatch != null) {
        final endPos = _findDoctypeEnd(text, doctypeMatch.end, end);
        tokens.add(Token(.keyword, pos, endPos));
        pos = endPos;
        continue;
      }

      // Tag: < or </ and the name, then its attributes
      final nameEnd = _tagNameEnd(text, pos);
      if (nameEnd != null) {
        tokens.add(Token(.keyword, pos, nameEnd));
        pos = _scanTag(text, nameEnd, end, tokens).$1;
        continue;
      }

      // Closing tag marker >
      if (text[pos] == '>') {
        pos++;
        continue;
      }

      // Entity reference
      final entityMatch = _entityRef.matchAsPrefix(text, pos);
      if (entityMatch != null) {
        tokens.add(Token(.literal, pos, entityMatch.end));
        pos = entityMatch.end;
        continue;
      }

      pos++;
    }

    return tokens;
  }

  @override
  Multiline? scanMultiline(String text, int from, int start) {
    var pos = from;

    while (pos < start) {
      if (isWhitespace(text, pos)) {
        pos++;
        continue;
      }

      // XML comment
      if (matchesAt(text, pos, '<!--')) {
        final endIdx = text.indexOf('-->', pos + 4);
        if (endIdx == -1 || endIdx + 3 > start) return Multiline.blockComment;
        pos = endIdx + 3;
        continue;
      }

      // CDATA section
      if (matchesAt(text, pos, '<![CDATA[')) {
        final endIdx = text.indexOf(']]>', pos + 9);
        if (endIdx == -1 || endIdx + 3 > start) {
          return const Multiline('CDATA');
        }
        pos = endIdx + 3;
        continue;
      }

      // Processing instruction (no state: just skip it, as tokenize does)
      if (matchesAt(text, pos, '<?')) {
        pos = _findPiEnd(text, pos + 2, start);
        continue;
      }

      // Tag, open at start if its > comes later
      final nameEnd = _tagNameEnd(text, pos);
      if (nameEnd != null) {
        final (tagEnd, open) = _scanTag(text, nameEnd, start, null);
        if (open != null) return Multiline(open);
        pos = tagEnd;
        continue;
      }

      pos++;
    }

    return null;
  }

  /// End of `<name` or `</name` at [pos], or null if no tag starts there.
  int? _tagNameEnd(String text, int pos) {
    final tagStart = _tagStart.matchAsPrefix(text, pos);
    if (tagStart == null) return null;
    return _tagName.matchAsPrefix(text, tagStart.end)?.end;
  }

  /// Scans the rest of a tag from [pos], just after its name (or, with
  /// [quote], inside an attribute value quoted with it), adding attribute
  /// tokens to [tokens] if given.
  ///
  /// Returns the offset after the tag's `>` or `/>` and null, or [end] and
  /// what is still open there: 'TAG', or the quote of an attribute value.
  (int, String?) _scanTag(
    String text,
    int pos,
    int end,
    List<Token>? tokens, {
    String? quote,
  }) {
    var valueStart = pos;
    while (true) {
      if (quote != null) {
        final close = text.indexOf(quote, pos);
        if (close == -1 || close >= end) {
          if (end > valueStart) tokens?.add(Token(.string, valueStart, end));
          return (end, quote);
        }
        tokens?.add(Token(.string, valueStart, close + 1));
        pos = close + 1;
        quote = null;
      }

      while (pos < end && isWhitespace(text, pos)) {
        pos++;
      }
      if (pos >= end) return (end, 'TAG');
      if (text[pos] == '>') return (pos + 1, null);
      if (matchesAt(text, pos, '/>')) return (pos + 2, null);

      final attrMatch = _attrName.matchAsPrefix(text, pos);
      if (attrMatch == null) {
        pos++; // skip anything else
        continue;
      }
      tokens?.add(Token(.type, pos, attrMatch.end));
      pos = attrMatch.end;

      // = and a quoted value, with optional whitespace around =
      while (pos < end && isWhitespace(text, pos)) {
        pos++;
      }
      if (pos < end && text[pos] == '=') {
        pos++;
        while (pos < end && isWhitespace(text, pos)) {
          pos++;
        }
        if (pos < end && (text[pos] == '"' || text[pos] == "'")) {
          quote = text[pos];
          valueStart = pos;
          pos++;
        }
      }
    }
  }

  int _findCommentEnd(String text, int pos, int end) {
    final endIdx = text.indexOf('-->', pos);
    if (endIdx == -1 || endIdx + 3 > end) {
      return end;
    }
    return endIdx + 3;
  }

  int _findCdataEnd(String text, int pos, int end) {
    final endIdx = text.indexOf(']]>', pos);
    if (endIdx == -1 || endIdx + 3 > end) {
      return end;
    }
    return endIdx + 3;
  }

  int _findPiEnd(String text, int pos, int end) {
    final endIdx = text.indexOf('?>', pos);
    if (endIdx == -1 || endIdx + 2 > end) {
      return end;
    }
    return endIdx + 2;
  }

  int _findDoctypeEnd(String text, int pos, int end) {
    // DOCTYPE can contain internal subset in brackets
    var depth = 0;
    while (pos < end) {
      final c = text[pos];
      if (c == '[') {
        depth++;
      } else if (c == ']') {
        depth--;
      } else if (c == '>' && depth == 0) {
        return pos + 1;
      }
      pos++;
    }
    return end;
  }
}
