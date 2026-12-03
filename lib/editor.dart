import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:termio/termio.dart';

import 'action/popup_actions.dart';
import 'bindings.dart';
import 'bracketed_paste.dart';
import 'buffer_manager.dart';
import 'cli_args.dart';
import 'command.dart';
import 'config.dart';
import 'edit_operation.dart';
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
import 'motion/motion.dart';
import 'motion/motion_type.dart';
import 'mouse_handler.dart';
import 'operator/operator_actions.dart';
import 'operator/operator_base.dart';
import 'popup/file_browser.dart';
import 'popup/popup.dart';
import 'range.dart';
import 'renderer.dart';
import 'selection.dart';
import 'string_ext.dart';
import 'yank_buffer.dart';

class Editor {
  Config config;
  final TerminalBase terminal;
  final bool redraw;
  final String workingDirectory = Directory.current.path;

  late final BufferManager _bufferManager;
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

  /// Routes mouse events (clicks and scroll).
  final _mouseHandler = MouseHandler();

  /// Jump list for Ctrl-o / Ctrl-i navigation.
  final jumpList = JumpList();

  /// History of `:` commands, and of `/` and `?` searches.
  final commandHistory = LineEditHistory();
  final searchHistory = LineEditHistory();

  /// Buffer accessors — delegated to the BufferManager.
  FileBuffer get file => _bufferManager.current;

  set file(FileBuffer buffer) {
    _bufferManager.current = buffer;
  }

  List<FileBuffer> get buffers => _bufferManager.buffers;
  int get bufferCount => _bufferManager.count;
  int get currentBufferIndex => _bufferManager.currentIndex;

  Editor({
    required this.terminal,
    this.redraw = true,
    this.config = const Config(),
  }) {
    _highlighter = Highlighter(themeType: config.syntaxTheme);
    renderer = Renderer(terminal: terminal, highlighter: _highlighter);
    _bufferManager = BufferManager(
      workingDirectory: workingDirectory,
      onAttach: _attachBuffer,
      onActivated: _onBufferActivated,
      onBufferSwitch: (oldBuffer, _) => _cursorPositions?.remember(oldBuffer),
      onOpened: _onFileOpen,
      onClosing: (buffer) {
        _cursorPositions?.remember(buffer);
        lsp?.onBufferClose(buffer);
      },
      onEmpty: quit,
    );
    _bufferManager.add(
      FileBuffer(cwd: workingDirectory),
    ); // Start with one empty buffer
  }

  /// Called when the active buffer changes: update title and redraw.
  void _onBufferActivated(FileBuffer buffer) {
    terminal.write(Ansi.setTitle('vid ${buffer.path ?? '[No Name]'}'));
    requestDraw();
  }

  void _attachBuffer(FileBuffer buffer) {
    buffer.addListener((buf, start, end, newText, oldText) {
      lsp?.onTextChange(buf, start, end, newText, oldText);
    });
  }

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
    _initTerminal(fileArgs.firstOrNull?.path);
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
      final buffer = result.value!;
      if (i == 0) {
        _bufferManager.replace(0, buffer);
      } else {
        _bufferManager.add(buffer);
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

  ErrorOr<FileBuffer> loadFile(String path, {bool switchTo = true}) {
    return _bufferManager.load(path, switchTo: switchTo);
  }

  /// Switch to buffer at given index
  void switchBuffer(int index) {
    _bufferManager.switchToBuffer(index);
  }

  /// Switch to next buffer
  void nextBuffer() {
    _bufferManager.next();
  }

  /// Switch to previous buffer
  void prevBuffer() {
    _bufferManager.prev();
  }

  /// Close buffer at given index, returns true if closed
  bool closeBuffer(int index, {bool force = false}) {
    if (index < 0 || index >= _bufferManager.count) return false;
    if (!force && _bufferManager.buffers[index].modified) {
      showMessage(.error('Buffer has unsaved changes (use :bd! to force)'));
      return false;
    }
    return _bufferManager.close(index, force: force);
  }

  /// Check if any buffer has unsaved changes
  bool get hasUnsavedChanges => _bufferManager.hasUnsavedChanges;

  /// Get count of buffers with unsaved changes
  int get unsavedBufferCount => _bufferManager.unsavedCount;

  void _initTerminal(String? path) {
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

    terminal.write(Ansi.graphemeCluster(true));
    terminal.write(Ansi.altBuffer(true));
    terminal.write(Ansi.altScroll(true));
    terminal.write(Ansi.mouseMode(true));
    terminal.write(Ansi.cursorStyle(.steadyBlock));
    terminal.write(
      Ansi.bracketedPasteMode(true),
    ); // Enable bracketed paste mode
    terminal.write(Ansi.pushTitle());
    terminal.write(Ansi.setTitle('vid ${path ?? '[No Name]'}'));

    terminal.input.listen(onInput);
    terminal.resize.listen(onResize);
    terminal.interrupt.listen(onSigint);
  }

  void quit() {
    _cursorPositions
      ?..remember(file)
      ..save();
    lsp?.onQuit();

    terminal.write(
      Ansi.bracketedPasteMode(false),
    ); // Disable bracketed paste mode
    terminal.write(Ansi.mouseMode(false));
    terminal.write(Ansi.popTitle());
    terminal.write(Ansi.reset());
    terminal.write(Ansi.cursorReset());
    terminal.write(Ansi.resetCursorColor());
    terminal.write(Ansi.altBuffer(false));

    terminal.flowControl = true;
    terminal.rawMode = false;
    exit(0);
  }

  void toggleSyntax() {
    config = config.copyWith(syntaxHighlighting: !config.syntaxHighlighting);
    final status = config.syntaxHighlighting ? 'enabled' : 'disabled';
    showMessage(.info('Syntax highlighting $status'));
  }

  void cycleTheme() {
    final nextTheme = ThemeType
        .values[(config.syntaxTheme.index + 1) % ThemeType.values.length];
    setTheme(nextTheme);
    showMessage(.info('Theme: ${nextTheme.theme.name}'));
  }

  void setTheme(ThemeType theme) {
    config = config.copyWith(syntaxTheme: theme);
    _highlighter.themeType = theme;
  }

  void onResize(ProcessSignal signal) {
    showMessage(.info('${terminal.width}x${terminal.height}'));
  }

  void onSigint(ProcessSignal event) {
    input(Keys.ctrlC);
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
    List<SemanticToken>? semanticTokens;
    GutterSigns? gutterSigns;
    final lsp = this.lsp;
    final path = file.absolutePath;
    if (lsp != null && lsp.isConnected && path != null) {
      final uri = fileUri(path);
      final diagnostics = lsp.getDiagnostics(uri);
      final linesWithCodeActions = lsp.getLinesWithCodeActions(uri);
      diagnosticCount = diagnostics.length;

      // Build gutter signs from diagnostics and code actions
      if (config.showDiagnosticSigns &&
          (diagnostics.isNotEmpty || linesWithCodeActions.isNotEmpty)) {
        gutterSigns = _buildGutterSigns(diagnostics, linesWithCodeActions);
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
      semanticTokens: semanticTokens,
      gutterSigns: gutterSigns,
    );
  }

  /// Build gutter signs from LSP diagnostics and code action availability.
  GutterSigns _buildGutterSigns(
    List<LspDiagnostic> diagnostics,
    Set<int> linesWithCodeActions,
  ) {
    final signs = GutterSigns();

    // Add diagnostic signs, marking those with code actions
    for (final diag in diagnostics) {
      final signType = switch (diag.severity) {
        DiagnosticSeverity.error => GutterSignType.error,
        DiagnosticSeverity.warning => GutterSignType.warning,
        _ => GutterSignType.hint,
      };
      final hasAction = linesWithCodeActions.contains(diag.startLine);
      signs.add(
        diag.startLine,
        GutterSign(type: signType, hasCodeAction: hasAction),
      );
    }

    // Add code action signs for lines without diagnostics
    for (final line in linesWithCodeActions) {
      // Only add if no diagnostic already covers this line
      if (!diagnostics.any((d) => d.startLine == line)) {
        signs.add(line, GutterSign(type: GutterSignType.codeAction));
      }
    }

    return signs;
  }

  /// Show a popup menu.
  void showPopup<T>(PopupState<T> popupState) {
    _popupPreviousMode = file.mode;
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

  void onInput(List<int> codes) {
    input(utf8.decode(codes));
  }

  void alias(String str) {
    int? count = file.edit.count;
    file.edit.reset();
    file.edit.count = count;
    file.input.resetCmdKey();
    _processInputEvents(str);
  }

  void input(String str) {
    // Clear untimed messages (like diagnostics) from PREVIOUS input
    // This must happen before processing new input so messages shown
    // during this input cycle aren't immediately cleared.
    if (_messageUntimed && message != null) {
      message = null;
      _messageUntimed = false;
    }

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
          _handleMouseEvent(mouse.event);
      }
    }
  }

  /// Whether the current mode has a binding for exactly [key].
  bool _bindsKey(String key) =>
      keyBindings[file.mode]!.bindings.containsKey(key);

  /// Handle mouse events (clicks and scroll)
  void _handleMouseEvent(MouseEvent mouse) {
    _mouseHandler.handle(this, mouse);
  }

  /// Keys of the last change, replayed by `.`.
  List<String>? _lastChange;

  /// Keys of the change being typed, from the first key typed in idle normal
  /// mode until normal mode is idle again. Null when not recording.
  List<String>? _changeKeys;

  /// Buffer and text when [_changeKeys] started, to tell if it changed text.
  FileBuffer? _changeFile;
  String? _changeText;

  /// False if the keys went through undo, redo, `.` or a mode that is not
  /// replayed (command line, search, popup).
  var _changeRepeatable = true;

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

  bool get _inUnrepeatableMode => switch (file.mode) {
    .command || .search || .searchBackward || .popup => true,
    _ => false,
  };

  /// Handle one key, keeping the keys of a partly typed command for the
  /// status bar.
  void _handleInput(String key) {
    if (_dispatching) return _dispatchKey(key);
    final pending = file.input.pendingKeys + key;
    _recordChange(key);
    file.input.pendingKeys = _hasPending ? pending : '';
  }

  /// Dispatch [key] and record it as part of the current change.
  void _recordChange(String key) {
    if (_isIdle) {
      _changeKeys = [];
      _changeFile = file;
      _changeText = file.text;
      _changeRepeatable = true;
    }
    final keys = _changeKeys;
    if (keys == null) return _dispatchKey(key);

    if (_inUnrepeatableMode) _changeRepeatable = false;
    keys.add(key);
    _dispatchKey(key);
    if (_inUnrepeatableMode) _changeRepeatable = false;

    if (_isIdle) {
      if (_changeRepeatable &&
          identical(file, _changeFile) &&
          !identical(file.text, _changeText)) {
        _lastChange = keys;
      }
      _changeKeys = null;
      _changeFile = null;
      _changeText = null;
    }
  }

  /// Replay the last change (`.`). A [count] replaces the change's count.
  void repeatLastChange({int? count}) {
    final keys = _lastChange;
    if (keys == null) return;

    // A leading count belongs to the change; a new count replaces it.
    var start = 0;
    while (start < keys.length &&
        _isCountDigit(keys[start], first: start == 0)) {
      start++;
    }
    final recordedCount = int.tryParse(keys.take(start).join());

    file.edit.reset();
    file.input.resetCmdKey();
    file.edit.count = count ?? recordedCount;
    for (final key in keys.skip(start)) {
      _handleInput(key);
    }
  }

  static bool _isCountDigit(String key, {required bool first}) =>
      key.length == 1 && (first ? '123456789' : '0123456789').contains(key);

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
          _changeRepeatable = false;
        }
        command.execute(this, file, char);
        state.resetCmdKey();
    }
  }

  /// Execute an edit operation (motion with optional operator).
  ///
  /// Runs the motion [edit.count] times to calculate the affected range,
  /// then either moves the cursor (no operator) or applies the operator
  /// to the range.
  void commitEdit(EditOperation edit) {
    final mode = file.mode;
    final motion = edit.motion;
    final op = edit.op;
    final linewise = motion.linewise;

    // Set findStr on builder for motions like f/t that need it.
    // Motions may also write to this during execution (capturing char for repeat).
    file.edit.findStr = edit.findStr;

    if (op != null) {
      // Apply operator with motion to all cursors (works for single and multi-cursor)
      _applyOperator(motion, edit.count, op, linewise);
    } else if (mode == .visual || mode == .visualLine) {
      // Visual/visualLine with no operator: apply motion to all selection cursors,
      // preserving anchors.
      _applyMotionToSelections(motion, edit.count);
    } else if ((mode == .normal ||
            mode == .operatorPending ||
            mode == .insert) &&
        file.hasMultipleCursors) {
      // Multi-cursor normal/operator-pending/insert with no operator: apply
      // motion to all cursors, collapsing selections.
      _applyMotionToSelections(motion, edit.count, collapsed: true);
    } else {
      // Single cursor, no operator - just move cursor.
      var pos = file.cursor;
      for (var i = 0; i < edit.count; i++) {
        pos = motion.fn(this, file, pos);
      }
      file.cursor = pos;
    }

    _saveForRepeat(edit);
    _clearDesiredColumnIfNeeded(motion.type);
    file.edit.reset();
  }

  /// Clear desiredColumn if motion is not vertical (j/k).
  /// Vertical motions set their own desiredColumn; others should reset it.
  void _clearDesiredColumnIfNeeded(MotionType type) {
    if (type != .lineUp && type != .lineDown) {
      file.desiredColumn = null;
    }
  }

  /// Apply motion to all selections.
  ///
  /// If [collapsed] is false, preserves anchor for visual selections.
  /// If [collapsed] is true, collapses selections to cursor-only (multi-cursor mode).
  void _applyMotionToSelections(
    Motion motion,
    int count, {
    bool collapsed = false,
  }) {
    final newSelections = <Selection>[];
    final isVisualLineMode = file.mode == .visualLine;

    for (final sel in file.selections) {
      var newCursor = sel.cursor;
      for (var i = 0; i < count; i++) {
        newCursor = motion.fn(this, file, newCursor);
      }

      if (collapsed) {
        newSelections.add(Selection.collapsed(newCursor));
      } else if (isVisualLineMode) {
        // In visual line mode, expand anchor and cursor to line boundaries.
        // Use the synthesized selection (sel.anchor, newCursor) so direction
        // is computed from the post-motion cursor.
        newSelections.add(
          file.expandSelectionToLines(Selection(sel.anchor, newCursor)),
        );
      } else {
        newSelections.add(sel.withCursor(newCursor));
      }
    }
    file.selections = mergeSelections(newSelections);
    file.clampCursor();
  }

  /// Apply operator with motion to all cursors.
  void _applyOperator(
    Motion motion,
    int count,
    OperatorAction op,
    bool linewise,
  ) {
    // Calculate ranges for each cursor position
    final ranges = <Selection>[];
    for (final sel in file.selections) {
      final start = sel.cursor;
      var end = start;
      for (var i = 0; i < count; i++) {
        end = motion.fn(this, file, end);
      }
      var range = Range(start, end).norm;
      // Inclusive motions include the character at the far end of the range,
      // whichever direction the motion moved.
      if (motion.inclusive && range.end < file.text.length) {
        if (linewise || file.text[range.end] != '\n') {
          range = Range(range.start, file.nextGrapheme(range.end));
        }
      }
      if (linewise) {
        range = file.lineRangeOf(range.start, range.end);
      }
      ranges.add(Selection(range.start, range.end));
    }

    // Sort ranges, resolve main cursor index, and dispatch to the operator.
    applyOperatorToRanges(this, file, op, ranges, linewise: linewise);
  }

  /// Save a find-like motion for repeat with ; , n N.
  void _saveForRepeat(EditOperation edit) {
    // Motions like f/t, search, * and # leave a find string for ; , n N
    final findStr = file.edit.findStr;
    if (findStr != null) {
      file.lastFind = EditOperation(motion: edit.motion, findStr: findStr);
    }
  }

  void setWrapMode(WrapMode wrapMode) {
    config = config.copyWith(wrapMode: wrapMode);
  }

  /// Push current location to jump list (call before jumping).
  void pushJumpLocation() {
    jumpList.push(file.absolutePath, file.cursor);
  }

  /// Go back in jump list (Ctrl-o).
  bool jumpBack() {
    final loc = jumpList.back(file.absolutePath, file.cursor);
    if (loc != null) {
      _goToJumpLocation(loc);
      return true;
    }
    return false;
  }

  /// Go forward in jump list (Ctrl-i).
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
