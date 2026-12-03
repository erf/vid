import 'motion_actions.dart';
import '../regex.dart';
import 'motion_base.dart';
import 'motion_type.dart';

extension MotionTypeExt on MotionType {
  /// The action that implements this motion. [findStr] is the target of
  /// find and search motions.
  MotionAction fn([String? findStr]) => switch (this) {
    .charNext => const CharNext(),
    .charPrev => const CharPrev(),
    .lineDown => const LineDown(),
    .lineUp => const LineUp(),
    .lineStart => const LineStart(),
    .lineEnd => const LineEnd(),
    .firstNonBlank => const FirstNonBlank(),
    .wordNext => WordNextMotion(Regex.word),
    .wordPrev => WordPrevMotion(Regex.word),
    .wordEnd => WordEndMotion(Regex.word),
    .wordEndPrev => WordEndPrevMotion(Regex.word),
    .wordEndAfter => const WordEndAfterMotion(),
    .wordCapNext => WordNextMotion(Regex.wordCap),
    .wordCapPrev => WordPrevMotion(Regex.wordCap),
    .wordCapEnd => WordEndMotion(Regex.wordCap),
    .wordCapEndPrev => WordEndPrevMotion(Regex.wordCap),
    .fileStart => const FileStart(),
    .fileEnd => const FileEnd(),
    .textStart => const TextStart(),
    .textEnd => const TextEnd(),
    .findNextChar => FindNextChar(findStr),
    .findPrevChar => FindPrevChar(findStr),
    .findTillNextChar => FindTillNextChar(findStr),
    .findTillPrevChar => FindTillPrevChar(findStr),
    .paragraphNext => const ParagraphNext(),
    .paragraphPrev => const ParagraphPrev(),
    .sentenceNext => const SentenceNext(),
    .sentencePrev => const SentencePrev(),
    .sameWordNext => const SameWordMotion(.next),
    .sameWordPrev => const SameWordMotion(.prev),
    .searchNext => SearchNext(findStr ?? ''),
    .searchPrev => SearchPrev(findStr ?? ''),
    .matchBracket => const MatchBracket(),
    .linewise => const Linewise(),
  };

  /// Whether the motion stops next to its target (t/T).
  bool get isTill => this == .findTillNextChar || this == .findTillPrevChar;

  /// Whether the motion takes the next typed key as its target (f/F/t/T).
  bool get needsChar => switch (this) {
    .findNextChar ||
    .findPrevChar ||
    .findTillNextChar ||
    .findTillPrevChar => true,
    _ => false,
  };

  /// The reversed motion type, or null if not reversible
  MotionType? get reversed => switch (this) {
    .charNext => .charPrev,
    .charPrev => .charNext,
    .lineDown => .lineUp,
    .lineUp => .lineDown,
    .wordNext => .wordPrev,
    .wordPrev => .wordNext,
    .wordEnd => .wordEndPrev,
    .wordEndPrev => .wordEnd,
    .wordCapNext => .wordCapPrev,
    .wordCapPrev => .wordCapNext,
    .wordCapEnd => .wordCapEndPrev,
    .wordCapEndPrev => .wordCapEnd,
    .fileStart => .fileEnd,
    .fileEnd => .fileStart,
    .textStart => .textEnd,
    .textEnd => .textStart,
    .findNextChar => .findPrevChar,
    .findPrevChar => .findNextChar,
    .findTillNextChar => .findTillPrevChar,
    .findTillPrevChar => .findTillNextChar,
    .paragraphNext => .paragraphPrev,
    .paragraphPrev => .paragraphNext,
    .sentenceNext => .sentencePrev,
    .sentencePrev => .sentenceNext,
    .sameWordNext => .sameWordPrev,
    .sameWordPrev => .sameWordNext,
    .searchNext => .searchPrev,
    .searchPrev => .searchNext,
    _ => null,
  };
}
