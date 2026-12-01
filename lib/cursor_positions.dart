import 'dart:io';

import 'package:termio/termio.dart';

import 'file_buffer/file_buffer.dart';
import 'xdg_paths.dart';

/// Remembers the cursor position per file across sessions.
///
/// Stored in the cache dir as one `path,offset` line per file. The offset is
/// split off at the last comma, so paths containing commas are fine.
class CursorPositions {
  final _positions = <String, int>{};

  /// File the positions are stored in.
  final String path;

  CursorPositions([String? path])
    : path = path ?? '${XdgPaths.appCacheDir}/cursor_positions';

  void load() {
    final file = File(path);
    if (!file.existsSync()) return;
    try {
      for (final line in file.readAsLinesSync()) {
        final comma = line.lastIndexOf(',');
        if (comma <= 0) continue;
        final offset = int.tryParse(line.substring(comma + 1));
        if (offset != null) _positions[line.substring(0, comma)] = offset;
      }
    } on Exception {
      // Unreadable or not UTF-8; start fresh.
    }
  }

  void save() {
    try {
      final file = File(path)..parent.createSync(recursive: true);
      file.writeAsStringSync(
        _positions.entries.map((e) => '${e.key},${e.value}\n').join(),
      );
    } on FileSystemException {
      // Losing cursor positions isn't worth failing quit over.
    }
  }

  /// Move [file]'s cursor to its remembered position, if any.
  void restore(FileBuffer file, TerminalBase terminal) {
    final path = file.absolutePath;
    if (path == null) return;
    final cursor = _positions[path];
    if (cursor == null) return;
    file.cursor = cursor;
    file.clampCursor();
    file.centerViewport(terminal);
  }

  /// Remember [file]'s current cursor position.
  void remember(FileBuffer file) {
    final path = file.absolutePath;
    if (path == null) return;
    if (file.cursor == 0) {
      _positions.remove(path);
    } else {
      _positions[path] = file.cursor;
    }
  }
}
