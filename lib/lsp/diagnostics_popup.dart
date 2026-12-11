import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../message.dart';
import '../popup/popup.dart';
import 'lsp_position.dart';
import 'lsp_protocol.dart';

/// Diagnostic item value containing location info.
class _DiagnosticLocation {
  final String? filePath;
  final int line;
  final int character;

  const _DiagnosticLocation({
    this.filePath,
    required this.line,
    required this.character,
  });
}

/// LSP diagnostics popup for viewing and navigating to errors/warnings.
class DiagnosticsPopup {
  /// Show diagnostics popup for current file.
  static void show(Editor editor) {
    final lsp = editor.lsp;
    if (lsp == null || !lsp.isConnected) {
      editor.showMessage(Message.error('LSP not connected'));
      return;
    }

    final file = editor.file;
    final path = file.absolutePath;
    if (path == null) {
      editor.showMessage(Message.error('File not saved'));
      return;
    }

    final uri = fileUri(path);
    final diagnostics = lsp.getDiagnostics(uri);

    if (diagnostics.isEmpty) {
      editor.showMessage(Message.info('No diagnostics'));
      return;
    }

    final items = _buildItems(diagnostics, file.absolutePath);

    editor.showPopup(
      PopupState.create(
        title: 'Diagnostics',
        items: items,
        onSelect: (item) => _onSelect(editor, item),
        onCancel: () => editor.closePopup(),
      ),
    );
  }

  /// Show diagnostics popup for all open files.
  static void showAll(Editor editor) {
    final lsp = editor.lsp;
    if (lsp == null || !lsp.isConnected) {
      editor.showMessage(Message.error('LSP not connected'));
      return;
    }

    final items = <PopupItem<_DiagnosticLocation>>[];

    // Gather diagnostics from all open buffers
    for (final buffer in editor.buffers) {
      final path = buffer.absolutePath;
      if (path == null) continue;

      final uri = fileUri(path);
      final diagnostics = lsp.getDiagnostics(uri);

      if (diagnostics.isNotEmpty) {
        final shownPath = pathRelativeTo(path, editor.workingDirectory);
        items.addAll(_buildItems(diagnostics, path, shownPath: shownPath));
      }
    }

    if (items.isEmpty) {
      editor.showMessage(Message.info('No diagnostics'));
      return;
    }

    // Sort by file, then by line
    items.sort((a, b) {
      final aFile = a.value.filePath ?? '';
      final bFile = b.value.filePath ?? '';
      if (aFile != bFile) return aFile.compareTo(bFile);
      return a.value.line.compareTo(b.value.line);
    });

    editor.showPopup(
      PopupState.create(
        title: 'All Diagnostics',
        items: items,
        onSelect: (item) => _onSelect(editor, item),
        onCancel: () => editor.closePopup(),
      ),
    );
  }

  /// Build popup items from [diagnostics] in [filePath]. With [shownPath],
  /// each label starts with it and the line, for diagnostics of many files.
  static List<PopupItem<_DiagnosticLocation>> _buildItems(
    List<LspDiagnostic> diagnostics,
    String? filePath, {
    String? shownPath,
  }) {
    return diagnostics.map((diag) {
      final prefix = diag.severity.label[0];
      final line = diag.startLine + 1;

      // One line; the popup cuts it to its width
      final message = diag.message.replaceAll('\n', ' ');

      final label = shownPath != null
          ? '$shownPath:$line [$prefix] $message'
          : '[$prefix] L$line: $message';

      return PopupItem<_DiagnosticLocation>(
        label: label,
        // Muted directories, so the file name stands out
        dimLength: shownPath != null ? shownPath.lastIndexOf('/') + 1 : 0,
        value: _DiagnosticLocation(
          filePath: filePath,
          line: diag.startLine,
          character: diag.startChar,
        ),
      );
    }).toList();
  }

  /// Handle diagnostic selection.
  static void _onSelect(Editor editor, PopupItem<_DiagnosticLocation> item) {
    editor.closePopup();

    final loc = item.value;
    jumpToPosition(editor, loc.filePath, loc.line, loc.character);
  }
}
