import 'editor.dart';
import 'file_buffer/file_buffer.dart';
import 'motion/motion.dart';
import 'operator/operator_actions.dart';
import 'operator/operator_base.dart';
import 'range.dart';
import 'selection.dart';

/// Immutable operation: a motion with optional operator and count.
class EditOperation {
  final OperatorAction? op;
  final Motion motion;
  final int count;

  bool get linewise => motion.linewise;

  const EditOperation({this.op, required this.motion, this.count = 1});
}

/// Accumulates input to build an [EditOperation].
///
/// Used during input parsing to collect operator, motion and count before
/// building an immutable [EditOperation].
class EditBuilder {
  OperatorAction? op;
  Motion? motion;
  int? count;

  void reset() {
    op = null;
    motion = null;
    count = null;
  }

  /// Build an immutable EditOperation from accumulated state.
  EditOperation build() {
    return EditOperation(op: op, motion: motion!, count: count ?? 1);
  }
}

/// Execute an edit operation (motion with optional operator).
///
/// Runs the motion [edit.count] times to calculate the affected range,
/// then either moves the cursor (no operator) or applies the operator
/// to the range.
void commitEdit(Editor e, FileBuffer f, EditOperation edit) {
  final mode = f.mode;
  final motion = edit.motion;
  final op = edit.op;

  if (op != null) {
    // Apply operator with motion to all cursors (works for single and multi-cursor)
    _applyOperator(e, f, motion, edit.count, op);
  } else if (mode == .visual || mode == .visualLine) {
    // Visual/visualLine with no operator: apply motion to all selection cursors,
    // preserving anchors.
    _applyMotionToSelections(e, f, motion, edit.count);
  } else if ((mode == .normal || mode == .operatorPending || mode == .insert) &&
      f.hasMultipleCursors) {
    // Multi-cursor normal/operator-pending/insert with no operator: apply
    // motion to all cursors, collapsing selections.
    _applyMotionToSelections(e, f, motion, edit.count, collapsed: true);
  } else {
    // Single cursor, no operator - just move cursor.
    f.cursor = motion.run(e, f, f.cursor, edit.count);
  }

  _saveForRepeat(f, motion);
  // Vertical motions (j/k) set their own desiredColumn; others reset it.
  if (motion.type != .lineUp && motion.type != .lineDown) {
    f.desiredColumn = null;
  }
  f.edit.reset();
}

/// Apply motion to all selections.
///
/// If [collapsed] is false, preserves anchor for visual selections.
/// If [collapsed] is true, collapses selections to cursor-only (multi-cursor mode).
void _applyMotionToSelections(
  Editor e,
  FileBuffer f,
  Motion motion,
  int count, {
  bool collapsed = false,
}) {
  final newSelections = <Selection>[];
  final isVisualLineMode = f.mode == .visualLine;

  for (final sel in f.selections) {
    final newCursor = motion.run(e, f, sel.cursor, count);

    if (collapsed) {
      newSelections.add(Selection.collapsed(newCursor));
    } else if (isVisualLineMode) {
      // In visual line mode, expand anchor and cursor to line boundaries.
      // Use the synthesized selection (sel.anchor, newCursor) so direction
      // is computed from the post-motion cursor.
      newSelections.add(
        f.expandSelectionToLines(Selection(sel.anchor, newCursor)),
      );
    } else {
      newSelections.add(sel.withCursor(newCursor));
    }
  }
  f.selections = mergeSelections(newSelections);
  f.clampCursor();
}

/// Apply operator with motion to all cursors.
void _applyOperator(
  Editor e,
  FileBuffer f,
  Motion motion,
  int count,
  OperatorAction op,
) {
  final linewise = motion.linewise;

  // Calculate ranges for each cursor position
  final ranges = <Selection>[];
  for (final sel in f.selections) {
    final start = sel.cursor;
    final end = motion.run(e, f, start, count);
    var range = Range(start, end).norm;
    // Inclusive motions include the character at the far end of the range,
    // whichever direction the motion moved.
    if (motion.inclusive && range.end < f.text.length) {
      if (linewise || f.text[range.end] != '\n') {
        range = Range(range.start, f.nextGrapheme(range.end));
      }
    }
    if (linewise) {
      range = f.lineRangeOf(range.start, range.end);
    }
    ranges.add(Selection(range.start, range.end));
  }

  // Sort ranges, resolve main cursor index, and dispatch to the operator.
  applyOperatorToRanges(e, f, op, ranges, linewise: linewise);
}

/// Save a find-like motion (f/t, search, * and #) for repeat with ; , n N.
void _saveForRepeat(FileBuffer f, Motion motion) {
  final findStr = motion.findStr;
  if (findStr == null) return;
  f.lastFind = switch (motion.type) {
    // n and N after * and # search for the word
    .sameWordNext => Motion(.searchNext, findStr: findStr),
    .sameWordPrev => Motion(.searchPrev, findStr: findStr),
    _ => motion,
  };
}
