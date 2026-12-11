import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../message.dart';
import '../popup/popup.dart';
import 'lsp.dart';
import 'lsp_position.dart';
import 'lsp_protocol.dart';

/// LSP references popup for viewing and navigating to symbol usages.
class ReferencesPopup {
  /// Show references popup for symbol at cursor.
  static Future<void> show(Editor editor, FileBuffer file) async {
    final t = lspTarget(editor, file);
    if (t == null) return;

    editor.showMessage(Message.info('Finding references...'));
    editor.requestDraw();

    final locations = await t.lsp.findReferences(t);

    if (locations.isEmpty) {
      // Message already shown by findReferences
      return;
    }

    // If only one reference, jump directly
    if (locations.length == 1) {
      final loc = locations.first;
      jumpToPosition(editor, loc.filePath, loc.line, loc.character);
      return;
    }

    final items = buildLocationItems(editor, locations);

    editor.showPopup(
      PopupState.create(
        title: 'References (${locations.length})',
        items: items,
        onSelect: (item) {
          editor.closePopup();
          final loc = item.value;
          jumpToPosition(editor, loc.filePath, loc.line, loc.character);
        },
        onCancel: () => editor.closePopup(),
      ),
    );
  }
}

/// Popup items for [locations] ("path:line  preview"), sorted by file then
/// line. Previews come from open buffers.
List<PopupItem<LspLocation>> buildLocationItems(
  Editor editor,
  List<LspLocation> locations,
) {
  final items = [for (final loc in locations) _locationItem(editor, loc)];
  items.sort((a, b) {
    final pathCompare = a.value.filePath.compareTo(b.value.filePath);
    if (pathCompare != 0) return pathCompare;
    return a.value.line.compareTo(b.value.line);
  });
  return items;
}

PopupItem<LspLocation> _locationItem(Editor editor, LspLocation loc) {
  final filePath = loc.filePath;
  final relativePath = pathRelativeTo(filePath, editor.workingDirectory);
  final where = '$relativePath:${loc.line + 1}';

  final buffer = editor.buffers
      .where((b) => b.absolutePath == filePath)
      .firstOrNull;
  final preview = buffer != null && loc.line < buffer.totalLines
      ? _linePreview(buffer, loc.line)
      : null;

  return PopupItem(
    label: preview != null ? '$where  $preview' : where,
    // Muted directories, so the file name stands out
    dimLength: relativePath.lastIndexOf('/') + 1,
    value: loc,
  );
}

/// Trimmed line content; the popup cuts it to its width.
String _linePreview(FileBuffer buffer, int line) =>
    buffer.lineTextAt(line).trim();
