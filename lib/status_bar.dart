import 'dart:math';

import 'package:termio/termio.dart';

import 'config.dart';
import 'file_buffer/file_buffer.dart';
import 'highlighting/highlighter.dart';
import 'string_ext.dart';

/// Renders the bottom status bar and the command/search input line.
class StatusBar {
  final TerminalBase terminal;
  final Highlighter highlighter;

  StatusBar({required this.terminal, required this.highlighter});

  /// Draw the command/search input line at the bottom of the screen.
  void drawLineEdit(StringBuffer buffer, FileBuffer file) {
    final lineEdit = file.input.lineEdit;
    final prompt = switch (file.mode) {
      .search => '/',
      .searchBackward => '?',
      _ => ':',
    };
    final beforeCursor = lineEdit.substring(0, file.input.lineEditCursor);
    final cursorCol = prompt.length + beforeCursor.renderLength();

    // Scroll the line so the cursor stays on screen. Leave the last column
    // empty: filling it on the bottom row can make the terminal scroll.
    final width = terminal.width - 1;
    final scroll = max(0, cursorCol - width + 1);
    buffer.write(Ansi.cursor(x: 1, y: terminal.height));
    buffer.write('$prompt$lineEdit'.visibleLine(scroll, width));
    buffer.write(Ansi.cursorStyle(.steadyBar));
    buffer.write(Ansi.cursor(x: cursorCol - scroll + 1, y: terminal.height));
  }

  /// Draw the status bar at the bottom of the screen.
  void draw(
    StringBuffer buffer,
    FileBuffer file,
    Config config,
    int cursorLine,
    int bufferIndex,
    int bufferCount,
    int diagnosticCount,
    String? lspName,
  ) {
    buffer.write(Ansi.inverse(true));
    buffer.write(Ansi.cursor(x: 1, y: terminal.height));

    int cursorCol = file.columnInLine(file.cursor);
    String mode = file.mode.label;
    // Show selection count when multiple selections exist
    if (file.selections.length > 1) {
      mode = '$mode[${file.selections.length}]';
    }
    String path = file.relativePath ?? '[No Name]';
    var modified = file.modified ? '*' : '';
    var pathWithMod = '$path$modified';
    String wrap = config.wrapSymbol;

    // Build left side with special formatting for buffer indicator and diagnostics
    final leftParts = <String>[mode, pathWithMod];
    if (wrap.isNotEmpty) leftParts.add(wrap);
    String left = leftParts.join(' ');

    // Calculate extra parts that need special formatting
    // After Ansi.reset(), we must restore theme colors before continuing
    final theme = highlighter.theme;
    final themeRestore = '${theme.background ?? ''}${theme.foreground ?? ''}';

    var bufferPart = '';
    if (bufferCount > 1) {
      bufferPart =
          ' ${Ansi.dim()}${bufferIndex + 1}/$bufferCount${Ansi.reset()}$themeRestore${Ansi.inverse(true)}';
    }
    var diagPart = '';
    if (diagnosticCount > 0) {
      diagPart =
          ' ${Ansi.fg(Color.red)}!$diagnosticCount${Ansi.reset()}$themeRestore${Ansi.inverse(true)}';
    }

    // Calculate visible lengths (without ANSI codes)
    int bufferVisibleLen = bufferCount > 1
        ? ' ${bufferIndex + 1}/$bufferCount'.length
        : 0;
    int diagVisibleLen = diagnosticCount > 0 ? ' !$diagnosticCount'.length : 0;

    // Keys of a partly typed command, like vim's showcmd, then the LSP
    // server for this file, then the cursor position
    final pending = file.input.pendingKeys;
    final showPending = pending.isNotEmpty && !pending.isControlKey;
    final right = [
      if (showPending) pending,
      ?lspName,
      '${cursorLine + 1}, ${cursorCol + 1}',
    ].map((part) => ' $part ').join();
    // Keep the status line one column short of the terminal width: filling
    // the last column triggers auto-wrap in most terminals, which would
    // push the content rows up and hide the top row. If the left side is
    // too long, drop the directory part, then truncate the file name.
    final budget =
        terminal.width -
        bufferVisibleLen -
        diagVisibleLen -
        right.renderLength() -
        3;
    if (left.renderLength() > budget) {
      final fileName = path.split('/').last;
      left = ([
        mode,
        '$fileName$modified',
        if (wrap.isNotEmpty) wrap,
      ]).join(' ');
    }
    if (left.renderLength() > budget) {
      left = left.visibleLine(0, budget.clamp(0, 1 << 30));
    }
    int padLeft =
        terminal.width -
        left.renderLength() -
        bufferVisibleLen -
        diagVisibleLen -
        3;
    String padding = right.padLeft(padLeft);

    buffer.write(' $left$bufferPart$diagPart $padding');
    buffer.write(Ansi.inverse(false));
  }
}
