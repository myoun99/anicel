import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../models/canvas_size.dart';
import '../models/cut.dart';
import '../models/cut_metadata.dart';
import '../models/timeline_coverage.dart' show TimelineBlockEdge;
import 'cut/cut_note_dialog.dart';
import 'dialogs/cut_settings_window.dart';
import 'editor_command_actions.dart';
import 'dialogs/app_progress_dialog.dart' show AppWaitWindow;
import 'dialogs/behind_the_wait_window.dart';
import 'dialogs/dialog_verb.dart';
import 'dialogs/canvas_size_dialog.dart';
import 'dialogs/new_cut_dialog.dart';
import 'dialogs/unread_cel_window.dart' show takePastAnUnreadPicture;
import 'editor_session_manager.dart';
import 'session/canvas_adjust.dart';
import 'shortcuts/editor_action_icons.dart' show editorActionIcon;
import 'shortcuts/editor_action_registry.dart';
import 'shortcuts/editor_shortcut_scope.dart';
import 'text/app_strings.dart';
import 'timeline/layer_name_commands.dart' show renameActiveCutWithDialog;
import 'timeline/frame_count_window.dart' show askFrameCount;
import 'timeline/pill_button.dart';
import 'timeline/timeline_frame_range_policy.dart' show timelineDurationLabel;
import 'widgets/command_pill.dart';
import 'widgets/panel_flyout.dart';
import 'timeline/layer_label_controls.dart'
    show layerMarkFlyoutEntries, layerMarkSwatch;

/// The CUT pill, mounted IDENTICALLY on the timeline and storyboard bars.
///
/// One of the bar's four nouns ([CommandPill]): the name cell writes 「컷」
/// and opens the full cut command set, and the one verb outside the menu is
/// `＋`, which makes a cut. The cut used to be folded into the layer group
/// as "행"; the user split it back out because 「오히려 나누는 게 알기 쉬울
/// 것 같아서」.
///
/// ⚠️The pill is mounted on BOTH bars but cut editing is a storyboard job
/// (유저 2026-08-13: 「컷 편집은 스토리보드패널에서 하는거고」) — this pill
/// rides the timeline 「일단 통일성으로」. That is why the shared delete not
/// reaching a cut from the timeline is the intended shape rather than a hole.
///
/// Its dialog flows (rename/note/settings/canvas size) are free functions of
/// this file, so both hosts — and a key — share the wiring; menu item keys
/// reuse the retired buttons' key strings so tests only gain a menu-open
/// tap.
class CutCommandGroup extends StatefulWidget {
  const CutCommandGroup({super.key, required this.session});

  final EditorSessionManager session;

  @override
  State<CutCommandGroup> createState() => _CutCommandGroupState();
}

/// 「컷 메모」 is the memo on the timesheet's FIRST page — F-301-Q1 (유저
/// 2026-10-08): 「봉투와 「컷 메모」 창은 1쪽 메모 … 구조만 통일하면됨」.
Future<void> _editActiveCutNote(
  BuildContext context,
  EditorSessionManager session,
) => askAboutThenCommit<String, String>(
  context,
  session.cutVerbs.activeCutNoteOf(0),
  dialog: (note) => CutNoteDialog(initialNote: note),
  commit: (note) => session.cutVerbs.updateActiveCutNote(page: 0, note: note),
);

/// 컷 설정 on the cuts the pick is about — the range's, or the active cut
/// ([CutVerbs.addressedCutIds], as the 색 라벨 beside it).
Future<void> _editCutSettings(
  BuildContext context,
  EditorSessionManager session,
) => askAboutThenCommit<CutMetadata, CutSettingsSave>(
  context,
  session.cutVerbs.addressedCutMetadata,
  dialog: (cut) => CutSettingsWindow(cut: cut),
  commit: (save) => session.cutVerbs.saveAddressedCutSettings(
    save.names,
    openFolds: save.openFolds,
  ),
);

Future<void> _resizeActiveCutCanvas(
  BuildContext context,
  EditorSessionManager session,
) => askAboutThenCommit<Cut, CanvasResizeRequest>(
  context,
  // The cuts the pick is about, opened on the first as 컷 설정 is
  // ([CutVerbs.addressedCut]) — none in the gap state.
  session.cutVerbs.addressedCut,
  dialog: (cut) => CanvasSizeDialog(
    initialSize: cut.canvasSize,
    onAdjustOnCanvas: () => session.canvasAdjust.begin(
      CanvasEdgesDraft.of(cut.id, cut.canvasSize),
    ),
  ),
  commit: (request) => resizeBehindTheWaitWindow(
    context,
    () => session.cutVerbs.resizeActiveCutCanvas(
      request.size,
      anchor: request.anchor,
      fit: request.fit,
    ),
    title: AppText.strings.canvasSizeTitle,
    ahead: (report) => session.cutVerbs.resizeActiveCutCanvasAhead(
      request.size,
      anchor: request.anchor,
      fit: request.fit,
      report: report,
    ),
  ),
);

/// Lands what is adjusted on the canvas. A canvas (I-79): the size its
/// edges make, the picture moved by the edges pulled out on the left and the
/// top — behind the same wait window as a size typed into the window. The
/// camera's frame (I-80): the project camera takes its size, as the camera
/// size window's 적용 gives it.
Future<void> landCanvasAdjust(
  BuildContext context,
  EditorSessionManager session,
) async {
  final adjust = session.canvasAdjust;
  if (!adjust.isOpenOn(session.activeCutOrNull?.id)) {
    adjust.end();
    return;
  }
  switch (adjust.draft) {
    case CameraSizeDraft(:final size):
      session.camera.setProjectCameraSize(size);
      adjust.end();
    case CanvasEdgesDraft(:final size, :final contentOffset, :final fit):
      await resizeBehindTheWaitWindow(
        context,
        () {
          session.cutVerbs.placeActiveCutCanvas(
            size,
            contentOffset: contentOffset,
            fit: fit,
          );
          adjust.end();
        },
        title: AppText.strings.canvasSizeTitle,
        ahead: (report) => session.cutVerbs.placeActiveCutCanvasAhead(
          size,
          contentOffset: contentOffset,
          fit: fit,
          report: report,
        ),
      );
    case null:
      return;
  }
}

/// What the cut pill's ＋ does when pressed — open the new cut window
/// ([NewCutDialog]) and make the cut it confirms where the ＋ stands — or
/// null where it has no place to put one ([CutPlacement.canCreateCut],
/// #18): the button and its key read this one answer.
///
/// 🗣️F-455 (유저 2026-10-23): 「컷 종류버튼의 새 컷은 +버튼이랑 겹치니
/// 삭제 … 종류버튼에 들어갈거 없으니 잠정적으로 삭제. 필요해질때 다시 만듬」
/// — the ＋ wears no band. ↩️Its band offered 새 컷 (the ＋'s own verb a
/// second time) and 겸용컷 만들기, which went to [cutMenuEntries].
VoidCallback? newCutPress(
  BuildContext context,
  EditorSessionManager session,
) => session.cutPlacement.canCreateCut
    ? () => unawaited(_askNewCut(context, session))
    : null;

/// The window offers the cut [CutVerbs.createCut] makes unasked — its name
/// where it lands, the open cut's canvas — and the cut is made as the window
/// leaves it.
Future<void> _askNewCut(BuildContext context, EditorSessionManager session) {
  final planned = session.cutVerbs.plannedNewCut;
  var size = planned?.canvasSize;
  return askAboutThenCommit<Cut, String>(
    context,
    planned,
    dialog: (cut) => NewCutDialog(
      initialName: cut.name,
      initialSize: cut.canvasSize,
      onSizeChanged: (typed) => size = typed,
    ),
    commit: (name) =>
        session.cutVerbs.createCut(name: name, canvasSize: size),
  );
}

/// The same window for a 겸용 cut of the active cut (🗣️I-100-Q1): the name
/// [CutVerbs.createLinkedCutFromActiveCut] gives it unasked, over the
/// active cut's canvas, which it keeps.
Future<void> _askLinkedCut(
  BuildContext context,
  EditorSessionManager session,
) => switch (session.activeCutOrNull) {
  final activeCut? when activeCut.holdsUnreadRows => refuseForUnreadRows(
    context,
  ),
  _ => _askNamedLinkedCut(context, session),
};

Future<void> _askNamedLinkedCut(
  BuildContext context,
  EditorSessionManager session,
) => askAboutThenCommit<({String name, CanvasSize canvasSize}), String>(
  context,
  session.cutVerbs.plannedLinkedCut,
  dialog: (planned) => NewCutDialog(
    action: EditorActionIds.cutCreateLinked,
    initialName: planned.name,
    initialSize: planned.canvasSize,
    onSizeChanged: null,
  ),
  commit: (name) => session.cutVerbs.createLinkedCutFromActiveCut(name: name),
);

/// The cut pill's menu as it opens. [context] is where a row's window opens
/// from — the pill's, or the shell's when a key presses the row.
///
/// 🗣️I-40 (유저 2026-09-18): 「버튼 전수감사해서 숏컷리스트에 등록. 타임라인
/// 버튼같은거나」 — every row here IS an action: it wears that action's
/// name, names the action for its key, and a key presses the row itself
/// ([pressFlyoutRow]). ⛔So this list is a function, not a method of the
/// pill's state: the shell builds the same rows to press one.
///
/// ⛔🗣️F-455 (유저 2026-10-23) took five rows out:
/// - 컷 이름 변경 — 「공용알약꺼 쓰거나 더블클릭으로 되니 삭제」 (↩️back since
///   I-154, below);
/// - 컷 복제 — 「공용알약에 복제 버튼 만들고 … 컷복제 삭제」;
/// - 컷 왼쪽/오른쪽으로 — 「필요시 공용알약에서 구현할것임」;
/// - 카메라 AE 키프레임 복사 — 「다른 카드에서 선택한 행 ae복사(애니메이션
///   행의 경우 트랜스폼이나 노출같은거 다 포함해서)로 폭넓게 구현할것임」.
List<PanelFlyoutEntry> cutMenuEntries(
  BuildContext context,
  EditorSessionManager session,
) {
  return [
    // ↩️🗣️I-154 (유저 2026-11-04): 「컷 버튼에 이름변경 … 추가. 역시 있는게
    // 나을거같음」 — the row F-455 took out, back at the head.
    PanelFlyoutItem(
      keyValue: 'rename-cut-button',
      label: editorActionLabel(EditorActionIds.cutRename),
      shortcuts: const [EditorActionIds.cutRename],
      icon: editorActionIcon(EditorActionIds.cutRename),
      onSelected: () =>
          unawaited(renameActiveCutWithDialog(context, session)),
    ),
    PanelFlyoutItem(
      keyValue: 'edit-cut-note-button',
      label: editorActionLabel(EditorActionIds.cutEditNote),
      shortcuts: const [EditorActionIds.cutEditNote],
      icon: editorActionIcon(EditorActionIds.cutEditNote),
      onSelected: () => unawaited(_editActiveCutNote(context, session)),
    ),
    // 🗣️유저 2026-09-26: 「색라벨 정하는건 블록마다 다른거니까 컷버튼안에
    // 있다던가. 선택범위 한상태로 조작가능한거 물론이고」 — THE label list
    // ([layerMarkFlyoutEntries], its third trigger after the rail chip and
    // the export window), aimed at the cuts the pick is about: the range's,
    // or the active cut ([CutVerbs.addressedCutIds]).
    // (No action: this row runs nothing — it opens the list of labels.)
    PanelFlyoutItem(
      keyValue: 'cut-mark-button',
      label: AppText.strings.tlLayerMark,
      swatch: PanelFlyoutSwatch(
        layerMarkSwatch(session.cutVerbs.addressedCutMark),
      ),
      submenuBuilder: () => layerMarkFlyoutEntries(
        onSelected: session.cutVerbs.setAddressedCutMark,
      ),
    ),
    PanelFlyoutItem(
      keyValue: 'cut-settings-button',
      label: editorActionLabel(EditorActionIds.cutSettings),
      shortcuts: const [EditorActionIds.cutSettings],
      icon: editorActionIcon(EditorActionIds.cutSettings),
      onSelected: () => unawaited(_editCutSettings(context, session)),
    ),
    _endLineItem(context, session),
    // ↩️It wore the window's title, 「Canvas size」; it wears its action's
    // name, as every row does.
    PanelFlyoutItem(
      keyValue: 'resize-cut-canvas-button',
      label: editorActionLabel(EditorActionIds.cutCanvasSize),
      shortcuts: const [EditorActionIds.cutCanvasSize],
      icon: editorActionIcon(EditorActionIds.cutCanvasSize),
      onSelected: () =>
          unawaited(_resizeActiveCutCanvas(context, session)),
    ),
    const PanelFlyoutDivider(),
    // 겸용컷: same pictures, own timing — 🗣️F-455: 「종류버튼의 겸용컷
    // 만들기는 컷 버튼으로 옮김. 겸용컷 변환 위」. ↩️It stood in the ＋'s
    // band, beside the other ways of making a cut.
    PanelFlyoutItem(
      keyValue: 'add-cut-create-linked',
      label: editorActionLabel(EditorActionIds.cutCreateLinked),
      shortcuts: const [EditorActionIds.cutCreateLinked],
      icon: editorActionIcon(EditorActionIds.cutCreateLinked),
      enabled: session.activeCutOrNull != null,
      onSelected: () => unawaited(_askLinkedCut(context, session)),
    ),
    PanelFlyoutItem(
      keyValue: 'convert-cut-to-linked-button',
      label: editorActionLabel(EditorActionIds.cutConvertLinked),
      shortcuts: const [EditorActionIds.cutConvertLinked],
      icon: editorActionIcon(EditorActionIds.cutConvertLinked),
      enabled: canConvertActiveCutToLinked(session),
      onSelected: () =>
          unawaited(showConvertActiveCutToLinked(context, session)),
    ),
    const PanelFlyoutDivider(),
    // 🗣️I-227 (유저 2026-12-16): 「버튼 두개있고 … 컷을 새 프로젝트로 분리
    // (컷 전부 한 프로젝트) · 컷을 새 프로젝트로 분리 (컷마다 한 프로젝트)」 —
    // the cuts in hand, as the pill's other cut verbs take them.
    for (final (id, oneEach) in const [
      (EditorActionIds.cutSplitIntoOneProject, false),
      (EditorActionIds.cutSplitEachIntoAProject, true),
    ])
      PanelFlyoutItem(
        keyValue: '$id-button',
        label: editorActionLabel(id),
        shortcuts: [id],
        icon: editorActionIcon(id),
        enabled: session.cutsIntoNewProjects.canSplit,
        onSelected: () => unawaited(
          splitCutsInHand(context, session, id, oneEach: oneEach),
        ),
      ),
    // NO push/pull here any more: it is ONE verb aimed at whatever is
    // selected, so it lives as ONE button pair on the rail's toolbar
    // (TimelineShiftButtons) rather than a cut-flavoured copy in this
    // menu. The cut axis is still what it commits when a cut row is what
    // the selection is on.
    //
    // ⛔The cut DELETE is in NEITHER place now. It left this menu for the
    // pill (① 유저 2026-08-12), and left the pill for the one shared
    // delete (T24 유저 2026-08-13) — see the build method for why the
    // objection that kept it there expired.
  ];
}

/// The cuts in hand split out into new projects (I-227) behind the app's
/// wait window, under [actionId]'s name — refused, as a copy is, where one
/// holds a row this build has no word for.
///
/// 🚨A picture of theirs that would not read this moment stops the split
/// before a project is made (their pictures are thawed first,
/// [CutsIntoNewProjects.split]), and is asked of
/// ([takePastAnUnreadPicture] — -Q3 a: 취소 · 다시 읽기, split anew once
/// it reads). ↩️It threw past the window, said to no one.
Future<void> splitCutsInHand(
  BuildContext context,
  EditorSessionManager session,
  String actionId, {
  required bool oneEach,
}) {
  final split = session.cutsIntoNewProjects;
  if (split.handHoldsUnreadRows) {
    return refuseForUnreadRows(context);
  }
  return takePastAnUnreadPicture(
    context,
    () => AppWaitWindow.working(editorActionLabel(actionId)).standBehind<void>(
      context,
      (report) => split.split(oneEach: oneEach, report: report),
    ),
    unread: session.unreadPictures,
  );
}

/// The active cut's END LINE, asked in a window: where the cut's length
/// ends, given as every length is given ([askFrameCount] — the bare count,
/// or its seconds and its koma, I-24), the window opening on where it
/// stands. Dark with no cut active (gap parking), in its place.
///
/// 🗣️F-633 (유저 2026-12-01): 「컷버튼의 엔드라인 조정버튼, 이건 리스트안
/// 바로적용버튼이 아니라 확실하게 버튼으로 해서 변경창 띄워서 변경하게하도록.
/// N코마로 설정 창 최대한 재사용하면서.」 — the N commas' own window.
/// ↩️It was a number in the row, dragged, stepped or typed on its pencil's
/// number pad and applied as it moved (H105).
///
/// 🗣️H105 (유저 2026-11-30): 「엔드라인을 숫자로 직접 변경할수있게. 컷 버튼
/// 안」. What it writes is the line's own drag ([EdgeDragVerbs
/// .beginCutEdgeDrag] on the cut's end): one undo, and every end line —
/// the ruler's, the frames', the sheet's — follows it, as it follows the
/// line dragged.
PanelFlyoutItem _endLineItem(
  BuildContext context,
  EditorSessionManager session,
) => PanelFlyoutItem(
  keyValue: 'cut-end-line-button',
  label: editorActionLabel(EditorActionIds.cutEndLine),
  shortcuts: const [EditorActionIds.cutEndLine],
  icon: editorActionIcon(EditorActionIds.cutEndLine),
  readout: _endLineReadout(session),
  enabled: session.activeCutOrNull != null,
  onSelected: () => unawaited(_askEndLine(context, session)),
);

/// The active cut's end line as every length reads
/// ([timelineDurationLabel]): the bare count, or under the ruler's seconds
/// view its seconds+koma — what the window opens on, read at the row's end.
/// ⚠️Mine: none with no cut active, where the row is dark and the window
/// has nothing to open on.
///
/// 🗣️F-633-Q1 (유저 2026-12-01, b): 「보인다 — 줄 끝에 읽기 전용 숫자」 ·
/// 「표시방식은 지금대로 초+코마 표시버튼의 상태를 따름. 아무튼 읽기전용」.
String? _endLineReadout(EditorSessionManager session) {
  final cut = session.activeCutOrNull;
  return cut == null
      ? null
      : timelineDurationLabel(
          cut.duration,
          showSeconds: session.panelViews.rulerView.value.seconds,
          countingBase: session.projectSettings.projectFrameRate.countingBase,
        );
}

/// The active cut's end line asked for, and moved there by the line's
/// own drag.
Future<void> _askEndLine(
  BuildContext context,
  EditorSessionManager session,
) async {
  final cut = session.activeCutOrNull;
  if (cut == null) {
    return;
  }
  final end = await askFrameCount(
    context,
    session,
    keyPrefix: 'cut-end-line',
    title: AppText.strings.cutEndLine,
    titleIcon: editorActionIcon(EditorActionIds.cutEndLine)!,
    initialCount: cut.duration,
  );
  if (end == null ||
      end < 1 ||
      !session.edgeDrag.beginCutEdgeDrag(
        cutId: cut.id,
        edge: TimelineBlockEdge.end,
      )) {
    return;
  }
  session.edgeDrag.updateCutEdgeDrag(end - cut.duration);
  session.edgeDrag.endCutEdgeDrag();
}

/// The cut pill's `＋`, as the row it is (🗣️I-188 — [PillButton]): the
/// pill draws it, and a cut's press menu lists it.
///
/// #18 — the button reads the SAME sentence the verb runs on
/// ([CutPlacement.cutCreationPlan], the T25 law). The bare tear-off before
/// this could never go null, so the button lit in exactly the states where
/// pressing it did something other than it promised — a gap press appended
/// at the track's end, and the frame buttons lit for that far-away cut.
/// (The ＋-accent source contract reads a ±320-char window around the glyph
/// constant — prose between it and its `accent:` pushes the answer out of
/// the window, and the constant's literal name inside a comment is a match
/// of its own. So the prose stands here, above the row.)
PillButton newCutButton(BuildContext context, EditorSessionManager session) {
  final press = newCutPress(context, session);
  return PillButton(
    PanelFlyoutItem(
      keyValue: 'new-cut-button',
      // 🗣️I-40: this button IS the New cut action's entrance, so it wears
      // that action's name and shows its key (I-19). No band ([newCutPress]
      // has why). `add` and not `add_photo_alternate`: which noun it adds
      // is what the pill around it says, and 「＋가 있는 모든 곳」 wears the
      // same glyph (유저 확정).
      label: editorActionLabel(EditorActionIds.cutNew),
      shortcuts: const [EditorActionIds.cutNew],
      icon: editorActionIcon(EditorActionIds.cutNew),
      enabled: press != null,
      onSelected: press,
    ),
    accent: true,
  );
}

class _CutCommandGroupState extends State<CutCommandGroup> {
  EditorSessionManager get session => widget.session;

  /// Baked whole, as the layer pill is, in the one zone it lays on its sheet
  /// ([CommandPill.bakedWhole]). ↩️In TWO zones round the cut's name
  /// ([CommandGroupZone]) from F-463 ④: the name ticked, and a tick layer
  /// inside a bake kept the pill from baking (`panel_static_raster_test`).
  /// The name stands at the head of the bar's right group since F-491
  /// (`TimelineViewCluster`) — the conte panel's; the timeline panel's legend
  /// heading since I-154 (`cutListButton`).
  @override
  Widget build(BuildContext context) {
    return CommandPill.bakedWhole(
      head: PillNameCell(
        keyValue: 'cut-menu-button',
        label: AppText.strings.tlCut,
        tooltip: AppText.strings.cutCommands,
        entriesBuilder: () => cutMenuEntries(context, session),
      ),
      children: _verbs(),
    );
  }

  /// The pill's verbs after the name.
  List<Widget> _verbs() => [
    const PillDivider(),
    // The ＋, as the row a press menu lists too (I-188).
    newCutButton(context, session).strap(),
    // ⛔THE CUT DELETE IS GONE (T24, 유저 2026-08-13: 「컷알약 삭제버튼
    // 일단 삭제. 공통버튼에 존재하니까」). ⑰'s one delete has it.
    //
    // This button was kept back once, and the reason is worth keeping
    // because it is the reason that expired rather than a reason that
    // was wrong: the shared delete reaches a cut through a cut
    // SELECTION, the cut axis lives only on the storyboard, so removing
    // this would leave the timeline unable to delete a cut at all — the
    // same mistake as pulling the layer delete before ⑨ built row
    // selection.
    //
    // 유저 2026-08-13 retired the premise, not the reasoning: 「타임라인
    // 에서 컷 선택은 못해도되. 할필요도없어. **컷 편집은 스토리보드
    // 패널에서 하는거고**」 — and the cut pill itself is only here 「일단
    // 통일성으로」. A capability the timeline is not supposed to have is
    // not a capability the timeline loses.
  ];
}
