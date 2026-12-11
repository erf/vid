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

      // Path relative to the working directory, as in the file popup
      final path = buffer.relativePath;
      final prefix = '${isCurrent ? '> ' : '  '}${i + 1}. ';
      items.add(
        PopupItem(
          label: '$prefix${path ?? '[No Name]'}${isModified ? ' *' : ''}',
          value: i,
          // Muted number and directories, so the file name stands out
          dimLength: path != null
              ? prefix.length + path.lastIndexOf('/') + 1
              : 0,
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
