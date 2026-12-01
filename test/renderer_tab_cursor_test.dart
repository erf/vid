import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/config.dart';
import 'package:vid/editor.dart';
import 'package:vid/highlighting/theme.dart';
import 'package:vid/selection.dart';

void main() {
  test('primary cursor on tab is highlighted full width with multi-cursor', () {
    final e = Editor(
      terminal: TestTerminal(width: 20, height: 10),
      redraw: false,
      config: const Config(
        tabWidth: 4,
        syntaxHighlighting: false,
        showLineNumbers: false,
        showDiagnosticSigns: false,
        syntaxTheme: .rosePine,
        themeExplicitlySet: true,
      ),
    );
    final f = e.file;
    f.text = '\ta\n\tb\n';
    f.selections = [Selection.collapsed(0), Selection.collapsed(3)];

    e.draw();
    final out = (e.terminal as TestTerminal).takeOutput();
    final bg = ThemeType.rosePine.theme.selectionBackground!;

    // Both the primary (line 1) and secondary (line 2) tab are highlighted.
    expect('$bg    '.allMatches(out).length, 2);
  });
}
