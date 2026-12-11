import 'dart:io';

import '../config.dart';
import '../editor.dart';
import '../error_or.dart';
import '../file_buffer/file_buffer.dart';
import '../popup/file_browser.dart';
import '../selection.dart';
import 'line_edit_base.dart';
import '../action/file_actions.dart';

/// No operation - just returns to normal mode.
class CmdNoop extends LineEditAction {
  const CmdNoop();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
  }
}

/// Open file or directory (:e, :edit, :o, :open).
class CmdOpen extends LineEditAction {
  const CmdOpen();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    if (args.length < 2 || args[1].isEmpty) {
      // No path specified - show file browser in current directory
      FileBrowser.show(e);
      return;
    }
    String path = args[1];

    // Check if path is a directory
    final dir = Directory(path);
    if (dir.existsSync()) {
      // Path is a directory - show file browser
      FileBrowser.show(e, path);
      return;
    }

    // Path is a file - open it, or start a new one that is created on write
    final exists = File(path).existsSync();
    final result = e.loadFile(path, createIfNotExists: true);
    if (result.hasError) {
      e.showMessage(.error(result.error!));
    } else {
      e.showMessage(.info(exists ? 'Opened \'$path\'' : 'New file \'$path\''));
    }
  }
}

/// Open an empty buffer (:new), or a file as :e does (:new {file}).
class CmdNew extends LineEditAction {
  const CmdNew();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    if (args.length > 1 && args[1].isNotEmpty) {
      return const CmdOpen()(e, f, args);
    }
    f.setMode(e, .normal);
    e.newBuffer();
  }
}

/// Read file into buffer (:r, :read).
class CmdRead extends LineEditAction {
  const CmdRead();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    if (args.length < 2 || args[1].isEmpty) {
      e.showMessage(.error('No file name'));
      return;
    }
    String path = args[1];
    ErrorOr result = f.insertFile(e, path);
    if (result.hasError) {
      e.showMessage(.error(result.error!));
    } else {
      e.showMessage(.info('Read \'$path\''));
    }
  }
}

/// Write buffer to file (:w, :write).
class CmdWrite extends LineEditAction {
  const CmdWrite();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    _write(e, f, args, force: false);
  }

  static Future<void> _write(
    Editor e,
    FileBuffer f,
    List<String> args, {
    required bool force,
  }) async {
    String? path = f.path;
    if (args.length > 1) {
      path = args[1];
    }

    // Check if writing to a different path and file already exists
    if (!force && path != null && path != f.path && File(path).existsSync()) {
      e.showMessage(.error('File exists (use :w! to override): \'$path\''));
      return;
    }

    final (:error, :formatted) = await saveBuffer(e, f, path);
    if (error != null) {
      e.showMessage(.error(error));
    } else {
      final msg = formatted ? 'Saved \'$path\' (formatted)' : 'Saved \'$path\'';
      e.showMessage(.info(msg));
    }
  }
}

/// Force write buffer to file (:w!, :write!).
class CmdForceWrite extends LineEditAction {
  const CmdForceWrite();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    CmdWrite._write(e, f, args, force: true);
  }
}

/// Write and quit (:wq, :x, :exit).
class CmdWriteAndQuit extends LineEditAction {
  const CmdWriteAndQuit();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    _writeAndQuit(e, f, args);
  }

  Future<void> _writeAndQuit(Editor e, FileBuffer f, List<String> args) async {
    // If a path argument is provided, save current buffer to that path first
    if (args.length > 1) {
      final path = args[1];
      final (:error, formatted: _) = await saveBuffer(e, f, path);
      if (error != null) {
        e.showMessage(.error(error));
        return;
      }
    }
    await saveAllAndQuit(e);
  }
}

/// Quit (:q, :quit).
class CmdQuit extends LineEditAction {
  const CmdQuit();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    const Quit()(e, f);
  }
}

/// Force quit (:q!, :quit!).
class CmdForceQuit extends LineEditAction {
  const CmdForceQuit();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    e.quit();
  }
}

/// Set wrap mode (:nowrap, :charwrap, :wordwrap).
class CmdSetWrap extends LineEditAction {
  final WrapMode mode;
  final String label;
  const CmdSetWrap(this.mode, this.label);

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    e.setWrapMode(mode);
    e.showMessage(.info('Wrap: $label'));
  }
}

/// Select all matches of a regex pattern (:sel pattern).
///
/// If there's an active visual selection (from visual or visual line mode),
/// only matches within that selection are returned.
class CmdSelect extends LineEditAction {
  const CmdSelect();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    if (args.length < 2) {
      f.setMode(e, .normal);
      e.showMessage(.error('Pattern required: :sel <pattern>'));
      return;
    }
    final pattern = args[1];
    try {
      final regex = RegExp(pattern);

      // Check if we have a visual selection to scope the search
      final List<Selection> selections;
      if (f.hasVisualSelection) {
        // Search within each visual selection and combine results
        final results = <Selection>[];
        for (final sel in f.selections) {
          // Visual mode is inclusive, extend end by one grapheme
          final rangeEnd = f.nextGrapheme(sel.end);
          final matches = selectAllMatches(
            f.text,
            regex,
            start: sel.start,
            end: rangeEnd,
          );
          results.addAll(matches);
        }
        selections = results;
      } else {
        selections = selectAllMatches(f.text, regex);
      }

      if (selections.isEmpty) {
        f.setMode(e, .normal);
        e.showMessage(.info('No matches found'));
        return;
      }
      f.selections = selections;
      // Enter visual mode for multiple visual selections
      f.setMode(e, .visual);
      e.showMessage(.info('${selections.length} selection(s)'));
    } on FormatException catch (ex) {
      f.setMode(e, .normal);
      e.showMessage(.error('Invalid regex: ${ex.message}'));
    }
  }
}

/// Clear all selections (:selclear).
class CmdSelectClear extends LineEditAction {
  const CmdSelectClear();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    f.selections = [f.selection.collapse()];
    e.showMessage(.info('Selections cleared'));
  }
}

/// Substitute pattern (:s/pattern/replacement/[g]).
class CmdSubstitute extends LineEditAction {
  const CmdSubstitute();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    final parts = args.first.split('/');
    f.setMode(e, .normal);
    if (parts.length < 2 || parts[1].isEmpty) {
      e.showMessage(.error('Usage: :s/pattern/replacement/[g]'));
      return;
    }
    final pattern = parts[1];
    final replacement = parts.length >= 3 ? parts[2] : '';
    final global = parts.length >= 4 && parts[3] == 'g';

    final regex = RegExp(RegExp.escape(pattern));
    final matches = global
        ? regex.allMatches(f.text).toList()
        : [?regex.firstMatch(f.text)];
    if (matches.isEmpty) {
      e.showMessage(.error('Pattern not found: $pattern'));
      return;
    }

    // One batch = one undo entry; matches never overlap.
    applyEdits(f, [
      for (final m in matches) TextEdit(m.start, m.end, replacement),
    ], e.config);
    f.cursor = matches.first.start;
    f.clampCursor();
  }
}
