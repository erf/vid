import 'dart:math';

import '../bindings.dart';
import '../command.dart';
import '../editor.dart';
import '../edit_operation.dart';
import '../file_buffer/file_buffer.dart';
import '../input_state.dart';
import '../motion/motion.dart';
import '../regex.dart';
import '../string_ext.dart';
import 'action_base.dart';
import '../line_edit/line_edit_actions.dart';

/// Utility methods for line edit input mode.
class LineEditInputActions {
  /// Add character to line edit buffer.
  static void input(Editor e, FileBuffer f, String s) {
    // Unbound control keys and escape sequences (arrows, ...) are not text
    if (s.isControlKey) return;
    final input = f.input;
    final text = input.lineEdit;
    final cursor = input.lineEditCursor;
    input.lineEdit = text.replaceRange(cursor, cursor, s);
    input.lineEditCursor = cursor + s.length;
  }

  /// Delete [start, end) from the line and put the cursor at [start].
  static void delete(FileBuffer f, int start, int end) {
    final input = f.input;
    input.lineEdit = input.lineEdit.replaceRange(start, end, '');
    input.lineEditCursor = start;
  }
}

/// Recall an older or newer line from history (Up/Down). Only entries that
/// start with the text typed before browsing are shown; going past the
/// newest brings that text back.
class LineEditHistoryMove extends Action {
  final bool older;
  const LineEditHistoryMove({required this.older});

  @override
  void call(Editor e, FileBuffer f) {
    final history = f.mode == .command ? e.commandHistory : e.searchHistory;
    final entries = history.entries;
    final input = f.input;

    // Start browsing anew unless the line still shows where we went.
    final index = input.historyIndex;
    final browsing =
        index != null &&
        index <= entries.length &&
        input.lineEdit ==
            (index < entries.length ? entries[index] : input.historyPrefix);
    if (!browsing) {
      input.historyPrefix = input.lineEdit;
      input.historyIndex = entries.length;
    }

    final from = input.historyIndex!;
    final prefix = input.historyPrefix;
    final found = history.find(from, prefix, older: older);
    if (found != null) {
      input.historyIndex = found;
      input.lineEdit = entries[found];
    } else if (!older && from < entries.length) {
      input.historyIndex = entries.length;
      input.lineEdit = prefix;
    }
  }
}

enum LineEditCursorPos { left, right, start, end, wordLeft, wordRight }

/// Move the cursor in the command or search line.
class LineEditCursor extends Action {
  final LineEditCursorPos position;
  const LineEditCursor(this.position);

  @override
  void call(Editor e, FileBuffer f) {
    final input = f.input;
    final text = input.lineEdit;
    final cursor = input.lineEditCursor;
    input.lineEditCursor = switch (position) {
      .left => text.prevGraphemeAt(cursor),
      .right => text.nextGraphemeAt(cursor),
      .start => 0,
      .end => text.length,
      .wordLeft => text.prevWordStartAt(cursor),
      .wordRight => text.nextWordEndAt(cursor),
    };
  }
}

/// Delete the character after the cursor in the command or search line.
class LineEditDelete extends Action {
  const LineEditDelete();

  @override
  void call(Editor e, FileBuffer f) {
    final cursor = f.input.lineEditCursor;
    final next = f.input.lineEdit.nextGraphemeAt(cursor);
    LineEditInputActions.delete(f, cursor, next);
  }
}

/// Delete the word before the cursor in the command or search line.
class LineEditDeleteWord extends Action {
  const LineEditDeleteWord();

  @override
  void call(Editor e, FileBuffer f) {
    final cursor = f.input.lineEditCursor;
    final start = f.input.lineEdit.prevWordStartAt(cursor);
    LineEditInputActions.delete(f, start, cursor);
  }
}

/// Leave the command or search line, discarding what was typed (Esc).
class LineEditEscape extends Action {
  const LineEditEscape();

  @override
  void call(Editor e, FileBuffer f) {
    f.input.lineEdit = '';
    f.setMode(e, .normal);
  }
}

/// Delete the character before the cursor in the line, or leave the line
/// if it is empty.
class LineEditBackspace extends Action {
  const LineEditBackspace();

  @override
  void call(Editor e, FileBuffer f) {
    final String lineEdit = f.input.lineEdit;
    if (lineEdit.isEmpty) {
      f.setMode(e, .normal);
    } else {
      final cursor = f.input.lineEditCursor;
      LineEditInputActions.delete(f, lineEdit.prevGraphemeAt(cursor), cursor);
    }
  }
}

/// Execute the command in line edit buffer.
class LineEditExecuteCommand extends Action {
  const LineEditExecuteCommand();

  @override
  void call(Editor e, FileBuffer f) {
    final String command = f.input.lineEdit;
    e.commandHistory.add(command);
    final cmd = LineEditCommand.parseArgs(command).first;
    if (lineEditCommands.containsKey(cmd)) {
      lineEditCommands[cmd]!.execute(e, f, '');
      return;
    }
    if (command.startsWith(Regex.substitute)) {
      const CmdSubstitute()(e, f, [command]);
      f.input.lineEdit = '';
      return;
    }
    f.input.lineEdit = '';
    f.setMode(e, .normal);
    e.showMessage(.error('Unknown command: \'$command\''));
  }
}

/// Complete the command name in line edit buffer (Tab).
///
/// Extends the input to the longest common prefix of matching commands. If
/// that adds nothing and there are several matches, lists them; pressing Tab
/// again cycles through them.
class LineEditComplete extends Action {
  const LineEditComplete();

  @override
  void call(Editor e, FileBuffer f) {
    final input = f.input;
    final prefix = input.lineEdit;

    // Tab again after listing: cycle, unless the input was edited since.
    final completions = input.completions;
    final index = input.completionIndex;
    if (completions.isNotEmpty && index >= 0 && completions[index] == prefix) {
      _select(e, input, (index + 1) % completions.length);
      return;
    }
    input.completions = [];

    // Only the command name is completed, not its arguments.
    if (prefix.contains(' ')) return;
    final matches =
        lineEditCommands.keys
            .where((k) => k.isNotEmpty && k.startsWith(prefix))
            .toList()
          ..sort();
    if (matches.isEmpty) {
      e.showMessage(.error('No matching command: \'$prefix\''));
      return;
    }
    final common = matches.reduce(_commonPrefix);
    if (common.length > prefix.length) {
      input.lineEdit = common;
    } else if (matches.length > 1) {
      input.completions = matches;
      // Keep the input if it is a command itself, else take the first match.
      _select(e, input, max(matches.indexOf(prefix), 0));
    }
  }

  static void _select(Editor e, InputState input, int index) {
    input.completionIndex = index;
    input.lineEdit = input.completions[index];
    final list = [
      for (final (i, c) in input.completions.indexed) i == index ? '[$c]' : c,
    ];
    e.showMessage(.info(list.join(' ')));
  }

  static String _commonPrefix(String a, String b) {
    var i = 0;
    while (i < a.length && i < b.length && a[i] == b[i]) {
      i++;
    }
    return a.substring(0, i);
  }
}

/// Search direction for line-edit search.
enum SearchDir { forward, backward }

/// Execute the search pattern in line edit buffer.
class LineEditExecuteSearch extends Action {
  final SearchDir dir;
  const LineEditExecuteSearch([this.dir = SearchDir.forward]);

  @override
  void call(Editor e, FileBuffer f) {
    f.setMode(e, .normal);
    final pattern = f.input.lineEdit;
    f.edit.motion = switch (dir) {
      .forward => Motion(.searchNext, findStr: pattern),
      .backward => Motion(.searchPrev, findStr: pattern),
    };
    e.searchHistory.add(f.input.lineEdit);
    f.input.lineEdit = '';
    commitEdit(e, f, f.edit.build());
  }
}
