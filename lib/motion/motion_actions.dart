import 'dart:math';

import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../regex.dart';
import '../regex_ext.dart';
import '../string_ext.dart';
import 'motion_base.dart';

/// Move to next character (l)
class CharNext extends MotionAction {
  const CharNext();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    int next = f.nextGrapheme(offset);
    if (next >= f.text.length) return offset;
    return next;
  }
}

/// Move to previous character (h)
class CharPrev extends MotionAction {
  const CharPrev();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    if (offset <= 0) return 0;
    return f.prevGrapheme(offset);
  }
}

/// Move to next line (j) - linewise
class LineDown extends MotionAction {
  const LineDown();

  @override
  int call(Editor e, FileBuffer f, int offset) =>
      _moveVertical(e, f, offset, 1);
}

/// Move to previous line (k) - linewise
class LineUp extends MotionAction {
  const LineUp();

  @override
  int call(Editor e, FileBuffer f, int offset) =>
      _moveVertical(e, f, offset, -1);
}

/// Move [delta] lines keeping the visual column. With
/// `preserveColumnOnVerticalMove`, the sticky [FileBuffer.desiredColumn] is
/// used and kept for subsequent vertical moves.
int _moveVertical(Editor e, FileBuffer f, int offset, int delta) {
  final target = f.lineNumber(offset) + delta;
  if (target < 0 || target >= f.totalLines) return offset;

  final tabWidth = e.config.tabWidth;
  final sticky = e.config.preserveColumnOnVerticalMove;
  final column =
      (sticky ? f.desiredColumn : null) ?? f.visualColumn(offset, tabWidth);
  if (sticky) f.desiredColumn = column;
  return f.offsetAtVisualColumn(
    line: target,
    column: column,
    tabWidth: tabWidth,
    clamp: .lineEnd,
  );
}

/// Move to start of line (0)
class LineStart extends MotionAction {
  const LineStart();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    return f.lineStart(offset);
  }
}

/// Move to end of line ($) - inclusive
/// Returns the newline character position at the end of the line.
class LineEnd extends MotionAction {
  const LineEnd();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final lineEndOff = f.lineEnd(offset);

    // Set desiredColumn to end-of-line sentinel for sticky column
    if (e.config.preserveColumnOnVerticalMove) {
      f.desiredColumn = MotionAction.endOfLineColumn;
    }

    // Go to the newline position (makes newline reachable by cursor)
    return lineEndOff;
  }
}

/// Move to first non-blank character (^) - linewise
class FirstNonBlank extends MotionAction {
  const FirstNonBlank();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    int lineNum = f.lineNumber(offset);
    int lineStartOff = f.lines[lineNum].start;
    String lineText = f.lineTextAt(lineNum);
    final int firstNonBlankIdx = lineText.indexOf(Regex.nonSpace);
    return firstNonBlankIdx == -1
        ? lineStartOff
        : lineStartOff + firstNonBlankIdx;
  }
}

/// Move to next word/WORD (w/W)
class WordNextMotion extends MotionAction {
  final RegExp pattern;
  const WordNextMotion(this.pattern);

  @override
  int call(Editor e, FileBuffer f, int offset) {
    return pattern.nextMatch(f.text, offset);
  }
}

/// Move to previous word/WORD (b/B)
class WordPrevMotion extends MotionAction {
  final RegExp pattern;
  const WordPrevMotion(this.pattern);

  @override
  int call(Editor e, FileBuffer f, int offset) {
    return pattern.prevMatch(f.text, offset);
  }
}

/// Move to just after the end of the word under or after the cursor, across
/// lines and past empty lines (Alt-Right in insert mode, as in most editors).
/// Stays put at the end of the text.
class WordEndAfterMotion extends MotionAction {
  const WordEndAfterMotion();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    for (final m in Regex.word.allMatches(f.text, offset)) {
      if (m.end > offset && m[0] != '\n') return m.end;
    }
    return offset;
  }
}

/// Move to end of word/WORD (e/E) - inclusive
/// Returns the position of the last character of the word.
class WordEndMotion extends MotionAction {
  final RegExp pattern;
  const WordEndMotion(this.pattern);

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final matches = pattern.allMatches(f.text, offset);
    if (matches.isEmpty) return offset;
    final match = matches.firstWhere(
      (m) => offset < f.prevGrapheme(m.end),
      orElse: () => matches.first,
    );
    return f.prevGrapheme(match.end); // Position ON the last char
  }
}

/// Move to end of previous word/WORD (ge/gE) - inclusive
class WordEndPrevMotion extends MotionAction {
  final RegExp pattern;
  const WordEndPrevMotion(this.pattern);

  @override
  int call(Editor e, FileBuffer f, int offset, {int chunkSize = 1000}) {
    int searchStart = max(0, offset - chunkSize);

    while (true) {
      final matches = pattern.allMatchesEndingBefore(
        f.text,
        start: searchStart,
        endBefore: offset,
      );
      final lastMatch = matches.lastOrNull;
      if (lastMatch != null) return f.prevGrapheme(lastMatch.end);

      // No match found - expand search or give up
      if (searchStart == 0) return offset;
      searchStart = max(0, searchStart - chunkSize);
    }
  }
}

/// Move to start of file or line number (gg) - linewise
class FileStart extends MotionAction {
  const FileStart();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    var targetLine = 0;
    if (f.edit.count != null) {
      targetLine = min(f.edit.count! - 1, f.totalLines - 1);
    }
    int lineStartOff = f.lineOffset(targetLine);
    return const FirstNonBlank().call(e, f, lineStartOff);
  }
}

/// Move to end of file or line number (G) - linewise
class FileEnd extends MotionAction {
  const FileEnd();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    int targetLine = f.totalLines - 1;
    if (f.edit.count != null) {
      targetLine = min(f.edit.count! - 1, f.totalLines - 1);
    }
    int lineStartOff = f.lineOffset(targetLine);
    return const FirstNonBlank().call(e, f, lineStartOff);
  }
}

/// Move to the very start of the text (Ctrl-Home in insert mode).
class TextStart extends MotionAction {
  const TextStart();

  @override
  int call(Editor e, FileBuffer f, int offset) => 0;
}

/// Move to the very end of the text, before the final newline (Ctrl-End in
/// insert mode).
class TextEnd extends MotionAction {
  const TextEnd();

  @override
  int call(Editor e, FileBuffer f, int offset) => f.text.length - 1;
}

/// Find next character (f) - inclusive
/// Returns the position of the matched character.
class FindNextChar extends MotionAction {
  const FindNextChar();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final findStr = f.edit.findStr ?? f.readNextChar();
    f.edit.findStr = findStr;
    return findStr.literal.nextMatch(f.text, offset);
  }
}

/// Find previous character (F) - inclusive
class FindPrevChar extends MotionAction {
  const FindPrevChar();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final findStr = f.edit.findStr ?? f.readNextChar();
    f.edit.findStr = findStr;
    return findStr.literal.prevMatch(f.text, offset);
  }
}

/// Find till next character (t) - inclusive, stops one before
class FindTillNextChar extends MotionAction {
  const FindTillNextChar();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final next = const FindNextChar().call(e, f, offset);
    // Move back one grapheme, but not past original position
    if (next > offset) {
      return max(f.prevGrapheme(next), offset);
    }
    return next;
  }
}

/// Find till previous character (T) - inclusive, stops one after
class FindTillPrevChar extends MotionAction {
  const FindTillPrevChar();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final prev = const FindPrevChar().call(e, f, offset);
    // Move forward one grapheme, but not past original position
    if (prev < offset) {
      return min(f.nextGrapheme(prev), offset);
    }
    return prev;
  }
}

/// Move to next paragraph (})
class ParagraphNext extends MotionAction {
  const ParagraphNext();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    return Regex.paragraph.nextMatch(f.text, offset, skip: 1);
  }
}

/// Move to previous paragraph ({)
class ParagraphPrev extends MotionAction {
  const ParagraphPrev();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    return Regex.paragraphPrev.prevMatch(f.text, offset);
  }
}

/// Move to next sentence ())
class SentenceNext extends MotionAction {
  const SentenceNext();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    return Regex.sentence.nextMatch(f.text, offset, skip: 1);
  }
}

/// Move to previous sentence (()
class SentencePrev extends MotionAction {
  const SentencePrev();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    return Regex.sentence.prevMatch(f.text, offset);
  }
}

enum SameWordDir { next, prev }

/// Move to next/previous same word (* / #)
///
/// If the cursor is not on a word, moves to the start of the next word.
/// If the cursor is on a word, finds the next (or previous) occurrence
/// of that exact word and stores it in `findStr`.
///
/// Note: matching is a plain substring search without word boundaries,
/// so a word like `cat` also matches inside `concat` (unlike vim's `*`,
/// which uses `\<word\>` boundaries).
class SameWordMotion extends MotionAction {
  final SameWordDir direction;
  const SameWordMotion(this.direction);

  @override
  int call(Editor e, FileBuffer f, int offset, {int chunkSize = 1000}) {
    final text = f.text;
    // Find word containing cursor - search backwards in chunks
    int searchStart = max(0, offset - chunkSize);

    while (true) {
      final matches = Regex.word.allMatches(text, searchStart);
      Match? match;
      for (final m in matches) {
        if (offset < m.end) {
          match = m;
          break;
        }
      }

      if (match != null) {
        final word = text.substring(match.start, match.end);
        f.edit.findStr = word;
        // We are not on the word - move to its start
        if (offset < match.start || offset >= match.end) {
          return match.start;
        }
        // We are on the word - find the next/prev same word
        final pattern = word.literal;
        final int index = direction == .next
            ? text.indexOf(pattern, match.end)
            : text.lastIndexOf(pattern, max(0, match.start - 1));
        return index == -1 ? match.start : index;
      }

      // No match found - expand search or give up
      if (searchStart == 0) return offset;
      searchStart = max(0, searchStart - chunkSize);
    }
  }
}

/// Search next (n)
class SearchNext extends MotionAction {
  const SearchNext();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final String pattern = f.edit.findStr ?? '';
    return pattern.literal.nextMatch(f.text, offset, skip: 1);
  }
}

/// Search previous (N)
class SearchPrev extends MotionAction {
  const SearchPrev();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final String pattern = f.edit.findStr ?? '';
    return pattern.literal.prevMatch(f.text, offset);
  }
}

/// Match bracket (%) - jump to matching (), {}, []
/// If cursor is on a bracket, jump to its match.
/// If cursor is not on a bracket, search forward on the current line
/// for a bracket and jump to its match.
class MatchBracket extends MotionAction {
  const MatchBracket();

  static const _pairs = {'(': ')', '{': '}', '[': ']'};
  static const _brackets = {'(', ')', '{', '}', '[', ']'};

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final text = f.text;
    if (offset >= text.length) return offset;

    // Use the bracket under the cursor, or the next one on the line
    var pos = offset;
    final lineEnd = f.lineEnd(offset);
    while (pos < lineEnd && !_brackets.contains(text[pos])) {
      pos++;
    }
    if (pos >= lineEnd) return offset;

    final c = text[pos];
    final close = _pairs[c];
    final match = close != null
        ? text.matchForward(pos + 1, c, close)
        : text.matchBackward(
            pos - 1,
            _pairs.entries.firstWhere((p) => p.value == c).key,
            c,
          );
    return match == -1 ? offset : match;
  }
}

/// Linewise motion for same-line operators (dd, yy, cc)
class Linewise extends MotionAction {
  const Linewise();

  @override
  int call(Editor e, FileBuffer f, int offset) {
    final lineNum = f.lineNumber(offset);
    final lineEndOff = f.lines[lineNum].end;
    final lineStartOff = f.lines[lineNum].start;

    // If already at line end (but not an empty line), move to end of next line
    // This enables count support (e.g., 3dd deletes 3 lines)
    // For empty lines (lineStart == lineEnd), stay on current line
    if (offset >= lineEndOff &&
        lineStartOff != lineEndOff &&
        lineEndOff + 1 < f.text.length) {
      return f.lines[lineNum + 1].end;
    }
    return lineEndOff;
  }
}
