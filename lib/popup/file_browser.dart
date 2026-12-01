import 'dart:io';

import '../editor.dart';
import '../message.dart';
import 'popup.dart';

/// File picker popup that lists all files recursively.
class FileBrowser {
  /// Show file picker popup starting at the given path.
  static void show(Editor editor, [String? path]) {
    final rootPath = _resolvePath(path);

    // The scan belongs to this popup instance: it stops as soon as the popup
    // is closed or replaced. Popup copies keep the same callbacks, so the
    // cancel closure identifies the instance.
    void onCancel() => editor.closePopup();
    bool isActive() => editor.popup?.onCancel == onCancel;

    // Show popup immediately with "Scanning..." message
    editor.showPopup(
      PopupState.create(
        title: 'Files (scanning...)',
        items: <PopupItem<String>>[],
        onSelect: (item) => _onSelect(editor, item),
        onCancel: onCancel,
        customFilter: (items, filter) => _fuzzyFilter(items, filter),
      ),
    );

    _scanFilesAsync(editor, rootPath, isActive);
  }

  /// Scan files asynchronously and update popup progressively.
  static Future<void> _scanFilesAsync(
    Editor editor,
    String rootPath,
    bool Function() isActive,
  ) async {
    final items = <PopupItem<String>>[];
    final rootLen = rootPath.length + 1;
    var lastUpdateCount = 0;
    final config = editor.config;
    final maxFiles = config.fileBrowserMaxFiles;
    final maxDepth = config.fileBrowserMaxDepth;

    bool done() => !isActive() || items.length >= maxFiles;

    Future<void> scanDir(Directory dir, int depth) async {
      if (done() || depth > maxDepth) return;

      final List<FileSystemEntity> entries;
      try {
        entries = await dir.list().toList()
          ..sort(_compareEntries);
      } catch (_) {
        return; // Skip directories we can't read
      }

      for (final entry in entries) {
        if (done()) return;

        final name = entry.path.split(Platform.pathSeparator).last;

        // Skip hidden files/directories unless configured to show them
        if (!config.fileBrowserShowHidden && name.startsWith('.')) continue;

        if (entry is Directory) {
          if (config.fileBrowserExcludeDirs.contains(name)) continue;
          await scanDir(entry, depth + 1);
        } else if (entry is File) {
          final relativePath = entry.path.length > rootLen
              ? entry.path.substring(rootLen)
              : name;
          items.add(PopupItem(label: relativePath, value: entry.path));

          // Update popup periodically for progressive loading
          if (items.length - lastUpdateCount >= _updateEvery) {
            lastUpdateCount = items.length;
            _updatePopup(editor, items, complete: false);
          }
        }
      }
    }

    await scanDir(Directory(rootPath), 0);
    if (isActive()) _updatePopup(editor, items, complete: true);
  }

  /// Number of new files between progressive popup updates.
  static const _updateEvery = 100;

  /// Update the popup with current items.
  static void _updatePopup(
    Editor editor,
    List<PopupItem<String>> items, {
    required bool complete,
  }) {
    final current = editor.popup;
    if (current is! PopupState<String>) return;

    editor.popup = current.copyWith(
      title: complete ? 'Files' : 'Files (scanning...)',
      allItems: List.of(items),
      items: current.filterText.isEmpty
          ? List.of(items)
          : _fuzzyFilter(List.of(items), current.filterText),
    );
    editor.requestDraw();
  }

  /// Resolve path to an absolute directory path.
  static String _resolvePath(String? path) {
    if (path == null || path.isEmpty || path == '.') {
      return Directory.current.path;
    }
    final resolved = Directory(path);
    if (resolved.existsSync()) {
      var absPath = resolved.absolute.path;
      // Remove trailing slash to ensure consistent path handling
      if (absPath.endsWith('/') && absPath.length > 1) {
        absPath = absPath.substring(0, absPath.length - 1);
      }
      return absPath;
    }
    return Directory.current.path;
  }

  /// Compare directory entries for sorting (directories first, then alphabetically).
  static int _compareEntries(FileSystemEntity a, FileSystemEntity b) {
    final aIsDir = a is Directory;
    final bIsDir = b is Directory;
    if (aIsDir && !bIsDir) return -1;
    if (!aIsDir && bIsDir) return 1;
    final aName = a.path.split(Platform.pathSeparator).last.toLowerCase();
    final bName = b.path.split(Platform.pathSeparator).last.toLowerCase();
    return aName.compareTo(bName);
  }

  /// Handle item selection.
  static void _onSelect(Editor editor, PopupItem<String> item) {
    editor.closePopup();
    final result = editor.loadFile(item.value);
    if (result.hasError) {
      editor.showMessage(Message.error(result.error!));
    }
  }

  /// Fuzzy filter for file paths.
  static List<PopupItem<String>> _fuzzyFilter(
    List<PopupItem<String>> items,
    String filter,
  ) {
    if (filter.isEmpty) return items;
    final lowerFilter = filter.toLowerCase();
    final results = <(PopupItem<String>, int)>[];
    for (final item in items) {
      final score = _fuzzyScore(item.label.toLowerCase(), lowerFilter);
      if (score > 0) results.add((item, score));
    }
    results.sort((a, b) => b.$2.compareTo(a.$2));
    return results.map((r) => r.$1).toList();
  }

  /// Calculate fuzzy match score.
  static int _fuzzyScore(String text, String pattern) {
    if (pattern.isEmpty) return 1;
    if (text.isEmpty) return 0;
    // Exact substring match gets high score
    if (text.contains(pattern)) {
      if (text.startsWith(pattern)) return 100 + pattern.length;
      // Bonus for matching filename part
      final lastSlash = text.lastIndexOf('/');
      if (lastSlash >= 0 && text.substring(lastSlash + 1).contains(pattern)) {
        return 80 + pattern.length;
      }
      return 50 + pattern.length;
    }
    // Check if all pattern chars exist in order
    var patternIndex = 0;
    var score = 0;
    var prevMatched = false;
    for (var i = 0; i < text.length && patternIndex < pattern.length; i++) {
      if (text[i] == pattern[patternIndex]) {
        patternIndex++;
        score += prevMatched ? 2 : 1;
        prevMatched = true;
      } else {
        prevMatched = false;
      }
    }
    return patternIndex == pattern.length ? score : 0;
  }
}
