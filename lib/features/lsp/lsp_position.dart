import '../../editor.dart';
import '../../file_buffer/file_buffer.dart';
import 'lsp_protocol.dart';

/// Convert an LSP position (line, character) to a text offset in [file].
///
/// LSP `character` is a UTF-16 code unit offset within the line, and Dart
/// String offsets are also UTF-16 code units — so the character can be used
/// directly as an offset into the line text (no conversion needed).
/// Out-of-range values return -1.
int lspPositionToOffset(FileBuffer file, int line, int char) {
  if (line < 0 || line >= file.lines.length || char < 0) {
    return -1;
  }
  final lineStart = file.lineOffset(line);
  final lineLength = file.lines[line].length;
  return lineStart + char.clamp(0, lineLength);
}

/// Convert LSP text edits to buffer [TextEdit]s.
///
/// Returns null if any edit has an out-of-range position (e.g. the server's
/// view of the document is stale), so callers never apply a partial or
/// corrupt set of edits.
List<TextEdit>? lspEditsToTextEdits(FileBuffer file, List<LspTextEdit> edits) {
  final result = <TextEdit>[];
  for (final edit in edits) {
    final r = edit.range;
    final start = lspPositionToOffset(file, r.startLine, r.startChar);
    final end = lspPositionToOffset(file, r.endLine, r.endChar);
    if (start < 0 || end < 0 || start > end) return null;
    result.add(TextEdit(start, end, edit.newText));
  }
  return result;
}

/// Result of applying a [WorkspaceEdit].
class WorkspaceEditResult {
  final int editCount;
  final int fileCount;
  final String? error;

  const WorkspaceEditResult.success(this.editCount, this.fileCount)
    : error = null;

  const WorkspaceEditResult.failure(String this.error)
    : editCount = 0,
      fileCount = 0;

  bool get success => error == null;

  /// "N edits in M file(s)" summary.
  String get summary =>
      '$editCount edits in $fileCount ${fileCount == 1 ? 'file' : 'files'}';
}

/// Apply a workspace edit across potentially multiple files, loading files
/// that are not open yet (without switching to them).
///
/// All edits are validated before any file is modified.
WorkspaceEditResult applyWorkspaceEdit(Editor editor, WorkspaceEdit edit) {
  final planned = <(FileBuffer, List<TextEdit>)>[];
  for (final MapEntry(key: uri, value: lspEdits) in edit.changes.entries) {
    if (lspEdits.isEmpty) continue;

    final path = Uri.parse(uri).toFilePath();
    final loaded = editor.loadFile(path, switchTo: false);
    if (loaded.hasError) {
      return WorkspaceEditResult.failure('Failed to load $path');
    }
    final buffer = loaded.value!;
    final edits = lspEditsToTextEdits(buffer, lspEdits);
    if (edits == null) {
      return WorkspaceEditResult.failure('Invalid edit range in $path');
    }
    planned.add((buffer, edits));
  }

  var editCount = 0;
  for (final (buffer, edits) in planned) {
    applyEdits(buffer, edits, editor.config);
    editCount += edits.length;
  }
  return WorkspaceEditResult.success(editCount, planned.length);
}
