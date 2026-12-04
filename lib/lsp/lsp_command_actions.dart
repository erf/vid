import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../message.dart';
import '../line_edit/line_edit_base.dart';
import 'diagnostics_popup.dart';
import 'lsp_position.dart';
import 'lsp_protocol.dart';
import 'lsp_server_config.dart';
import 'rename_popup.dart';
import 'symbols_popup.dart';

/// Show LSP status or run LSP subcommand (:lsp).
class CmdLsp extends LineEditAction {
  const CmdLsp();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    if (args.length < 2) {
      _status(e, f);
      return;
    }
    switch (args[1]) {
      case 'restart':
        _restart(e, f);
      case 'status':
        _status(e, f);
      default:
        f.setMode(e, .normal);
        e.showMessage(.error('Unknown lsp command: ${args[1]}'));
    }
  }

  void _restart(Editor e, FileBuffer f) {
    f.setMode(e, .normal);
    final lsp = e.lsp;
    if (lsp == null) {
      e.showMessage(.error('LSP not available'));
      return;
    }
    lsp.restart(e);
  }

  void _status(Editor e, FileBuffer f) {
    f.setMode(e, .normal);
    final lsp = e.lsp;
    if (lsp == null) {
      e.showMessage(.info('LSP: not loaded'));
      return;
    }
    lsp.showStatus(e);
  }
}

/// Show diagnostics popup (:diagnostics, :d).
class CmdDiagnostics extends LineEditAction {
  const CmdDiagnostics();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    DiagnosticsPopup.show(e);
  }
}

/// Show all diagnostics popup (:da).
class CmdDiagnosticsAll extends LineEditAction {
  const CmdDiagnosticsAll();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    DiagnosticsPopup.showAll(e);
  }
}

/// Show document symbols (:symbols, :sym).
class CmdSymbols extends LineEditAction {
  const CmdSymbols();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    SymbolsPopup.show(e, f);
  }
}

/// Rename symbol at cursor (:rename).
class CmdLspRename extends LineEditAction {
  const CmdLspRename();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    RenamePopup.show(e, f);
  }
}

/// Format document via LSP (:format, :fmt).
class CmdFormat extends LineEditAction {
  const CmdFormat();

  @override
  void call(Editor e, FileBuffer f, List<String> args) {
    f.setMode(e, .normal);
    formatBuffer(e, f);
  }
}

/// Result of a formatting operation.
enum FormatResult {
  /// Formatting was applied successfully.
  success,

  /// No formatting changes needed.
  noChanges,

  /// LSP not available for this file.
  noLsp,

  /// No file path set.
  noPath,

  /// Formatting failed with an error.
  error,
}

/// Format a buffer via LSP.
///
/// Returns the result of the formatting operation.
/// If [showMessages] is true (default), shows status messages to the user.
/// If [redraw] is true (default), redraws the editor after formatting.
/// The edits are dropped if the buffer changes before they arrive, or if
/// they take longer than [timeout].
Future<FormatResult> formatBuffer(
  Editor e,
  FileBuffer f, {
  bool showMessages = true,
  bool redraw = true,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final lsp = e.lsp;
  if (lsp == null) {
    if (showMessages) e.showMessage(Message.error('LSP not available'));
    return FormatResult.noLsp;
  }

  final path = f.absolutePath;
  if (path == null) {
    if (showMessages) e.showMessage(Message.error('No file path'));
    return FormatResult.noPath;
  }

  final protocol = lsp.getProtocolForPath(path);
  if (protocol == null) {
    if (showMessages) {
      e.showMessage(Message.error('No LSP server for this file type'));
    }
    return FormatResult.noLsp;
  }

  final uri = fileUri(path);
  final version = lsp.documentVersion(uri);

  try {
    final lspEdits = await protocol.formatting(
      uri,
      tabSize: e.config.tabWidth,
      insertSpaces: true,
      timeout: timeout,
    );

    if (lsp.documentVersion(uri) != version) {
      if (showMessages) {
        e.showMessage(Message.error('Format failed: buffer changed'));
      }
      return FormatResult.error;
    }

    if (lspEdits == null || lspEdits.isEmpty) {
      if (showMessages) e.showMessage(Message.info('No formatting changes'));
      return FormatResult.noChanges;
    }

    final edits = lspEditsToTextEdits(f, lspEdits);
    if (edits == null) {
      if (showMessages) {
        e.showMessage(Message.error('Format failed: invalid edit range'));
      }
      return FormatResult.error;
    }

    // Apply edits to buffer
    applyEdits(f, edits, e.config);

    if (showMessages) {
      e.showMessage(Message.info('Formatted (${edits.length} edits)'));
    }
    if (redraw) e.requestDraw();
    return FormatResult.success;
  } catch (err) {
    if (showMessages) e.showMessage(Message.error('Format failed: $err'));
    return FormatResult.error;
  }
}

/// Check if format-on-save should run for the given file.
///
/// Returns true if:
/// - formatOnSave is enabled in config
/// - Either formatOnSaveLanguages is empty (format all) or contains this file's language
bool shouldFormatOnSave(Editor e, FileBuffer f) {
  if (!e.config.formatOnSave) return false;

  final path = f.absolutePath;
  if (path == null) return false;

  final langs = e.config.formatOnSaveLanguages;
  if (langs.isEmpty) return true; // empty = format all languages

  final languageId = LspServerRegistry.languageIdFromPath(path);
  return langs.contains(languageId);
}

/// How long a save waits for format-on-save before saving unformatted.
const formatOnSaveTimeout = Duration(seconds: 3);

/// Format buffer on save if configured.
///
/// Returns true if formatting was applied successfully.
/// Shows no messages by default since it's part of the save flow, and
/// waits at most [formatOnSaveTimeout], so a hung server can't hold up the
/// save.
Future<bool> maybeFormatOnSave(Editor e, FileBuffer f) async {
  if (!shouldFormatOnSave(e, f)) return false;

  final result = await formatBuffer(
    e,
    f,
    showMessages: false,
    redraw: false,
    timeout: formatOnSaveTimeout,
  );
  return result == FormatResult.success;
}
