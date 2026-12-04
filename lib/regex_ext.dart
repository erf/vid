import 'dart:math';

/// Extension on [RegExp] for range-limited matching.
extension RegExpExt on RegExp {
  /// Returns all non-overlapping matches within the given range.
  ///
  /// Uses [start] as the starting string index (default 0).
  /// If [end] is provided, only matches starting before [end] are included.
  /// Uses `takeWhile` for efficient early termination.
  Iterable<RegExpMatch> allMatchesInRange(
    String text, {
    int start = 0,
    int? end,
  }) {
    final matches = allMatches(text, start);
    if (end == null) return matches;
    return matches.takeWhile((m) => m.start < end);
  }

  /// Find the first match at or after the given offset.
  ///
  /// If a match starts exactly at [offset], its *end* is returned (moving
  /// off the current match); otherwise the next match's start is returned.
  /// Matches that merely *contain* [offset] are not seen — scanning starts
  /// at `offset + skip`.
  ///
  /// Returns [offset] unchanged if no match is found. [skip] must be >= 0.
  int nextMatch(String text, int offset, {int skip = 0}) {
    final matches = allMatches(text, offset + skip);
    if (matches.isEmpty) return offset;
    final m = matches.firstWhere(
      (ma) => ma.start > offset,
      orElse: () => matches.first,
    );
    return m.start == offset ? m.end : m.start;
  }

  /// Find the last match before the given offset.
  ///
  /// If [offset] is *inside* a match (starts before it, ends after it),
  /// that match's start is returned.
  ///
  /// Returns [offset] unchanged if no match is found.
  int prevMatch(String text, int offset) =>
      lastMatchWhere(text, offset, (m) => m.start < offset)?.start ?? offset;

  /// The last match of those that pass [take], tested in order from the
  /// start of the text until one fails, or null if there is none. [take]
  /// should hold for matches before [offset] and fail after it.
  ///
  /// Searches back from [offset] in chunks that double in size, so a match
  /// nearby is found fast and none at all costs one pass over the text. A
  /// match at a chunk's start may be cut short by it (part of a word), so
  /// it counts only once the chunk reaches the start of the text.
  RegExpMatch? lastMatchWhere(
    String text,
    int offset,
    bool Function(RegExpMatch m) take, {
    int chunkSize = 1000,
  }) {
    var size = chunkSize;
    while (true) {
      final searchStart = max(0, offset - size);
      final last = allMatches(text, searchStart).takeWhile(take).lastOrNull;
      if (searchStart == 0) return last;
      if (last != null && last.start > searchStart) return last;
      size *= 2;
    }
  }
}
