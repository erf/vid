import 'dart:io';

/// vid's directories under the XDG Base Directory specification.
///
/// Each is null when neither the XDG variable nor `HOME` is set, so callers
/// skip reading or writing rather than falling back to the working directory.
class XdgPaths {
  static const appName = 'vid';

  /// `$XDG_CONFIG_HOME/vid`, or `~/.config/vid`.
  static String? get configDir => _appDir('XDG_CONFIG_HOME', '.config');

  /// `$XDG_STATE_HOME/vid`, or `~/.local/state/vid`.
  static String? get stateDir => _appDir('XDG_STATE_HOME', '.local/state');

  static String? _appDir(String xdgVar, String homeRelative) {
    final env = Platform.environment;
    final xdg = env[xdgVar];
    if (xdg != null && xdg.isNotEmpty) return '$xdg/$appName';
    final home = env['HOME'];
    if (home != null && home.isNotEmpty) return '$home/$homeRelative/$appName';
    return null;
  }

  /// Config file paths to search, in priority order:
  ///
  /// 1. `./[localFileName]` (local project config, hidden dotfile)
  /// 2. `[configDir]/[globalFileName]`
  static List<String> configFilePaths(
    String globalFileName,
    String localFileName,
  ) => [
    '${Directory.current.path}/$localFileName',
    if (configDir case final dir?) '$dir/$globalFileName',
  ];
}
