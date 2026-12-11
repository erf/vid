import 'package:test/test.dart';
import 'package:vid/config.dart';
import 'package:vid/highlighting/theme.dart';

void main() {
  group('Config.fromMap', () {
    group('_parseStringSet', () {
      test('parses YAML list', () {
        final config = Config.fromMap({
          'fileBrowserExcludeDirs': ['.git', 'node_modules', 'build'],
        });
        expect(config.fileBrowserExcludeDirs, {
          '.git',
          'node_modules',
          'build',
        });
      });

      test('parses empty YAML list', () {
        final config = Config.fromMap({'formatOnSaveLanguages': []});
        expect(config.formatOnSaveLanguages, <String>{});
      });

      test('uses default when field not provided', () {
        final config = Config.fromMap({});
        expect(config.fileBrowserExcludeDirs, Config.defaultExcludeDirs);
        expect(config.formatOnSaveLanguages, <String>{});
      });

      test('uses default when field is null', () {
        final config = Config.fromMap({'fileBrowserExcludeDirs': null});
        expect(config.fileBrowserExcludeDirs, Config.defaultExcludeDirs);
      });

      test('uses default when field is invalid type', () {
        final config = Config.fromMap({'fileBrowserExcludeDirs': 'not a list'});
        expect(config.fileBrowserExcludeDirs, Config.defaultExcludeDirs);
      });

      test('handles mixed list types', () {
        final config = Config.fromMap({
          'formatOnSaveLanguages': ['dart', 123, true, 'python'],
        });
        expect(config.formatOnSaveLanguages, {'dart', '123', 'true', 'python'});
      });
    });
  });

  group('theme names', () {
    test('accepts enum and display names', () {
      expect(
        Config.fromMap({'syntaxTheme': 'rosePineDawn'}).syntaxTheme,
        ThemeType.rosePineDawn,
      );
      expect(
        Config.fromMap({'syntaxTheme': 'rosepine-dawn'}).syntaxTheme,
        ThemeType.rosePineDawn,
      );
    });
    test('invalid theme is not treated as explicitly set', () {
      final config = Config.fromMap({'syntaxTheme': 'nope'});
      expect(config.themeExplicitlySet, false);
    });
  });

  test('a value of the wrong type is ignored, not the whole config', () {
    final config = Config.fromMap({'breakat': 5, 'tabWidth': 8});
    expect(config.breakat, const Config().breakat);
    expect(config.tabWidth, 8);
    expect(
      Config.fromMap({'newlineSymbol': true}).newlineSymbol,
      const Config().newlineSymbol,
    );
  });
}
