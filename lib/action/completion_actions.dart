import 'dart:async';

import 'package:termio/termio.dart';

import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../lsp/lsp.dart';
import '../lsp/lsp_protocol.dart';
import '../popup/popup.dart';
import 'action_base.dart';
import 'insert_actions.dart';
import '../regex.dart';

/// Show word completion popup using LSP.
class ShowCompletion extends Action {
  const ShowCompletion();

  @override
  void call(Editor e, FileBuffer f) {
    final lsp = e.lsp;
    if (lsp == null || !lsp.isConnected || f.absolutePath == null) {
      e.showMessage(.info('LSP not connected'));
      return;
    }

    showLspCompletion(e, f, lsp);
  }

  /// Get the start offset of the word being completed.
  int getWordStart(FileBuffer f) {
    if (f.cursor == 0) return 0;

    int start = f.cursor;
    while (start > 0) {
      final prevChar = f.text[start - 1];
      if (!Regex.wordChar.hasMatch(prevChar)) break;
      start--;
    }

    return start;
  }

  /// The word before the cursor, which filters the completion items.
  String word(FileBuffer f) => f.text.substring(getWordStart(f), f.cursor);

  /// Show LSP-based completion.
  void showLspCompletion(Editor e, FileBuffer f, Lsp lsp) async {
    final path = f.absolutePath!;
    final uri = fileUri(path);
    final line = f.lineNumber(f.cursor);
    final lineStart = f.lineStart(f.cursor);
    final char = f.cursor - lineStart;

    try {
      final items = await lsp
          .getProtocolForPath(path)
          ?.completion(uri, line, char);

      // Check we're still in insert mode after async call
      if (f.mode != .insert) return;

      if (items == null || items.isEmpty) {
        e.showMessage(.info('No completions'));
        e.requestDraw();
        return;
      }

      // Convert LSP items to popup items
      final popupItems = items.map((item) {
        return PopupItem<String>(
          label: item.label,
          detail: item.detail,
          value: item.insertText ?? item.label,
        );
      }).toList();

      showCompletionPopup(e, f, popupItems);
    } on TimeoutException {
      if (f.mode != .insert) return;
      e.showMessage(.info('Completion timed out'));
      e.requestDraw();
    } catch (err) {
      if (f.mode != .insert) return;
      e.showMessage(.error('$err'));
      e.requestDraw();
    }
  }

  /// Show the completion popup next to the cursor. Typing goes on into
  /// the buffer and narrows the items to the word before the cursor.
  void showCompletionPopup(
    Editor e,
    FileBuffer f,
    List<PopupItem<String>> items,
  ) {
    final popup = PopupState<String>.create(
      title: 'Complete',
      items: items,
      showFilter: false,
      atCursor: true,
      keepOrder: true,
      onSelect: (item) {
        final start = getWordStart(f);
        f.replace(start, f.cursor, item.value, config: e.config);
        f.cursor = start + item.value.length;
        e.closePopup();
      },
      onCancel: e.closePopup,
      onInput: (key) => _onInput(e, f, key),
    );
    // The server already matched the word; keep its items if our filter
    // would drop them all.
    final filtered = popup.setFilter(word(f));
    e.showPopup(filtered.items.isEmpty ? popup : filtered);
  }

  /// Handle a key typed with the completion popup open: word characters and
  /// Backspace edit the word and narrow the items; other text closes the
  /// popup and is inserted; other keys only close the popup.
  void _onInput(Editor e, FileBuffer f, String key) {
    if (key == Keys.backspace && word(f).isNotEmpty) {
      InsertActions.backspaceImpl(e, f);
    } else if (key.runes.every(_isWordChar)) {
      InsertActions.insert(e, f, key);
    } else {
      e.closePopup();
      if (key == Keys.backspace) {
        InsertActions.backspaceImpl(e, f);
      } else if (key.codeUnits.every((c) => c >= 0x20 && c != 0x7f)) {
        InsertActions.insert(e, f, key);
      }
      return;
    }
    final popup = e.popup;
    if (popup == null) return;
    final filtered = popup.setFilter(word(f));
    if (filtered.items.isEmpty) {
      e.closePopup();
    } else {
      e.popup = filtered;
      e.notifyPopupHighlight();
    }
  }

  static bool _isWordChar(int rune) =>
      Regex.wordChar.hasMatch(String.fromCharCode(rune));
}
