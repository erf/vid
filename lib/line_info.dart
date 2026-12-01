/// Lightweight line metadata for fast line-based operations
class LineInfo {
  int start; // offset of line start
  int end; // offset of \n (or text.length for last line)

  LineInfo(this.start, this.end);

  /// Length of line (excluding \n)
  int get length => end - start;
}
