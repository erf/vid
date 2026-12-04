import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../message.dart';
import '../selection.dart';
import 'lsp_protocol.dart';

/// Convert an LSP position (line, character) to a text offset in [file].
///
/// LSP `character` is a UTF-16 code unit offset within the line, and Dart
/// String offsets are also UTF-16 code units — so the character can be used
/// directly as an offset into the line text (no conversion needed).
/// As the spec says, a character past the end of its line is the end of the
/// line, and a line past the last one is the end of the document (servers
/// end whole-document edits at (lineCount, 0)). Negative values return -1.
int lspPositionToOffset(FileBuffer file, int line, int char) {
  if (line < 0 || char < 0) return -1;
  if (line >= file.lines.length) return file.text.length;
  final lineStart = file.lineOffset(line);
  final lineLength = file.lines[line].length;
  return lineStart + char.clamp(0, lineLength);
}

/// Convert LSP text edits to buffer [TextEdit]s.
///
/// Returns null if any edit has an invalid range (a negative position, or
/// a start after its end), so callers never apply a partial or corrupt set
/// of edits.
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
    final selections = buffer.selections;
    applyEdits(buffer, edits, editor.config);
    // Keep each cursor on the text it was on, e.g. when an import is added
    // above it.
    buffer.selections = [
      for (final s in selections)
        Selection(
          offsetAfterEdits(s.anchor, edits),
          offsetAfterEdits(s.cursor, edits),
        ),
    ];
    buffer.clampCursor();
    editCount += edits.length;
  }
  return WorkspaceEditResult.success(editCount, planned.length);
}

/// Jump to an LSP position, switching to [path] first when it is given and
/// differs from the current file. Records the jump (go returns here).
/// Returns false if the file could not be loaded.
bool jumpToPosition(Editor editor, String? path, int line, int character) {
  editor.pushJumpLocation();
  if (path != null && editor.file.absolutePath != path) {
    final result = editor.loadFile(path);
    if (result.hasError) {
      editor.showMessage(Message.error(result.error!));
      return false;
    }
  }
  final file = editor.file;
  final offset = lspPositionToOffset(
    file,
    line.clamp(0, file.totalLines - 1),
    character,
  );
  if (offset >= 0) file.cursor = offset;
  file.clampCursor();
  file.centerViewport(editor.terminal);
  editor.requestDraw();
  return true;
}

/// The LSP range (in old-text coordinates) replaced by an edit at
/// [start] that removed [oldText].
///
/// The buffer is already modified, but the text before [start] is
/// unchanged, so the start position comes from the current line index; the
/// end position is derived from [oldText].
LspRange replacedLspRange(FileBuffer file, int start, String oldText) {
  // A position right after a newline starts a new line, even when it is
  // the end of the (new) text, e.g. after deleting the last line.
  final text = file.text;
  final atLineStart = start == 0 || text[start - 1] == '\n';
  final startLine = atLineStart
      ? (start == 0 ? 0 : file.lineNumber(start - 1) + 1)
      : file.lineNumber(start);
  final startChar = atLineStart ? 0 : start - file.lines[startLine].start;

  final newlines = '\n'.allMatches(oldText).length;
  final endChar = newlines == 0
      ? startChar + oldText.length
      : oldText.length - oldText.lastIndexOf('\n') - 1;

  return LspRange(
    startLine: startLine,
    startChar: startChar,
    endLine: startLine + newlines,
    endChar: endChar,
  );
}
