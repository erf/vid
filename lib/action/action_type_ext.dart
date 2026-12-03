import 'action_base.dart';
import 'completion_actions.dart';
import 'insert_actions.dart';
import 'line_edit_input_actions.dart';
import 'normal_actions.dart';
import 'file_actions.dart';
import 'paste_actions.dart';
import 'scroll_actions.dart';
import 'history_actions.dart';
import 'popup_actions.dart';
import 'replace_actions.dart';
import 'selection_actions.dart';
import '../lsp/lsp_actions.dart';
import 'action_type.dart';

extension ActionTypeExt on ActionType {
  /// The action that implements this action type.
  Action get fn => switch (this) {
    // Normal mode
    .quit => const Quit(),
    .forceQuit => const Quit(.force),
    .writeAndQuit => const WriteAndQuit(),
    .save => const Save(),
    .appendCharNext => const AppendCharNext(),
    .openLineBelow => const OpenLineBelow(),
    .openLineAbove => const OpenLineAbove(),
    .pasteAfter => const Paste(.after),
    .pasteBefore => const Paste(.before),
    .moveDownHalfPage => const MoveHalfPage(.down),
    .moveUpHalfPage => const MoveHalfPage(.up),
    .joinLines => const JoinLines(),
    .undo => const Undo(),
    .redo => const Redo(),
    .toggleCaseUnderCursor => const ToggleCaseUnderCursor(),
    .repeat => const Repeat(),
    .repeatFindStr => const RepeatFind(.forward),
    .repeatFindStrReverse => const RepeatFind(.reverse),
    .increase => const ChangeNumber(.increase),
    .decrease => const ChangeNumber(.decrease),
    .toggleWrap => const ToggleWrap(),
    .openFilePicker => const OpenPopup(.filePicker),
    .openBufferSelector => const OpenPopup(.bufferSelector),
    .openThemeSelector => const OpenPopup(.themeSelector),
    .openDiagnostics => const OpenPopup(.diagnostics),
    .openHelp => const OpenPopup(.help),
    .centerView => const ScrollView(.center),
    .topView => const ScrollView(.top),
    .bottomView => const ScrollView(.bottom),
    .toggleSyntax => const ToggleSyntax(),
    .enterVisualMode => const EnterVisualMode(),
    .enterVisualLineMode => const EnterVisualLineMode(),
    .escape => const Escape(),

    // Insert mode
    .insertBackspace => const InsertBackspace(),
    .insertDelete => const InsertDelete(),
    .insertDeleteWord => const InsertDeleteWord(),
    .insertEnter => const InsertEnter(),
    .insertEscape => const InsertEscape(),

    // Completion
    .showCompletion => const ShowCompletion(),

    // Replace mode
    .replaceEscape => const ReplaceEscape(),
    .replaceBackspace => const ReplaceBackspace(),

    // Selection
    .addCursorBelow => const AddCursor(.below),
    .addCursorAbove => const AddCursor(.above),
    .escapeVisual => const EscapeVisual(.toNormal),
    .escapeVisualLine => const EscapeVisual(.toVisual),
    .swapEnds => const SwapEnds(),
    .nextSelection => const CycleSelection(.next),
    .prevSelection => const CycleSelection(.prev),
    .removeSelection => const RemoveSelection(),
    .selectWordUnderCursor => const SelectWordUnderCursor(),
    .selectAllMatchesOfSelection => const SelectAllMatchesOfSelection(),
    .selectNextMatch => const SelectNextMatch(),
    .splitSelectionIntoLines => const SplitSelectionIntoLines(),
    .visualPaste => const VisualPaste(),
    .visualLineInsertAtLineStarts => const VisualLineInsert(.start),
    .visualLineInsertAtLineEnds => const VisualLineInsert(.end),

    // LSP
    .goToDefinition => const GoToDefinition(),
    .findReferences => const FindReferences(),
    .lspRename => const LspRename(),
    .hover => const Hover(),
    .showLineDiagnostic => const ShowLineDiagnostic(),
    .showCodeActions => const ShowCodeActions(),
    .showSymbols => const ShowSymbols(),
    .jumpBack => const JumpBack(),
    .jumpForward => const JumpForward(),

    // Line edit input
    .lineEditBackspace => const LineEditBackspace(),
    .lineEditEscape => const LineEditEscape(),
    .lineEditHistoryPrev => const LineEditHistoryMove(older: true),
    .lineEditHistoryNext => const LineEditHistoryMove(older: false),
    .lineEditDelete => const LineEditDelete(),
    .lineEditDeleteWord => const LineEditDeleteWord(),
    .lineEditCursorLeft => const LineEditCursor(.left),
    .lineEditCursorRight => const LineEditCursor(.right),
    .lineEditCursorToStart => const LineEditCursor(.start),
    .lineEditCursorToEnd => const LineEditCursor(.end),
    .lineEditWordLeft => const LineEditCursor(.wordLeft),
    .lineEditWordRight => const LineEditCursor(.wordRight),
    .lineEditExecuteCommand => const LineEditExecuteCommand(),
    .lineEditComplete => const LineEditComplete(),
    .lineEditExecuteSearch => const LineEditExecuteSearch(.forward),
    .lineEditExecuteSearchBackward => const LineEditExecuteSearch(.backward),

    // Popup
    .popupCancel => const PopupCancel(),
    .popupSelect => const PopupSelect(),
    .popupMoveDown => const PopupMove(.down),
    .popupMoveUp => const PopupMove(.up),
    .popupFilterBackspace => const PopupFilterBackspace(),
    .popupFilterDelete => const PopupFilterDelete(),
    .popupFilterDeleteWord => const PopupFilterDeleteWord(),
    .popupFilterCursorLeft => const PopupFilterCursor(.left),
    .popupFilterCursorRight => const PopupFilterCursor(.right),
    .popupFilterCursorToStart => const PopupFilterCursor(.start),
    .popupFilterCursorToEnd => const PopupFilterCursor(.end),
    .popupPageDown => const PopupMove(.pageDown),
    .popupPageUp => const PopupMove(.pageUp),
  };
}
