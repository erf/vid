import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../message.dart';
import '../popup/popup.dart';
import 'lsp.dart';
import 'lsp_position.dart';
import 'lsp_protocol.dart';

/// Code action popup for quick fixes and refactorings.
class CodeActionsPopup {
  /// Show code actions popup for cursor position.
  static Future<void> show(Editor editor, FileBuffer file) async {
    final t = lspTarget(editor, file);
    if (t == null) return;
    final (:lsp, :protocol, :uri, line: _, character: _) = t;

    // Use selection range (supports visual mode selections for refactorings)
    final selection = file.selections.first;
    final startLine = file.lineNumber(selection.start);
    final startLineOffset = file.lineOffset(startLine);
    final startChar = selection.start - startLineOffset;

    final endLine = file.lineNumber(selection.end);
    final endLineOffset = file.lineOffset(endLine);
    final endChar = selection.end - endLineOffset;

    // Get diagnostics in range to include in request
    final allDiagnostics = lsp.getDiagnostics(uri);
    final rangeDiagnostics = allDiagnostics
        .where((d) => d.startLine >= startLine && d.startLine <= endLine)
        .toList();

    editor.showMessage(Message.info('Fetching code actions...'));
    final version = lsp.documentVersion(uri);

    try {
      final actions = await protocol.codeAction(
        uri,
        LspRange(
          startLine: startLine,
          startChar: startChar,
          endLine: endLine,
          endChar: endChar,
        ),
        diagnostics: rangeDiagnostics.isNotEmpty ? rangeDiagnostics : null,
      );

      editor.clearMessage();

      // Actions carry edits for the text they were computed for.
      if (lsp.documentVersion(uri) != version) {
        editor.showMessage(Message.error('Buffer changed, try again'));
        return;
      }

      if (actions == null || actions.isEmpty) {
        editor.showMessage(Message.info('No code actions available'));
        return;
      }

      // If only one action and it's preferred, apply directly
      if (actions.length == 1 && actions.first.isPreferred) {
        await _applyAction(editor, protocol, actions.first);
        return;
      }

      _showActionsPopup(editor, protocol, actions);
    } catch (e) {
      editor.showMessage(Message.error('LSP error: $e'));
    }
  }

  /// Show popup with available code actions.
  static void _showActionsPopup(
    Editor editor,
    LspProtocol protocol,
    List<LspCodeAction> actions,
  ) {
    // Sort: preferred first, then quickfixes, then refactors, then source
    actions.sort((a, b) {
      // Preferred actions first
      if (a.isPreferred != b.isPreferred) {
        return a.isPreferred ? -1 : 1;
      }
      // Then by kind
      final kindOrder = _kindOrder(a.kind) - _kindOrder(b.kind);
      if (kindOrder != 0) return kindOrder;
      // Finally alphabetically
      return a.title.compareTo(b.title);
    });

    final items = actions.map((action) {
      final icon = _kindIcon(action.kind);
      final label = '$icon ${action.title}';

      return PopupItem<LspCodeAction>(
        label: label,
        detail: action.kind,
        value: action,
      );
    }).toList();

    editor.showPopup(
      PopupState<LspCodeAction>.create(
        title: 'Code Actions',
        items: items,
        onSelect: (item) {
          editor.closePopup();
          _applyAction(editor, protocol, item.value);
        },
        onCancel: () => editor.closePopup(),
      ),
    );
  }

  /// Get sort order for action kind.
  static int _kindOrder(String? kind) {
    if (kind == null) return 99;
    if (kind.startsWith('quickfix')) return 0;
    if (kind.startsWith('refactor')) return 1;
    if (kind.startsWith('source')) return 2;
    return 99;
  }

  /// Get icon for action kind.
  static String _kindIcon(String? kind) {
    if (kind == null) return '*';
    if (kind.startsWith('quickfix')) return '*'; // fix
    if (kind.startsWith('refactor.extract')) return '>'; // extract
    if (kind.startsWith('refactor.inline')) return '<'; // inline
    if (kind.startsWith('refactor')) return '~'; // refactor
    if (kind.startsWith('source')) return '#'; // source
    return '*';
  }

  /// Apply a code action.
  static Future<void> _applyAction(
    Editor editor,
    LspProtocol protocol,
    LspCodeAction action,
  ) async {
    final edit = action.edit;
    final command = action.command;
    final hasEdit = edit != null && !edit.isEmpty;
    if (!hasEdit && command == null) {
      editor.showMessage(Message.error('Action has no edit or command'));
      return;
    }

    // With both, the edit is applied first, then the command is run.
    String? summary;
    if (hasEdit) {
      final result = applyWorkspaceEdit(editor, edit);
      if (!result.success) {
        editor.showMessage(Message.error(result.error ?? 'Failed to apply'));
        return;
      }
      summary = result.summary;
    }

    if (command != null) {
      try {
        await protocol.executeCommand(command.command, command.arguments);
      } catch (e) {
        editor.showMessage(Message.error('Command failed: $e'));
        return;
      }
    }

    editor.showMessage(
      Message.info(
        summary != null
            ? 'Applied: ${action.title} ($summary)'
            : 'Executed: ${action.title}',
      ),
    );
  }
}
