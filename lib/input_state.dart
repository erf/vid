/// Input state - key matching and line edit
class InputState {
  var cmdKey = '';

  /// Keys of a partly typed command (count, operator, prefix), shown in the
  /// status bar.
  var pendingKeys = '';

  /// Takes the next key instead of matching it against bindings (the target
  /// of f/F/t/T).
  void Function(String key)? pendingChar;

  /// Text of the command or search line.
  String get lineEdit => _lineEdit;
  var _lineEdit = '';

  /// Cursor offset in [lineEdit].
  var lineEditCursor = 0;

  /// Setting the text puts the cursor at its end.
  set lineEdit(String text) {
    _lineEdit = text;
    lineEditCursor = text.length;
  }

  /// Position while browsing history with Up/Down (history length: the
  /// typed text), and the typed text that entries must start with.
  int? historyIndex;
  var historyPrefix = '';

  /// Command candidates being cycled with Tab, and the current index.
  var completions = <String>[];
  var completionIndex = -1;

  void resetCmdKey() => cmdKey = '';
}
