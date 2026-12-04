import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../message.dart';
import '../popup/popup.dart';
import 'lsp.dart';
import 'lsp_position.dart';
import 'lsp_protocol.dart';
import 'references_popup.dart';
import '../regex.dart';

/// Show rename popup and handle the rename flow.
class RenamePopup {
  /// Show rename popup for symbol at current cursor position.
  ///
  /// Flow:
  /// 1. Call prepareRename to validate and get current name
  /// 2. Find all references to show what will be changed
  /// 3. Show popup with references and input field for new name
  /// 4. On Enter, apply the rename
  static Future<void> show(Editor editor, FileBuffer file) async {
    final t = lspTarget(editor, file);
    if (t == null) return;
    final (:lsp, :protocol, :uri, :line, character: char) = t;
    // The position (and the server's edits) are for the current text.
    final version = lsp.documentVersion(uri);

    // First, call prepareRename to validate and get current name
    editor.showMessage(Message.info('Preparing rename...'));

    try {
      final prepareResult = await protocol.prepareRename(uri, line, char);

      if (prepareResult == null) {
        editor.showMessage(Message.error('Cannot rename at this location'));
        return;
      }

      if (prepareResult.isError) {
        editor.showMessage(Message.error(prepareResult.errorMessage!));
        return;
      }

      // Get current symbol name
      var currentName = '';
      if (prepareResult.placeholder != null) {
        currentName = prepareResult.placeholder!;
      } else if (prepareResult.range != null) {
        final range = prepareResult.range!;
        final startOffset = lspPositionToOffset(
          file,
          range.startLine,
          range.startChar,
        );
        final endOffset = lspPositionToOffset(
          file,
          range.endLine,
          range.endChar,
        );
        if (startOffset < endOffset && endOffset <= file.text.length) {
          currentName = file.text.substring(startOffset, endOffset);
        }
      }

      if (currentName.isEmpty) {
        currentName = _wordAtCursor(file);
      }

      // Find all references to show what will be renamed
      editor.showMessage(Message.info('Finding references...'));
      editor.requestDraw();

      final locations = await lsp.findReferences(t);

      if (locations.isEmpty) {
        editor.showMessage(Message.error('No references found'));
        return;
      }

      editor.clearMessage();

      // Show rename popup with references and input field
      _showRenamePopup(editor, t, version, currentName, locations);
    } catch (e) {
      editor.showMessage(Message.error('LSP error: $e'));
    }
  }

  /// Show popup with references and input field for new name.
  static void _showRenamePopup(
    Editor editor,
    LspTarget t,
    int? version,
    String currentName,
    List<LspLocation> locations,
  ) {
    final items = buildLocationItems(editor, locations);
    final fileCount = locations.map((l) => l.filePath).toSet().length;
    final fileText = fileCount == 1 ? 'file' : 'files';

    // Use a custom filter that doesn't actually filter - we want all items visible
    List<PopupItem<LspLocation>> noFilter(
      List<PopupItem<LspLocation>> items,
      String filter,
    ) => items;

    editor.showPopup(
      PopupState<LspLocation>(
        title: "Rename '$currentName' in $fileCount $fileText",
        allItems: items,
        items: items, // All items always visible
        filterText: currentName, // Pre-fill with current name
        filterCursor: currentName.length, // Cursor at end of pre-filled text
        showFilter: true,
        filterPrompt: 'New name: ',
        customFilter: noFilter,
        onSelect: (item) {
          // Read from editor.popup which has the current state with updated filterText
          final currentPopup = editor.popup as PopupState<LspLocation>?;
          final newName = currentPopup?.filterText ?? currentName;
          if (newName == currentName) {
            editor.showMessage(Message.error('New name must be different'));
            return;
          }
          editor.closePopup();
          _performRename(editor, t, version, newName);
        },
        onCancel: () => editor.closePopup(),
      ),
    );
  }

  /// Perform the actual rename operation, unless the buffer changed since
  /// [version].
  static Future<void> _performRename(
    Editor editor,
    LspTarget t,
    int? version,
    String newName,
  ) async {
    if (newName.isEmpty) {
      editor.showMessage(Message.error('Name cannot be empty'));
      return;
    }

    editor.showMessage(Message.info('Renaming...'));

    try {
      final workspaceEdit = await t.protocol.rename(
        t.uri,
        t.line,
        t.character,
        newName,
      );

      if (t.lsp.documentVersion(t.uri) != version) {
        editor.showMessage(Message.error('Buffer changed, rename cancelled'));
        return;
      }

      if (workspaceEdit == null || workspaceEdit.isEmpty) {
        editor.showMessage(Message.error('Rename returned no changes'));
        return;
      }

      // Apply the workspace edit
      final result = applyWorkspaceEdit(editor, workspaceEdit);

      if (result.success) {
        editor.showMessage(Message.info('Renamed: ${result.summary}'));
      } else {
        editor.showMessage(Message.error(result.error ?? 'Rename failed'));
      }
    } catch (e) {
      editor.showMessage(Message.error('Rename failed: $e'));
    }
  }

  /// Get word at cursor position.
  static String _wordAtCursor(FileBuffer file) {
    final text = file.text;
    final cursor = file.cursor;

    if (cursor >= text.length) return '';

    var start = cursor;
    var end = cursor;

    while (start > 0 && Regex.wordChar.hasMatch(text[start - 1])) {
      start--;
    }

    while (end < text.length && Regex.wordChar.hasMatch(text[end])) {
      end++;
    }

    if (start >= end) return '';
    return text.substring(start, end);
  }
}
