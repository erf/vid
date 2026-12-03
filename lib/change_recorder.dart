import 'file_buffer/file_buffer.dart';
import 'modes.dart';

/// Records the keys of each change, so `.` can replay the last one.
///
/// A change runs from a key typed with normal mode idle (nothing pending)
/// until normal mode is idle again. It is kept if it changed the text of the
/// buffer it started in, and did not go through undo, redo, `.` or a mode
/// that is not replayed (command line, search, popup).
class ChangeRecorder {
  /// Keys of the last change.
  List<String>? _last;

  /// Keys of the change being typed. Null when not recording.
  List<String>? _keys;

  /// Buffer and text when [_keys] started, to tell if it changed text.
  FileBuffer? _file;
  String? _text;

  var _repeatable = true;

  /// Start a change in [f]: call before a key typed with normal mode idle.
  void start(FileBuffer f) {
    _keys = [];
    _file = f;
    _text = f.text;
    _repeatable = true;
  }

  /// Add [key] to the change, if one is being recorded. The key was typed in
  /// mode [before] and left the editor in mode [after].
  void add(String key, {required Mode before, required Mode after}) {
    final keys = _keys;
    if (keys == null) return;
    keys.add(key);
    if (_notReplayed(before) || _notReplayed(after)) _repeatable = false;
  }

  /// Keep the current change from being replayed (undo, redo and `.`).
  void discard() => _repeatable = false;

  /// End the change: call when normal mode is idle again in buffer [f].
  void finish(FileBuffer f) {
    final keys = _keys;
    if (keys != null &&
        _repeatable &&
        identical(f, _file) &&
        !identical(f.text, _text)) {
      _last = keys;
    }
    _keys = null;
    _file = null;
    _text = null;
  }

  /// The last change: its keys after any leading count, and that count.
  ({List<String> keys, int? count})? get last {
    final keys = _last;
    if (keys == null) return null;
    var start = 0;
    while (start < keys.length && _isCountDigit(keys[start], start == 0)) {
      start++;
    }
    return (
      keys: keys.sublist(start),
      count: int.tryParse(keys.take(start).join()),
    );
  }

  static bool _notReplayed(Mode mode) => switch (mode) {
    .command || .search || .searchBackward || .popup => true,
    _ => false,
  };

  static bool _isCountDigit(String key, bool first) =>
      key.length == 1 && (first ? '123456789' : '0123456789').contains(key);
}
