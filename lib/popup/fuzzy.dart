import 'dart:math';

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
/// Ties keep shorter labels first, then the original order.
List<PopupItem<T>> fuzzyFilter<T>(List<PopupItem<T>> items, String filter) {
  final terms = filter.split(' ').where((t) => t.isNotEmpty).toList();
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
    final lengths = a.$1.label.length.compareTo(b.$1.label.length);
    if (lengths != 0) return lengths;
    return a.$3.compareTo(b.$3);
  });
  return [for (final r in results) r.$1];
}

/// Score the best alignment of [pattern] in [text] as a subsequence, or
/// null if it doesn't match. Case-insensitive unless [pattern] has an
/// uppercase letter.
int? fuzzyScore(String text, String pattern) {
  if (pattern.isEmpty) return 0;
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
  var best = List.filled(t.length, _none);
  for (var i = 0; i < t.length; i++) {
    if (t[i] == p[0]) best[i] = _match + _bonus(text, i);
  }
  for (var j = 1; j < p.length; j++) {
    final next = List.filled(t.length, _none);
    // Max of best[k] + k * _gapExtend over k <= i - 2, so a gap from k to i
    // costs _gapStart + (i - k - 2) * _gapExtend.
    var gapBest = _none;
    for (var i = j; i < t.length; i++) {
      if (i >= 2 && best[i - 2] != _none) {
        gapBest = max(gapBest, best[i - 2] + (i - 2) * _gapExtend);
      }
      if (t[i] != p[j]) continue;
      var score = _none;
      if (best[i - 1] != _none) score = best[i - 1] + _consecutive;
      if (gapBest != _none) {
        score = max(score, gapBest - _gapStart - (i - 2) * _gapExtend);
      }
      if (score != _none) next[i] = score + _match + _bonus(text, i);
    }
    best = next;
  }
  return best.reduce(max);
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
