/// Lines entered on the command or search line, oldest first.
class LineEditHistory {
  /// Most entries kept; the oldest are dropped.
  static const maxEntries = 100;

  final entries = <String>[];

  /// Remember [line], moving it to the end if it is already there.
  void add(String line) {
    if (line.isEmpty) return;
    entries.remove(line);
    entries.add(line);
    if (entries.length > maxEntries) entries.removeAt(0);
  }

  /// Index of the nearest entry older (before [index]) or newer (after it)
  /// that starts with [prefix], or null if there is none.
  int? find(int index, String prefix, {required bool older}) {
    if (older) {
      for (var i = index - 1; i >= 0; i--) {
        if (entries[i].startsWith(prefix)) return i;
      }
    } else {
      for (var i = index + 1; i < entries.length; i++) {
        if (entries[i].startsWith(prefix)) return i;
      }
    }
    return null;
  }
}
