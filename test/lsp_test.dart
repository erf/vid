import 'dart:io';

import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';
import 'package:vid/lsp/code_actions_popup.dart';
import 'package:vid/lsp/lsp.dart';
import 'package:vid/lsp/lsp_client.dart';
import 'package:vid/lsp/lsp_command_actions.dart';
import 'package:vid/lsp/lsp_config_loader.dart';
import 'package:vid/lsp/lsp_protocol.dart';
import 'package:vid/lsp/lsp_server_config.dart';

/// An editor with [Lsp] using test/fake_lsp_server.dart for `.fake` files,
/// started with [flags].
class FakeLspEditor {
  final Editor e;
  final Lsp lsp;
  final Directory dir;

  FakeLspEditor._(this.e, this.lsp, this.dir);

  static FakeLspEditor create([List<String> flags = const []]) {
    LspServerRegistry.reset();
    LspServerRegistry.initializeWith(
      LspConfig(
        servers: {
          'fake': LspServerConfig(
            name: 'fake',
            executable: Platform.resolvedExecutable,
            args: [File('test/fake_lsp_server.dart').absolute.path, ...flags],
            extensions: {'fake'},
            languageIds: {'fake'},
            projectMarkers: [],
          ),
        },
      ),
    );
    final e = Editor(
      terminal: TestTerminal(width: 80, height: 24),
      redraw: false,
    );
    final lsp = Lsp(e);
    e.lsp = lsp;
    // Resolved, as buffers are (macOS's temp dir is behind a symlink).
    final dir = Directory.systemTemp
        .createTempSync('vid')
        .resolveSymbolicLinksSync();
    return FakeLspEditor._(e, lsp, Directory(dir));
  }

  /// Create [name] with [text] and open it.
  FileBuffer open(String name, String text) {
    final path = '${dir.path}/$name';
    File(path).writeAsStringSync(text);
    return e.loadFile(path).value!;
  }

  /// Open [name] and wait until the server has it open.
  Future<FileBuffer> openAndWait(String name, String text) async {
    final f = open(name, text);
    await waitFor(() async => await serverText(f) != null);
    return f;
  }

  /// The server's copy of [f]'s text (null if not open there).
  Future<String?> serverText(FileBuffer f) async {
    final client = lsp.getClientForPath(f.absolutePath!);
    if (client == null || !client.isConnected) return null;
    final response = await client.sendRequest('fake/text', {
      'textDocument': {'uri': fileUri(f.absolutePath!)},
    });
    return response?['result'] as String?;
  }

  /// Make the server publish one diagnostic per line in [lines] for [uri].
  Future<void> publish(String uri, List<int> lines) =>
      _client.sendRequest('fake/publish', {'uri': uri, 'lines': lines});

  /// The `(method, uri)` of every message the server received.
  Future<List<(String?, String?)>> received() async {
    final response = await _client.sendRequest('fake/received', null);
    return [
      for (final m in response!['result'] as List)
        (m['method'] as String?, m['uri'] as String?),
    ];
  }

  LspClient get _client => lsp.getClientForPath('x.fake')!;

  void dispose() {
    lsp.onQuit();
    dir.deleteSync(recursive: true);
    LspServerRegistry.reset();
  }
}

/// Wait until [condition] holds, polling every 20 ms for up to 10 s.
Future<void> waitFor(Future<bool> Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late FakeLspEditor t;
  tearDown(() => t.dispose());

  group('document sync', () {
    test('opens every buffer once its server has started', () async {
      t = FakeLspEditor.create(['--init-delay-ms=200']);
      final a = t.open('a.fake', 'a\n');
      final b = t.open('b.fake', 'b\n');
      await waitFor(() async => await t.serverText(a) != null);
      expect(await t.serverText(b), 'b\n');
    });

    test('an edit that opens the document is sent once', () async {
      t = FakeLspEditor.create();
      final f = await t.openAndWait('a.fake', 'abc\n');
      t.lsp.onBufferClose(f);
      f.insertAt(0, 'x', config: t.e.config);
      expect(await t.serverText(f), 'xabc\n');
    });
  });

  group('requests', () {
    test('are not sent before the server is initialized', () async {
      t = FakeLspEditor.create(['--init-delay-ms=300']);
      final f = t.open('a.fake', 'abc\n');
      expect(lspTarget(t.e, f), isNull);
      expect(t.e.message?.text, 'LSP server not connected');
      expect(await formatBuffer(t.e, f), FormatResult.noLsp);
      await waitFor(() async => await t.serverText(f) != null);
      expect(lspTarget(t.e, f), isNotNull);
    });
  });

  group('format', () {
    test('applies an edit replacing the whole document', () async {
      t = FakeLspEditor.create();
      final f = await t.openAndWait('a.fake', 'abc\ndef\n');
      expect(await formatBuffer(t.e, f), FormatResult.success);
      expect(f.text, 'ABC\nDEF\n');
    });

    test('drops the edits when the buffer changed meanwhile', () async {
      t = FakeLspEditor.create(['--format-delay-ms=300']);
      final f = await t.openAndWait('a.fake', 'abc\n');
      final result = formatBuffer(t.e, f);
      f.insertAt(0, 'x', config: t.e.config);
      expect(await result, FormatResult.error);
      expect(f.text, 'xabc\n');
    });

    test('gives up after the timeout', () async {
      t = FakeLspEditor.create(['--format-delay-ms=2000']);
      final f = await t.openAndWait('a.fake', 'abc\n');
      final result = await formatBuffer(
        t.e,
        f,
        timeout: const Duration(milliseconds: 100),
      );
      expect(result, FormatResult.error);
      expect(f.text, 'abc\n');
    });
  });

  group('code action signs', () {
    test('are checked only for open documents', () async {
      t = FakeLspEditor.create();
      final f = await t.openAndWait('a.fake', 'a\nb\n');
      final uri = fileUri(f.absolutePath!);
      final other = fileUri('${t.dir.path}/other.fake');
      await t.publish(other, [0]);
      await t.publish(uri, [1]);
      await waitFor(() async => t.lsp.getLinesWithCodeActions(uri).isNotEmpty);
      expect(t.lsp.getLinesWithCodeActions(uri), {1});
      final checked = (await t.received())
          .where((m) => m.$1 == 'textDocument/codeAction')
          .map((m) => m.$2);
      expect(checked, [uri]);
    });

    test('are checked when a document is opened later', () async {
      t = FakeLspEditor.create();
      await t.openAndWait('a.fake', 'a\n');
      final path = '${t.dir.path}/b.fake';
      final uri = fileUri(path);
      await t.publish(uri, [0]);
      File(path).writeAsStringSync('b\n');
      t.e.loadFile(path);
      await waitFor(() async => t.lsp.getLinesWithCodeActions(uri).isNotEmpty);
    });

    test('an older check finishing last does not win', () async {
      t = FakeLspEditor.create(['--code-action-delay-ms=150']);
      final f = await t.openAndWait('a.fake', 'a\n');
      final uri = fileUri(f.absolutePath!);
      // Checks 4 lines, one request at a time: done after ~800 ms.
      await t.publish(uri, [0, 1, 2, 3]);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // Checks 1 line: done after ~350 ms.
      await t.publish(uri, [5]);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expect(t.lsp.getLinesWithCodeActions(uri), {5});
    });
  });

  group('code actions', () {
    test('show the actions for the current text', () async {
      t = FakeLspEditor.create();
      final f = await t.openAndWait('a.fake', 'abc\n');
      await CodeActionsPopup.show(t.e, f);
      expect(t.e.popup?.items.map((i) => i.label), ['* fix']);
    });

    test('are shown by Alt+.', () async {
      t = FakeLspEditor.create();
      await t.openAndWait('a.fake', 'abc\n');
      t.e.input('\x1b.');
      await waitFor(() async => t.e.popup != null);
      expect(t.e.file.text, 'abc\n');
    });

    test('apply the edit, then run the command', () async {
      t = FakeLspEditor.create();
      final f = await t.openAndWait('a.fake', 'abc\n');
      f.cursor = 2;
      await CodeActionsPopup.show(t.e, f);
      t.e.popup!.invokeSelect();
      expect(f.text, '!abc\n');
      expect(f.cursor, 3, reason: 'the cursor stays on c');
      await waitFor(
        () async =>
            (await t.received()).any((m) => m.$1 == 'workspace/executeCommand'),
      );
    });

    test('are dropped when the buffer changed meanwhile', () async {
      t = FakeLspEditor.create(['--code-action-delay-ms=300']);
      final f = await t.openAndWait('a.fake', 'abc\n');
      final shown = CodeActionsPopup.show(t.e, f);
      f.insertAt(0, 'x', config: t.e.config);
      await shown;
      expect(t.e.popup, isNull);
      expect(t.e.message?.text, 'Buffer changed, try again');
    });
  });
}
