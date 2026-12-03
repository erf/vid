import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../range.dart';
import '../string_ext.dart';
import 'action_base.dart';

/// Utility methods for replace mode actions.
class ReplaceActions {
  /// Replace single character under cursor and return to normal mode (r command).
  /// Cursor stays in place (vim behavior).
  static void replaceSingle(Editor e, FileBuffer f, String s) {
    f.setMode(e, .normal);
    // r followed by an arrow or other control key cancels
    if (s.isControlKey) return;
    // Nothing to replace on an empty line (cursor on the newline)
    if (f.text[f.cursor] == '\n') return;
    f.replaceAt(f.cursor, s, config: e.config);
    // Cursor stays in place for single 'r' command
  }

  /// Replace character under cursor and stay in replace mode (for R command).
  /// If at newline, insert instead of replace (allows extending past line end).
  /// Advances cursor after replacement.
  static void replace(Editor e, FileBuffer f, String s) {
    // Unbound control keys and escape sequences are not text
    if (s.isControlKey) return;
    // If at newline or at end of text, insert instead of replace
    if (f.cursor >= f.text.length - 1 || f.text[f.cursor] == '\n') {
      f.insertAt(f.cursor, s, config: e.config);
      f.cursor += s.length;
      f.clampCursor();
      return;
    }

    f.replaceAt(f.cursor, s, config: e.config);
    // Move cursor forward to next grapheme position
    f.cursor = f.nextGrapheme(f.cursor);
    f.clampCursor();
  }
}

/// Exit replace mode and return to normal mode.
/// Moves cursor back one char (vim behavior), but not past line start.
class ReplaceEscape extends Action {
  const ReplaceEscape();

  @override
  void call(Editor e, FileBuffer f) {
    f.setMode(e, .normal);
    int lineStart = f.lineStart(f.cursor);
    int prev = f.prevGrapheme(f.cursor);
    // Only move back if we won't go before line start
    if (prev >= lineStart) {
      f.cursor = prev;
    }
    f.clampCursor();
  }
}

/// Delete character before cursor in replace mode.
/// TODO: Proper vim behavior should restore the original character that was
/// replaced, not just delete. This requires tracking original chars when
/// entering replace mode.
class ReplaceBackspace extends Action {
  const ReplaceBackspace();

  @override
  void call(Editor e, FileBuffer f) {
    if (f.cursor == 0) return;
    int prevPos = f.prevGrapheme(f.cursor);
    f.deleteRange(Range(prevPos, f.cursor), config: e.config);
    f.cursor = prevPos;
  }
}
