import '../edit_operation.dart';
import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import 'action_base.dart';

/// Undo.
class Undo extends Action {
  const Undo();

  @override
  void call(Editor e, FileBuffer f) {
    for (var i = 0; i < (f.edit.count ?? 1); i++) {
      f.undo(); // Restores selections internally
    }
    f.edit.reset();
  }
}

/// Redo.
class Redo extends Action {
  const Redo();

  @override
  void call(Editor e, FileBuffer f) {
    for (var i = 0; i < (f.edit.count ?? 1); i++) {
      f.redo(); // Positions cursor internally
    }
    f.edit.reset();
  }
}

/// Repeat last edit.
class Repeat extends Action {
  const Repeat();

  @override
  void call(Editor e, FileBuffer f) {
    if (f.mode != .normal) return;
    e.repeatLastChange(count: f.edit.count);
  }
}

/// Repeat find direction.
enum RepeatFindDir { forward, reverse }

/// Repeat find string (; or ,).
class RepeatFind extends Action {
  final RepeatFindDir dir;
  const RepeatFind(this.dir);

  @override
  void call(Editor e, FileBuffer f) {
    final prev = f.lastFind;
    if (prev == null) return;
    final count = f.edit.count ?? 1;
    switch (dir) {
      case .forward:
        e.commitEdit(
          EditOperation(
            motion: prev.motion,
            count: count,
            findStr: prev.findStr,
          ),
        );
      case .reverse:
        final reversedMotion = prev.motion.reversed;
        if (reversedMotion == null) return;

        // Set findStr for the motion to use
        f.edit.findStr = prev.findStr;

        // Execute the motion count times
        var newPos = f.cursor;
        for (var i = 0; i < count; i++) {
          newPos = reversedMotion.fn(e, f, newPos);
        }
        f.cursor = newPos;
        f.edit.reset();
    }
  }
}
