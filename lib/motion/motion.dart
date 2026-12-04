import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import 'motion_base.dart';
import 'motion_type.dart';
import 'motion_type_ext.dart';

/// A motion defined by type.
///
/// Motions move the cursor or define a range for operators.
/// - [inclusive]: If true, the character at the end position is included
///   in operator ranges. For cursor movement, this has no effect.
/// - [linewise]: If true, operators expand the range to full lines.
/// - [findStr]: The target of find and search motions (f/t, `/`, `*`).
/// - [repeated]: Whether it runs as a repeat with ; or ,.
class Motion {
  const Motion(
    this.type, {
    this.inclusive = false,
    this.linewise = false,
    this.findStr,
    this.repeated = false,
  });

  final MotionType type;

  /// Whether the end character is included in operator ranges (e.g., e, $, f).
  /// Inclusive motions: the cursor lands ON the last affected character.
  /// Exclusive motions: the cursor lands AFTER the last affected character.
  final bool inclusive;

  /// Whether this motion operates on whole lines (e.g., j, k, gg, G).
  final bool linewise;

  /// The character to find (f/t), the search pattern (`/`, `?`) or the word
  /// (`*`, `#`). Null for other motions, and for find motions until the
  /// target key is typed.
  final String? findStr;

  /// Whether this motion runs as a repeat with ; or , (see [run]).
  final bool repeated;

  /// Execute this motion
  MotionAction get fn => type.fn(findStr);

  /// Run this motion [count] times from [offset].
  ///
  /// A till motion (t/T) stops next to its target, so each further step
  /// starts one character on, past that target. A repeat with ; or , and no
  /// count starts past it too, as in vim; otherwise it would not move.
  ///
  /// The same-line motion of dd, yy and cc moves one line down per step,
  /// and runs `count - 1` steps: `3dd` covers the current line and 2 more.
  int run(Editor e, FileBuffer f, int offset, int count) {
    final action = fn;
    final steps = type == .linewise ? count - 1 : count;
    var pos = offset;
    for (var i = 0; i < steps; i++) {
      if (type.isTill && (i > 0 || (repeated && count == 1))) {
        final start = type == .findTillNextChar
            ? f.nextGrapheme(pos)
            : f.prevGrapheme(pos);
        final next = action(e, f, start);
        if (next == start) return pos; // No further target
        pos = next;
      } else {
        pos = action(e, f, pos);
      }
    }
    return pos;
  }

  /// This motion with [findStr] as its target.
  Motion withFindStr(String findStr) => Motion(
    type,
    inclusive: inclusive,
    linewise: linewise,
    findStr: findStr,
    repeated: repeated,
  );

  /// This motion as a repeat with ; or ,.
  Motion asRepeat() => Motion(
    type,
    inclusive: inclusive,
    linewise: linewise,
    findStr: findStr,
    repeated: true,
  );

  /// Returns the reversed motion, or null if not reversible
  Motion? get reversed {
    final rev = type.reversed;
    if (rev == null) return null;
    return Motion(
      rev,
      inclusive: inclusive,
      linewise: linewise,
      findStr: findStr,
      repeated: repeated,
    );
  }
}
