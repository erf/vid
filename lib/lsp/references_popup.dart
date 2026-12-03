import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../message.dart';
import '../popup/popup.dart';
import '../string_ext.dart';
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
  final shortPath = _shortenPath(filePath);
  final where = '$shortPath:${loc.line + 1}';

  final buffer = editor.buffers
      .where((b) => b.absolutePath == filePath)
      .firstOrNull;
  final preview = buffer != null && loc.line < buffer.totalLines
      ? _linePreview(buffer, loc.line)
      : null;

  return PopupItem(
    label: preview != null ? '$where  $preview' : where,
    detail: filePath != shortPath ? filePath : null,
    value: loc,
  );
}

/// Trimmed line content, cut to 50 columns.
String _linePreview(FileBuffer buffer, int line) {
  final text = buffer.lineTextAt(line).trim();
  return text.renderLength() > 50 ? '${text.visibleLine(0, 47)}...' : text;
}

/// Last two path components, for display.
String _shortenPath(String path) {
  final parts = path.split('/');
  if (parts.length <= 2) return path;
  return parts.sublist(parts.length - 2).join('/');
}
