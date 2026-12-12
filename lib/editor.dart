import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:termio/termio.dart';

import 'action/popup_actions.dart';
import 'bindings.dart';
import 'bracketed_paste.dart';
import 'change_recorder.dart';
import 'cli_args.dart';
import 'command.dart';
import 'config.dart';
import 'error_or.dart';
import 'cursor_positions.dart';
import 'file_buffer/file_buffer.dart';
import 'gutter.dart';
import 'highlighting/highlighter.dart';
import 'highlighting/theme.dart';
import 'jump_list.dart';
import 'line_edit/line_edit_history.dart';
import 'lsp/lsp.dart';
import 'lsp/lsp_protocol.dart';
import 'message.dart';
import 'modes.dart';
import 'mouse_handler.dart';
import 'popup/file_browser.dart';
import 'popup/popup.dart';
import 'renderer.dart';
import 'string_ext.dart';
import 'yank_buffer.dart';

class Editor {
  Config config;
  final TerminalBase terminal;
  final bool redraw;
  final String workingDirectory = Directory.current.path;

  YankBuffer? yankBuffer; // Shared across all buffers
  Message? message;
  Timer? _messageTimer;

  /// Whether the current message is untimed (should clear on next input).
  var _messageUntimed = false;

  /// LSP clients. Set in [init]; null in tests that skip it.
  Lsp? lsp;

  /// Remembered cursor positions. Set in [init]; null in tests that skip it.
  CursorPositions? _cursorPositions;

  late final Highlighter _highlighter;
  late final Renderer renderer;
  final _inputParser = InputParser();

  /// Current popup state (null if no popup is shown).
  PopupState? popup;

  /// Mode to restore when popup is closed.
  Mode? _popupPreviousMode;

  /// Bracketed paste state machine (buffers paste content across chunks).
  final _pasteHandler = BracketedPasteHandler();

  /// Jump list for go / gi navigation.
  final jumpList = JumpList();

  /// History of `:` commands, and of `/` and `?` searches.
  final commandHistory = LineEditHistory();
  final searchHistory = LineEditHistory();

  /// Open buffers, never empty; [file] is the current one.
  final buffers = <FileBuffer>[];
  var _currentIndex = 0;

  FileBuffer get file => buffers[_currentIndex];

  int get bufferCount => buffers.length;
  int get currentBufferIndex => _currentIndex;

  Editor({
    required this.terminal,
    this.redraw = true,
    this.config = const Config(),
  }) {
    _highlighter = Highlighter(themeType: config.syntaxTheme);
    renderer = Renderer(terminal: terminal, highlighter: _highlighter);
    buffers.add(_attach(FileBuffer(cwd: workingDirectory)));
  }

  /// Terminal title for the current buffer.
  String get _title => Ansi.setTitle('vid ${file.path ?? '[No Name]'}');

  /// Called when the active buffer changes: update title and redraw.
  void _onBufferActivated() {
    terminal.write(_title);
    requestDraw();
  }

  /// Forward [buffer]'s text changes to LSP.
  FileBuffer _attach(FileBuffer buffer) =>
      buffer..addListener((buf, start, end, newText, oldText) {
        lsp?.onTextChange(buf, start, end, newText, oldText);
      });

  void _onFileOpen(FileBuffer buffer) {
    _cursorPositions?.restore(buffer, terminal);
    lsp?.onFileOpen(buffer);
  }

  /// Initialize the editor with command-line arguments.
  ///
  /// Returns an [ErrorOr] with an error if a requested file could not be
  /// loaded. On success the editor is fully initialized and the first frame
  /// has been drawn.
  ErrorOr<void> init(List<String> args) {
    final parsed = CliArgs.parse(args);
    final fileArgs = parsed.files;

    if (fileArgs.isNotEmpty) {
      final loadResult = _loadInitialFiles(fileArgs);
      if (loadResult.hasError) return ErrorOr.error(loadResult.error!);
    }
    _initTerminal();
    _initServices();
    _applyLineArgs(fileArgs);

    draw();

    if (parsed.directory != null) {
      FileBrowser.show(this, parsed.directory!);
    }
    return ErrorOr.value(null);
  }

  ErrorOr<void> _loadInitialFiles(List<CliFileArg> fileArgs) {
    for (var i = 0; i < fileArgs.length; i++) {
      final result = FileBuffer.load(
        fileArgs[i].path,
        createIfNotExists: true,
        cwd: workingDirectory,
      );
      if (result.hasError) return ErrorOr.error(result.error!);
      final buffer = _attach(result.value!);
      if (i == 0) {
        buffers[0] = buffer;
      } else {
        buffers.add(buffer);
      }
    }
    return ErrorOr.value(null);
  }

  void _initServices() {
    _cursorPositions = CursorPositions()..load();
    lsp = Lsp(this)..onInit();

    for (final buffer in buffers) {
      _onFileOpen(buffer);
    }
  }

  void _applyLineArgs(List<CliFileArg> fileArgs) {
    for (var i = 0; i < fileArgs.length; i++) {
      final line = fileArgs[i].line;
      if (line != null) {
        buffers[i].gotoLine(line);
      }
    }
  }

  /// Open [path] in a buffer, or find the buffer it is already open in, and
  /// switch to it unless [switchTo] is false. A missing file is an error,
  /// unless [createIfNotExists] is true: then the buffer gets [path] and
  /// the file is created on write.
  ErrorOr<FileBuffer> loadFile(
    String path, {
    bool switchTo = true,
    bool createIfNotExists = false,
  }) {
    final absolutePath = FileBufferIo.toAbsolutePath(path);
    final open = buffers.indexWhere((b) => b.absolutePath == absolutePath);
    if (open != -1) {
      if (switchTo) switchBuffer(open);
      return ErrorOr.value(buffers[open]);
    }

    final result = FileBuffer.load(
      path,
      createIfNotExists: createIfNotExists,
      cwd: workingDirectory,
    );
    if (result.hasError) return result;
    final buffer = _attach(result.value!);

    // Replace an untouched buffer instead of adding a new one (vim behavior)
    if (file.isUntouched) {
      buffers[_currentIndex] = buffer;
    } else {
      buffers.add(buffer);
      if (switchTo) _currentIndex = buffers.length - 1;
    }
    if (switchTo) _onBufferActivated();
    _onFileOpen(buffer);
    return result;
  }

  /// Add an empty buffer with no path and switch to it.
  void newBuffer() {
    buffers.add(_attach(FileBuffer(cwd: workingDirectory)));
    switchBuffer(buffers.length - 1);
  }

  /// Switch to buffer at given index
  void switchBuffer(int index) {
    if (index < 0 || index >= buffers.length) return;
    final oldBuffer = file;
    _currentIndex = index;
    _onBufferActivated();
    _cursorPositions?.remember(oldBuffer);
  }

  /// Switch to next buffer, wrapping around
  void nextBuffer() {
    if (buffers.length > 1) switchBuffer((_currentIndex + 1) % buffers.length);
  }

  /// Switch to previous buffer, wrapping around
  void prevBuffer() {
    if (buffers.length > 1) switchBuffer((_currentIndex - 1) % buffers.length);
  }

  /// Close buffer at given index. A modified buffer closes only with [force].
  /// Closing the last buffer quits.
  void closeBuffer(int index, {bool force = false}) {
    if (index < 0 || index >= buffers.length) return;
    final buffer = buffers[index];
    if (buffer.modified && !force) {
      showMessage(.error('Buffer has unsaved changes (use :bd! to force)'));
      return;
    }
    // Quit before removing: quit() reads the current buffer.
    if (buffers.length == 1) return quit();

    _cursorPositions?.remember(buffer);
    lsp?.onBufferClose(buffer);
    buffers.removeAt(index);

    if (_currentIndex >= buffers.length) {
      _currentIndex = buffers.length - 1;
    } else if (_currentIndex > index) {
      _currentIndex--;
    }
    _onBufferActivated();
  }

  /// Number of buffers with unsaved changes
  int get unsavedBufferCount => buffers.where((b) => b.modified).length;

  void _initTerminal() {
    terminal.rawMode = true;
    terminal.flowControl = false;

    // Only auto-detect theme if user hasn't explicitly set one in config file
    if (!config.themeExplicitlySet) {
      final detectedTheme = ThemeDetector.detectSync();
      if (detectedTheme != null) {
        final themeType = detectedTheme == .light
            ? config.preferredLightTheme
            : config.preferredDarkTheme;
        config = config.copyWith(syntaxTheme: themeType);
        _highlighter.themeType = themeType;
      }
    }

    terminal.write(
      [
        Ansi.graphemeCluster(true),
        Ansi.altBuffer(true),
        Ansi.altScroll(true),
        Ansi.mouseMode(true),
        Ansi.cursorStyle(.steadyBlock),
        Ansi.bracketedPasteMode(true),
        Ansi.pushTitle(),
        _title,
      ].join(),
    );

    terminal.input.listen(onInput);
    terminal.resize.listen(
      (_) => showMessage(.info('${terminal.width}x${terminal.height}')),
    );
    terminal.interrupt.listen((_) => input(Keys.ctrlC));
  }

  void quit() {
    _cursorPositions?.remember(file);
    _cursorPositions?.save();
    lsp?.onQuit();

    terminal.write(
      [
        Ansi.bracketedPasteMode(false),
        Ansi.mouseMode(false),
        Ansi.altScroll(false),
        Ansi.popTitle(),
        Ansi.reset(),
        Ansi.cursorReset(),
        Ansi.resetCursorColor(),
        Ansi.altBuffer(false),
        Ansi.graphemeCluster(false),
      ].join(),
    );

    terminal.flowControl = true;
    terminal.rawMode = false;
    exit(0);
  }

  void toggleSyntax() {
    config = config.copyWith(syntaxHighlighting: !config.syntaxHighlighting);
    final status = config.syntaxHighlighting ? 'enabled' : 'disabled';
    showMessage(.info('Syntax highlighting $status'));
  }

  void setTheme(ThemeType theme) {
    config = config.copyWith(syntaxTheme: theme);
    _highlighter.themeType = theme;
  }

  /// Whether a coalesced draw is pending (see [requestDraw]).
  var _drawScheduled = false;

  /// Request a redraw. Multiple requests in the same event-loop turn (e.g.
  /// from LSP notifications, messages and popups) are coalesced into a single
  /// [draw]. A direct [draw] call satisfies any pending request.
  void requestDraw() {
    if (!redraw || _drawScheduled) return;
    _drawScheduled = true;
    scheduleMicrotask(() {
      if (_drawScheduled) draw();
    });
  }

  void draw() {
    _drawScheduled = false;

    // Keep popup scrolling in sync with the rows actually drawn (the
    // terminal may have been resized).
    popup = popup?.withVisibleRows(renderer.popupRenderer.visibleRows(popup!));

    // Get diagnostic count and semantic tokens for current file from LSP
    var diagnosticCount = 0;
    String? lspName;
    List<SemanticToken>? semanticTokens;
    GutterSigns? gutterSigns;
    final lsp = this.lsp;
    final path = file.absolutePath;
    if (lsp != null && lsp.isConnected && path != null) {
      final uri = fileUri(path);
      final diagnostics = lsp.getDiagnostics(uri);
      final linesWithCodeActions = lsp.getLinesWithCodeActions(uri);
      diagnosticCount = diagnostics.length;
      lspName = lsp.connectedServerName(path);

      // Build gutter signs from diagnostics and code actions
      if (config.showDiagnosticSigns &&
          (diagnostics.isNotEmpty || linesWithCodeActions.isNotEmpty)) {
        gutterSigns = GutterSigns.fromLsp(diagnostics, linesWithCodeActions);
      }

      // Get cached semantic tokens if available
      if (config.semanticHighlighting && lsp.supportsSemanticTokensFor(path)) {
        semanticTokens = lsp.getSemanticTokens(uri);
      }
    }

    renderer.draw(
      file: file,
      config: config,
      message: message,
      bufferIndex: currentBufferIndex,
      bufferCount: bufferCount,
      popup: popup,
      diagnosticCount: diagnosticCount,
      lspName: lspName,
      semanticTokens: semanticTokens,
      gutterSigns: gutterSigns,
    );
  }

  /// Show a popup menu, in place of the open one if there is one (e.g. an
  /// LSP reply that arrives while another popup is open).
  void showPopup<T>(PopupState<T> popupState) {
    // Closing goes back to the mode from before the first popup
    if (popup == null) _popupPreviousMode = file.mode;
    popup = popupState.withVisibleRows(
      renderer.popupRenderer.visibleRows(popupState),
    );
    file.setMode(this, .popup);
    requestDraw();
  }

  /// Close the current popup and restore previous mode.
  void closePopup() {
    popup = null;
    file.setMode(this, _popupPreviousMode ?? .normal);
    _popupPreviousMode = null;
    requestDraw();
  }

  /// Notify popup that highlighted item changed.
  void notifyPopupHighlight() {
    popup?.invokeHighlight();
  }

  /// Show a message. New messages replace any existing message.
  void showMessage(Message newMessage, {bool timed = true}) {
    _messageTimer?.cancel();
    message = newMessage;
    _messageUntimed = !timed;
    requestDraw();

    if (timed) {
      _messageTimer = Timer(Duration(milliseconds: config.messageTime), () {
        message = null;
        requestDraw();
      });
    }
  }

  /// Clear the current message.
  void clearMessage() {
    _messageTimer?.cancel();
    message = null;
    _messageUntimed = false;
  }

  /// Handle raw input bytes from the terminal.
  void onInput(List<int> codes) {
    input(utf8.decode(codes));
  }

  void alias(String str) {
    final count = file.edit.count;
    file.edit.reset();
    file.edit.count = count;
    file.input.resetCmdKey();
    _processInputEvents(str);
  }

  void input(String str) {
    // Clear untimed messages (like diagnostics) from PREVIOUS input
    // This must happen before processing new input so messages shown
    // during this input cycle aren't immediately cleared.
    if (_messageUntimed) clearMessage();

    // Handle bracketed paste sequences: paste content is inserted as bulk,
    // everything else goes through the normal event flow.
    for (final event in _pasteHandler.feed(str)) {
      switch (event) {
        case PasteNormalInput(:final text):
          _processInputEvents(text);
        case PasteContent(:final content):
          // With a popup open, paste goes into the popup filter (e.g. some
          // terminals wrap emoji-picker input in bracketed paste), unless
          // the popup takes its own input (completion): then it closes and
          // the paste goes into the buffer.
          if (popup case final p? when p.onInput == null) {
            PopupActions.pasteFilter(this, content);
          } else {
            if (popup != null) closePopup();
            BracketedPasteHandler.insertContent(file, content, config);
          }
      }
    }

    if (redraw) {
      draw();
    }
  }

  /// Process input string through the normal event parsing and handling.
  void _processInputEvents(String str) {
    final events = _inputParser.parseString(str);
    for (var i = 0; i < events.length; i++) {
      switch (events[i]) {
        case KeyInputEvent key:
          // Terminals send Alt+key as ESC then the key in one write (Ghostty
          // and Terminal.app send Option+Left/Right as ESC b / ESC f). Take
          // the pair as one key if the mode binds it, else as Esc then key.
          if (key.raw == Keys.escape && i + 1 < events.length) {
            if (events[i + 1] case KeyInputEvent next
                when _bindsKey(Keys.escape + next.raw)) {
              _handleInput(Keys.escape + next.raw);
              i++;
              continue;
            }
          }
          _handleInput(key.raw);
        case MouseInputEvent mouse:
          handleMouse(this, mouse.event);
      }
    }
  }

  /// Whether the current mode has a binding for exactly [key].
  bool _bindsKey(String key) =>
      keyBindings[file.mode]!.bindings.containsKey(key);

  /// Records changes for `.`.
  final _changes = ChangeRecorder();

  /// Whether a command is running. Keys it feeds (alias, `.`) are part of
  /// the key that started it and are not recorded.
  var _dispatching = false;

  /// Whether a command is partly typed: a count, operator, key prefix or a
  /// key waiting for its argument.
  bool get _hasPending =>
      file.input.cmdKey.isNotEmpty ||
      file.input.pendingChar != null ||
      file.edit.op != null ||
      file.edit.count != null;

  /// Normal mode with nothing pending: a change starts or ends here.
  bool get _isIdle => file.mode == .normal && !_hasPending;

  /// Handle one key: dispatch it, record it as part of the current change,
  /// and keep the keys of a partly typed command for the status bar.
  void _handleInput(String key) {
    if (_dispatching) return _dispatchKey(key);
    final pending = file.input.pendingKeys + key;
    if (_isIdle) _changes.start(file);
    final mode = file.mode;
    _dispatchKey(key);
    _changes.add(key, before: mode, after: file.mode);
    if (_isIdle) _changes.finish(file);
    file.input.pendingKeys = _hasPending ? pending : '';
  }

  /// Replay the last change (`.`). A [count] replaces the change's count.
  void repeatLastChange({int? count}) {
    final last = _changes.last;
    if (last == null) return;
    file.edit.reset();
    file.input.resetCmdKey();
    file.edit.count = count ?? last.count;
    for (final key in last.keys) {
      _handleInput(key);
    }
  }

  /// Match a key against the mode's bindings and execute the command.
  void _dispatchKey(String char) {
    final wasDispatching = _dispatching;
    _dispatching = true;
    try {
      _matchKey(char);
    } finally {
      _dispatching = wasDispatching;
    }
  }

  void _matchKey(String char) {
    final state = file.input;

    // A command waiting for a key (f/F/t/T) takes it; a control key cancels.
    if (state.pendingChar case final pending?) {
      state.pendingChar = null;
      if (char.isControlKey) {
        if (file.mode == .operatorPending) file.setMode(this, .normal);
        file.edit.reset();
      } else {
        pending(char);
      }
      return;
    }

    // append char to input
    state.cmdKey += char;

    // check if we match or partial match a key
    switch (keyBindings[file.mode]!.match(state.cmdKey)) {
      case (.none, _):
        // Unmatched key: cancel pending multi-key sequence and any pending
        // count/operator, but stay in the current mode (vim-style no-op).
        file.edit.reset();
        state.resetCmdKey();
      case (.partial, _):
        // wait for more input
        break;
      case (.match, Command command):
        if (command case ActionCommand(type: .undo || .redo || .repeat)) {
          _changes.discard();
        }
        command.execute(this, file, char);
        state.resetCmdKey();
    }
  }

  void setWrapMode(WrapMode wrapMode) {
    config = config.copyWith(wrapMode: wrapMode);
  }

  /// Push current location to jump list (call before jumping).
  void pushJumpLocation() {
    jumpList.push(file.absolutePath, file.cursor);
  }

  /// Go back in jump list (go).
  bool jumpBack() {
    final loc = jumpList.back(file.absolutePath, file.cursor);
    if (loc != null) {
      _goToJumpLocation(loc);
      return true;
    }
    return false;
  }

  /// Go forward in jump list (gi).
  bool jumpForward() {
    final loc = jumpList.forward();
    if (loc != null) {
      _goToJumpLocation(loc);
      return true;
    }
    return false;
  }

  void _goToJumpLocation(JumpLocation loc) {
    // Switch to file if different
    if (file.absolutePath != loc.path) {
      final result = loadFile(loc.path);
      if (result.hasError) return;
    }
    file.cursor = loc.cursor.clamp(0, file.text.length - 1);
    file.clampCursor();
    file.centerViewport(terminal);
  }
}
