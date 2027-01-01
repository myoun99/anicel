import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/app_frame_count_settings.dart';
import '../../models/frame.dart' show InbetweenMark;
import '../../models/ruler_marker.dart' show RulerMarkerColor;
import '../canvas/canvas_selection_pill.dart' show selectionNudgeRows;
import '../dialogs/marker_dialog.dart' show markerColorName;
import '../editor_session_manager.dart';
import '../selection_nudge_press.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../text/app_strings.dart';
import '../theme/ruler_marker_palette.dart';
import '../widgets/panel_flyout.dart';
import 'colour_edit_rows.dart';
import 'frame_pill_windows.dart';
import 'instance_editor_commands.dart'
    show autoNameWithWindow;
import 'merge_layer_rows.dart' show mergeSelectionSubject;
import 'pill_button.dart';
import 'timeline_bar_menus.dart';
import 'toolbar_panel_context.dart';

/// THE BUTTONS ON THE BAR'S PILLS, AS ROWS (🗣️I-188), for ONE panel: each
/// pill draws these as its buttons ([PillButton]); a press menu lists the
/// same rows (`press_menu.dart`). ⛔Not a second list of the buttons: the
/// row IS the button, so the two cannot come to press, gate, name or draw
/// different things.
///
/// ↩️The buttons were built inline in the toolbar's pills, and their rows
/// stood in [TimelineBarMenus] for one round — the menus the pills' NAME
/// cells open, which these are not.
class TimelinePillButtons {
  const TimelinePillButtons({required this.session, required this.panel});

  final EditorSessionManager session;

  /// B8 — WHICH PANEL is asking: every button's gate and press is that
  /// panel's.
  final ToolbarPanelContext panel;

  /// A button that IS [actionId]'s entrance: its name, its key and its icon,
  /// lit where [press] is.
  static PillButton _action(
    String keyValue,
    String actionId,
    VoidCallback? press,
  ) => PillButton(
    PanelFlyoutItem(
      keyValue: keyValue,
      label: editorActionLabel(actionId),
      shortcuts: [actionId],
      icon: editorActionIcon(actionId),
      enabled: press != null,
      onSelected: press,
    ),
  );

  /// The shared delete — the one red row ([PanelFlyoutItem.danger]: the
  /// ＋'s twin law, 유저 2026-08-12 「딜리트는 지금처럼 빨간색 공통규칙두자」).
  static PillButton _deleteButton(VoidCallback? press) => PillButton(
    PanelFlyoutItem(
      keyValue: 'shared-delete-button',
      label: editorActionLabel(EditorActionIds.editDelete),
      shortcuts: const [EditorActionIds.editDelete],
      icon: editorActionIcon(EditorActionIds.editDelete),
      danger: true,
      enabled: press != null,
      onSelected: press,
    ),
  );

  /// The shared pill's first group: Edit, then 자동 이름 지정. [context] is
  /// where their windows open; [onEditInstance] is the panel's door to Edit
  /// — null leaves the row dark.
  List<PillButton> sharedEditButtons(
    BuildContext context, {
    required VoidCallback? onEditInstance,
  }) => [
    // 🚨T25 — Edit Instance, on the SHARED pill because its subject is
    // 「지금 무엇이 선택됐나」 and that is what this pill is for.
    //
    // ⚠️It keeps the key it had on the frame pill. The button moved; it
    // did not become a different button, and every test that reached it
    // still does.
    // 🗣️F-261: an action now, so it wears that action's name and its
    // key — I-19's five beside it did the same.
    //
    // B8: ONE source — the panel. The timeline's context answers with the
    // session's subject (the same answer [editSelectionInstance] dispatches
    // on, so lit and does-something cannot come apart); the storyboard's
    // answers with its standing row's block, from the SAME resolver its
    // host dispatches on.
    _action(
      'shared-edit-button',
      EditorActionIds.editInstance,
      onEditInstance != null && panel.canEditInstance ? onEditInstance : null,
    ),
    // 🗣️I-18 — 자동 이름 지정, beside Edit (유저: 「타임라인 공용 알약에
    // 새 버튼 신설. 내용은 블록 이름 자동편집으로 … 버튼은 자동 이름
    // 지정」). It asks what is selected, the pill's one ladder, and
    // numbers what the panel names from the number its window asks for.
    _action(
      'shared-auto-name-button',
      EditorActionIds.editAutoName,
      panel.canAutoName
          ? () => unawaited(autoNameWithWindow(context, session, panel: panel))
          : null,
    ),
  ];

  /// The shared pill's second group, cut to delete. [context] is where the
  /// merge's windows open; [onDeleteRowSelection] is the host's confirmation
  /// for the delete's ROW rung ([ToolbarSharedPresses.deletePress]).
  List<PillButton> sharedClipButtons(
    BuildContext context, {
    required VoidCallback? onDeleteRowSelection,
  }) => [
    // 🚨T3 신설 — 잘라내기, 「복사 버튼 왼쪽」 (유저 2026-08-13).
    //
    // Copy keeps the original and stores the clip; this one stores the
    // clip and takes the original out, and the tail closes over the
    // hole. It is the LIFT half of the one splice — the same half a
    // paste-over-a-selection does before it puts the clip down — so it
    // needed no placement rules of its own.
    // 🗣️I-19: each of these six IS one action's entrance, so it wears
    // that action's registry name and names the action for its key.
    _action(
      'shared-cut-button',
      EditorActionIds.editCut,
      panel.cutPress,
    ),
    // I-77: with rows selected the copy takes the ROWS, and the two
    // pastes put down whichever the hand holds. The panel answers which
    // ([ToolbarPanelContext]); nothing here knows the difference.
    _action(
      'shared-copy-button',
      EditorActionIds.editCopy,
      panel.copyPress,
    ),
    // ㉕ 확정 #8: the paste that makes a REAL frame, not a link. Two
    // buttons rather than one with a modifier, because which one you
    // meant is not a detail — a linked paste that was meant to be
    // independent is only discovered later, by drawing on it and
    // watching another cel change.
    _action(
      'shared-paste-independent-button',
      EditorActionIds.editPasteIndependent,
      panel.pasteIndependentPress,
    ),
    _action(
      'shared-paste-linked-button',
      EditorActionIds.editPasteLinked,
      panel.pasteLinkedPress,
    ),
    // 🚨I-45 — 링크 독립, beside the paste that makes a link (유저
    // 2026-09-20: 「링크 독립버튼. 위치는 타임라인의 공용 알약부분? 프레임
    // 독립시키거나 레이어나 컷이나」). It asks what is selected, the pill's
    // one ladder: rows → their links, the frame axis → its shared
    // pictures, and on the storyboard the cuts.
    _action(
      'shared-unlink-button',
      EditorActionIds.editUnlink,
      panel.unlinkPress,
    ),
    // 🗣️F-455 (유저 2026-10-23): 「공용알약에 복제 버튼 만들고 레이어랑
    // 컷버튼의 레이어복제/컷복제 삭제」 — the layer pill's and the cut
    // pill's duplicates, one button. The panel answers which noun
    // ([ToolbarPanelContext.canDuplicate]): the rows on the timeline,
    // the cut on the storyboard.
    _action(
      'shared-duplicate-button',
      EditorActionIds.editDuplicate,
      panel.duplicatePress,
    ),
    // 🗣️I-78 (유저 2026-10-06): 「병합버튼. 우선 레이어 다중선택하고
    // 병합하는걸 원하는데, 프레임도 사용가능할거같으니 공용알약에 두는걸
    // 생각중」 — beside 복제, the other verb that makes a row of rows.
    _action(
      'shared-merge-button',
      EditorActionIds.editMerge,
      panel.canMerge
          ? () => unawaited(
              mergeSelectionSubject(context, session, panel.mergeSubject),
            )
          : null,
    ),
    _deleteButton(
      panel.deletePress(onDeleteRowSelection: onDeleteRowSelection),
    ),
  ];

  /// The shared pill's 색 편집 — a head that RUNS NOTHING: its
  /// rows are the colour edit list ([ColourEditRows]), open while any of
  /// them can run. The pill opens them under the head with their heading
  /// ([TimelineBarMenus.colourEdit]); a press menu one level down beside it.
  ///
  /// ✅I-8-Q3/Q4 (유저 2026-08-27): 「그걸 하나의 버튼으로 넣어서
  /// 앵커팝오버로 열리도록 … 색 편집 버튼이란 느낌? 그 안에 색관련
  /// 편집버튼 존재하는느낌」. 🗣️I-188-Q5 (유저 2026-12-03): 「셋 다 넣는다」
  /// — the press menu takes it too.
  ///
  /// ⚠️Dark, it carries no list: a row with a second level opens it on a
  /// touch whatever its gate (`showPanelFlyout` — a finger has no hover),
  /// so a head that may not open has none to open.
  PillButton colourEditButton(BuildContext context) {
    final opens = session.pixelVerbs.canOpenColourEdit;
    final list = ColourEditRows(session);
    return PillButton(
      PanelFlyoutItem(
        keyValue: 'shared-colour-edit-button',
        label: AppText.strings.tlSharedColourEdit,
        icon: Icons.palette_outlined,
        enabled: opens,
        submenuBuilder: opens ? () => list.rows(context) : null,
        onSubmenuDismissed: list.closed,
      ),
    );
  }

  /// The shared pill's ▲▼◀▶, right of 색 편집 — 🗣️I-239 (유저 2027-01-02):
  /// 「편집버튼의 색편집버튼 오른쪽에 상하좌우 버튼 추가. 동작은 선택도구
  /// 사용시 등장하는 알약의 오른쪽 1px밀기등과 버튼 법 통일」.
  List<PillButton> nudgeButtons(BuildContext context) => [
    for (final row in selectionNudgeRows(
      keyPrefix: 'shared',
      nudge: session.pixelVerbs.canNudge
          ? (way) => unawaited(pressSelectionNudge(context, session, way))
          : null,
    ))
      PillButton(row),
  ];

  /// The frame pill's push and pull (design D): the rigid shove a drag used
  /// to do, aimed — at the live selection's rows, or with none at the row
  /// the panel stands on ([ToolbarPanelContext.shiftCurrentRow]) at the
  /// current cell. One pair for both axes and both panels.
  /// 🗣️I-188-Q5 (유저 2026-12-03): 「셋 다 넣는다」 — the press menu lists
  /// them as these rows.
  List<PillButton> shiftButtons() {
    final shift = session.blockShift;
    final currentRow = panel.shiftCurrentRow;
    return [
      PillButton(
        PanelFlyoutItem(
          keyValue: 'push-blocks-button',
          label: AppText.strings.tlPush,
          shortcuts: const [EditorActionIds.timelinePushBlocks],
          icon: editorActionIcon(EditorActionIds.timelinePushBlocks),
          enabled: shift.canPushBlocks(currentRow: currentRow),
          onSelected: () => shift.pushBlocks(1, currentRow: currentRow),
        ),
      ),
      PillButton(
        PanelFlyoutItem(
          keyValue: 'pull-blocks-button',
          label: AppText.strings.tlPull,
          shortcuts: const [EditorActionIds.timelinePullBlocks],
          icon: editorActionIcon(EditorActionIds.timelinePullBlocks),
          enabled: shift.canPullBlocks(currentRow: currentRow),
          onSelected: () => shift.pullBlocks(1, currentRow: currentRow),
        ),
      ),
    ];
  }

  /// The layer pill's `＋`: a head that RUNS NOTHING — it opens the list of
  /// every kind the panel can add ([TimelineBarMenus.addLayer]).
  ///
  /// 🗣️유저 2026-12-24 (I-228-Q1): 「레이어추가의 오른쪽 펼치기버튼 없애고,
  /// 기존 새 레이어 버튼의 동작을 레이어 추가 펼치기버튼으로 교체. 그거누르면
  /// 무슨 레이어 추가할지 정하는식으로. 레이어에만 추가펼치기버튼있는게
  /// 별로여서」. ↩️It added one kind on the press (⑥, 2026-08-12) with a
  /// caret beside it for the rest (T27, 2026-08-14). The Add Layer KEY still
  /// adds that one kind, and is shown on its row of the list: a button wears
  /// the key that presses it, and none presses this one.
  PillButton addLayerButton() => PillButton(
    PanelFlyoutItem(
      keyValue: 'timeline-toolbar-add-layer-button',
      label: editorActionLabel(EditorActionIds.layerAdd),
      submenuBuilder: TimelineBarMenus(
        session: session,
        panel: panel,
      ).addLayer,
      // The pill paints it as an add (accent); a menu row as its peers.
      icon: editorActionIcon(EditorActionIds.layerAdd),
    ),
    accent: true,
  );

  /// The frame pill's first group: ＋ · × · ○ · ● · 블록 마커.
  ///
  /// ↩️이름 앞자리 0 제거 ended it (I-206, 12-09), and 프레임 자동 생성 and the ●
  /// every n koma stood among them, until the user moved each into the
  /// 「프레임」 button's list ([TimelineBarMenus.frame], 12-10 · F-732).
  List<PillButton> frameMakeButtons() => [
    newFrameButton(),
    blankButton(),
    ...markButtons(),
    markerButton(),
  ];

  /// ⛔NO list on this `＋`: it makes ONE thing, in the place you are
  /// standing.
  ///
  /// 🗣️I-58 (유저 2026-10-18): 「컷 추가버튼은 새 컷이고 레이어는 레이어
  /// 추가고 프레임은 추가임 … 통일」 — the ＋ × ● wear their actions'
  /// names, as the cut's and the layer's ＋ do (I-40). ↩️Each had a string
  /// of its own. The film verbs ship unbound; naming the action is what
  /// shows a key the day one is recorded for it.
  ///
  /// ⑬: the panel's own creation — standing on the storyboard's transition
  /// row, `＋` makes a span, that row's only creation verb.
  PillButton newFrameButton() => PillButton(
    PanelFlyoutItem(
      keyValue: 'new-frame-button',
      label: editorActionLabel(EditorActionIds.frameNewDrawing),
      shortcuts: const [EditorActionIds.frameNewDrawing],
      icon: editorActionIcon(EditorActionIds.frameNewDrawing),
      enabled: panel.canCreateInstance,
      onSelected: panel.createInstance,
    ),
    accent: true,
  );

  /// The × — 비우기 (I-58: the user's name for it).
  PillButton blankButton() => _action(
    'blank-exposure-button',
    EditorActionIds.frameBlankExposure,
    panel.canBlankExposure ? panel.blankExposure : null,
  );

  /// 🗣️I-130 (유저 2026-10-25): 「기존 중간나누기 버튼 왼쪽에 중간나누기
  /// 마크1 버튼 신설」 — ○ mark 1, then ● mark 2.
  List<PillButton> markButtons() => [
    for (final (mark, key) in const [
      (InbetweenMark.one, 'toggle-mark-one-button'),
      (InbetweenMark.two, 'toggle-mark-button'),
    ])
      _action(
        key,
        markToggleActionOf(mark),
        panel.canToggleMark ? () => panel.toggleMark(mark) : null,
      ),
  ];

  /// 🗣️I-186 (유저 2026-12-01): 「중간나누기 자동지정버튼 오른쪽에 마크버튼」,
  /// and 「마커버튼오른쪽에 펼치는 버튼 있어서 마커의 색 바꿀수있게하도록.
  /// 기본값은 룰러랑 동일하게 노랑」 — the caret the ＋ wears beside it
  /// (`StrapIconButton`, 유저 확정 08-14), listing the ruler markers' six.
  ///
  /// 🗣️I-186 (유저 2026-12-06, on the build): 「블록 마커 아이콘, 색을 골라진
  /// 색으로 바꿀수있나? 외곽라인없이 바탕색만 존재하는 실제 마커 아이콘처럼」 —
  /// the filled bookmark, in the colour the caret picked.
  PillButton markerButton() {
    final picked = AppFrameCountSettings.settings.value.blockMarkerColor;
    return PillButton(
      PanelFlyoutItem(
        keyValue: 'block-marker-button',
        label: editorActionLabel(EditorActionIds.frameBlockMarker),
        shortcuts: const [EditorActionIds.frameBlockMarker],
        icon: editorActionIcon(EditorActionIds.frameBlockMarker),
        ink: rulerMarkerRibbon(picked),
        enabled: panel.canToggleMarker,
        onSelected: panel.toggleMarker,
        submenuBuilder: () => [
          for (final color in RulerMarkerColor.values)
            PanelFlyoutItem(
              keyValue: 'block-marker-color-${color.name}',
              label: markerColorName(AppText.strings, color),
              swatch: PanelFlyoutSwatch(rulerMarkerRibbon(color)),
              selected: color == picked,
              onSelected: () => session.appSettings.setFrameCountSettings(
                AppFrameCountSettings.settings.value.copyWith(
                  blockMarkerColor: color,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Comma set (UI-R17 #7, TVP-style): the current block — or the whole
  /// selection, packed — takes the pressed exposure outright; N asks for a
  /// count. Shortcuts 1-5. [context] is where N's window opens.
  ///
  /// B8: the press lands on THE PANEL's block — the timeline's
  /// selection-or-current, or the storyboard's block under the cursor
  /// (컷블록 위 4 = 컷길이 4), one rule per panel for every block kind.
  List<PillButton> commaButtons(BuildContext context) => [
    for (var comma = 1; comma <= 4; comma += 1)
      PillButton(
        PanelFlyoutItem(
          keyValue: 'set-comma-$comma-button',
          label: AppText.strings.tlSetCommaTemplate.replaceAll(
            '{n}',
            '$comma',
          ),
          shortcuts: [
            const [
              EditorActionIds.timelineComma1,
              EditorActionIds.timelineComma2,
              EditorActionIds.timelineComma3,
              EditorActionIds.timelineComma4,
            ][comma - 1],
          ],
          enabled: panel.canSetComma,
          onSelected: () => panel.setComma(comma),
        ),
        face: '$comma',
      ),
    PillButton(
      PanelFlyoutItem(
        keyValue: 'set-comma-n-button',
        label: AppText.strings.tlSetCommasN,
        shortcuts: const [EditorActionIds.timelineCommaN],
        enabled: panel.canSetComma,
        onSelected: () => unawaited(
          showTimelineCommaCountDialog(context, session, panel: panel),
        ),
      ),
      face: 'N',
    ),
  ];
}
