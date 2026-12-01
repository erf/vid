import '../../editor.dart';
import '../../file_buffer/file_buffer.dart';
import '../../message.dart';
import '../../popup/popup.dart';
import 'lsp_feature.dart';
import 'lsp_position.dart';
import 'lsp_protocol.dart';

/// Symbol location value for popup items.
class SymbolLocation {
  final int line;
  final int character;

  const SymbolLocation({required this.line, required this.character});
}

/// LSP document symbols popup for viewing and navigating to symbols.
class SymbolsPopup {
  /// Show document symbols popup.
  static Future<void> show(Editor editor, FileBuffer file) async {
    final t = lspTarget(editor, file);
    if (t == null) return;

    editor.showMessage(Message.info('Loading symbols...'));
    editor.requestDraw();

    final symbols = await t.lsp.getDocumentSymbols(t);

    if (symbols.isEmpty) {
      // Message already shown by getDocumentSymbols
      return;
    }

    final items = _buildItems(symbols);

    editor.showPopup(
      PopupState.create(
        title: 'Symbols (${items.length})',
        items: items,
        onSelect: (item) => _onSelect(editor, item),
        onCancel: () => editor.closePopup(),
      ),
    );
  }

  /// Build popup items from symbols (flattening hierarchy).
  static List<PopupItem<SymbolLocation>> _buildItems(
    List<LspDocumentSymbol> symbols, {
    int indent = 0,
  }) {
    final items = <PopupItem<SymbolLocation>>[];

    for (final symbol in symbols) {
      final lineNum = symbol.selectionRange.startLine + 1; // 1-based display
      final indentStr = '  ' * indent;
      final detail = symbol.detail;

      // Format: "icon name : line" with optional detail
      final label = '$indentStr${symbol.kind.icon} ${symbol.name}';

      items.add(
        PopupItem<SymbolLocation>(
          label: label,
          detail: detail != null ? '$detail  L$lineNum' : 'L$lineNum',
          value: SymbolLocation(
            line: symbol.selectionRange.startLine,
            character: symbol.selectionRange.startChar,
          ),
        ),
      );

      // Add children with increased indent
      if (symbol.children.isNotEmpty) {
        items.addAll(_buildItems(symbol.children, indent: indent + 1));
      }
    }

    return items;
  }

  /// Handle symbol selection.
  static void _onSelect(Editor editor, PopupItem<SymbolLocation> item) {
    editor.closePopup();
    jumpToPosition(editor, null, item.value.line, item.value.character);
  }
}
