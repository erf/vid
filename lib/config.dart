import 'highlighting/theme.dart';

import 'package:yaml/yaml.dart';

/// Text wrapping mode for the editor.
enum WrapMode {
  /// No wrapping - lines extend beyond the viewport.
  none,

  /// Wrap at any character boundary.
  char,

  /// Wrap at word boundaries (spaces and break characters).
  word,
}

/// Configuration settings for the vid editor.
///
/// All settings have sensible defaults. Configuration can be loaded from
/// a YAML file using [Config.fromMap], with missing values falling back
/// to defaults.
class Config {
  /// Duration in milliseconds to display status messages.
  final int messageTime;

  /// Number of spaces to render for tab characters.
  final int tabWidth;

  /// Maximum number of undo operations to keep in history.
  final int maxNumUndo;

  /// Number of lines to keep visible above/below the cursor when scrolling.
  final int scrollMargin;

  /// Number of lines to advance per mouse wheel tick (editor and popup).
  final int scrollLines;

  /// Number of empty lines allowed past the end of file when scrolling.
  final int scrollPadding;

  /// Symbols displayed at line wrap points for each [WrapMode].
  /// Index corresponds to [WrapMode.index]: none, char, word.
  final List<String> wrapSymbols;

  /// Symbol to display at the end of each line to represent the newline character.
  /// Default is a space ' ' for subtle visibility. Can be set to '¬', '↩', '␤', etc.
  final String newlineSymbol;

  /// Current text wrapping mode.
  final WrapMode wrapMode;

  /// Characters that can break a line in word-wrap mode.
  final String breakat;

  /// Whether auto-indentation is enabled.
  /// When true, pressing Enter copies indentation from the current line.
  final bool autoIndent;

  /// Whether syntax highlighting is enabled.
  final bool syntaxHighlighting;

  /// Whether LSP semantic highlighting is enabled.
  /// When true, uses richer token info from the language server.
  /// When false, falls back to tokenizer-based syntax highlighting.
  final bool semanticHighlighting;

  /// The current syntax highlighting theme.
  final ThemeType syntaxTheme;

  /// Whether the theme was explicitly set by the user in the config file.
  /// When false, the theme is auto-detected based on terminal light/dark mode.
  final bool themeExplicitlySet;

  /// The theme to use when system is in light mode (used for auto-detection).
  final ThemeType preferredLightTheme;

  /// The theme to use when system is in dark mode (used for auto-detection).
  final ThemeType preferredDarkTheme;

  /// Maximum number of files to collect in the file browser.
  final int fileBrowserMaxFiles;

  /// Maximum directory depth to scan in the file browser.
  final int fileBrowserMaxDepth;

  /// Maximum width for popup windows (null for auto-sizing based on terminal).
  final int? popupMaxWidth;

  /// Whether to show hidden files (starting with '.') in the file browser.
  final bool fileBrowserShowHidden;

  /// Whether to preserve column position when moving vertically (j/k).
  /// When true (vim-like), cursor "remembers" its column through short lines.
  /// When false, column is recalculated from cursor position each time.
  final bool preserveColumnOnVerticalMove;

  /// Directories to exclude from file browser scanning.
  /// If not set in config, uses built-in defaults.
  final Set<String> fileBrowserExcludeDirs;

  /// Whether to show line numbers in the gutter.
  final bool showLineNumbers;

  /// Whether to show diagnostic signs (errors/warnings) in the gutter.
  final bool showDiagnosticSigns;

  /// Whether to automatically format files on save via LSP.
  final bool formatOnSave;

  /// Languages to format on save. Empty set means format all languages.
  /// Uses language IDs like 'dart', 'typescript', 'python', etc.
  final Set<String> formatOnSaveLanguages;

  /// Default directories to exclude from file browser scanning.
  static const defaultExcludeDirs = <String>{
    '.git',
    'node_modules',
    '.dart_tool',
    'build',
    'target',
    'vendor',
    '.pub-cache',
    '__pycache__',
    '.venv',
    'venv',
    '.gradle',
    '.idea',
    '.vs',
    'dist',
    'out',
    '.next',
    '.nuxt',
    'coverage',
    '.cache',
    'tmp',
    'temp',
  };

  /// Returns the wrap symbol for the current [wrapMode].
  String get wrapSymbol => wrapSymbols[wrapMode.index];

  const Config({
    this.messageTime = 3000,
    this.tabWidth = 4,
    this.maxNumUndo = 100,
    this.scrollMargin = 10,
    this.scrollLines = 3,
    this.scrollPadding = 3,
    this.wrapSymbols = const ['', 'c', 'w'],
    this.newlineSymbol = ' ',
    this.wrapMode = .none,
    this.breakat = ' !@*-+;:,./?',
    this.autoIndent = true,
    this.syntaxHighlighting = true,
    this.semanticHighlighting = true,
    this.syntaxTheme = .mono,
    this.themeExplicitlySet = false,
    this.preferredLightTheme = .rosePineDawn,
    this.preferredDarkTheme = .rosePine,
    this.fileBrowserMaxFiles = 5000,
    this.fileBrowserMaxDepth = 4,
    this.fileBrowserShowHidden = false,
    this.fileBrowserExcludeDirs = defaultExcludeDirs,
    this.popupMaxWidth,
    this.preserveColumnOnVerticalMove = true,
    this.showLineNumbers = false,
    this.showDiagnosticSigns = true,
    this.formatOnSave = false,
    this.formatOnSaveLanguages = const {},
  });

  /// Creates a [Config] from a map (typically parsed from YAML).
  /// Missing or invalid values fall back to defaults.
  factory Config.fromMap(Map<String, dynamic> map) {
    const defaults = Config();
    return defaults.copyWith(
      messageTime: _parseInt(map['messageTime']),
      tabWidth: _parseInt(map['tabWidth']),
      maxNumUndo: _parseInt(map['maxNumUndo']),
      scrollMargin: _parseInt(map['scrollMargin']),
      scrollLines: _parseInt(map['scrollLines']),
      scrollPadding: _parseInt(map['scrollPadding']),
      newlineSymbol: map['newlineSymbol'] as String?,
      wrapMode: _parseEnum(map['wrapMode'], WrapMode.values),
      breakat: map['breakat'] as String?,
      autoIndent: _parseBool(map['autoIndent']),
      syntaxHighlighting: _parseBool(map['syntaxHighlighting']),
      semanticHighlighting: _parseBool(map['semanticHighlighting']),
      syntaxTheme: _parseEnum(map['syntaxTheme'], ThemeType.values),
      themeExplicitlySet:
          _parseEnum(map['syntaxTheme'], ThemeType.values) != null,
      preferredLightTheme: _parseEnum(
        map['preferredLightTheme'],
        ThemeType.values,
      ),
      preferredDarkTheme: _parseEnum(
        map['preferredDarkTheme'],
        ThemeType.values,
      ),
      fileBrowserMaxFiles: _parseInt(map['fileBrowserMaxFiles']),
      fileBrowserMaxDepth: _parseInt(map['fileBrowserMaxDepth']),
      fileBrowserShowHidden: _parseBool(map['fileBrowserShowHidden']),
      fileBrowserExcludeDirs: _parseStringSet(map['fileBrowserExcludeDirs']),
      popupMaxWidth: _parseInt(map['popupMaxWidth']),
      preserveColumnOnVerticalMove: _parseBool(
        map['preserveColumnOnVerticalMove'],
      ),
      showLineNumbers: _parseBool(map['showLineNumbers']),
      showDiagnosticSigns: _parseBool(map['showDiagnosticSigns']),
      formatOnSave: _parseBool(map['formatOnSave']),
      formatOnSaveLanguages: _parseStringSet(map['formatOnSaveLanguages']),
    );
  }

  static int? _parseInt(dynamic value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    return null;
  }

  static bool? _parseBool(dynamic value) {
    if (value is bool) return value;
    if (value is String) {
      if (value.toLowerCase() == 'true') return true;
      if (value.toLowerCase() == 'false') return false;
    }
    return null;
  }

  /// Parse an enum by name, ignoring case and separators, so both
  /// `rosePineDawn` and the display form `rosepine-dawn` are accepted.
  static T? _parseEnum<T extends Enum>(dynamic value, List<T> values) {
    if (value is! String) return null;
    String normalize(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final key = normalize(value);
    for (final v in values) {
      if (normalize(v.name) == key) return v;
    }
    return null;
  }

  /// Parses a YAML value into a `Set<String>`, or null if not present.
  /// Accepts YAML lists only. Returns null for invalid/missing input.
  static Set<String>? _parseStringSet(dynamic value) {
    if (value is YamlList) {
      return value.map((e) => e.toString()).toSet();
    }
    if (value is List) {
      return value.map((e) => e.toString()).toSet();
    }
    return null;
  }

  Config copyWith({
    int? messageTime,
    int? tabWidth,
    int? maxNumUndo,
    int? scrollMargin,
    int? scrollLines,
    int? scrollPadding,
    List<String>? wrapSymbols,
    String? newlineSymbol,
    WrapMode? wrapMode,
    String? breakat,
    bool? autoIndent,
    bool? syntaxHighlighting,
    bool? semanticHighlighting,
    ThemeType? syntaxTheme,
    bool? themeExplicitlySet,
    ThemeType? preferredLightTheme,
    ThemeType? preferredDarkTheme,
    int? fileBrowserMaxFiles,
    int? fileBrowserMaxDepth,
    bool? fileBrowserShowHidden,
    Set<String>? fileBrowserExcludeDirs,
    int? popupMaxWidth,
    bool? preserveColumnOnVerticalMove,
    bool? showLineNumbers,
    bool? showDiagnosticSigns,
    bool? formatOnSave,
    Set<String>? formatOnSaveLanguages,
  }) {
    return Config(
      messageTime: messageTime ?? this.messageTime,
      tabWidth: tabWidth ?? this.tabWidth,
      maxNumUndo: maxNumUndo ?? this.maxNumUndo,
      scrollMargin: scrollMargin ?? this.scrollMargin,
      scrollLines: scrollLines ?? this.scrollLines,
      scrollPadding: scrollPadding ?? this.scrollPadding,
      wrapSymbols: wrapSymbols ?? this.wrapSymbols,
      newlineSymbol: newlineSymbol ?? this.newlineSymbol,
      wrapMode: wrapMode ?? this.wrapMode,
      breakat: breakat ?? this.breakat,
      autoIndent: autoIndent ?? this.autoIndent,
      syntaxHighlighting: syntaxHighlighting ?? this.syntaxHighlighting,
      semanticHighlighting: semanticHighlighting ?? this.semanticHighlighting,
      syntaxTheme: syntaxTheme ?? this.syntaxTheme,
      themeExplicitlySet: themeExplicitlySet ?? this.themeExplicitlySet,
      preferredLightTheme: preferredLightTheme ?? this.preferredLightTheme,
      preferredDarkTheme: preferredDarkTheme ?? this.preferredDarkTheme,
      fileBrowserMaxFiles: fileBrowserMaxFiles ?? this.fileBrowserMaxFiles,
      fileBrowserMaxDepth: fileBrowserMaxDepth ?? this.fileBrowserMaxDepth,
      fileBrowserShowHidden:
          fileBrowserShowHidden ?? this.fileBrowserShowHidden,
      fileBrowserExcludeDirs:
          fileBrowserExcludeDirs ?? this.fileBrowserExcludeDirs,
      popupMaxWidth: popupMaxWidth ?? this.popupMaxWidth,
      preserveColumnOnVerticalMove:
          preserveColumnOnVerticalMove ?? this.preserveColumnOnVerticalMove,
      showLineNumbers: showLineNumbers ?? this.showLineNumbers,
      showDiagnosticSigns: showDiagnosticSigns ?? this.showDiagnosticSigns,
      formatOnSave: formatOnSave ?? this.formatOnSave,
      formatOnSaveLanguages:
          formatOnSaveLanguages ?? this.formatOnSaveLanguages,
    );
  }
}
