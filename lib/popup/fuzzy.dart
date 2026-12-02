import 'popup.dart';

/// Score for each matched character.
const _match = 16;

/// Bonus for a match right after the previous one.
const _consecutive = 8;

/// Bonus for a match at a word start (start of text, after a separator, or
/// at a camelCase hump).
const _wordStart = 8;

/// Penalty for opening a gap between matches, and per further skipped char.
const _gapStart = 3;
const _gapExtend = 1;

/// Filter and rank [items] by fuzzy matching [filter] against their labels.
///
/// The filter is split on whitespace into terms, and every term must match.
/// Ties keep shorter labels first, then the original order; with
/// [keepOrder], only the original order.
List<PopupItem<T>> fuzzyFilter<T>(
  List<PopupItem<T>> items,
  String filter, {
  bool keepOrder = false,
}) {
  final terms = _terms(filter);
  if (terms.isEmpty) return items;
  final results = <(PopupItem<T>, int, int)>[];
  for (final (index, item) in items.indexed) {
    int? total = 0;
    for (final term in terms) {
      final score = fuzzyScore(item.label, term);
      if (score == null) {
        total = null;
        break;
      }
      total = total! + score;
    }
    if (total != null) results.add((item, total, index));
  }
  results.sort((a, b) {
    if (a.$2 != b.$2) return b.$2.compareTo(a.$2);
    if (keepOrder) return a.$3.compareTo(b.$3);
    final lengths = a.$1.label.length.compareTo(b.$1.label.length);
    if (lengths != 0) return lengths;
    return a.$3.compareTo(b.$3);
  });
  return [for (final r in results) r.$1];
}

/// Offsets in [text] matched by the terms of [filter], sorted, for
/// highlighting. Empty if any term doesn't match.
List<int> fuzzyPositions(String text, String filter) {
  final positions = <int>{};
  for (final term in _terms(filter)) {
    final match = _align(text, term, trace: true);
    if (match == null) return const [];
    positions.addAll(match.$2!);
  }
  return positions.toList()..sort();
}

/// Score the best alignment of [pattern] in [text] as a subsequence, or
/// null if it doesn't match. Case-insensitive unless [pattern] has an
/// uppercase letter.
int? fuzzyScore(String text, String pattern) =>
    _align(text, pattern, trace: false)?.$1;

List<String> _terms(String filter) =>
    filter.split(' ').where((t) => t.isNotEmpty).toList();

/// Best alignment of [pattern] in [text]: its score and, if [trace], the
/// matched offsets.
(int, List<int>?)? _align(String text, String pattern, {required bool trace}) {
  if (pattern.isEmpty) return (0, trace ? const [] : null);
  final caseSensitive = pattern.codeUnits.any((c) => _fold(c) != c);
  final t = caseSensitive
      ? text.codeUnits
      : [for (final c in text.codeUnits) _fold(c)];
  final p = caseSensitive
      ? pattern.codeUnits
      : [for (final c in pattern.codeUnits) _fold(c)];

  // Quick reject: pattern must be a subsequence of text.
  var pi = 0;
  for (var i = 0; i < t.length && pi < p.length; i++) {
    if (t[i] == p[pi]) pi++;
  }
  if (pi < p.length) return null;

  // best[i]: best score with the current pattern char matched at text[i].
  // from[j][i]: where pattern char j - 1 was matched, for that score.
  var best = List.filled(t.length, _none);
  final from = trace ? <List<int>>[] : null;
  for (var i = 0; i < t.length; i++) {
    if (t[i] == p[0]) best[i] = _match + _bonus(text, i);
  }
  for (var j = 1; j < p.length; j++) {
    final next = List.filled(t.length, _none);
    final prevAt = trace ? List.filled(t.length, -1) : null;
    // Max of best[k] + k * _gapExtend over k <= i - 2, so a gap from k to i
    // costs _gapStart + (i - k - 2) * _gapExtend.
    var gapBest = _none;
    var gapFrom = -1;
    for (var i = j; i < t.length; i++) {
      if (i >= 2 && best[i - 2] != _none) {
        final candidate = best[i - 2] + (i - 2) * _gapExtend;
        if (candidate > gapBest) {
          gapBest = candidate;
          gapFrom = i - 2;
        }
      }
      if (t[i] != p[j]) continue;
      var score = _none;
      var at = -1;
      if (best[i - 1] != _none) {
        score = best[i - 1] + _consecutive;
        at = i - 1;
      }
      if (gapBest != _none) {
        final gapScore = gapBest - _gapStart - (i - 2) * _gapExtend;
        if (gapScore > score) {
          score = gapScore;
          at = gapFrom;
        }
      }
      if (score != _none) {
        next[i] = score + _match + _bonus(text, i);
        prevAt?[i] = at;
      }
    }
    best = next;
    from?.add(prevAt!);
  }

  var end = 0;
  for (var i = 1; i < best.length; i++) {
    if (best[i] > best[end]) end = i;
  }
  if (from == null) return (best[end], null);
  final positions = List.filled(p.length, 0);
  positions[p.length - 1] = end;
  for (var j = p.length - 1; j > 0; j--) {
    positions[j - 1] = from[j - 1][positions[j]];
  }
  return (best[end], positions);
}

const _none = -(1 << 30);

int _bonus(String text, int i) => _isWordStart(text, i) ? _wordStart : 0;

/// Lowercase a single UTF-16 code unit, if it has a single-unit lowercase.
int _fold(int c) {
  if (c >= 0x41 && c <= 0x5a) return c + 32;
  if (c < 0x80) return c;
  final lower = String.fromCharCode(c).toLowerCase();
  return lower.length == 1 ? lower.codeUnitAt(0) : c;
}

bool _isWordStart(String text, int i) {
  if (i == 0) return true;
  final c = text.codeUnitAt(i);
  final prev = text.codeUnitAt(i - 1);
  if (_isUpper(c) && _isLower(prev)) return true;
  return _isAlnum(c) && !_isAlnum(prev) && prev < 0x80;
}

bool _isUpper(int c) => c >= 0x41 && c <= 0x5a;
bool _isLower(int c) => c >= 0x61 && c <= 0x7a;
bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isAlnum(int c) => _isUpper(c) || _isLower(c) || _isDigit(c);
