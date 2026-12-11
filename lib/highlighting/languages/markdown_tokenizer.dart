import '../token.dart';
import '../tokenizer.dart';

/// Regex-based tokenizer for Markdown files.
///
/// Produces tokens with absolute offsets for a given text range.
class MarkdownTokenizer extends MultilineTokenizer {
  /// Code fence marker (``` or ~~~), possibly indented (in a list item)
  static final _codeFence = RegExp(r'[ \t]*(`{3,}|~{3,})');

  /// Inline code
  static final _inlineCode = RegExp(r'`[^`\n]+`');

  /// Headers at start of line (# to ######)
  static final _header = RegExp(r'#{1,6}\s');

  /// Bold **text** or __text__
  static final _bold = RegExp(r'\*\*[^*\n]+\*\*|__[^_\n]+__');

  /// Italic *text* or _text_ (not inside words for underscore)
  static final _italic = RegExp(
    r'(?<!\*)\*(?!\*)[^*\n]+\*(?!\*)|(?<![a-zA-Z])_(?!_)[^_\n]+_(?![a-zA-Z_])',
  );

  /// Links [text](url)
  static final _link = RegExp(r'\[[^\]\n]+\]\([^)\n]+\)');

  /// Blockquote at start of line
  static final _blockquote = RegExp(r'>\s?');

  /// List item at start of line
  static final _listItem = RegExp(r'[ \t]*(?:[-*+]|\d+\.)\s');

  @override
  List<Token> tokenize(String text, int start, int end) {
    final tokens = <Token>[];
    var pos = start;

    // If starting inside a fenced code block, find its end
    final open = findMultiline(text, start);
    if (open != null) {
      pos = _codeBlock(text, pos, pos, end, open.delimiter!, tokens);
    }

    while (pos < end) {
      // Check for code fence at start of line
      if (isLineStart(text, pos)) {
        final fenceMatch = _codeFence.matchAsPrefix(text, pos);
        if (fenceMatch != null) {
          final bodyStart = findLineEnd(text, pos, text.length) + 1;
          final fence = fenceMatch.group(1)!;
          pos = _codeBlock(text, pos, bodyStart, end, fence, tokens);
          continue;
        }

        // Headers - highlight the whole line
        final headerMatch = _header.matchAsPrefix(text, pos);
        if (headerMatch != null) {
          final lineEnd = findLineEnd(text, pos, end);
          tokens.add(Token(.keyword, pos, lineEnd));
          pos = lineEnd;
          continue;
        }

        // Blockquote - highlight the whole line with muted color
        final quoteMatch = _blockquote.matchAsPrefix(text, pos);
        if (quoteMatch != null) {
          final lineEnd = findLineEnd(text, pos, end);
          tokens.add(Token(.lineComment, pos, lineEnd));
          pos = lineEnd;
          continue;
        }

        // List items
        final listMatch = _listItem.matchAsPrefix(text, pos);
        if (listMatch != null) {
          tokens.add(Token(.number, pos, listMatch.end));
          pos = listMatch.end;
          continue;
        }
      }

      // Inline code (highest priority for inline elements)
      final codeMatch = _inlineCode.matchAsPrefix(text, pos);
      if (codeMatch != null) {
        tokens.add(Token(.string, pos, codeMatch.end));
        pos = codeMatch.end;
        continue;
      }

      // Bold
      final boldMatch = _bold.matchAsPrefix(text, pos);
      if (boldMatch != null) {
        tokens.add(Token(.literal, pos, boldMatch.end));
        pos = boldMatch.end;
        continue;
      }

      // Links
      final linkMatch = _link.matchAsPrefix(text, pos);
      if (linkMatch != null) {
        tokens.add(Token(.type, pos, linkMatch.end));
        pos = linkMatch.end;
        continue;
      }

      // Italic
      final italicMatch = _italic.matchAsPrefix(text, pos);
      if (italicMatch != null) {
        tokens.add(Token(.type, pos, italicMatch.end));
        pos = italicMatch.end;
        continue;
      }

      pos++;
    }

    return tokens;
  }

  @override
  Multiline? scanMultiline(String text, int from, int start) {
    var pos = from; // a line start
    while (pos < start) {
      final lineEnd = text.indexOf('\n', pos);
      if (lineEnd == -1) break;
      final fenceMatch = _codeFence.matchAsPrefix(text, pos);
      if (fenceMatch != null) {
        final fence = fenceMatch.group(1)!;
        final close = _closingFence(text, lineEnd + 1, start, fence);
        if (close == -1 || close >= start) return Multiline(fence);
        pos = close + 1;
        continue;
      }
      pos = lineEnd + 1;
    }
    return null;
  }

  /// Adds a token for a code block from [pos] whose body starts at
  /// [bodyStart], up to its closing fence or [end], and returns where it
  /// ends.
  int _codeBlock(
    String text,
    int pos,
    int bodyStart,
    int end,
    String fence,
    List<Token> tokens,
  ) {
    final close = _closingFence(text, bodyStart, end, fence);
    final blockEnd = close == -1 || close > end ? end : close;
    tokens.add(Token(.blockComment, pos, blockEnd));
    return blockEnd;
  }

  /// End (the offset of the `\n`) of the first line from [pos] that closes
  /// a code block opened with [fence], among lines starting before [limit],
  /// or -1.
  int _closingFence(String text, int pos, int limit, String fence) {
    final fenceChar = fence.codeUnitAt(0);
    while (pos < limit) {
      var i = pos;
      while (i < text.length && (text[i] == ' ' || text[i] == '\t')) {
        i++;
      }
      var count = 0;
      while (i < text.length && text.codeUnitAt(i) == fenceChar) {
        count++;
        i++;
      }
      final lineEnd = findLineEnd(text, i, text.length);
      // A closing fence has at least as many chars as the opening one
      if (count >= fence.length) return lineEnd;
      pos = lineEnd + 1;
    }
    return -1;
  }
}
