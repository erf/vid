import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/config.dart';
import 'package:vid/editor.dart';
import 'package:vid/highlighting/theme.dart';

void main() {
  String draw(Editor e) {
    e.draw();
    return (e.terminal as TestTerminal).takeOutput();
  }

  test('switching to a theme without a cursor color resets it', () {
    final e = Editor(
      terminal: TestTerminal(width: 20, height: 5),
      redraw: false,
      config: const Config(syntaxTheme: .rosePine, themeExplicitlySet: true),
    );
    e.file.text = 'abc\n';
    expect(draw(e), contains(ThemeType.rosePine.theme.cursorColor));

    e.setTheme(.mono);
    expect(draw(e), contains(Ansi.resetCursorColor()));
    expect(draw(e), isNot(contains(Ansi.resetCursorColor())));
  });
}
