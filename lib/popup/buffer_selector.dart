import '../editor.dart';
import '../message.dart';
import 'popup.dart';

/// Buffer selector popup for switching between open buffers.
class BufferSelector {
  /// Show buffer selector popup.
  static void show(Editor editor) {
    final items = _listBuffers(editor);

    if (items.isEmpty) {
      editor.showMessage(Message.info('No buffers open'));
      return;
    }

    // Pre-select current buffer
    final selectedIndex = editor.currentBufferIndex;

    editor.showPopup(
      PopupState.create(
        title: 'Buffers',
        items: items,
        onSelect: (item) => _onSelect(editor, item),
        onCancel: () => editor.closePopup(),
      ).copyWith(selectedIndex: selectedIndex),
    );
  }

  /// List open buffers as popup items.
  static List<PopupItem<int>> _listBuffers(Editor editor) {
    final items = <PopupItem<int>>[];

    for (var i = 0; i < editor.bufferCount; i++) {
      final buffer = editor.buffers[i];
      final isCurrent = i == editor.currentBufferIndex;
      final isModified = buffer.modified;

      // File name, and its directory relative to the working directory as
      // detail
      final path = buffer.relativePath;
      var name = '[No Name]';
      String? detail;
      if (path != null) {
        final slash = path.lastIndexOf('/');
        name = path.substring(slash + 1);
        if (slash > 0) detail = path.substring(0, slash);
      }

      final prefix = isCurrent ? '> ' : '  ';
      items.add(
        PopupItem(
          label: '$prefix${i + 1}. $name${isModified ? ' *' : ''}',
          detail: detail,
          value: i,
        ),
      );
    }

    return items;
  }

  /// Handle buffer selection.
  static void _onSelect(Editor editor, PopupItem<int> item) {
    editor.closePopup();
    editor.switchBuffer(item.value);
    editor.showMessage(
      Message.info('Buffer ${item.value + 1}/${editor.bufferCount}'),
    );
  }
}
