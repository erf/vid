import 'package:termio/termio.dart';

import 'token.dart';

/// Available syntax highlighting themes.
enum ThemeType {
  mono,
  rosePineDawn,
  rosePine,
  ayuLight,
  ayuDark,
  unicornLight,
  unicornDark;

  /// Get the [Theme] instance for this type.
  Theme get theme => switch (this) {
    .mono => Theme._mono,
    .rosePineDawn => Theme._rosePineDawn,
    .rosePine => Theme._rosePine,
    .ayuLight => Theme._ayuLight,
    .ayuDark => Theme._ayuDark,
    .unicornLight => Theme._unicornLight,
    .unicornDark => Theme._unicornDark,
  };
}

/// A theme defines colors for each token type.
class Theme {
  final String name;
  final Map<TokenType, String> _colors;

  /// ANSI code for setting background color, or null to use terminal default.
  final String? background;

  /// ANSI code for setting foreground color, or null to use terminal default.
  final String? foreground;

  /// OSC 12 escape sequence to set terminal cursor color.
  final String? cursorColor;

  /// ANSI code for selection background color.
  final String? selectionBackground;

  /// ANSI code for gutter background color (where line numbers appear).
  final String? gutterBackground;

  /// ANSI code for gutter foreground color (line numbers).
  final String? gutterForeground;

  /// ANSI code for active line number color (current cursor line).
  final String? gutterActiveLine;

  /// ANSI code for muted text, e.g. directories in the file popup: between
  /// the background and [foreground], lighter than the gutter.
  final String? mutedForeground;

  /// ANSI code for diagnostic error signs in gutter.
  final String? diagnosticError;

  /// ANSI code for diagnostic warning signs in gutter.
  final String? diagnosticWarning;

  /// ANSI code for diagnostic hint/info signs in gutter.
  final String? diagnosticHint;

  /// ANSI code for secondary cursor background in visual mode multi-cursor.
  final String? secondaryCursorBackground;

  const Theme._(
    this.name,
    this._colors, {
    this.background,
    this.foreground,
    this.cursorColor,
    this.selectionBackground,
    this.gutterBackground,
    this.gutterForeground,
    this.gutterActiveLine,
    this.mutedForeground,
    this.diagnosticError,
    this.diagnosticWarning,
    this.diagnosticHint,
    this.secondaryCursorBackground,
  });

  /// A theme from a palette of semantic roles; each role colors a group of
  /// related token types (e.g. [type] colors classes, enums, interfaces).
  Theme.palette(
    String name, {
    required String keyword,
    required String comment,
    required String string,
    required String number,
    required String literal,
    required String type,
    required String namespace,
    required String variable,
    required String parameter,
    required String property,
    required String function,
    required String operator,
    String? background,
    String? foreground,
    String? cursorColor,
    String? selectionBackground,
    String? gutterBackground,
    String? gutterForeground,
    String? gutterActiveLine,
    String? mutedForeground,
    String? diagnosticError,
    String? diagnosticWarning,
    String? diagnosticHint,
    String? secondaryCursorBackground,
  }) : this._(
         name,
         {
           // Basic token types (regex-based)
           TokenType.keyword: keyword,
           TokenType.lineComment: comment,
           TokenType.blockComment: comment,
           TokenType.string: string,
           TokenType.number: number,
           TokenType.literal: literal,
           TokenType.type: type,
           TokenType.plain: reset,
           // LSP semantic token types
           TokenType.namespace: namespace,
           TokenType.class_: type,
           TokenType.enum_: type,
           TokenType.interface: type,
           TokenType.struct: type,
           TokenType.typeParameter: type,
           TokenType.parameter: parameter,
           TokenType.variable: variable,
           TokenType.property: property,
           TokenType.enumMember: literal,
           TokenType.event: function,
           TokenType.function: function,
           TokenType.method: function,
           TokenType.macro: keyword,
           TokenType.modifier: keyword,
           TokenType.regexp: string,
           TokenType.operator: operator,
           TokenType.decorator: property,
         },
         background: background,
         foreground: foreground,
         cursorColor: cursorColor,
         selectionBackground: selectionBackground,
         gutterBackground: gutterBackground,
         gutterForeground: gutterForeground,
         gutterActiveLine: gutterActiveLine,
         mutedForeground: mutedForeground,
         diagnosticError: diagnosticError,
         diagnosticWarning: diagnosticWarning,
         diagnosticHint: diagnosticHint,
         secondaryCursorBackground: secondaryCursorBackground,
       );

  /// ANSI reset code for clearing styles.
  static final String reset = Ansi.reset();

  /// Get the ANSI color code for a given [TokenType].
  String colorFor(TokenType type) => _colors[type] ?? reset;

  /// Code to reset back to theme's base colors.
  /// For themes with explicit colors, resets and reapplies bg/fg.
  /// For mono theme, just resets.
  void resetCode(StringBuffer buffer) {
    buffer.write(reset);
    if (background != null) buffer.write(background);
    if (foreground != null) buffer.write(foreground);
  }

  /// Rosé Pine Dawn (light) - https://rosepinetheme.com/palette/ingredients
  static final _rosePineDawn = Theme.palette(
    'rosepine-dawn',
    keyword: Ansi.fgRgb(40, 105, 131), // Pine #286983
    comment: Ansi.fgRgb(152, 147, 165), // Muted #9893a5
    string: Ansi.fgRgb(234, 157, 52), // Gold #ea9d34
    number: Ansi.fgRgb(215, 130, 126), // Rose #d7827e
    literal: Ansi.fgRgb(180, 99, 122), // Love #b4637a
    type: Ansi.fgRgb(86, 148, 159), // Foam #56949f
    namespace: Ansi.fgRgb(87, 82, 121), // Text #575279
    variable: Ansi.fgRgb(87, 82, 121), // Text #575279
    parameter: Ansi.fgRgb(144, 122, 169), // Iris #907aa9
    property: Ansi.fgRgb(144, 122, 169), // Iris #907aa9
    function: Ansi.fgRgb(215, 130, 126), // Rose #d7827e
    operator: Ansi.fgRgb(87, 82, 121), // Text #575279
    background: Ansi.bgRgb(250, 244, 237), // Base #faf4ed
    foreground: Ansi.fgRgb(87, 82, 121), // Text #575279
    cursorColor: Ansi.setCursorColor('#9893a5'), // Muted
    selectionBackground: Ansi.bgRgb(223, 218, 228), // Highlight Med #dfdae4
    gutterBackground: Ansi.bgRgb(242, 233, 222), // Surface #f2e9de
    gutterForeground: Ansi.fgRgb(152, 147, 165), // Muted #9893a5
    mutedForeground: Ansi.fgRgb(121, 117, 147), // Subtle #797593
    gutterActiveLine: Ansi.fgRgb(87, 82, 121), // Text #575279
    diagnosticError: Ansi.fgRgb(180, 99, 122), // Love #b4637a
    diagnosticWarning: Ansi.fgRgb(234, 157, 52), // Gold #ea9d34
    diagnosticHint: Ansi.fgRgb(86, 148, 159), // Foam #56949f
    secondaryCursorBackground: Ansi.bgRgb(
      144,
      122,
      169,
    ), // Iris #907aa9 (muted)
  );

  /// Rosé Pine (dark) - https://rosepinetheme.com/palette/ingredients
  static final _rosePine = Theme.palette(
    'rosepine',
    keyword: Ansi.fgRgb(49, 116, 143), // Pine #31748f
    comment: Ansi.fgRgb(110, 106, 134), // Muted #6e6a86
    string: Ansi.fgRgb(246, 193, 119), // Gold #f6c177
    number: Ansi.fgRgb(235, 188, 186), // Rose #ebbcba
    literal: Ansi.fgRgb(235, 111, 146), // Love #eb6f92
    type: Ansi.fgRgb(156, 207, 216), // Foam #9ccfd8
    namespace: Ansi.fgRgb(224, 222, 244), // Text #e0def4
    variable: Ansi.fgRgb(224, 222, 244), // Text #e0def4
    parameter: Ansi.fgRgb(196, 167, 231), // Iris #c4a7e7
    property: Ansi.fgRgb(196, 167, 231), // Iris #c4a7e7
    function: Ansi.fgRgb(235, 188, 186), // Rose #ebbcba
    operator: Ansi.fgRgb(224, 222, 244), // Text #e0def4
    background: Ansi.bgRgb(25, 23, 36), // Base #191724
    foreground: Ansi.fgRgb(224, 222, 244), // Text #e0def4
    cursorColor: Ansi.setCursorColor('#e0def4'), // Text
    selectionBackground: Ansi.bgRgb(57, 53, 82), // Highlight Med #393552
    gutterBackground: Ansi.bgRgb(30, 28, 45), // Surface #1e1c2d
    gutterForeground: Ansi.fgRgb(110, 106, 134), // Muted #6e6a86
    mutedForeground: Ansi.fgRgb(144, 140, 170), // Subtle #908caa
    gutterActiveLine: Ansi.fgRgb(224, 222, 244), // Text #e0def4
    diagnosticError: Ansi.fgRgb(235, 111, 146), // Love #eb6f92
    diagnosticWarning: Ansi.fgRgb(246, 193, 119), // Gold #f6c177
    diagnosticHint: Ansi.fgRgb(156, 207, 216), // Foam #9ccfd8
    secondaryCursorBackground: Ansi.bgRgb(110, 106, 134), // Muted #6e6a86
  );

  /// Ayu Dark
  static final _ayuDark = Theme.palette(
    'ayu-dark',
    keyword: Ansi.fgRgb(255, 143, 64), // #FF8F40
    comment: Ansi.fgRgb(153, 173, 191), // #99ADBF
    string: Ansi.fgRgb(170, 217, 76), // #AAD94C
    number: Ansi.fgRgb(210, 166, 255), // #D2A6FF
    literal: Ansi.fgRgb(210, 166, 255), // #D2A6FF
    type: Ansi.fgRgb(89, 194, 255), // #59C2FF
    namespace: Ansi.fgRgb(89, 194, 255), // #59C2FF
    variable: Ansi.fgRgb(191, 189, 182), // #BFBDB6
    parameter: Ansi.fgRgb(210, 166, 255), // #D2A6FF
    property: Ansi.fgRgb(240, 113, 120), // #F07178
    function: Ansi.fgRgb(255, 180, 84), // #FFB454
    operator: Ansi.fgRgb(242, 150, 104), // #F29668
    background: Ansi.bgRgb(16, 20, 28), // #10141C
    foreground: Ansi.fgRgb(191, 189, 182), // #BFBDB6
    cursorColor: Ansi.setCursorColor('#E6B450'),
    selectionBackground: Ansi.bgRgb(49, 57, 68), // #313944
    gutterBackground: Ansi.bgRgb(22, 27, 37), // Slightly lighter than base
    gutterForeground: Ansi.fgRgb(106, 115, 125), // #6A737D
    mutedForeground: Ansi.fgRgb(130, 130, 128), // #828280
    gutterActiveLine: Ansi.fgRgb(191, 189, 182), // #BFBDB6
    diagnosticError: Ansi.fgRgb(240, 113, 120), // #F07178
    diagnosticWarning: Ansi.fgRgb(255, 180, 84), // #FFB454
    diagnosticHint: Ansi.fgRgb(89, 194, 255), // #59C2FF
    secondaryCursorBackground: Ansi.bgRgb(70, 80, 95), // Muted blue-gray
  );

  /// Ayu Light
  static final _ayuLight = Theme.palette(
    'ayu-light',
    keyword: Ansi.fgRgb(255, 126, 51), // #FF7E33
    comment: Ansi.fgRgb(120, 123, 128), // #787B80
    string: Ansi.fgRgb(134, 179, 0), // #86B300
    number: Ansi.fgRgb(163, 122, 204), // #A37ACC
    literal: Ansi.fgRgb(163, 122, 204), // #A37ACC
    type: Ansi.fgRgb(57, 158, 230), // #399EE6
    namespace: Ansi.fgRgb(57, 158, 230), // #399EE6
    variable: Ansi.fgRgb(92, 97, 102), // #5C6166
    parameter: Ansi.fgRgb(163, 122, 204), // #A37ACC
    property: Ansi.fgRgb(240, 113, 113), // #F07171
    function: Ansi.fgRgb(242, 163, 0), // #F2A300
    operator: Ansi.fgRgb(237, 147, 102), // #ED9366
    background: Ansi.bgRgb(252, 252, 252), // #FCFCFC
    foreground: Ansi.fgRgb(92, 97, 102), // #5C6166
    cursorColor: Ansi.setCursorColor('#F29718'),
    selectionBackground: Ansi.bgRgb(229, 237, 246), // #E5EDF6
    gutterBackground: Ansi.bgRgb(242, 242, 242), // Slightly darker than base
    gutterForeground: Ansi.fgRgb(150, 155, 160), // #969BA0
    mutedForeground: Ansi.fgRgb(148, 151, 154), // #94979A
    gutterActiveLine: Ansi.fgRgb(92, 97, 102), // #5C6166
    diagnosticError: Ansi.fgRgb(240, 113, 113), // #F07171
    diagnosticWarning: Ansi.fgRgb(242, 163, 0), // #F2A300
    diagnosticHint: Ansi.fgRgb(57, 158, 230), // #399EE6
    secondaryCursorBackground: Ansi.bgRgb(180, 190, 205), // Muted blue-gray
  );

  /// Unicorn Dark - soft pastel theme
  static final _unicornDark = Theme.palette(
    'unicorn-dark',
    keyword: Ansi.fgRgb(198, 146, 233), // Soft purple #C692E9
    comment: Ansi.fgRgb(122, 129, 150), // Muted gray #7A8196
    string: Ansi.fgRgb(152, 219, 169), // Mint green #98DBA9
    number: Ansi.fgRgb(255, 183, 178), // Soft coral #FFB7B2
    literal: Ansi.fgRgb(255, 183, 178), // Soft coral #FFB7B2
    type: Ansi.fgRgb(137, 207, 240), // Soft blue #89CFF0
    namespace: Ansi.fgRgb(137, 207, 240), // Soft blue #89CFF0
    variable: Ansi.fgRgb(224, 224, 235), // Light gray #E0E0EB
    parameter: Ansi.fgRgb(255, 209, 220), // Soft pink #FFD1DC
    property: Ansi.fgRgb(255, 209, 220), // Soft pink #FFD1DC
    function: Ansi.fgRgb(255, 218, 185), // Peach #FFDAB9
    operator: Ansi.fgRgb(179, 179, 204), // Lavender gray #B3B3CC
    background: Ansi.bgRgb(40, 42, 54), // Dark purple-gray #282A36
    foreground: Ansi.fgRgb(224, 224, 235), // Light gray #E0E0EB
    cursorColor: Ansi.setCursorColor('#C692E9'), // Soft purple
    selectionBackground: Ansi.bgRgb(68, 71, 90), // Selection #44475A
    gutterBackground: Ansi.bgRgb(48, 50, 64), // Slightly lighter than base
    gutterForeground: Ansi.fgRgb(122, 129, 150), // Muted #7A8196
    mutedForeground: Ansi.fgRgb(160, 160, 172), // #A0A0AC
    gutterActiveLine: Ansi.fgRgb(224, 224, 235), // Light gray #E0E0EB
    diagnosticError: Ansi.fgRgb(255, 121, 121), // Soft red #FF7979
    diagnosticWarning: Ansi.fgRgb(255, 218, 185), // Peach #FFDAB9
    diagnosticHint: Ansi.fgRgb(137, 207, 240), // Soft blue #89CFF0
    secondaryCursorBackground: Ansi.bgRgb(90, 93, 110), // Muted purple-gray
  );

  /// Unicorn Light - soft pastel theme
  static final _unicornLight = Theme.palette(
    'unicorn-light',
    keyword: Ansi.fgRgb(155, 89, 182), // Purple #9B59B6
    comment: Ansi.fgRgb(149, 165, 166), // Gray #95A5A6
    string: Ansi.fgRgb(39, 174, 96), // Green #27AE60
    number: Ansi.fgRgb(231, 76, 60), // Soft red #E74C3C
    literal: Ansi.fgRgb(231, 76, 60), // Soft red #E74C3C
    type: Ansi.fgRgb(52, 152, 219), // Blue #3498DB
    namespace: Ansi.fgRgb(52, 152, 219), // Blue #3498DB
    variable: Ansi.fgRgb(68, 68, 85), // Dark gray #444455
    parameter: Ansi.fgRgb(199, 125, 159), // Dusty pink #C77D9F
    property: Ansi.fgRgb(199, 125, 159), // Dusty pink #C77D9F
    function: Ansi.fgRgb(230, 126, 34), // Orange #E67E22
    operator: Ansi.fgRgb(127, 140, 141), // Gray #7F8C8D
    background: Ansi.bgRgb(253, 245, 250), // Soft pink-white #FDF5FA
    foreground: Ansi.fgRgb(68, 68, 85), // Dark gray #444455
    cursorColor: Ansi.setCursorColor('#9B59B6'), // Purple
    selectionBackground: Ansi.bgRgb(243, 226, 238), // Light pink #F3E2EE
    gutterBackground: Ansi.bgRgb(243, 235, 240), // Slightly darker than base
    gutterForeground: Ansi.fgRgb(149, 165, 166), // Gray #95A5A6
    mutedForeground: Ansi.fgRgb(133, 130, 143), // #85828F
    gutterActiveLine: Ansi.fgRgb(68, 68, 85), // Dark gray #444455
    diagnosticError: Ansi.fgRgb(231, 76, 60), // Soft red #E74C3C
    diagnosticWarning: Ansi.fgRgb(230, 126, 34), // Orange #E67E22
    diagnosticHint: Ansi.fgRgb(52, 152, 219), // Blue #3498DB
    secondaryCursorBackground: Ansi.bgRgb(200, 180, 210), // Muted lavender
  );

  /// Monochrome theme using text attributes (uses terminal default colors)
  static final _mono = Theme._(
    'mono',
    {
      // Basic token types
      TokenType.keyword: Ansi.bold(),
      TokenType.lineComment: Ansi.dim(),
      TokenType.blockComment: Ansi.dim(),
      TokenType.string: Ansi.italic(),
      TokenType.number: '',
      TokenType.literal: Ansi.bold(),
      TokenType.type: Ansi.underline(),
      TokenType.plain: reset,
      // LSP semantic token types
      TokenType.namespace: '',
      TokenType.class_: Ansi.underline(),
      TokenType.enum_: Ansi.underline(),
      TokenType.interface: Ansi.underline(),
      TokenType.struct: Ansi.underline(),
      TokenType.typeParameter: Ansi.underline(),
      TokenType.parameter: Ansi.italic(),
      TokenType.variable: '',
      TokenType.property: Ansi.italic(),
      TokenType.enumMember: Ansi.bold(),
      TokenType.event: '',
      TokenType.function: Ansi.bold(),
      TokenType.method: Ansi.bold(),
      TokenType.macro: Ansi.bold(),
      TokenType.modifier: Ansi.bold(),
      TokenType.regexp: Ansi.italic(),
      TokenType.operator: '',
      TokenType.decorator: '${Ansi.dim()}${Ansi.italic()}',
    },
    selectionBackground: Ansi.inverse(true), // Use inverse video for mono
    secondaryCursorBackground: Ansi.bg(
      Color.brightBlack,
    ), // Subtle cursor marker
    // Mono theme uses default terminal colors for gutter
    // gutterForeground uses dim text for non-active lines
  );
}
