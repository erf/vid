import 'package:termio/termio.dart';

import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import 'action_base.dart';

/// Pass [key] to the popup's [PopupState.onInput] if it has one, in place of
/// editing the filter. Returns whether it was passed.
bool _passInput(Editor e, String key) {
  final onInput = e.popup?.onInput;
  if (onInput == null) return false;
  onInput(key);
  return true;
}

enum PopupMoveType { down, up, pageDown, pageUp }

/// Move popup selection (j/k/Ctrl-D/Ctrl-U).
class PopupMove extends Action {
  final PopupMoveType type;
  const PopupMove(this.type);

  @override
  void call(Editor e, FileBuffer f) {
    if (e.popup == null) return;
    final oldIndex = e.popup!.selectedIndex;
    e.popup = switch (type) {
      .down => e.popup!.moveDown(),
      .up => e.popup!.moveUp(),
      .pageDown => e.popup!.pageDown(),
      .pageUp => e.popup!.pageUp(),
    };
    if (e.popup!.selectedIndex != oldIndex) {
      e.notifyPopupHighlight();
    }
  }
}

/// Select current item (Enter).
class PopupSelect extends Action {
  const PopupSelect();

  @override
  void call(Editor e, FileBuffer f) {
    final popup = e.popup;
    if (popup == null) return;
    popup.invokeSelect();
  }
}

/// Cancel popup (Escape).
class PopupCancel extends Action {
  const PopupCancel();

  @override
  void call(Editor e, FileBuffer f) {
    final popup = e.popup;
    if (popup == null) return;

    if (popup.onCancel != null) {
      popup.onCancel!();
    } else {
      e.closePopup();
    }
  }
}

/// Remove last character from filter (Backspace).
class PopupFilterBackspace extends Action {
  const PopupFilterBackspace();

  @override
  void call(Editor e, FileBuffer f) {
    if (e.popup == null) return;
    if (_passInput(e, Keys.backspace)) return;
    final oldItem = e.popup!.selectedItem;
    e.popup = e.popup!.removeFilterChar();
    if (e.popup!.selectedItem != oldItem) {
      e.notifyPopupHighlight();
    }
  }
}

/// Delete character after cursor in filter (Delete).
class PopupFilterDelete extends Action {
  const PopupFilterDelete();

  @override
  void call(Editor e, FileBuffer f) {
    if (e.popup == null) return;
    if (_passInput(e, Keys.delete)) return;
    final oldItem = e.popup!.selectedItem;
    e.popup = e.popup!.removeFilterCharForward();
    if (e.popup!.selectedItem != oldItem) {
      e.notifyPopupHighlight();
    }
  }
}

/// Delete word before cursor in filter (Ctrl-W).
class PopupFilterDeleteWord extends Action {
  const PopupFilterDeleteWord();

  @override
  void call(Editor e, FileBuffer f) {
    if (e.popup == null) return;
    if (_passInput(e, Keys.ctrlW)) return;
    final oldItem = e.popup!.selectedItem;
    e.popup = e.popup!.removeFilterWord();
    if (e.popup!.selectedItem != oldItem) {
      e.notifyPopupHighlight();
    }
  }
}

enum FilterCursorPos { left, right, start, end }

/// Move filter cursor (Left/Right/Home/End/Ctrl-A/Ctrl-E).
class PopupFilterCursor extends Action {
  final FilterCursorPos position;
  const PopupFilterCursor(this.position);

  @override
  void call(Editor e, FileBuffer f) {
    if (e.popup == null) return;
    final key = switch (position) {
      .left => Keys.arrowLeft,
      .right => Keys.arrowRight,
      .start => Keys.home,
      .end => Keys.end,
    };
    if (_passInput(e, key)) return;
    e.popup = switch (position) {
      .left => e.popup!.moveFilterCursorLeft(),
      .right => e.popup!.moveFilterCursorRight(),
      .start => e.popup!.moveFilterCursorToStart(),
      .end => e.popup!.moveFilterCursorToEnd(),
    };
  }
}

/// Utility class for popup actions that aren't mapped to ActionType.
class PopupActions {
  /// Add character to filter. Unbound control keys and escape sequences
  /// (Tab, Ctrl-K, F-keys, ...) are ignored rather than inserted.
  static void filterInput(Editor e, FileBuffer f, String char) {
    if (e.popup == null) return;
    if (char.codeUnits.any((c) => c < 0x20 || c == 0x7f)) return;
    if (_passInput(e, char)) return;
    final oldItem = e.popup!.selectedItem;
    e.popup = e.popup!.addFilterText(char);
    if (e.popup!.selectedItem != oldItem) {
      e.notifyPopupHighlight();
    }
  }

  /// Insert pasted text into the filter (e.g. terminals that wrap
  /// emoji-picker input in bracketed paste).
  static void pasteFilter(Editor e, String text) {
    if (e.popup == null) return;
    final oldItem = e.popup!.selectedItem;
    e.popup = e.popup!.addFilterText(text);
    if (e.popup!.selectedItem != oldItem) {
      e.notifyPopupHighlight();
    }
  }

  /// Move selection to top (g or gg).
  static void moveToTop(Editor e, FileBuffer f) {
    if (e.popup == null) return;
    final oldIndex = e.popup!.selectedIndex;
    e.popup = e.popup!.moveToTop();
    if (e.popup!.selectedIndex != oldIndex) {
      e.notifyPopupHighlight();
    }
  }

  /// Move selection to bottom (G).
  static void moveToBottom(Editor e, FileBuffer f) {
    if (e.popup == null) return;
    final oldIndex = e.popup!.selectedIndex;
    e.popup = e.popup!.moveToBottom();
    if (e.popup!.selectedIndex != oldIndex) {
      e.notifyPopupHighlight();
    }
  }
}
