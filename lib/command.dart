import 'edit_operation.dart';

import 'operator/operator_actions.dart';
import 'editor.dart';
import 'file_buffer/file_buffer.dart';
import 'modes.dart';
import 'motion/motion.dart';
import 'motion/motion_actions.dart';
import 'motion/motion_type_ext.dart';
import 'selection.dart';
import 'string_ext.dart';
import 'action/action_type.dart';
import 'action/action_type_ext.dart';
import 'line_edit/line_edit_type.dart';
import 'line_edit/line_edit_type_ext.dart';
import 'operator/operator_type.dart';
import 'operator/operator_type_ext.dart';
import 'text_object/text_object_type.dart';
import 'text_object/text_object_type_ext.dart';

abstract class Command {
  const Command();

  void execute(Editor e, FileBuffer f, String s) {}
}

/// Command that executes an action without needing the input character.
/// Use for actions like escape, backspace, enter, etc.
class ActionCommand extends Command {
  final ActionType type;

  const ActionCommand(this.type);

  @override
  void execute(Editor e, FileBuffer f, String s) {
    type.fn(e, f);
    // A count or pending edit applies to this command only.
    f.edit.reset();
  }
}

/// Command that executes an action with the input character.
/// Use for default insert handlers, replace mode, etc.
class InputCommand extends Command {
  final void Function(Editor, FileBuffer, String) action;

  const InputCommand(this.action);

  @override
  void execute(Editor e, FileBuffer f, String s) => action(e, f, s);
}

/// Command that re-executes a sequence of keys.
class AliasCommand extends Command {
  final String alias;

  const AliasCommand(this.alias);

  @override
  void execute(Editor e, FileBuffer f, String s) => e.alias(alias);
}

/// Command that switches to a different mode.
class ModeCommand extends Command {
  final Mode mode;

  const ModeCommand(this.mode);

  @override
  void execute(Editor e, FileBuffer f, String s) {
    f.setMode(e, mode);
    f.edit.reset();
  }
}

/// Command that handles count prefix (0-9).
/// '0' without a count moves to line start, otherwise accumulates digits.
class CountCommand extends Command {
  final int count;

  const CountCommand(this.count);

  @override
  void execute(Editor e, FileBuffer f, String s) {
    final EditBuilder edit = f.edit;
    if (edit.count == null && count == 0) {
      edit.motion = Motion(.lineStart, linewise: true);
      commitEdit(e, f, edit.build());
    } else {
      edit.count = (edit.count ?? 0) * 10 + count;
    }
  }
}

/// Command that executes a motion.
class MotionCommand extends Command {
  final Motion motion;

  const MotionCommand(this.motion);

  @override
  void execute(Editor e, FileBuffer f, String s) {
    if (motion.type.needsChar) {
      // Wait for the target key (f/F/t/T), then run the motion.
      f.input.pendingChar = (key) {
        f.edit.motion = motion.withFindStr(key);
        commitEdit(e, f, f.edit.build());
      };
      return;
    }
    f.edit.motion = switch (motion.type) {
      // * and # remember the word, for n and N
      .sameWordNext || .sameWordPrev => switch (SameWordMotion.wordAt(
        f.text,
        f.cursor,
      )) {
        final word? => motion.withFindStr(word),
        null => motion,
      },
      _ => motion,
    };
    commitEdit(e, f, f.edit.build());
  }
}

/// Command that starts an operator (d, c, y, etc.).
class OperatorCommand extends Command {
  final OperatorType type;

  const OperatorCommand(this.type);

  @override
  void execute(Editor e, FileBuffer f, String s) {
    // If there are visual selections, operate on them immediately
    if (OperatorActions.handleVisualSelections(e, f, type)) {
      return;
    }
    // Otherwise, enter operator-pending mode to wait for a motion
    f.setMode(e, .operatorPending);
    f.edit.op = type.fn;
  }
}

/// Command that handles repeated operator (dd, yy, cc).
/// Applies the operator to the current line.
class OperatorPendingSameCommand extends OperatorCommand {
  const OperatorPendingSameCommand(super.type);

  @override
  void execute(Editor e, FileBuffer f, String s) {
    if (f.edit.op == type.fn) {
      f.edit.motion = Motion(.linewise, linewise: true);
      commitEdit(e, f, f.edit.build());
    } else {
      f.setMode(e, .normal);
      f.edit.reset();
    }
  }
}

/// Command that cancels operator-pending mode.
class OperatorEscapeCommand extends Command {
  const OperatorEscapeCommand();

  @override
  void execute(Editor e, FileBuffer f, String s) {
    f.setMode(e, .normal);
    f.edit.reset();
  }
}

/// Command that executes a line edit command with parsed arguments.
class LineEditCommand extends Command {
  final LineEditType type;

  const LineEditCommand(this.type);

  /// Split a command line into the command name and, if there is more, the
  /// rest of the line as one argument (a path may contain spaces).
  static List<String> parseArgs(String line) {
    final trimmed = line.trim();
    final space = trimmed.indexOf(' ');
    if (space == -1) return [trimmed];
    return [
      trimmed.substring(0, space),
      trimmed.substring(space + 1).trimLeft(),
    ];
  }

  @override
  void execute(Editor e, FileBuffer f, String s) {
    type.fn(e, f, parseArgs(f.input.lineEdit));
    f.input.lineEdit = '';
  }
}

/// Command for text objects (i(, a{, iw, etc.) used in operator-pending mode.
/// Returns a Range for the operator to act on.
class TextObjectCommand extends Command {
  final TextObjectType type;

  const TextObjectCommand(this.type);

  @override
  void execute(Editor e, FileBuffer f, String s) {
    if (f.mode case .visual || .visualLine) {
      _select(e, f);
      f.edit.reset();
      return;
    }
    if (f.mode != .operatorPending) return;

    final op = f.edit.op;
    if (op == null) {
      f.setMode(e, .normal);
      f.edit.reset();
      return;
    }

    // Build ranges for all cursors (multi-cursor support)
    final ranges = <Selection>[];
    for (final sel in f.selections) {
      final range = type.fn(e, f, sel.cursor);
      if (range.start == range.end) continue;
      final norm = range.norm;
      ranges.add(Selection(norm.start, norm.end));
    }

    // Sort ranges, resolve main cursor index, and dispatch to the operator.
    // If no valid ranges found, cancel instead.
    final applied = applyOperatorToRanges(e, f, op, ranges, linewise: false);
    if (!applied) {
      f.setMode(e, .normal);
      f.edit.reset();
      return;
    }

    f.edit.reset();
  }

  /// Select the text object at each selection's cursor (viw, va(, Vip).
  /// Selections without the text object are kept.
  void _select(Editor e, FileBuffer f) {
    final selections = f.selections.map((sel) {
      final range = type.fn(e, f, sel.cursor).norm;
      if (range.start == range.end) return sel;
      final last = f.text.lastGraphemeIn(range.start, range.end);
      final selected = Selection(range.start, last);
      return f.mode == .visualLine
          ? f.expandSelectionToLines(selected)
          : selected;
    }).toList();
    f.selections = mergeSelections(selections);
  }
}
