import 'dart:convert';

import 'package:test/test.dart';
import 'package:vid/features/lsp/lsp_client.dart';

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
}
