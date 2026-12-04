import 'package:characters/characters.dart';
import 'package:termio/termio.dart';

import 'highlighting/highlighter.dart';
import 'message.dart';
import 'string_ext.dart';

/// Renders transient messages (info/error) just above the status bar.
class MessageRenderer {
  final TerminalBase terminal;
  final Highlighter highlighter;

  MessageRenderer({required this.terminal, required this.highlighter});

  /// Maximum number of message lines to display.
  static const maxLines = 5;

  /// Draw [message] above the status bar.
  void draw(StringBuffer buffer, Message message) {
    final text = message.text;
    final contentWidth = terminal.width - 2; // Leave space for padding

    // Split text into lines, respecting embedded newlines and wrapping long
    // lines by rendered width (wide chars take two columns)
    final lines = <String>[];
    for (final paragraph in text.split('\n')) {
      if (lines.length >= maxLines) break;
      var remaining = paragraph;
      while (remaining.isNotEmpty && lines.length < maxLines) {
        var line = remaining.visibleLine(0, contentWidth);
        // A wide char wider than the line: take it anyway, to make progress
        if (line.isEmpty) line = remaining.characters.first;
        // Prefer to break at a space in the second half of the line
        if (line.length < remaining.length && remaining[line.length] != ' ') {
          final space = line.lastIndexOf(' ');
          if (space > line.length ~/ 2) line = line.substring(0, space);
        }
        lines.add(line);
        remaining = remaining.substring(line.length).trimLeft();
      }
    }

    final msgRow = terminal.height - lines.length;

    switch (message.type) {
      case MessageType.info:
        buffer.write(Ansi.fg(Color.green));
      case MessageType.error:
        buffer.write(Ansi.fg(Color.red));
    }
    buffer.write(Ansi.inverse(true));

    for (var i = 0; i < lines.length; i++) {
      buffer.write(Ansi.cursor(x: 1, y: msgRow + i));
      buffer.write(' ${lines[i]} ');
    }

    buffer.write(Ansi.inverse(false));
    highlighter.theme.resetCode(buffer);
  }
}
