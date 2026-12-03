import 'dart:math';

import '../bindings.dart';
import '../editor.dart';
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
    f.input.lineEdit += s;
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

/// Delete last character in line edit buffer, or exit if empty.
class LineEditBackspace extends Action {
  const LineEditBackspace();

  @override
  void call(Editor e, FileBuffer f) {
    final String lineEdit = f.input.lineEdit;
    if (lineEdit.isEmpty) {
      f.setMode(e, .normal);
    } else {
      f.input.lineEdit = lineEdit.substring(
        0,
        lineEdit.prevGraphemeAt(lineEdit.length),
      );
    }
  }
}

/// Execute the command in line edit buffer.
class LineEditExecuteCommand extends Action {
  const LineEditExecuteCommand();

  @override
  void call(Editor e, FileBuffer f) {
    final String command = f.input.lineEdit;
    List<String> args = command.split(' ');
    String cmd = args.isNotEmpty ? args.first : command;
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
    f.edit.motion = switch (dir) {
      .forward => Motion(.searchNext),
      .backward => Motion(.searchPrev),
    };
    f.edit.findStr = f.input.lineEdit;
    f.input.lineEdit = '';
    e.commitEdit(f.edit.build());
  }
}
