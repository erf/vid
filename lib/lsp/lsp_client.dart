import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'lsp_server_config.dart';

/// JSON-RPC client for LSP communication over stdin/stdout.
/// Handles Content-Length framing and request/response correlation.
class LspClient {
  Process? _process;
  final _pendingRequests = <int, Completer<Map<String, dynamic>>>{};
  final _notificationController = StreamController<LspNotification>.broadcast();
  var _nextId = 1;

  /// Raw bytes received but not yet parsed. Content-Length counts UTF-8
  /// bytes, so framing must happen before decoding.
  var _pending = Uint8List(0);
  int? _contentLength;
  var _initialized = false;
  LspServerConfig? _serverConfig;

  /// Semantic token type legend from server capabilities.
  List<String> _semanticTokenTypes = [];

  /// Whether the server supports `textDocument/semanticTokens/full/delta`.
  var _supportsSemanticTokensDelta = false;

  /// Whether the server supports incremental text sync.
  var _supportsIncrementalSync = false;

  /// Whether the server wants `textDocument/didSave` notifications.
  var _supportsSave = false;

  /// Whether `textDocument/didSave` should include the document text.
  var _saveIncludesText = false;

  /// Whether the server supports `textDocument/prepareRename`.
  var _supportsPrepareRename = false;

  /// Handles server→client requests not handled by the client itself (e.g.
  /// `workspace/applyEdit`). Returns the response `result`.
  Object? Function(String method, Map<String, dynamic>? params)? requestHandler;

  /// Stream of notifications from the server (diagnostics, log messages, etc.)
  Stream<LspNotification> get notifications => _notificationController.stream;

  /// Whether the LSP client is connected and initialized.
  bool get isConnected => _process != null && _initialized;

  /// The server configuration being used.
  LspServerConfig? get serverConfig => _serverConfig;

  /// Whether the server supports semantic tokens.
  bool get supportsSemanticTokens => _semanticTokenTypes.isNotEmpty;

  /// Semantic token type legend for decoding responses.
  List<String> get semanticTokenTypes => _semanticTokenTypes;

  /// Whether the server supports semantic token delta requests.
  bool get supportsSemanticTokensDelta => _supportsSemanticTokensDelta;

  /// Whether the server supports incremental text document sync.
  bool get supportsIncrementalSync => _supportsIncrementalSync;

  /// Whether the server wants `textDocument/didSave` notifications.
  bool get supportsSave => _supportsSave;

  /// Whether `textDocument/didSave` should include the document text.
  bool get saveIncludesText => _saveIncludesText;

  /// Whether the server supports `textDocument/prepareRename`.
  bool get supportsPrepareRename => _supportsPrepareRename;

  /// Start the LSP server process for [config] and initialize the
  /// connection.
  Future<bool> start(String rootPath, {required LspServerConfig config}) async {
    _serverConfig = config;

    try {
      _process = await Process.start(
        _serverConfig!.executable,
        _serverConfig!.args,
        workingDirectory: rootPath,
        // Run the server in a separate process group so SIGINT (Ctrl-C)
        // intended for the editor doesn't also get delivered to the LSP server.
        mode: ProcessStartMode.detachedWithStdio,
      );

      _process!.stdout.listen(addBytes, onError: _onError, onDone: _onDone);

      // Writing to a server that has exited fails with a broken pipe, which
      // would crash the editor unhandled. The exit itself is handled by
      // _onDone when stdout closes.
      _process!.stdin.done.catchError((_) {});

      _process!.stderr.transform(utf8.decoder).listen((data) {
        // LSP servers may log to stderr - ignore or log
      });

      // Send initialize request
      final result = await initialize(rootPath);
      if (result != null) {
        _initialized = true;
        // Extract server capabilities
        _extractSemanticTokenLegend(result);
        _extractTextDocumentSync(result);
        // renameProvider is boolean | RenameOptions ({prepareProvider?}).
        final renameProvider =
            result['result']?['capabilities']?['renameProvider'];
        _supportsPrepareRename =
            renameProvider is Map && renameProvider['prepareProvider'] == true;
        // Send initialized notification
        sendNotification('initialized', {});
        return true;
      }
      _killProcess();
      return false;
    } catch (e) {
      _killProcess();
      _notify(LspNotification('error', {'message': 'Failed to start LSP: $e'}));
      return false;
    }
  }

  /// Extract the semantic token type legend from the initialize response.
  void _extractSemanticTokenLegend(Map<String, dynamic> result) {
    try {
      final capabilities = result['result']?['capabilities'];
      if (capabilities == null) return;

      final semanticProvider = capabilities['semanticTokensProvider'];
      if (semanticProvider == null) return;

      final full = semanticProvider['full'];
      _supportsSemanticTokensDelta = full is Map && full['delta'] == true;

      final legend = semanticProvider['legend'];
      if (legend == null) return;

      final types = legend['tokenTypes'];
      if (types is List) {
        _semanticTokenTypes = types.cast<String>();
      }
    } catch (_) {
      // Ignore parsing errors
    }
  }

  /// Extract textDocumentSync capability from initialize response.
  void _extractTextDocumentSync(Map<String, dynamic> result) {
    try {
      final capabilities = result['result']?['capabilities'];
      if (capabilities == null) return;

      final textDocumentSync = capabilities['textDocumentSync'];
      if (textDocumentSync == null) return;

      // textDocumentSync can be a number (TextDocumentSyncKind) or an object
      // TextDocumentSyncKind: 0 = None, 1 = Full, 2 = Incremental
      if (textDocumentSync is int) {
        _supportsIncrementalSync = textDocumentSync == 2;
      } else if (textDocumentSync is Map) {
        final change = textDocumentSync['change'];
        _supportsIncrementalSync = change == 2;
        // save is boolean | SaveOptions ({includeText?: boolean}).
        final save = textDocumentSync['save'];
        _supportsSave = save == true || save is Map;
        _saveIncludesText = save is Map && save['includeText'] == true;
      }
    } catch (_) {
      // Default to full sync on error
      _supportsIncrementalSync = false;
    }
  }

  /// Stop the LSP server process: shutdown request, exit notification,
  /// then kill. Pending requests fail with an error.
  Future<void> stop() async {
    if (_process != null) {
      try {
        await sendRequest('shutdown', null, timeout: Duration(seconds: 2));
      } catch (_) {}
      sendNotification('exit', null);
      await Future.delayed(Duration(milliseconds: 100));
    }
    _killProcess();
  }

  /// Exit immediately: send the exit notification and kill the process
  /// without waiting for a shutdown response. Used when the editor quits.
  void terminate() {
    sendNotification('exit', null);
    _killProcess();
  }

  /// Kill the process (if any) and reset connection state.
  void _killProcess() {
    _process?.kill();
    _process = null;
    _initialized = false;
    _failPending('LSP connection closed');
    _pending = Uint8List(0);
    _contentLength = null;
  }

  void _failPending(String reason) {
    final pending = _pendingRequests.values.toList();
    _pendingRequests.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) completer.completeError(reason);
    }
  }

  /// Send a request and wait for response.
  Future<Map<String, dynamic>?> sendRequest(
    String method,
    dynamic params, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (_process == null) return null;

    final id = _nextId++;
    final request = {
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': ?params,
    };

    final completer = Completer<Map<String, dynamic>>();
    _pendingRequests[id] = completer;

    _send(request);

    try {
      return await completer.future.timeout(
        timeout,
        onTimeout: () {
          _pendingRequests.remove(id);
          throw TimeoutException('LSP request timed out: $method');
        },
      );
    } catch (e) {
      _pendingRequests.remove(id);
      rethrow;
    }
  }

  /// Send a notification (no response expected).
  void sendNotification(String method, dynamic params) {
    if (_process == null) return;

    final notification = {
      'jsonrpc': '2.0',
      'method': method,
      'params': ?params,
    };

    _send(notification);
  }

  /// Send initialize request.
  Future<Map<String, dynamic>?> initialize(String rootPath) async {
    final rootUri = Uri.file(rootPath).toString();
    return sendRequest('initialize', {
      'processId': pid,
      'rootUri': rootUri,
      'rootPath': rootPath,
      'capabilities': {
        'textDocument': {
          'synchronization': {
            'dynamicRegistration': false,
            'didSave': true,
            'willSave': false,
            'willSaveWaitUntil': false,
          },
          'definition': {'dynamicRegistration': false},
          'references': {'dynamicRegistration': false},
          'hover': {'dynamicRegistration': false},
          'completion': {
            'dynamicRegistration': false,
            'completionItem': {'snippetSupport': false},
          },
          'codeAction': {
            'dynamicRegistration': false,
            'codeActionLiteralSupport': {
              'codeActionKind': {
                'valueSet': [
                  'quickfix',
                  'refactor',
                  'refactor.extract',
                  'refactor.inline',
                  'refactor.rewrite',
                  'source',
                  'source.organizeImports',
                  'source.fixAll',
                ],
              },
            },
          },
          'publishDiagnostics': {
            'relatedInformation': true,
            'dataSupport': true,
          },
          'semanticTokens': {
            'dynamicRegistration': false,
            'requests': {
              'full': {'delta': true},
            },
            'tokenTypes': [
              'namespace',
              'type',
              'class',
              'enum',
              'interface',
              'struct',
              'typeParameter',
              'parameter',
              'variable',
              'property',
              'enumMember',
              'event',
              'function',
              'method',
              'macro',
              'keyword',
              'modifier',
              'comment',
              'string',
              'number',
              'regexp',
              'operator',
              'decorator',
            ],
            'tokenModifiers': [
              'declaration',
              'definition',
              'readonly',
              'static',
              'deprecated',
              'abstract',
              'async',
              'modification',
              'documentation',
              'defaultLibrary',
            ],
            'formats': ['relative'],
            'overlappingTokenSupport': false,
            'multilineTokenSupport': false,
          },
        },
        'workspace': {
          'applyEdit': true,
          'workspaceFolders': true,
          'didChangeConfiguration': {'dynamicRegistration': false},
        },
      },
      'workspaceFolders': [
        {'uri': rootUri, 'name': rootPath.split('/').last},
      ],
    });
  }

  void _send(Map<String, dynamic> message) {
    final body = utf8.encode(jsonEncode(message));
    final header = ascii.encode('Content-Length: ${body.length}\r\n\r\n');
    _process?.stdin.add(header);
    _process?.stdin.add(body);
  }

  /// Feed raw bytes from the server's stdout. Public for testing framing.
  void addBytes(List<int> data) {
    if (_pending.isEmpty) {
      _pending = Uint8List.fromList(data);
    } else {
      _pending =
          (BytesBuilder(copy: false)
                ..add(_pending)
                ..add(data))
              .takeBytes();
    }
    _processBuffer();
  }

  /// Index of the `\r\n\r\n` header terminator in [_pending], or -1.
  int _headerEnd() {
    final b = _pending;
    for (var i = 0; i + 3 < b.length; i++) {
      if (b[i] == 13 && b[i + 1] == 10 && b[i + 2] == 13 && b[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  void _processBuffer() {
    while (true) {
      // Parse Content-Length header if we don't have it
      if (_contentLength == null) {
        final headerEnd = _headerEnd();
        if (headerEnd == -1) return; // Wait for complete header

        final header = latin1.decode(
          Uint8List.sublistView(_pending, 0, headerEnd),
        );
        _pending = Uint8List.sublistView(_pending, headerEnd + 4);
        final match = RegExp(r'Content-Length:\s*(\d+)').firstMatch(header);
        if (match == null) continue; // Invalid header, skip
        _contentLength = int.parse(match.group(1)!);
      }

      // Wait until the full body (in bytes) has arrived
      final length = _contentLength!;
      if (_pending.length < length) return;

      final body = Uint8List.sublistView(_pending, 0, length);
      _pending = Uint8List.sublistView(_pending, length);
      _contentLength = null;

      try {
        final message = jsonDecode(
          utf8.decode(body, allowMalformed: true),
        ) as Map<String, dynamic>;
        _handleMessage(message);
      } catch (e) {
        // Invalid JSON, skip
      }
    }
  }

  void _handleMessage(Map<String, dynamic> message) {
    if (message.containsKey('id') && message.containsKey('result')) {
      // Response to a request
      final id = message['id'] as int;
      final completer = _pendingRequests.remove(id);
      completer?.complete(message);
    } else if (message.containsKey('id') && message.containsKey('error')) {
      // Error response
      final id = message['id'] as int;
      final completer = _pendingRequests.remove(id);
      completer?.complete(message);
    } else if (message.containsKey('method')) {
      // Notification or request from server
      final method = message['method'] as String;
      final params = message['params'] as Map<String, dynamic>?;

      // Handle server requests that need a response
      if (message.containsKey('id')) {
        _handleServerRequest(message['id'], method, params);
      } else {
        // Notification
        _notify(LspNotification(method, params ?? {}));
      }
    }
  }

  void _handleServerRequest(
    dynamic id,
    String method,
    Map<String, dynamic>? params,
  ) {
    final result = switch (method) {
      // One (empty) value per requested configuration item.
      'workspace/configuration' => [
        for (final _ in (params?['items'] as List?) ?? const []) null,
      ],
      // client/registerCapability and unknown requests: acknowledge.
      _ => requestHandler?.call(method, params),
    };
    _sendResponse(id, result);
  }

  void _sendResponse(dynamic id, dynamic result) {
    final response = {'jsonrpc': '2.0', 'id': id, 'result': result};
    _send(response);
  }

  void _onError(dynamic error) {
    _notify(LspNotification('error', {'message': 'LSP stream error: $error'}));
  }

  void _onDone() {
    _initialized = false;
    _process = null;
    _failPending('LSP connection closed');
    _notify(LspNotification('disconnected', {}));
  }

  void _notify(LspNotification notification) {
    if (!_notificationController.isClosed) {
      _notificationController.add(notification);
    }
  }

  /// Stop the server and close the notification stream.
  Future<void> dispose() async {
    await stop();
    await _notificationController.close();
  }
}

/// A notification received from the LSP server.
class LspNotification {
  final String method;
  final Map<String, dynamic> params;

  LspNotification(this.method, this.params);
}
