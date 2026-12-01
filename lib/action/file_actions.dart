import '../editor.dart';
import '../features/lsp/lsp_command_actions.dart';
import '../file_buffer/file_buffer.dart';
import 'action_base.dart';

/// Whether quit forces (discards unsaved changes) or checks first.
enum QuitMode { check, force }

/// Quit editor. With [QuitMode.check], aborts if any buffer has unsaved
/// changes. With [QuitMode.force], quits unconditionally.
class Quit extends Action {
  final QuitMode mode;
  const Quit([this.mode = QuitMode.check]);

  @override
  void call(Editor e, FileBuffer f) {
    if (mode == .check) {
      final unsavedCount = e.unsavedBufferCount;
      if (unsavedCount > 0) {
        e.showMessage(.error('$unsavedCount buffer(s) have unsaved changes'));
        return;
      }
    }
    e.quit();
  }
}

/// Save and quit (ZZ).
class WriteAndQuit extends Action {
  const WriteAndQuit();

  @override
  void call(Editor e, FileBuffer f) => saveAllAndQuit(e);
}

/// Save file.
class Save extends Action {
  const Save();

  @override
  void call(Editor e, FileBuffer f) => _save(e, f);

  Future<void> _save(Editor e, FileBuffer f) async {
    final (:error, :formatted) = await saveBuffer(e, f, f.path);
    if (error != null) {
      e.showMessage(.error(error));
    } else {
      e.showMessage(.info(formatted ? 'Saved (formatted)' : 'File saved'));
    }
  }
}

/// Format [f] on save (if configured) and write it to [path].
/// Returns the error message (null on success) and whether it was formatted.
Future<({String? error, bool formatted})> saveBuffer(
  Editor e,
  FileBuffer f,
  String? path,
) async {
  final formatted = await maybeFormatOnSave(e, f);
  final result = f.save(e, path);
  return (error: result.hasError ? result.error : null, formatted: formatted);
}

/// Save every modified buffer, then quit. If any buffer can't be saved,
/// shows the first error and stays open.
Future<void> saveAllAndQuit(Editor e) async {
  final errors = <String>[];
  for (final buffer in e.buffers) {
    if (!buffer.modified) continue;
    final path = buffer.path;
    if (path == null || path.isEmpty) {
      final name = buffer.relativePath ?? '[No Name]';
      errors.add('No file name for buffer \'$name\'');
      continue;
    }
    final (:error, formatted: _) = await saveBuffer(e, buffer, path);
    if (error != null) errors.add(error);
  }
  if (errors.isNotEmpty) {
    e.showMessage(.error(errors.first));
  } else {
    e.quit();
  }
}
