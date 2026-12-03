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
class Motion {
  const Motion(
    this.type, {
    this.inclusive = false,
    this.linewise = false,
    this.findStr,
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

  /// Execute this motion
  MotionAction get fn => type.fn(findStr);

  /// This motion with [findStr] as its target.
  Motion withFindStr(String findStr) =>
      Motion(type, inclusive: inclusive, linewise: linewise, findStr: findStr);

  /// Returns the reversed motion, or null if not reversible
  Motion? get reversed {
    final rev = type.reversed;
    if (rev == null) return null;
    return Motion(
      rev,
      inclusive: inclusive,
      linewise: linewise,
      findStr: findStr,
    );
  }
}
