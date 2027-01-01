import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../models/timeline_row_address.dart';
import '../cut_command_group.dart' show cutMenuEntries, newCutButton;
import '../editor_session_manager.dart';
import '../input/held_press.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart';
import '../widgets/panel_flyout.dart';
import 'instance_editor_commands.dart' show editOnPanel;
import 'layer_name_commands.dart' show deleteRowSelectionWithDialog;
import 'press_menu_scope.dart';
import 'timeline_bar_menus.dart';
import 'timeline_pill_buttons.dart';
import 'toolbar_panel_context.dart';

/// THE PRESS MENU (🗣️I-188, 유저 2026-12-02): 「우클릭 기능 슬슬 도입 …
/// 컷블록 우클릭하면 컷버튼안에있는 … 다만 추가로 공용알약에 있는것도 표시 …
/// 레이어에도 동일하게 … 프레임도 마찬가지」 — a cut block, a row's head or a
/// frame, right-clicked or held (`PressMenuRegion`), opens one list: the
/// shared pill's buttons, then the noun's own — its name button's list and
/// the buttons on its pill. Every row is the bar's own row
/// ([TimelineBarMenus], [TimelinePillButtons]): the same press, gate, name
/// and key.
///
/// The approved drawing is the spec (https://claude.ai/artifact/
/// EHqjf5nqzBwcc5JfvYVhr8), with the user's answers on card I-188.
///
/// One panel's: [panel] is what its bar presses — 「메뉴가 뜨는 패널의
/// 알약」, as a key presses the panel being worked in — and the two doors
/// are the ones its host hands that bar, the same two.
class PanelPressMenus implements PressMenus {
  const PanelPressMenus({
    required this.session,
    required this.panel,
    required this.onEditInstance,
    required this.onDeleteRowSelection,
  });

  /// The menus of [panel]'s rows, whose windows open over [context]: the
  /// edit its key opens too (③/B8, F-261), and the delete's row rung with
  /// the confirmation the loose layer button used to carry (F). [previewAxis] is the way its rows run.
  /// ↩️The two hosts each wrote them; the effects panel made it three.
  PanelPressMenus.over(
    BuildContext context,
    this.session, {
    required this.panel,
    Axis previewAxis = Axis.horizontal,
  }) : onEditInstance = (() => unawaited(
         editOnPanel(context, session, panel: panel, previewAxis: previewAxis),
       )),
       onDeleteRowSelection = (() =>
           unawaited(deleteRowSelectionWithDialog(context, session)));

  final EditorSessionManager session;
  final ToolbarPanelContext panel;

  /// The panel's Edit door, as its shared pill opens it (`SharedCommandPill`).
  final VoidCallback? onEditInstance;

  /// The confirmation for the delete's row rung, that pill's too.
  final VoidCallback? onDeleteRowSelection;

  /// [pick] is the press's own: stand there, letting a selection go when
  /// the press is outside it and keeping it when inside (🗣️I-188-Q1 a, 유저
  /// 2026-12-03: 「거기에 서고 선택을 풀고, 그것의 메뉴」).
  @override
  bool frame(
    BuildContext context,
    HeldPress held, {
    required VoidCallback pick,
  }) => _openOn(context, held, PressMenuNoun.frame, pick);

  @override
  bool cut(
    BuildContext context,
    HeldPress held, {
    required VoidCallback pick,
  }) => _openOn(context, held, PressMenuNoun.cut, pick);

  /// 「그것의 메뉴」 (I-188-Q1 a) for a row means the shared pill's rows act
  /// on THAT row — copy, delete, Edit's rename — and they act on the row
  /// selection (the ladder 컷 > 레이어 > 셀). So after the pick the press
  /// makes the selection a one-row sweep of the rail makes (F-468): the same
  /// two calls. Inside the selection it stays, as a press inside one does.
  @override
  bool row(
    BuildContext context,
    HeldPress held,
    TimelineRowAddress row, {
    required VoidCallback pick,
  }) => _openOn(context, held, PressMenuNoun.layer, () {
    pick();
    final rows = session.rowSelectionVerbs;
    if (!rows.rowIsSelected(row)) {
      rows.beginRowSelection(row);
      rows.endRowSelection();
    }
  });

  /// Two rows, the marker's own — its window, its removal — and none of the
  /// shared pill's: they act on what is selected, and a press on a marker
  /// selects nothing (I-202).
  @override
  bool marker(
    BuildContext context,
    HeldPress held, {
    required VoidCallback edit,
    required VoidCallback delete,
  }) => _open(
    context,
    held,
    pick: () {},
    entries: () => [
      PanelFlyoutItem(
        keyValue: 'press-menu-marker-edit',
        label: editorActionLabel(EditorActionIds.editInstance),
        icon: editorActionIcon(EditorActionIds.editInstance),
        onSelected: edit,
      ),
      PanelFlyoutItem(
        keyValue: 'press-menu-marker-delete',
        label: editorActionLabel(EditorActionIds.editDelete),
        icon: editorActionIcon(EditorActionIds.editDelete),
        danger: true,
        onSelected: delete,
      ),
    ],
  );

  /// One row: a marker made where the ruler was pressed — its window
  /// opens, as the key's does at the playhead (`rulerMarkerEdit`).
  @override
  bool ruler(
    BuildContext context,
    HeldPress held, {
    required VoidCallback add,
  }) => _open(
    context,
    held,
    pick: () {},
    entries: () => [
      PanelFlyoutItem(
        keyValue: 'press-menu-ruler-add-marker',
        label: editorActionLabel(EditorActionIds.rulerMarkerEdit),
        icon: editorActionIcon(EditorActionIds.rulerMarkerEdit),
        onSelected: add,
      ),
    ],
  );

  @override
  void downLetsGo(int pointer) =>
      session.rangeSelections.noteFoundBy(pointer);

  /// [noun]'s menu ([entriesFor]), after [pick].
  bool _openOn(
    BuildContext context,
    HeldPress held,
    PressMenuNoun noun,
    VoidCallback pick,
  ) => _open(
    context,
    held,
    pick: pick,
    entries: () => entriesFor(context, noun),
  );

  /// 🗣️I-188 (유저 2026-12-03): 「우클릭하고 작업이 끝나면 선택범위
  /// 돌릴수있나? … 아무것도 안하고 창 끝내도 풀리도록 … 규칙은 최대한
  /// 단순하면좋음」, and Q7 「모든 우클릭 메뉴에 같은 규칙으로 하자」 — every
  /// noun's menu, closed with a row chosen or none, lets go the selection
  /// its PRESS made and puts back the one the press found
  /// ([RangeSelections.letGoWhatThePressMade]), of the panel the menu
  /// opened on. ⛔Not the row you stand on
  /// (`Standing.currentRow`): the selection is the rows swept, a state of
  /// its own (`RowSelection`).
  bool _open(
    BuildContext context,
    HeldPress held, {
    required VoidCallback pick,
    required List<PanelFlyoutEntry> Function() entries,
  }) {
    final selections = session.rangeSelections;
    final before = selections.standAsFoundBy(held.down.pointer);
    pick();
    final made = selections.holdSelections();
    unawaited(
      showPressMenu(
        context,
        // Built after the pick: every row reads its gate where the press
        // stood.
        entries: entries(),
        held: held,
        onClosed: () =>
            selections.letGoWhatThePressMade(before: before, made: made),
      ),
    );
    return true;
  }

  /// [noun]'s press menu as it would open now. [context] is where a row's
  /// window opens.
  ///
  /// 🗣️I-188-Q2 (유저 2026-12-03, 메모): 「애초에 항목이름 안띄우도록 …
  /// 위치는 공용알약 우선. 그게 더 자주쓰는 버튼이기때문. 그래서 리스트에서
  /// 공용알약쪽을 위로두고, 각 버튼 내부 버튼을 아래로둠」 — the shared
  /// pill's rows first, then the noun's, with no heading over either and a
  /// rule between; the noun's name list, then its pill's buttons (Q2 a:
  /// 「알약 전체 — 목록 + 알약 위 버튼 + 공용 알약」).
  ///
  /// 🗣️I-188-Q5 (유저 2026-12-03): 「셋 다 넣는다」 — the shared pill's 색
  /// 편집 ▸ is among its rows, its list one level down; the frame pill's push
  /// and pull end the frame's, two rows at the bottom (the question's own
  /// words: 「프레임 메뉴 맨 아래에 줄 둘」). ↩️The approved drawing had left
  /// the three out.
  List<PanelFlyoutEntry> entriesFor(BuildContext context, PressMenuNoun noun) {
    final menus = TimelineBarMenus(session: session, panel: panel);
    final buttons = TimelinePillButtons(session: session, panel: panel);
    final (list, pill) = switch (noun) {
      PressMenuNoun.cut => (
        _withoutTheEditsTwin(
          cutMenuEntries(context, session),
          EditorActionIds.cutRename,
        ),
        <PanelFlyoutEntry>[newCutButton(context, session).row],
      ),
      PressMenuNoun.layer => (
        _withoutTheEditsTwin(menus.layer(context), EditorActionIds.layerRename),
        <PanelFlyoutEntry>[buttons.addLayerButton().row],
      ),
      PressMenuNoun.frame => (
        _withoutTheSetting(
          menus.frame(context),
          EditorActionIds.frameAutoCreate,
        ),
        <PanelFlyoutEntry>[
          for (final button in buttons.frameMakeButtons()) button.row,
          // The commas, one level down: five rows of one verb.
          PanelFlyoutItem(
            keyValue: 'press-menu-commas',
            label: AppText.strings.setLengthAction,
            submenuBuilder: () => [
              for (final button in buttons.commaButtons(context)) button.row,
            ],
          ),
          for (final button in buttons.shiftButtons()) button.row,
        ],
      ),
    };
    return [
      for (final button in [
        ...buttons.sharedEditButtons(context, onEditInstance: onEditInstance),
        ...buttons.sharedClipButtons(
          context,
          onDeleteRowSelection: onDeleteRowSelection,
        ),
        buttons.colourEditButton(context),
        ...buttons.nudgeButtons(context),
      ])
        button.row,
      const PanelFlyoutDivider(),
      ...list,
      if (list.lastOrNull is! PanelFlyoutDivider) const PanelFlyoutDivider(),
      ...pill,
    ];
  }
}

/// Which noun a press menu is for — I-188-Q3 (유저 2026-12-03): 「셋 다 두
/// 패널 모두 한 번에」.
enum PressMenuNoun { cut, layer, frame }

/// [entries] without the row that does what the shared Edit above it does
/// for the noun's own selection.
///
/// 🗣️I-188-Q2 (유저 2026-12-03, 메모): 「완전히 같은 역할을 하는 버튼은
/// 띄우지않음. 레이어로 예를들면 레이어버튼의 레이어 이름변경이랑 공용알약
/// 편집이랑 같은일 하기때문에 공용알약 우선으로 레이어 버튼의 이름변경을
/// 우클릭 리스트에서 없앰. 컷버튼도 마찬가지로 공용알약 편집 남기고 컷 이름
/// 변경 없앰」. Same job is the same CODE, not a like name: the shared Edit
/// on a row selection IS `renameActiveLayerWithDialog`, and on a cut
/// `renameActiveCutWithDialog` (`editOnPanel`) — the two functions those
/// rows call — and the press made the noun the selection
/// ([PanelPressMenus.row], [PanelPressMenus.cut]).
List<PanelFlyoutEntry> _withoutTheEditsTwin(
  List<PanelFlyoutEntry> entries,
  String actionId,
) => _without(entries, actionId);

/// [entries] without the row that turns a setting rather than doing
/// something to the noun.
///
/// 🗣️I-188 ① (유저 2026-12-03): 「프레임블록 우클릭하면 프레임 자동생성
/// 뜨는데, 이건 솔직히 세션설정에 해당하잖아? 이런건 없애고싶음」 — the
/// 「프레임」 list's 프레임 자동 생성 is an input setting
/// (`AppInputSettings.autoCreateFrameOnDraw`), and it stays where it is
/// turned: that button's list (F-732), and its key. Of every row the three
/// menus hold, it is the one setting (I-188, 12-03).
List<PanelFlyoutEntry> _withoutTheSetting(
  List<PanelFlyoutEntry> entries,
  String actionId,
) => _without(entries, actionId);

/// [entries] without the row named [actionId].
List<PanelFlyoutEntry> _without(
  List<PanelFlyoutEntry> entries,
  String actionId,
) => [
  for (final entry in entries)
    if (entry is! PanelFlyoutItem || !entry.shortcuts.contains(actionId))
      entry,
];
