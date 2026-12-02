/// Input state - key matching and line edit
class InputState {
  var cmdKey = '';
  var lineEdit = '';

  /// Command candidates being cycled with Tab, and the current index.
  var completions = <String>[];
  var completionIndex = -1;

  void resetCmdKey() => cmdKey = '';
}
