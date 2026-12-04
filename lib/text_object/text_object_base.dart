import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../range.dart';
import '../regex.dart';
import '../string_ext.dart';

/// Base class for text object actions.
///
/// Text objects define ranges of text (word, paragraph, quoted string, etc.)
/// that can be operated on with operators like delete, change, yank.
/// Implement [call] to define the text object behavior.
///
/// All text object actions should be const-constructible for zero allocation.
abstract class TextObjectAction {
  const TextObjectAction();

  /// Execute the text object to get a range.
  ///
  /// [e] Editor instance
  /// [f] FileBuffer instance
  /// [offset] Current offset (cursor position)
  /// Returns the Range representing this text object, or an empty range
  /// (start == end) if the text object is not found.
  Range call(Editor e, FileBuffer f, int offset);

  /// Find matching bracket pair containing offset.
  /// Returns (openPos, closePos) or (-1, -1) if not found.
  (int, int) findMatchingPair(
    FileBuffer f,
    int offset,
    String open,
    String close,
  ) {
    final text = f.text;
    final char = offset < text.length ? text[offset] : '';

    // On a closing bracket: treat it as being inside the pair
    if (char == close) {
      final openPos = text.matchBackward(offset - 1, open, close);
      return openPos == -1 ? (-1, -1) : (openPos, offset);
    }

    // On an opening bracket, or search backwards for the enclosing one
    final openPos = char == open
        ? offset
        : text.matchBackward(offset - 1, open, close);
    if (openPos == -1) return (-1, -1);

    final closePos = text.matchForward(openPos + 1, open, close);
    return closePos == -1 ? (-1, -1) : (openPos, closePos);
  }

  /// Find quote pair on same line containing offset.
  /// Returns (openPos, closePos) or (-1, -1) if not found.
  (int, int) findQuotePair(FileBuffer f, int offset, String quote) {
    final text = f.text;

    final lineStart = f.lineStart(offset);
    final lineEnd = f.lineEnd(offset);

    // Find all quote positions on the line
    final quotePositions = <int>[];
    for (var i = lineStart; i < lineEnd; i++) {
      if (text[i] == quote) {
        // Skip escaped quotes (simple check for backslash before)
        if (i > lineStart && text[i - 1] == '\\') continue;
        quotePositions.add(i);
      }
    }

    // Find pair that contains offset
    for (var i = 0; i < quotePositions.length - 1; i += 2) {
      final open = quotePositions[i];
      final close = quotePositions[i + 1];
      if (offset >= open && offset <= close) {
        return (open, close);
      }
    }

    // If cursor is on a quote, try to use it as start or end
    if (quotePositions.contains(offset)) {
      final idx = quotePositions.indexOf(offset);
      if (idx % 2 == 0 && idx + 1 < quotePositions.length) {
        // Cursor on opening quote
        return (quotePositions[idx], quotePositions[idx + 1]);
      } else if (idx % 2 == 1) {
        // Cursor on closing quote
        return (quotePositions[idx - 1], quotePositions[idx]);
      }
    }

    return (-1, -1);
  }

  /// The graphemes around [offset] that pass [test]: back from [offset],
  /// and forward from the grapheme at [offset] on.
  Range expandWhile(FileBuffer f, int offset, bool Function(String g) test) {
    final text = f.text;
    var start = offset;
    while (start > 0) {
      final prev = f.prevGrapheme(start);
      if (!test(text.substring(prev, start))) break;
      start = prev;
    }
    var end = offset;
    while (end < text.length) {
      final next = f.nextGrapheme(end);
      if (!test(text.substring(end, next))) break;
      end = next;
    }
    return Range(start, end);
  }

  /// Whether grapheme [g] is a word character, by its base character (see
  /// [Regex.wordChar]).
  bool isWordChar(String g) =>
      Regex.wordChar.hasMatch(String.fromCharCode(g.runes.first));

  /// Whitespace check
  bool isWhitespace(String char) {
    return char == ' ' || char == '\t';
  }

  /// The run of empty lines at [offset], or null if [offset] is not on an
  /// empty line.
  Range? emptyLinesAt(FileBuffer f, int offset) {
    final first = f.lineNumber(offset);
    bool isEmpty(int line) => f.lines[line].start == f.lines[line].end;
    if (!isEmpty(first)) return null;
    var start = first;
    var end = first;
    while (start > 0 && isEmpty(start - 1)) {
      start--;
    }
    while (end + 1 < f.totalLines && isEmpty(end + 1)) {
      end++;
    }
    return Range(f.lines[start].start, f.lines[end].end + 1);
  }
}
