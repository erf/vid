import 'package:termio/termio.dart';
import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/popup/popup.dart';

PopupState<String> popupWithItems([List<String>? labels]) {
  final items = (labels ?? ['apple', 'banana', 'cherry'])
      .map((l) => PopupItem(label: l, value: l))
      .toList();
  return PopupState<String>.create(title: 'test', items: items);
}

void main() {
  group('filter editing with ASCII', () {
    test('addFilterText appends at cursor', () {
      var p = popupWithItems();
      p = p.addFilterText('a');
      p = p.addFilterText('b');
      expect(p.filterText, 'ab');
      expect(p.filterCursor, 2);
    });

    test('addFilterText inserts at cursor position', () {
      var p = popupWithItems();
      p = p.addFilterText('a');
      p = p.addFilterText('c');
      p = p.moveFilterCursorLeft();
      p = p.addFilterText('b');
      expect(p.filterText, 'abc');
      expect(p.filterCursor, 2);
    });

    test('removeFilterChar deletes char before cursor', () {
      var p = popupWithItems();
      p = p.addFilterText('a');
      p = p.addFilterText('b');
      p = p.removeFilterChar();
      expect(p.filterText, 'a');
      expect(p.filterCursor, 1);
    });

    test('removeFilterChar at start is a no-op', () {
      var p = popupWithItems();
      p = p.addFilterText('a');
      p = p.moveFilterCursorToStart();
      p = p.removeFilterChar();
      expect(p.filterText, 'a');
      expect(p.filterCursor, 0);
    });

    test('cursor movement clamps at boundaries', () {
      var p = popupWithItems();
      p = p.addFilterText('a');
      p = p.moveFilterCursorLeft();
      p = p.moveFilterCursorLeft(); // already at 0
      expect(p.filterCursor, 0);
      p = p.moveFilterCursorRight();
      p = p.moveFilterCursorRight(); // already at end
      expect(p.filterCursor, 1);
    });
  });

  group('filter editing with multi-unit graphemes', () {
    // 'é' as a single code point (U+00E9) is 1 UTF-16 code unit.
    // Emoji '😀' is 2 UTF-16 code units. Combining sequences span multiple units.

    test('removeFilterChar removes whole emoji, not half a surrogate pair', () {
      var p = popupWithItems();
      p = p.addFilterText('😀');
      expect(p.filterText, '😀');
      expect(p.filterCursor, '😀'.length);

      p = p.removeFilterChar();
      expect(p.filterText, '');
      expect(p.filterCursor, 0);
    });

    test('cursor movement treats emoji as one unit', () {
      var p = popupWithItems();
      p = p.addFilterText('a');
      p = p.addFilterText('😀');
      p = p.addFilterText('b');

      // cursor at end; move left over 'b', then over whole emoji
      p = p.moveFilterCursorLeft();
      expect(p.filterCursor, 'a😀'.length);
      p = p.moveFilterCursorLeft();
      expect(p.filterCursor, 'a'.length);
      p = p.moveFilterCursorRight();
      expect(p.filterCursor, 'a😀'.length);
    });

    test('insert at cursor keeps emoji intact', () {
      var p = popupWithItems();
      p = p.addFilterText('😀');
      p = p.moveFilterCursorLeft(); // cursor before emoji
      expect(p.filterCursor, 0);
      p = p.addFilterText('x');
      expect(p.filterText, 'x😀');
      expect(p.filterCursor, 1);
    });

    test('removeFilterChar removes whole combining sequence', () {
      // 'e' + combining acute accent (U+0301) = single grapheme 'é'
      const accented = 'é'; // e + ́
      var p = popupWithItems();
      p = p.addFilterText(accented);
      expect(p.filterText, accented);

      p = p.removeFilterChar();
      expect(p.filterText, '');
      expect(p.filterCursor, 0);
    });

    test('removeFilterChar in middle leaves surrounding text intact', () {
      var p = popupWithItems();
      p = p.addFilterText('a');
      p = p.addFilterText('😀');
      p = p.addFilterText('b');
      p = p.moveFilterCursorLeft(); // before 'b', after emoji
      p = p.removeFilterChar(); // removes emoji
      expect(p.filterText, 'ab');
      expect(p.filterCursor, 1);
    });
  });

  group('filter deletion', () {
    test('removeFilterCharForward deletes char after cursor', () {
      var p = popupWithItems();
      p = p.addFilterText('abc');
      p = p.moveFilterCursorToStart();
      p = p.removeFilterCharForward();
      expect(p.filterText, 'bc');
      expect(p.filterCursor, 0);
    });

    test('removeFilterCharForward removes whole emoji', () {
      var p = popupWithItems();
      p = p.addFilterText('😀a');
      p = p.moveFilterCursorToStart();
      p = p.removeFilterCharForward();
      expect(p.filterText, 'a');
    });

    test('removeFilterCharForward at end is a no-op', () {
      var p = popupWithItems();
      p = p.addFilterText('a');
      p = p.removeFilterCharForward();
      expect(p.filterText, 'a');
    });

    test('removeFilterWord deletes word and trailing spaces', () {
      var p = popupWithItems();
      p = p.addFilterText('foo bar  ');
      p = p.removeFilterWord();
      expect(p.filterText, 'foo ');
      expect(p.filterCursor, 4);
    });

    test('removeFilterWord stops at path separator', () {
      var p = popupWithItems();
      p = p.addFilterText('lib/popup');
      p = p.removeFilterWord();
      expect(p.filterText, 'lib/');
      p = p.removeFilterWord();
      expect(p.filterText, 'lib');
    });

    test('removeFilterWord keeps text after cursor', () {
      var p = popupWithItems();
      p = p.addFilterText('ab cd');
      p = p.moveFilterCursorLeft();
      p = p.moveFilterCursorLeft();
      p = p.moveFilterCursorLeft();
      p = p.removeFilterWord();
      expect(p.filterText, ' cd');
      expect(p.filterCursor, 0);
    });

    test('removeFilterWord keeps combining marks with their letter', () {
      var p = popupWithItems();
      p = p.addFilterText('a e\u0301');
      p = p.removeFilterWord();
      expect(p.filterText, 'a ');
    });
  });

  group('popup keys', () {
    Editor helpPopup() {
      final e = Editor(
        terminal: TestTerminal(width: 80, height: 24),
        redraw: false,
      );
      e.file.text = 'hello\n';
      e.input(':h\n');
      return e;
    }

    test('control keys and escape sequences are not added to filter', () {
      final e = helpPopup();
      for (final key in [
        Keys.ctrlK,
        Keys.ctrlT,
        Keys.insert,
        Keys.f1,
        Keys.f5,
        Keys.altArrowUp,
      ]) {
        e.input(key);
      }
      expect(e.popup!.filterText, '');
    });

    test('Tab and Shift+Tab move selection', () {
      final e = helpPopup();
      e.input(Keys.tab);
      expect(e.popup!.filterText, '');
      expect(e.popup!.selectedIndex, 1);
      e.input(Keys.shiftTab);
      expect(e.popup!.selectedIndex, 0);
    });

    test('Ctrl+C cancels popup', () {
      final e = helpPopup();
      e.input(Keys.ctrlC);
      expect(e.popup, isNull);
    });

    test('Ctrl+W, Delete and Ctrl+H edit filter', () {
      final e = helpPopup();
      e.input('open help');
      e.input(Keys.ctrlW);
      expect(e.popup!.filterText, 'open ');
      e.input(Keys.ctrlH);
      expect(e.popup!.filterText, 'open');
      e.input(Keys.home);
      e.input(Keys.delete);
      expect(e.popup!.filterText, 'pen');
    });

    test('PageDown and PageUp move selection by half a page', () {
      final e = helpPopup();
      e.input(Keys.pageDown);
      final index = e.popup!.selectedIndex;
      expect(index, greaterThan(0));
      expect(e.popup!.filterText, '');
      e.input(Keys.pageUp);
      expect(e.popup!.selectedIndex, 0);
    });
  });
}
