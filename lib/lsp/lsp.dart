import 'dart:async';

import '../editor.dart';
import '../file_buffer/file_buffer.dart';
import '../message.dart';
import 'lsp_caches.dart';
import 'lsp_client.dart';
import 'lsp_position.dart';
import 'lsp_protocol.dart';
import 'lsp_server_config.dart';

/// The LSP server for a file plus the cursor position, as needed by
/// requests like definition, hover, references and rename.
typedef LspTarget = ({
  Lsp lsp,
  LspProtocol protocol,
  String uri,
  int line,
  int character,
});

/// Resolve the [LspTarget] for [file]'s cursor, or show why LSP can't be
/// used (no LSP, unsaved file, no server for the file type, server not
/// connected) and return null.
LspTarget? lspTarget(Editor editor, FileBuffer file) {
  final lsp = editor.lsp;
  if (lsp == null) {
    editor.showMessage(Message.error('LSP not available'));
    return null;
  }
  final path = file.absolutePath;
  if (path == null) {
    editor.showMessage(Message.error('File not saved'));
    return null;
  }
  final protocol = lsp.getProtocolForPath(path);
  if (protocol == null) {
    editor.showMessage(
      Message.error(
        lsp.getClientForPath(path) == null
            ? 'No LSP server for this file type'
            : 'LSP server not connected',
      ),
    );
    return null;
  }
  final line = file.lineNumber(file.cursor);
  return (
    lsp: lsp,
    protocol: protocol,
    uri: fileUri(path),
    line: line,
    character: file.cursor - file.lines[line].start,
  );
}

/// Manages multiple LSP clients for different languages.
class Lsp {
  final Editor editor;

  /// Map of server key to LSP client (e.g., 'dart' -> LspClient).
  final Map<String, LspClient> _clients = {};

  /// Map of server key to LSP protocol wrapper.
  final Map<String, LspProtocol> _protocols = {};

  /// Map of server key to notification subscription.
  final Map<String, StreamSubscription<LspNotification>> _notificationSubs = {};

  /// Tracks open documents (uri -> serverKey) and per-uri sync versions.
  final _documents = LspDocumentTracker();

  /// Diagnostics cache, per file URI.
  final _diagnosticsCache = LspDiagnosticsCache();

  /// Code-action availability cache (lines + pending timers), per file URI.
  final _codeActionsCache = LspCodeActionsCache();

  /// Semantic-token cache (current + previous + debounce timers), per file URI.
  final _semanticTokensCache = LspSemanticTokensCache();

  Lsp(this.editor);

  /// Server key for the server handling [path]'s extension, if any.
  String? _serverKeyForPath(String path) {
    final config = LspServerRegistry.getForExtension(path.split('.').last);
    return config == null ? null : _serverKeyForConfig(config);
  }

  /// Get client for a specific file path.
  LspClient? getClientForPath(String path) => _clients[_serverKeyForPath(path)];

  /// Get protocol for a specific file path, if its server is connected:
  /// requests must wait for initialization, and get no answer after the
  /// server has exited.
  LspProtocol? getProtocolForPath(String path) {
    final key = _serverKeyForPath(path);
    return _clients[key]?.isConnected ?? false ? _protocols[key] : null;
  }

  bool get isConnected => _clients.values.any((c) => c.isConnected);

  /// The version last sent to the server for [uri] (null if not open).
  /// It changes on every edit, so a request whose answer depends on the
  /// text can check it to drop answers for an older text.
  int? documentVersion(String uri) => _documents.version(uri);

  /// Whether semantic tokens are available for a given file.
  bool supportsSemanticTokensFor(String? path) {
    if (path == null) return false;
    final client = getClientForPath(path);
    if (client == null || !client.isConnected) return false;
    if (!client.supportsSemanticTokens) return false;
    return !(client.serverConfig?.disableSemanticTokens ?? false);
  }

  /// Get cached semantic tokens for a file.
  List<SemanticToken> getSemanticTokens(String? uri) =>
      _semanticTokensCache.getCurrent(uri);

  /// Debounce delay for semantic token requests.
  static const _semanticTokenDebounce = Duration(milliseconds: 150);

  /// Request semantic tokens for the entire document.
  void requestSemanticTokens(String uri, {bool immediate = false}) {
    final path = Uri.parse(uri).toFilePath();
    if (!supportsSemanticTokensFor(path)) return;
    if (!_documents.isOpen(uri)) return;

    if (immediate || _semanticTokenDebounce == Duration.zero) {
      _semanticTokensCache.cancelTimer(uri);
      _fetchSemanticTokens(uri);
    } else {
      _semanticTokensCache.setTimer(
        uri,
        Timer(_semanticTokenDebounce, () => _fetchSemanticTokens(uri)),
      );
    }
  }

  Future<void> _fetchSemanticTokens(String uri) async {
    try {
      final path = Uri.parse(uri).toFilePath();
      final protocol = getProtocolForPath(path);
      if (protocol == null) return;

      final requestVersion = _documents.version(uri);
      final tokens = await protocol.semanticTokensFull(uri);
      if (tokens == null) return;

      // The document changed while the request was in flight, so these
      // tokens are for an older version and would be misplaced. Don't
      // display them; a newer request is already scheduled.
      if (_documents.version(uri) != requestVersion) return;

      _semanticTokensCache.set(uri, tokens);
      if (_isCurrentFile(uri)) editor.requestDraw();
    } catch (_) {
      // Ignore errors - semantic tokens are optional enhancement
    }
  }

  /// Clear cached semantic tokens for a file (e.g., on close).
  void clearSemanticTokens(String uri) => _semanticTokensCache.clear(uri);

  /// Get diagnostics for a file.
  List<LspDiagnostic> getDiagnostics(String? uri) => _diagnosticsCache.get(uri);

  /// Get lines that have code actions available.
  Set<int> getLinesWithCodeActions(String? uri) =>
      _codeActionsCache.getLines(uri);

  void onInit() {
    _startLspServers();
  }

  void onQuit() {
    _stopAllLspServers(immediate: true);
  }

  void onFileOpen(FileBuffer file) {
    if (file.absolutePath == null) return;

    final uri = fileUri(file.absolutePath!);
    if (_documents.isOpen(uri)) return;

    final ext = file.absolutePath!.split('.').last;
    final config = LspServerRegistry.getForExtension(ext);
    if (config == null) return;

    final serverKey = _serverKeyForConfig(config);

    // Start server if not already running. Buffers opened while it starts
    // can't be opened yet, so open them all once it is ready.
    if (!_clients.containsKey(serverKey)) {
      _startLspServer(config).then((success) {
        if (success) _openBuffersWithServer(serverKey);
      });
      return;
    }

    _openDocumentWithServer(file, uri, serverKey);
  }

  /// Open every buffer handled by [serverKey] that isn't open yet.
  void _openBuffersWithServer(String serverKey) {
    for (final buffer in editor.buffers) {
      final path = buffer.absolutePath;
      if (path != null && _serverKeyForPath(path) == serverKey) {
        _openDocumentWithServer(buffer, fileUri(path), serverKey);
      }
    }
  }

  /// Open a document with a specific LSP server.
  void _openDocumentWithServer(FileBuffer file, String uri, String serverKey) {
    if (file.absolutePath == null) return;

    final client = _clients[serverKey];
    final protocol = _protocols[serverKey];
    if (client == null || !client.isConnected || protocol == null) return;

    // Check if already open (might have been opened while waiting for server)
    if (_documents.isOpen(uri)) return;

    final languageId = LspServerRegistry.languageIdFromPath(file.absolutePath!);
    _documents.open(uri, serverKey);
    protocol.didOpen(uri, languageId, 1, file.text);

    // Request semantic tokens immediately for the whole file
    requestSemanticTokens(uri, immediate: true);

    // Diagnostics published before the document was opened weren't checked.
    final diags = _diagnosticsCache.get(uri);
    if (diags.isNotEmpty) _checkCodeActionsForDiagnostics(uri, diags);
  }

  void onBufferClose(FileBuffer file) {
    if (file.absolutePath == null) return;

    final uri = fileUri(file.absolutePath!);
    final serverKey = _documents.serverFor(uri);
    if (serverKey == null) return;

    final protocol = _protocols[serverKey];
    protocol?.didClose(uri);

    _documents.close(uri);
    _diagnosticsCache.remove(uri);
    _codeActionsCache.cancelTimer(uri);
    _codeActionsCache.removeLines(uri);
    clearSemanticTokens(uri);
  }

  void onFileSave(FileBuffer file) {
    final path = file.absolutePath;
    if (path == null) return;
    final uri = fileUri(path);
    final serverKey = _documents.serverFor(uri);
    if (serverKey == null) return;
    final client = _clients[serverKey];
    if (client == null || !client.supportsSave) return;
    _protocols[serverKey]?.didSave(
      uri,
      text: client.saveIncludesText ? file.text : null,
    );
  }

  void onTextChange(
    FileBuffer file,
    int start,
    int end,
    String newText,
    String oldText,
  ) {
    if (file.absolutePath == null) return;

    final uri = fileUri(file.absolutePath!);

    // Open the document if needed. didOpen sends the text with this change
    // in it, so the change itself must not be sent too.
    if (!_documents.isOpen(uri)) {
      onFileOpen(file);
      return;
    }

    final serverKey = _documents.serverFor(uri);
    if (serverKey == null) return;

    final client = _clients[serverKey];
    final protocol = _protocols[serverKey];
    if (client == null || protocol == null) return;

    // Increment version
    final version = _documents.incrementVersion(uri);

    // Use incremental sync if server supports it, otherwise full sync
    if (client.supportsIncrementalSync) {
      // Calculate positions for the replaced range (in old text coordinates)
      final range = replacedLspRange(file, start, oldText);
      protocol.didChangeIncremental(uri, version, range, newText);
    } else {
      protocol.didChangeFull(uri, version, file.text);
    }

    // Only invalidate tokens on affected lines, keep the rest
    _semanticTokensCache.invalidateForEdit(uri, file, start, oldText, newText);

    // Re-fetch semantic tokens (debounced)
    requestSemanticTokens(uri);
  }

  /// Go to definition at the target position.
  Future<void> goToDefinition(LspTarget t) async {
    try {
      final locations = await t.protocol.definition(t.uri, t.line, t.character);
      if (locations.isEmpty) {
        editor.showMessage(Message.info('Definition not found'));
        return;
      }
      final loc = locations.first;
      jumpToPosition(editor, loc.filePath, loc.line, loc.character);
    } catch (e) {
      editor.showMessage(Message.error('LSP error: $e'));
    }
  }

  /// Show hover information at the target position.
  Future<void> hover(LspTarget t) async {
    try {
      final hoverText = await t.protocol.hover(t.uri, t.line, t.character);
      // Extract meaningful content from markdown hover response
      final display = hoverText == null ? '' : _extractHoverContent(hoverText);
      if (display.isEmpty) {
        editor.showMessage(Message.info('No hover info'));
        return;
      }
      editor.showMessage(Message.info(display), timed: false);
    } catch (e) {
      editor.showMessage(Message.error('LSP error: $e'));
    }
  }

  /// Find all references to the symbol at the target position.
  Future<List<LspLocation>> findReferences(LspTarget t) async {
    try {
      final locations = await t.protocol.references(t.uri, t.line, t.character);
      if (locations.isEmpty) {
        editor.showMessage(Message.info('No references found'));
      }
      return locations;
    } catch (e) {
      editor.showMessage(Message.error('LSP error: $e'));
      return [];
    }
  }

  /// Get all document symbols in the target file.
  Future<List<LspDocumentSymbol>> getDocumentSymbols(LspTarget t) async {
    try {
      final symbols = await t.protocol.documentSymbol(t.uri);
      if (symbols.isEmpty) {
        editor.showMessage(Message.info('No symbols found'));
      }
      return symbols;
    } catch (e) {
      editor.showMessage(Message.error('LSP error: $e'));
      return [];
    }
  }

  /// Extract meaningful content from markdown hover text.
  String _extractHoverContent(String text) {
    final lines = text.split('\n');
    final result = <String>[];

    var inCodeBlock = false;
    for (final line in lines) {
      // Skip markdown code fence markers
      if (line.startsWith('```')) {
        inCodeBlock = !inCodeBlock;
        continue;
      }
      // Skip empty lines
      if (line.trim().isEmpty) continue;
      // Skip horizontal rules
      if (line.trim() == '---') continue;

      result.add(line);
    }

    // Join with newlines to preserve structure, limit to 5 lines
    if (result.length > 5) {
      return '${result.take(5).join('\n')}...';
    }
    return result.join('\n');
  }

  /// Restart all LSP servers.
  Future<void> restart(Editor editor) async {
    editor.showMessage(Message.info('Restarting LSP servers...'));

    await _stopAllLspServers();
    _documents.clear();
    _diagnosticsCache.clear();
    _codeActionsCache.cancelAllTimers();
    _semanticTokensCache.clearAll();

    // Starts servers and re-opens all buffers.
    await _startLspServers();

    final count = _clients.length;
    if (count > 0) {
      final names = _clients.values
          .where((c) => c.isConnected)
          .map((c) => c.serverConfig?.name.split(' ').first ?? '?')
          .join(', ');
      editor.showMessage(Message.info('LSP restarted ($names)'));
    } else {
      editor.showMessage(Message.info('No LSP servers started'));
    }
    editor.requestDraw();
  }

  void showStatus(Editor editor) {
    final connectedServers = _clients.values
        .where((c) => c.isConnected)
        .map((c) => c.serverConfig?.name.split(' ').first ?? '?')
        .toList();

    if (connectedServers.isNotEmpty) {
      final openCount = _documents.openCount();
      editor.showMessage(
        Message.info(
          'LSP: ${connectedServers.join(", ")} ($openCount open docs)',
        ),
      );
    } else {
      editor.showMessage(Message.info('LSP: not connected'));
    }
  }

  /// Start LSP servers for all relevant languages detected in the project.
  Future<void> _startLspServers() async {
    if (!LspServerRegistry.enabled) return;

    final rootPath = editor.workingDirectory;

    // Detect all servers that might be relevant for this project
    final servers = LspServerRegistry.detectAllForProject(rootPath);

    final startedServers = <String>[];
    for (final config in servers) {
      final success = await _startLspServer(config, showMessage: false);
      if (success) {
        startedServers.add(config.name.split(' ').first);
      }
    }

    // Show consolidated message and open buffers
    if (startedServers.isNotEmpty) {
      final names = startedServers.join(', ');
      editor.showMessage(Message.info('LSP connected ($names)'));

      // Open all currently loaded buffers with their respective servers
      for (final buffer in editor.buffers) {
        onFileOpen(buffer);
      }

      editor.requestDraw();
    }
  }

  /// Start a specific LSP server.
  /// If [showMessage] is true, shows a connection message on success.
  Future<bool> _startLspServer(
    LspServerConfig config, {
    bool showMessage = true,
  }) async {
    if (!LspServerRegistry.enabled) return false;

    final rootPath = editor.workingDirectory;

    final serverKey = _serverKeyForConfig(config);

    // Don't start if already running
    if (_clients.containsKey(serverKey)) {
      return _clients[serverKey]!.isConnected;
    }

    final client = LspClient()..requestHandler = _handleServerRequest;
    final protocol = LspProtocol(client);

    _clients[serverKey] = client;
    _protocols[serverKey] = protocol;

    _notificationSubs[serverKey] = client.notifications.listen(
      (notification) => _handleNotification(serverKey, notification),
    );

    final success = await client.start(rootPath, config: config);
    if (success && showMessage) {
      final serverName = config.name;
      editor.showMessage(Message.info('LSP connected ($serverName)'));
    }
    if (!success) {
      // Clean up failed client
      _notificationSubs[serverKey]?.cancel();
      _notificationSubs.remove(serverKey);
      _clients.remove(serverKey);
      _protocols.remove(serverKey);
    }
    return success;
  }

  /// Handle server→client requests (currently `workspace/applyEdit`, used
  /// by servers that apply code action / command results themselves).
  Object? _handleServerRequest(String method, Map<String, dynamic>? params) {
    if (method != 'workspace/applyEdit') return null;
    final edit = params?['edit'];
    if (edit is! Map<String, dynamic>) return {'applied': false};
    final result = applyWorkspaceEdit(editor, WorkspaceEdit.fromJson(edit));
    if (!result.success) {
      editor.showMessage(Message.error(result.error!));
    }
    editor.requestDraw();
    return {'applied': result.success, 'failureReason': ?result.error};
  }

  /// Get a unique key for a server config.
  String _serverKeyForConfig(LspServerConfig config) {
    return config.executable;
  }

  /// Stop all servers. With [immediate], kill them synchronously (used on
  /// quit, where the process exits right after); otherwise shut them down
  /// gracefully and wait.
  Future<void> _stopAllLspServers({bool immediate = false}) async {
    for (final sub in _notificationSubs.values) {
      sub.cancel();
    }
    _notificationSubs.clear();

    final clients = _clients.values.toList();
    _clients.clear();
    _protocols.clear();

    if (immediate) {
      for (final client in clients) {
        client.terminate();
      }
    } else {
      await Future.wait(clients.map((c) => c.dispose()));
    }
  }

  void _handleNotification(String serverKey, LspNotification notification) {
    switch (notification.method) {
      case 'textDocument/publishDiagnostics':
        _handleDiagnostics(notification.params);
        break;
      case 'window/showMessage':
        _handleShowMessage(notification.params);
        break;
      case 'window/logMessage':
        break;
      case 'error':
        editor.showMessage(
          Message.error(notification.params['message'] ?? 'LSP error'),
        );
        break;
      case 'disconnected':
        final client = _clients[serverKey];
        final name = client?.serverConfig?.name ?? serverKey;
        editor.showMessage(Message.error('LSP disconnected ($name)'));
        break;
    }
  }

  void _handleDiagnostics(Map<String, dynamic> params) {
    final uri = params['uri'] as String?;
    if (uri == null) return;

    final diags = parseDiagnostics(params);
    _diagnosticsCache.set(uri, diags);

    // Check for code actions on diagnostic lines (debounced). Only for open
    // documents: servers like the Dart analyzer publish for every file.
    if (_documents.isOpen(uri)) _checkCodeActionsForDiagnostics(uri, diags);

    // Redraw to update diagnostic count and gutter signs (only shown for the
    // current file; servers like the Dart analyzer publish for many files).
    if (_isCurrentFile(uri)) editor.requestDraw();
  }

  /// Whether [uri] refers to the file in the active buffer.
  bool _isCurrentFile(String uri) {
    final path = editor.file.absolutePath;
    if (path == null) return false;
    if (uri == fileUri(path)) return true;
    try {
      return Uri.parse(uri).toFilePath() == path;
    } catch (_) {
      return false;
    }
  }

  /// Check for code actions on lines with diagnostics.
  void _checkCodeActionsForDiagnostics(String uri, List<LspDiagnostic> diags) {
    if (diags.isEmpty) {
      _codeActionsCache.cancelTimer(uri);
      _codeActionsCache.removeLines(uri);
      return;
    }

    // Debounce to avoid spamming requests
    _codeActionsCache.setTimer(
      uri,
      Timer(Duration(milliseconds: 200), () async {
        final protocol = _getProtocolForUri(uri);
        if (protocol == null) return;

        final linesWithActions = <int>{};

        // Group diagnostics by line to minimize requests
        final diagsByLine = <int, List<LspDiagnostic>>{};
        for (final diag in diags) {
          diagsByLine.putIfAbsent(diag.startLine, () => []).add(diag);
        }

        // Check each line with diagnostics
        for (final entry in diagsByLine.entries) {
          final line = entry.key;
          final lineDiags = entry.value;
          final firstDiag = lineDiags.first;

          try {
            final actions = await protocol.codeAction(
              uri,
              firstDiag.range,
              diagnostics: lineDiags,
            );

            if (actions != null && actions.isNotEmpty) {
              linesWithActions.add(line);
            }
          } catch (_) {
            // Ignore errors - code actions are optional
          }
        }

        // Newer diagnostics arrived while checking: their check sets the
        // lines, even if this one finishes last.
        if (!identical(_diagnosticsCache.get(uri), diags)) return;

        _codeActionsCache.setLines(uri, linesWithActions);
        if (_isCurrentFile(uri)) editor.requestDraw();
      }),
    );
  }

  /// Get protocol for a URI.
  LspProtocol? _getProtocolForUri(String uri) {
    final path = Uri.parse(uri).toFilePath();
    return getProtocolForPath(path);
  }

  void _handleShowMessage(Map<String, dynamic> params) {
    final type = params['type'] as int?;
    final message = params['message'] as String?;
    if (message == null) return;

    if (type == 1) {
      editor.showMessage(Message.error(message));
    } else {
      editor.showMessage(Message.info(message));
    }
    editor.requestDraw();
  }
}
