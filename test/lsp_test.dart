import 'dart:io';

import 'package:termio/testing.dart';
import 'package:test/test.dart';
import 'package:vid/editor.dart';
import 'package:vid/file_buffer/file_buffer.dart';
import 'package:vid/lsp/code_actions_popup.dart';
import 'package:vid/lsp/lsp.dart';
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
    return FakeLspEditor._(e, lsp, Directory.systemTemp.createTempSync('vid'));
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

  group('code actions', () {
    test('show the actions for the current text', () async {
      t = FakeLspEditor.create();
      final f = await t.openAndWait('a.fake', 'abc\n');
      await CodeActionsPopup.show(t.e, f);
      expect(t.e.popup?.items.map((i) => i.label), ['* fix']);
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
