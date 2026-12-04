import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:vid/lsp/lsp_client.dart';
import 'package:vid/lsp/lsp_position.dart';
import 'package:vid/lsp/lsp_protocol.dart';
import 'package:vid/lsp/lsp_server_config.dart';
import 'package:vid/file_buffer/file_buffer.dart';

List<int> frame(Map<String, dynamic> message) {
  final body = utf8.encode(jsonEncode(message));
  return [...ascii.encode('Content-Length: ${body.length}\r\n\r\n'), ...body];
}

void main() {
  group('LspClient framing', () {
    test('multi-byte payload split across chunks', () async {
      final c = LspClient();
      final received = <LspNotification>[];
      c.notifications.listen(received.add);

      final a = frame({
        'jsonrpc': '2.0',
        'method': 'window/logMessage',
        'params': {'message': 'héllo 👍 wörld'},
      });
      final b = frame({
        'jsonrpc': '2.0',
        'method': 'window/logMessage',
        'params': {'message': 'second'},
      });
      final bytes = [...a, ...b];

      // Feed in small chunks that split UTF-8 sequences and headers.
      for (var i = 0; i < bytes.length; i += 3) {
        c.addBytes(
          bytes.sublist(i, i + 3 > bytes.length ? bytes.length : i + 3),
        );
      }
      await Future<void>.delayed(Duration.zero);

      expect(received.map((n) => n.params['message']), [
        'héllo 👍 wörld',
        'second',
      ]);
    });
  });

  group('LspClient process', () {
    test('writing to a server that closed its input does not throw', () async {
      final c = LspClient();
      // A "server" that closes stdin at once but keeps running, so writes
      // fail with a broken pipe before the client sees it exit.
      final started = c.start(
        Directory.current.path,
        config: const LspServerConfig(
          name: 'closed stdin',
          executable: 'sh',
          args: ['-c', 'exec 0<&-; sleep 5'],
          extensions: {},
          languageIds: {},
          projectMarkers: [],
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      c.terminate();
      expect(await started, false);
    });
  });

  group('LspCodeAction.fromJson', () {
    test('a Command', () {
      final a = LspCodeAction.fromJson({
        'title': 'Run',
        'command': 'run',
        'arguments': [1],
      });
      expect(a.command?.command, 'run');
      expect(a.command?.arguments, [1]);
      expect(a.edit, isNull);
    });

    test('a CodeAction without kind, with an edit and a command', () {
      final a = LspCodeAction.fromJson({
        'title': 'Fix',
        'edit': {
          'changes': {'file:///a': <Object>[]},
        },
        'command': {'title': 'After', 'command': 'after'},
      });
      expect(a.kind, isNull);
      expect(a.edit?.changes.keys, ['file:///a']);
      expect(a.command?.command, 'after');
    });
  });

  group('LspDiagnostic.toJson', () {
    test('returns the diagnostic as the server sent it', () {
      final json = {
        'range': {
          'start': {'line': 1, 'character': 2},
          'end': {'line': 1, 'character': 5},
        },
        'severity': 1,
        'message': 'unused',
        'code': 42,
        'data': {
          'fix': [1, 2],
        },
      };
      expect(LspDiagnostic.fromJson(json).toJson(), json);
    });
  });

  group('replacedLspRange', () {
    LspRange rangeAfter(String before, int start, int end, String insert) {
      final f = FileBuffer(text: before);
      final oldText = before.substring(start, end);
      f.text = before.replaceRange(start, end, insert);
      return replacedLspRange(f, start, oldText);
    }

    void expectRange(LspRange r, int sl, int sc, int el, int ec) {
      expect(
        [r.startLine, r.startChar, r.endLine, r.endChar],
        [sl, sc, el, ec],
      );
    }

    test('single-line replace', () {
      expectRange(rangeAfter('abc\ndef\n', 5, 6, 'X'), 1, 1, 1, 2);
    });
    test('multi-line delete', () {
      expectRange(rangeAfter('abc\ndef\nghi\n', 2, 9, ''), 0, 2, 2, 1);
    });
    test('insert at end of text', () {
      expectRange(rangeAfter('abc\n', 4, 4, 'x\n'), 1, 0, 1, 0);
    });
    test('delete last line', () {
      expectRange(rangeAfter('abc\ndef\n', 4, 8, ''), 1, 0, 2, 0);
    });
  });

  group('lspPositionToOffset', () {
    test('a line past the last one is the end of the document', () {
      final f = FileBuffer(text: 'a\nb\n');
      expect(lspPositionToOffset(f, 2, 0), 4);
      expect(lspPositionToOffset(f, 5, 3), 4);
    });

    test('negative positions are invalid', () {
      final f = FileBuffer(text: 'a\nb\n');
      expect(lspPositionToOffset(f, -1, 0), -1);
      expect(lspPositionToOffset(f, 0, -1), -1);
    });

    test('an edit replacing the whole document converts', () {
      final f = FileBuffer(text: 'a\nb\n');
      final edits = lspEditsToTextEdits(f, [
        const LspTextEdit(
          range: LspRange(startLine: 0, startChar: 0, endLine: 2, endChar: 0),
          newText: 'A\nB\n',
        ),
      ]);
      expect(edits?.map((e) => (e.start, e.end, e.newText)), [
        (0, 4, 'A\nB\n'),
      ]);
    });
  });
}
