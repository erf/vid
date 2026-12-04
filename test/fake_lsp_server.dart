// A minimal language server for tests, run as a child process.
//
// It keeps the text of open documents (applying didOpen/didChange), logs
// every message it receives, and answers:
// - textDocument/formatting: one edit that upper-cases the whole document,
//   ending at the end-of-document position (lineCount, 0)
// - textDocument/codeAction: one quick fix that inserts '!' at the start of
//   the document, then runs a command
// - fake/text {uri}: the server's copy of a document
// - fake/received: [{method, uri}] of every message received
// - fake/publish {uri, lines}: publish one diagnostic per line
//
// Flags: --init-delay-ms=N, --format-delay-ms=N, --code-action-delay-ms=N
import 'dart:async';
import 'dart:convert';
import 'dart:io';

final _texts = <String, String>{};
final _received = <Map<String, Object?>>[];

Future<void> main(List<String> args) async {
  int flag(String name) {
    final arg = args.where((a) => a.startsWith('--$name=')).firstOrNull;
    return arg == null ? 0 : int.parse(arg.split('=').last);
  }

  final initDelay = Duration(milliseconds: flag('init-delay-ms'));
  final formatDelay = Duration(milliseconds: flag('format-delay-ms'));
  final codeActionDelay = Duration(milliseconds: flag('code-action-delay-ms'));

  var pending = <int>[];
  await for (final chunk in stdin) {
    pending = [...pending, ...chunk];
    while (true) {
      final header = ascii.decode(pending, allowInvalid: true);
      final end = header.indexOf('\r\n\r\n');
      if (end == -1) break;
      final length = int.parse(
        RegExp(r'Content-Length: (\d+)').firstMatch(header)!.group(1)!,
      );
      if (pending.length < end + 4 + length) break;
      final body = pending.sublist(end + 4, end + 4 + length);
      pending = pending.sublist(end + 4 + length);
      final message = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
      // Handle each message in order, but don't block reading on delays.
      unawaited(_handle(message, initDelay, formatDelay, codeActionDelay));
    }
  }
}

Future<void> _handle(
  Map<String, dynamic> m,
  Duration initDelay,
  Duration formatDelay,
  Duration codeActionDelay,
) async {
  final method = m['method'] as String?;
  final params = m['params'] as Map<String, dynamic>?;
  final uri = params?['textDocument']?['uri'] ?? params?['uri'];
  _received.add({'method': method, 'uri': uri});

  switch (method) {
    case 'initialize':
      await Future<void>.delayed(initDelay);
      _respond(m['id'], {
        'capabilities': {
          'textDocumentSync': {'change': 2},
          'documentFormattingProvider': true,
          'codeActionProvider': true,
        },
      });
    case 'shutdown':
      _respond(m['id'], null);
    case 'exit':
      exit(0);
    case 'textDocument/didOpen':
      _texts[uri as String] = params!['textDocument']['text'] as String;
    case 'textDocument/didChange':
      for (final change in params!['contentChanges'] as List) {
        _texts[uri as String] = _applyChange(_texts[uri] ?? '', change as Map);
      }
    case 'textDocument/formatting':
      final text = _texts[uri]!;
      await Future<void>.delayed(formatDelay);
      _respond(m['id'], [
        {
          'range': {
            'start': {'line': 0, 'character': 0},
            'end': {'line': '\n'.allMatches(text).length, 'character': 0},
          },
          'newText': text.toUpperCase(),
        },
      ]);
    case 'textDocument/codeAction':
      await Future<void>.delayed(codeActionDelay);
      _respond(m['id'], [
        {
          'title': 'fix',
          'kind': 'quickfix',
          'edit': {
            'changes': {
              uri: [
                {
                  'range': {
                    'start': {'line': 0, 'character': 0},
                    'end': {'line': 0, 'character': 0},
                  },
                  'newText': '!',
                },
              ],
            },
          },
          'command': {'title': 'fix', 'command': 'fake.fix'},
        },
      ]);
    case 'fake/text':
      _respond(m['id'], _texts[uri]);
    case 'fake/received':
      _respond(m['id'], _received);
    case 'fake/publish':
      _send({
        'jsonrpc': '2.0',
        'method': 'textDocument/publishDiagnostics',
        'params': {
          'uri': uri,
          'diagnostics': [
            for (final line in params!['lines'] as List)
              {
                'range': {
                  'start': {'line': line, 'character': 0},
                  'end': {'line': line, 'character': 1},
                },
                'severity': 1,
                'message': 'error',
              },
          ],
        },
      });
      _respond(m['id'], null);
    default:
      if (m.containsKey('id')) _respond(m['id'], null);
  }
}

String _applyChange(String text, Map change) {
  final range = change['range'];
  if (range == null) return change['text'] as String;
  int offset(Map pos) {
    var start = 0;
    for (var i = 0; i < (pos['line'] as int); i++) {
      start = text.indexOf('\n', start) + 1;
    }
    return start + (pos['character'] as int);
  }

  return text.replaceRange(
    offset(range['start'] as Map),
    offset(range['end'] as Map),
    change['text'] as String,
  );
}

void _respond(Object? id, Object? result) =>
    _send({'jsonrpc': '2.0', 'id': id, 'result': result});

void _send(Map<String, Object?> message) {
  final body = utf8.encode(jsonEncode(message));
  stdout.add(ascii.encode('Content-Length: ${body.length}\r\n\r\n'));
  stdout.add(body);
}
