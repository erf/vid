import 'dart:math';

import 'regex_ext.dart';
import 'string_ext.dart';

/// A selection in a buffer, defined by an anchor and cursor position.
///
/// The anchor is the fixed point where the selection started, and the cursor
/// is the movable point. This allows tracking selection direction.
/// When anchor == cursor, the selection is collapsed (no visual selection).
class Selection {
  /// The fixed point where selection started (offset).
  final int anchor;

  /// The movable cursor position (offset).
  final int cursor;

  const Selection(this.anchor, this.cursor);

  /// Create a collapsed selection (cursor only, no range).
  const Selection.collapsed(int offset) : this(offset, offset);

  /// The start of the selection range (min of anchor and cursor).
  int get start => min(anchor, cursor);

  /// The end of the selection range (max of anchor and cursor).
  int get end => max(anchor, cursor);

  /// Whether this selection is collapsed (no visual selection).
  bool get isCollapsed => anchor == cursor;

  /// The length of the selected text.
  int get length => end - start;

  /// Create a new selection with a different cursor position.
  Selection withCursor(int newCursor) => Selection(anchor, newCursor);

  /// Create a collapsed selection at the cursor position.
  Selection collapse() => Selection.collapsed(cursor);

  /// Create a collapsed selection at the start of the range.
  Selection collapseToStart() => Selection.collapsed(start);

  /// Create a collapsed selection at the end of the range.
  Selection collapseToEnd() => Selection.collapsed(end);

  @override
  bool operator ==(Object other) =>
      other is Selection && anchor == other.anchor && cursor == other.cursor;

  @override
  int get hashCode => Object.hash(anchor, cursor);

  @override
  String toString() =>
      isCollapsed ? 'Selection($cursor)' : 'Selection($anchor→$cursor)';
}

/// Convenience sorting methods for selection lists.
extension SelectionListExt on List<Selection> {
  /// Return a sorted copy ordered by cursor position (ascending).
  List<Selection> sortedByCursor() =>
      toList()..sort((a, b) => a.cursor.compareTo(b.cursor));

  /// Return a sorted copy ordered by start position (ascending).
  List<Selection> sortedByStart() =>
      toList()..sort((a, b) => a.start.compareTo(b.start));
}

/// Find all matches of a regex pattern and return as selections.
///
/// Each match becomes a selection with anchor at match.start and cursor
/// at the last character of the match (match.end - 1). This creates
/// cursor-based selections consistent with visual mode motions.
/// For empty matches, creates a collapsed selection.
///
/// If [start] is provided, matching begins at that offset.
/// If [end] is provided, only matches starting before [end] are included.
List<Selection> selectAllMatches(
  String text,
  RegExp pattern, {
  int start = 0,
  int? end,
}) {
  final matches = pattern.allMatchesInRange(text, start: start, end: end);
  return matches.map((m) {
    // Cursor on the last grapheme; collapsed for empty matches.
    return Selection(m.start, text.lastGraphemeIn(m.start, m.end));
  }).toList();
}

/// Merge overlapping or adjacent selections into a single list.
///
/// Selections are sorted by start position and then merged if they overlap
/// or touch. Merged selections get forward direction (anchor < cursor).
///
/// The primary is preserved: the result containing the input's first
/// selection is moved to the front; the rest stay sorted by start.
List<Selection> mergeSelections(List<Selection> selections) {
  if (selections.length <= 1) return selections;

  // Sort indices, not selections, to track where the primary (index 0) lands.
  final order = List.generate(selections.length, (i) => i)
    ..sort((a, b) => selections[a].start.compareTo(selections[b].start));

  final merged = <Selection>[];
  var primaryIndex = 0;
  var current = selections[order.first];

  for (var i = 1; i < order.length; i++) {
    final next = selections[order[i]];
    if (next.start <= current.end) {
      // Overlapping or adjacent - merge them
      current = Selection(current.start, max(current.end, next.end));
    } else {
      // No overlap - add current and move on
      merged.add(current);
      current = next;
    }
    if (order[i] == 0) primaryIndex = merged.length;
  }
  merged.add(current);

  promoteIndex(merged, primaryIndex);
  return merged;
}

/// Merge the ranges in [sorted] (sorted by start) that overlap into one
/// forward range each. Ranges that only touch stay apart, so each keeps its
/// own yank piece.
List<Selection> mergeOverlappingRanges(List<Selection> sorted) {
  final merged = <Selection>[];
  for (final r in sorted) {
    final last = merged.lastOrNull;
    if (last != null && (r.start < last.end || r == last)) {
      merged.last = Selection(last.start, max(last.end, r.end));
    } else {
      merged.add(r);
    }
  }
  return merged;
}

/// Move the item at [index] to the front of [list].
///
/// No-op if [index] is `<= 0` or out of bounds. This is the canonical
/// "promote main to front" operation used everywhere selections need a
/// stable primary at index 0.
void promoteIndex(List<Selection> list, int index) {
  if (index <= 0 || index >= list.length) return;
  final sel = list.removeAt(index);
  list.insert(0, sel);
}

/// Promote the selection closest to [offset] to front of list.
void promoteClosest(List<Selection> selections, int offset) {
  if (selections.length <= 1) return;
  var bestIdx = 0;
  int bestDist = (selections[0].cursor - offset).abs();
  for (var i = 1; i < selections.length; i++) {
    final dist = (selections[i].cursor - offset).abs();
    if (dist < bestDist) {
      bestDist = dist;
      bestIdx = i;
    }
  }
  promoteIndex(selections, bestIdx);
}

/// Collapse a sorted list of ranges to single-cursor selections at each
/// range's `start - cumulativeOffset`, where the per-range offset increment
/// is supplied by [deltaFor].
///
/// After collapsing, [mainIndex] is promoted to the front and overlapping
/// selections are merged.
///
/// - For non-destructive ops (yank, case change), `deltaFor` returns 0.
///   See [collapseToStarts].
/// - For full-range deletions, `deltaFor` returns `r.end - r.start`.
///   See [collapseAfterDelete].
/// - For linewise change (range replaced by `\n`), `deltaFor` returns
///   `(r.end - r.start) - 1`.
List<Selection> _collapseRanges(
  List<Selection> sortedRanges,
  int mainIndex,
  int Function(Selection r) deltaFor,
) {
  var offset = 0;
  final newSelections = <Selection>[];
  for (final r in sortedRanges) {
    newSelections.add(Selection.collapsed(r.start - offset));
    offset += deltaFor(r);
  }

  promoteIndex(newSelections, mainIndex);
  return mergeSelections(newSelections);
}

/// Collapse selections to their start positions (no offset adjustment).
/// Moves [mainIndex] to front, then merges overlapping selections.
/// Use for non-destructive operators like yank and case change.
List<Selection> collapseToStarts(List<Selection> sortedRanges, int mainIndex) =>
    _collapseRanges(sortedRanges, mainIndex, (_) => 0);

/// Collapse selections to their start positions after delete operations.
/// Adjusts positions based on cumulative deleted text length.
/// Moves [mainIndex] to front, then merges overlapping selections.
List<Selection> collapseAfterDelete(
  List<Selection> sortedRanges,
  int mainIndex,
) => _collapseRanges(sortedRanges, mainIndex, (r) => r.end - r.start);

/// Collapse selections after a linewise range replacement (range replaced
/// by a single `\n`). Adjusts positions accounting for the inserted newline.
/// Moves [mainIndex] to front, then merges overlapping selections.
List<Selection> collapseAfterLinewiseReplace(
  List<Selection> sortedRanges,
  int mainIndex,
) => _collapseRanges(sortedRanges, mainIndex, (r) => (r.end - r.start) - 1);

/// Find the index of the range containing [cursorPos] in a sorted list.
/// Returns 0 if no range contains the cursor.
int findMainIndex(List<Selection> sortedRanges, int cursorPos) {
  for (var i = 0; i < sortedRanges.length; i++) {
    if (sortedRanges[i].start <= cursorPos &&
        cursorPos <= sortedRanges[i].end) {
      return i;
    }
  }
  return 0;
}
