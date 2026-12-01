import 'dart:convert';

import 'package:test/test.dart';
import 'package:vid/features/lsp/lsp_client.dart';
import 'package:vid/features/lsp/lsp_position.dart';
import 'package:vid/features/lsp/lsp_protocol.dart';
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
}
