import 'dart:async' show FutureOr;

import 'package:flutter/material.dart';

import '../../models/audio_clip.dart' show AudioClip;
import '../../models/camera_instruction.dart';
import '../../models/cut.dart' show Cut;
import '../../models/cut_id.dart';
import '../../models/pill_subject.dart';
import '../../models/frame.dart' show Frame;
import '../../models/frame_id.dart';
import '../../models/layer.dart' show Layer;
import '../../models/layer_kind.dart';
import '../../models/property_track.dart' show KeySidesEdit, KeyTypePick;
import '../../models/layer_id.dart';
import '../../models/names_used.dart';
import '../../models/dialogue_reading.dart';
import '../../models/se_dialogue_spacing.dart';
import '../../models/se_line_type.dart';
import '../../models/timeline_coverage.dart'
    show TimelineDrawingBlock, coveringDrawingBlockAt;
import '../../services/project_lookup.dart' show layerAnywhereOrNull;
import '../conte/conte_words_window.dart' show editConteWordsStoodOn;
import '../editor_command_actions.dart' show createActiveInstance;
import '../dialogs/dialog_verb.dart';
import '../dialogs/frame_name_conflict_dialog.dart';
import '../dialogs/instruction_event_dialog.dart';
import '../dialogs/instruction_set_editor_dialog.dart';
import '../dialogs/rename_frame_dialog.dart';
import '../dialogs/se_instance_dialog.dart';
import '../dialogs/start_number_window.dart';
import '../editor_session_manager.dart';
import '../session/block_naming.dart'
    show AutoNameCuts, AutoNameFrames, AutoNamePlan;
import '../session/se_entries.dart' show SeLineAt;
import '../text/app_strings.dart';
import '../text/place_lines.dart' show drawingPlaceLines, rowPlaceLines;
import 'key_choice_row.dart' show KeyChoiceRow, KeyPathRow;
import 'key_sides_rows.dart' show KeySidesRows;
import 'layer_name_commands.dart'
    show renameActiveCutWithDialog, renameActiveLayerWithDialog;
import 'toolbar_panel_context.dart'
    show
        StoryboardEditConteWords,
        StoryboardEditCut,
        StoryboardEditLaneKey,
        StoryboardEditRows,
        StoryboardEditSeEntry,
        StoryboardEditTimelineCells,
        StoryboardEditTransitionSpan,
        StoryboardToolbarPanelContext,
        ToolbarPanelContext;

/// THE instance editor, in one place: what a double-tap on a cell opens, and
/// what the frame pill's `Edit Instance` opens at the playhead.
///
/// Free functions because BOTH frame panels' bars carry that entry now
/// (2026-08-10). They were private methods of the timeline's host — the panel
/// that grew them first — and the storyboard had to pass null and grey the
/// entry out because there was no way to reach them. Nothing in the dispatch
/// is about the timeline: it asks what row you are standing on and what kind
/// of layer owns it, which are session questions.
///
/// [previewAxis] is the one thing a HOST still decides: the miniature inside
/// the instruction dialog follows the surface's own orientation.
Future<void> activateCellEditor(
  BuildContext context,
  EditorSessionManager session, {
  required LayerId layerId,
  required int frameIndex,
  Axis previewAxis = Axis.horizontal,
}) async {
  final layer = session.activeLayer;
  if (layer == null || layer.id != layerId) {
    return;
  }
  // Pin the EDITING selection to the tapped cell: during playback the tap's
  // select routes to the playback clock and leaves the editing playhead
  // parked elsewhere — every editor below reads/writes selectedFrame, and a
  // stale playhead made the dialog edit the wrong cell.
  if (frameIndex >= 0 && session.currentFrameIndex != frameIndex) {
    session.selectFrameIndex(frameIndex);
  }
  // A LANE row's instance is its KEY. Asked BEFORE the kind switch, because
  // "which row am I standing on" is a different question from "what kind of
  // layer owns it" — a drawing row standing on its Rotation lane would
  // otherwise rename the frame, which is the row's cell and not the thing
  // under the cursor at all.
  //
  // ⚠️And a lane cell with NO key has no instance: the answer is nothing,
  // not the owner's cel, which is where this used to fall through to. The
  // camera row answers here too — it IS its transform header (F-17), and
  // the lane verbs say so.
  if (session.laneVerbs.laneVerbRange != null) {
    if (session.laneVerbs.canNameLaneKeys) {
      await _renameLaneKey(context, session);
    }
    return;
  }
  switch (layer.kind) {
    case LayerKind.se:
      await _editSeLabel(context, session);
    case LayerKind.instruction:
      await _editInstructionEvent(
        context,
        session,
        layerId,
        frameIndex,
        previewAxis,
      );
    case LayerKind.camera:
      // 🗣️F-17 (유저 2026-09-01): 「카메라레이어 헤더에서 편집작동시키면
      // 아직도 카메라 키 창 뜸. 이거 없애라고. 공통창 키 이름변경 창
      // 뜨게하라고. 다른 fx헤더에서 그렇게 뜨잖아」. The camera row's
      // instance is its KEY, answered by the lane branch above through the
      // common window; this arm is reached only under a cell band holding
      // more than the camera, which claims the press as cells.
      break;
    case LayerKind.folder:
    case LayerKind.adjustment:
    case LayerKind.unread:
      // A folder's band is the members' aggregate, an adjustment's and an
      // unread row's empty: none has a cell of its own to edit. A folder's
      // and an adjustment's work lives in the twirl-down.
      break;
    case LayerKind.transition:
      // 🚨The cut view OPENS the span its mark shows (유저 2026-09-25,
      // transition-row-open-in-the-cut: 「편집은 동일하게 타임라인에서 다
      // 할수있고, 원본 데이터는 글로벌에서 가지고있음」 — the 08-09 「컷
      // 타임라인은 보여주기만」 law is reversed for editing). The door is the
      // storyboard's own, on the GLOBAL span the projection drew here — for
      // every mark but an O.L's, which stays the storyboard's (유저
      // 2026-09-26).
      //
      // ⚠️This function dispatches on the CUT's drawing target; the
      // storyboard rail's standing row is separate state (user 2026-07-27),
      // so the storyboard host reaches the same door off `selectedRow`.
      final start = session.transitions.transitionSpanStartEditableInCutAt(
        frameIndex < 0 ? session.currentFrameIndex : frameIndex,
      );
      if (start != null) {
        await editTransitionSpanInstance(
          context,
          session,
          globalFrame: start,
          previewAxis: previewAxis,
        );
      }
    case LayerKind.animation || LayerKind.storyboard || LayerKind.image:
      await _renameSelectedFrame(context, session);
  }
}

/// 🚨★★★I-9 — WHAT A DOUBLE TAP ON A CELL MEANS: 「빈 칸이면 만들고, 찬 칸
/// 이면 연다」.
///
/// 유저 확정 2026-08-29 (I-9-Q2 = `all-kinds`): every row kind creates, each
/// through the verb it already has. 유저 원문: 「타임라인의 se행이랑
/// 트랜지션행이었는데 통일되서 사라졌을수도? 아무튼 **새로만들자.**」
///
/// ⛔SEPARATE from [activateCellEditor] on purpose, and this is the whole
/// reason: that function is ALSO the shared pill's `Edit Instance`, which
/// must never create. A fork inside it made the button author a camera key
/// instead of opening the key dialog — one entrance answering two gestures.
/// The double tap is a gesture with two meanings; the button has one.
///
/// [layerId] null: no layer in hand — the storyboard's lanes in a gap — so
/// a filled cell has nothing to open, and an empty one is made all the same.
Future<void> activateCellOnDoubleTap(
  BuildContext context,
  EditorSessionManager session, {
  required LayerId? layerId,
  required int frameIndex,
  Axis previewAxis = Axis.horizontal,
}) async {
  // The tap already seeked here (the press-seek gate), so the session's
  // 「is something in this cell」 is asked of the cell that was tapped.
  if (frameIndex >= 0 && session.currentFrameIndex != frameIndex) {
    session.selectFrameIndex(frameIndex);
  }
  // ⚠️Asked AFTER the seek, and of the ROW you stand on: a LANE row's
  // instance is its KEY (the camera row's too — it IS its transform
  // header), so a lane cell with no key is EMPTY whatever cel its owner
  // holds under the playhead, and the double tap keys it. 유저 2026-09-11:
  // 「트랜스폼행에서 더블클릭으로 편집창 안열리는것등 이런거 싹 법 하나로
  // 통일」 — the frame block's 「빈 칸이면 만들고, 찬 칸이면 연다」 on every
  // row.
  final instanceHere = session.laneVerbs.laneVerbRange != null
      ? session.laneVerbs.canNameLaneKeys
      : session.cellInstances.activeCellHoldsAnInstance;
  if (!instanceHere) {
    createActiveInstance(session);
    return;
  }
  if (layerId == null) {
    return;
  }
  await activateCellEditor(
    context,
    session,
    layerId: layerId,
    frameIndex: frameIndex,
    previewAxis: previewAxis,
  );
}

/// 🚨T25 — the SHARED pill's `Edit Instance`: whatever is selected, renamed.
///
/// 유저 확정 2026-08-14: 「인스턴스 편집 버튼도 공통버튼으로 이동. 그래서
/// **선택범위 통해 동사통일화** 가능하게. 그러고 **레이어 이름변경 버튼
/// 필요없어지니 삭제**」.
///
/// ★The ladder is the shared pill's one ([pillSubjectOn]), and each rung
/// was already a working verb — this gives the three of them one door.
///
/// ⚠️The layer rung in particular was ALREADY the batch confirmed #20 asks
/// for (「선택된 편집가능 레이어 전부를 같은 이름으로 일괄 변경」):
/// `renameActiveLayerWithDialog` reads `renameableSelectedLayerIds` and
/// commits `renameSelectedLayers`. Deleting the loose rename button is safe
/// BECAUSE of that — the successor does the predecessor's whole job, which
/// is the condition [[duplication-program]] makes the last step wait for.
Future<void> editSelectionInstance(
  BuildContext context,
  EditorSessionManager session, {
  Axis previewAxis = Axis.horizontal,
  // R5q1: the TIMELINE's Edit does not reach for cuts — they are the
  // storyboard's noun. Defaulted true so the storyboard's own callers keep
  // the rung; the timeline host passes false.
  bool cutsAreThisPanels = true,
}) async {
  switch (session.cellInstances.editInstanceSubjectFor(
    cutsAreThisPanels: cutsAreThisPanels,
  )) {
    case PillSubject.cuts:
      await renameActiveCutWithDialog(context, session);
    case PillSubject.layers:
      await renameActiveLayerWithDialog(context, session);
    case PillSubject.cells:
      await editActiveInstance(context, session, previewAxis: previewAxis);
    case PillSubject.nothing:
      break;
  }
}

/// 🚨T25 · F-261 — the shared pill's Edit on [panel], pressed by its button
/// or by its key: what opens is what that panel's gate read.
///
/// ③/B8: the storyboard edits THE BLOCK UNDER ITS CURSOR, whatever the
/// standing row holds — the cut's rename, the SE entry's dialog, the
/// transition span's editor, a lane key's rename. One resolver
/// ([StoryboardToolbarPanelContext.editTarget]) feeds the button's gate AND
/// this dispatch, so lit and does-something cannot come apart. The timeline
/// edits its selection's instance — R5q1: not cuts, 「타임라인에서는
/// 타임라인의 것을」 — its previews running along [previewAxis].
///
/// ↩️Each host held its half as the button's own callback, so a key had no
/// door to press (F-261: 「일단 편집버튼」).
Future<void> editOnPanel(
  BuildContext context,
  EditorSessionManager session, {
  required ToolbarPanelContext panel,
  Axis previewAxis = Axis.horizontal,
}) async {
  if (panel is! StoryboardToolbarPanelContext) {
    await editSelectionInstance(
      context,
      session,
      previewAxis: previewAxis,
      cutsAreThisPanels: false,
    );
    return;
  }
  switch (panel.editTarget) {
    case StoryboardEditCut():
      await renameActiveCutWithDialog(context, session);
    case StoryboardEditRows():
      // The shared ladder's rows rung, the timeline's rename (F-359).
      await renameActiveLayerWithDialog(context, session);
    case StoryboardEditSeEntry(:final layerId, :final globalFrame):
      await editSeEntryInstance(
        context,
        session,
        layerId: layerId,
        globalFrame: globalFrame,
      );
    case StoryboardEditTransitionSpan():
      await editTransitionSpanInstance(context, session);
    case StoryboardEditConteWords():
      await editConteWordsStoodOn(context, session);
    case StoryboardEditLaneKey():
      // Lane-key state is session-shared, so the shared cell entrance
      // serves it from this panel too.
      await editActiveInstance(context, session);
    case StoryboardEditTimelineCells():
      // F-186 · I-73: the timeline's own cells — a band of them, or the
      // cell a projection row stands on — so the timeline's Edit: the same
      // subject its gate read.
      await editSelectionInstance(context, session, cutsAreThisPanels: false);
    case null:
      break;
  }
}

/// The frame pill's `Edit Instance`: the same entrance at the playhead.
Future<void> editActiveInstance(
  BuildContext context,
  EditorSessionManager session, {
  Axis previewAxis = Axis.horizontal,
}) async {
  final layer = session.activeLayer;
  if (layer == null) {
    return;
  }
  await activateCellEditor(
    context,
    session,
    layerId: layer.id,
    frameIndex: session.currentFrameIndex,
    previewAxis: previewAxis,
  );
}

/// SE cells: covered cells edit the covering entry's name/dialogue in the
/// dialog; EMPTY cells create a default one-frame entry DIRECTLY (UI-R25 #2 —
/// creation never opens a dialog; edit it afterwards).
///
/// ↩️The EMPTY half left this editor (F-105, 유저 2026-09-12: 「se행만 현재
/// 인덱스 비어있을때 편집버튼이 활성화되는데다가, 누르면 프레임이 생김 … 기존
/// 로직대로 법 통일하고 삭제」). This is the Edit button's door as well as the
/// double tap's, and the double tap forks an empty cell to
/// [createActiveInstance] before it gets here (I-9) — so the only press that
/// still reached a creation here was the button's.
Future<void> _editSeLabel(
  BuildContext context,
  EditorSessionManager session,
) async {
  if (session.selectedFrame == null) {
    return;
  }

  // R5 #19: the block says what sound it carries. The clip's INDEX is the
  // token — a clip has no id, and it is read once here so the dialog and the
  // unlink below address the same list.
  final linked = session.audioClips.selectedSeAudioClips;
  final layerId = session.activeLayer!.id;
  final block = _trackSeRowAt(
    session,
    layerId,
    session.editingGlobalFrame,
  )?.block;
  if (block == null) {
    return;
  }
  await _editSeEntryWithDialog(
    context,
    session,
    layerId: layerId,
    at: (start: block.startIndex, length: block.length),
    initialSeName: session.seEntries.selectedFrameSeName ?? '',
    initialDialogue: session.selectedFrameName ?? '',
    initialSeTypes: session.seEntries.selectedFrameSeTypes,
    initialSpacing: session.seEntries.selectedFrameSeSpacing,
    initialReading: session.seEntries.selectedFrameSeReading,
    // The cut the timeline shows — its のりしろ too, which plays over the
    // cut in front.
    cuts: session.seEntries
        .seLineCutsAt(layerId, session.editingGlobalFrame)
        .cuts,
    initialCutId: session.activeCutId,
    linkedAudio: [
      for (final entry in linked)
        _audioLink(session, entry.clip, entry.index),
    ],
    commit: (dialogue, fields) => session.seEntries.updateSelectedSeEntry(
      dialogue: dialogue,
      fields: fields,
    ),
  );
}

/// One sound of the edited instance as the window shows it — its start
/// offset kept inside the file as long as the waveform the timeline draws
/// says it is, at the project's rate.
SeInstanceAudioLink _audioLink(
  EditorSessionManager session,
  AudioClip clip,
  int index,
) => (
  label: session.repository.requireProject().shownNameOfMedia(clip.filePath),
  token: index,
  offsetFrames: clip.offsetFrames,
  gain: clip.gain,
  fileFrames: session.voiceRecording
      .audioPeaksForDisplay(clip.filePath)
      ?.durationFrames(session.projectSettings.projectFrameRate),
);

/// The SE row [layerId] as the TRACK has it, and its block under
/// [globalFrame] (null over an empty cell) — null when [layerId] is no SE
/// row. What every SE door reads its block off: ⚠️not the cut's display
/// clone, which restarts a block spilled in from the cut before at local 0
/// with what is left of it (`TrackSeWindow`) — its head and its length are
/// the track's to say (F-113). The timeline's door read the clone, and a
/// spilled-in block's window counted its spacing over the cut's part of it
/// alone (F-496 ③).
({Layer layer, TimelineDrawingBlock? block})? _trackSeRowAt(
  EditorSessionManager session,
  LayerId layerId,
  int globalFrame,
) {
  final layer = layerAnywhereOrNull(
    session.repository.requireProject(),
    layerId,
  );
  if (layer == null || layer.kind != LayerKind.se) {
    return null;
  }
  return (
    layer: layer,
    block: coveringDrawingBlockAt(layer.timeline, globalFrame),
  );
}

/// The S row's DOUBLE TAP on the storyboard (I-9: 「빈 칸이면 만들고, 찬 칸이면
/// 연다」): an empty cell creates an entry at the storyboard cursor, a covered
/// one opens through the Edit button's own door ([editSeEntryInstance]).
Future<void> activateSeEntryCell(
  BuildContext context,
  EditorSessionManager session, {
  required LayerId layerId,
  required int globalFrame,
}) async {
  final row = _trackSeRowAt(session, layerId, globalFrame);
  if (row == null) {
    return;
  }
  if (row.block == null) {
    // 🚨★★★I-9 (유저 확정 2026-08-29, I-9-Q2 = `all-kinds`): an EMPTY cell
    // CREATES — the sentence [editTransitionSpanInstance] has said since
    // 2026-08-11, now said of sounds too. The doc above used to end 「COVERED
    // frames only: creation stays the timeline's cut-scoped entrance」, and
    // that was the asymmetry the user hit: 「타임라인의 se행이랑
    // 트랜지션행이었는데 통일되서 사라졌을수도? 아무튼 **새로만들자.**」
    //
    // The cursor verb, not these arguments: the first tap of the double
    // already stood on this row and seeked to this frame, which is the pair
    // the frame `＋` acts on. Passing them again would be a second address
    // for one cell.
    //
    // ↩️Moved here from [editSeEntryInstance] (F-105): that function is also
    // the Edit button's door, which never creates.
    session.storyboardCursor.createSeEntryAtStoryboardCursor();
    return;
  }
  await editSeEntryInstance(
    context,
    session,
    layerId: layerId,
    globalFrame: globalFrame,
  );
}

/// The SE instance editor addressed on the GLOBAL axis — the storyboard's
/// door (B6 2026-08-17: 「스토리보드 SE 레이어 … 더블클릭 편집창 미동작」).
///
/// The SAME dialog and the same commits as the timeline's cell double-tap
/// ([_editSeLabel]), addressed by (layer, global frame) because the
/// storyboard rail's standing row never moves the drawing target (유저
/// 2026-07-27) — the transition row's [editTransitionSpanInstance] pattern,
/// said of sounds — and I-9 (2026-08-29) finished that likeness: an EMPTY
/// cell CREATES here too, through the row's own cursor verb, exactly as the
/// transition row has done since 2026-08-11.
///
/// ↩️…through [activateSeEntryCell] now (F-105, 유저 2026-09-15 「통일 — 편집
/// 버튼은 빈 칸에서 꺼진다」): this door is the Edit button's as well, so an
/// empty cell here is nothing to edit.
Future<void> editSeEntryInstance(
  BuildContext context,
  EditorSessionManager session, {
  required LayerId layerId,
  required int globalFrame,
}) async {
  final row = _trackSeRowAt(session, layerId, globalFrame);
  final block = row?.block;
  if (row == null || block == null) {
    // ↩️F-105 (유저 2026-09-15, 「통일 — 편집 버튼은 빈 칸에서 꺼진다」): this is
    // the Edit button's door, and an empty cell is nothing to edit. The I-9
    // creation — and its decision note — moved to [activateSeEntryCell], the
    // double tap's door.
    return;
  }
  final layer = row.layer;
  Frame? entry;
  entry = layer.frameById(block.frameId);
  if (entry == null) {
    return;
  }
  final entryId = entry.id;
  final opening = session.seEntries.seLineCutsAt(layerId, globalFrame);
  await _editSeEntryWithDialog(
    context,
    session,
    layerId: layerId,
    at: (start: block.startIndex, length: block.length),
    initialSeName: entry.seName ?? '',
    initialDialogue: entry.name ?? '',
    initialSeTypes: entry.seTypes,
    initialSpacing: entry.seSpacing,
    initialReading: entry.seReading,
    cuts: opening.cuts,
    initialCutId: opening.atFrame,
    linkedAudio: [
      for (var index = 0; index < layer.audioClips.length; index += 1)
        if (layer.audioClips[index].frameId == entryId)
          _audioLink(session, layer.audioClips[index], index),
    ],
    commit: (dialogue, fields) => session.seEntries.updateSeEntryForLayer(
      layerId,
      entryId,
      dialogue: dialogue,
      fields: fields,
    ),
  );
}

/// The same window over a line that is not there yet, on the SE row
/// [layerId], there [at]: its OK makes it, in the one undo that writes it.
/// Cancelled, nothing was made.
Future<void> createSeLineWithDialog(
  BuildContext context,
  EditorSessionManager session, {
  required LayerId layerId,
  required SeLineAt at,
}) {
  final cuts = session.seEntries.seLineCutsUnder(layerId, at);
  return _editSeEntryWithDialog(
    context,
    session,
    layerId: layerId,
    at: at,
    creating: true,
    initialSeName: '',
    initialDialogue: '',
    initialSeTypes: SeLineTypes.allOn,
    initialSpacing: SeDialogueSpacing.standard,
    initialReading: null,
    cuts: cuts,
    initialCutId: cuts.firstOrNull?.id,
    linkedAudio: const [],
    commit: (dialogue, fields) {
      if (session.seEntries.createSeLine(layerId, at) case final cel?) {
        session.seEntries.updateSeEntryForLayer(
          layerId,
          cel,
          dialogue: dialogue,
          fields: fields,
        );
      }
    },
  );
}

/// The dialog + commit core EVERY SE entrance shares — the timeline's
/// standing-addressed one and the storyboard's row-addressed one. One body,
/// so "delete works from one door but not the other" has nowhere to start.
///
/// The sounds' writes are [layerId]'s, whichever door opened it — the row
/// the block stands on. ↩️Each door handed in its own offset, gain and
/// unlink, written out twice the same (F-710 folded them in here with the
/// offset the window shows while it is open).
Future<void> _editSeEntryWithDialog(
  BuildContext context,
  EditorSessionManager session, {
  required LayerId layerId,
  required SeLineAt at,
  bool creating = false,
  required String initialSeName,
  required String initialDialogue,
  required SeLineTypes initialSeTypes,
  required SeDialogueSpacing initialSpacing,
  required SeReading? initialReading,
  required List<Cut> cuts,
  required CutId? initialCutId,
  required List<SeInstanceAudioLink> linkedAudio,
  required void Function(String dialogue, SeEntryFields fields) commit,
}) async {
  final sounds = session.audioClips;
  final panelStart = session.seEntries.panelStartOf(
    layerId,
    at.start,
  );
  final result = await showDialogVerb<SeInstanceDialogResult>(
    context,
    (_) => SeInstanceDialog(
      creating: creating,
      initialSeName: initialSeName,
      usedNames: speakersUsedIn(session.repository.requireProject()),
      initialDialogue: initialDialogue,
      initialSeTypes: initialSeTypes,
      initialPlace: (start: at.start - panelStart, length: at.length),
      initialSpacing: initialSpacing,
      initialReading: initialReading,
      frameRate: session.projectSettings.projectFrameRate,
      // The count windows' entry, kept as theirs is (I-24-open-entry-Q1).
      onCountEntryChanged: session.appSettings.rememberFrameCountEntry,
      cuts: cuts,
      initialCutId: initialCutId,
      linkedAudio: linkedAudio,
      // 🗣️F-710 (유저 2026-12-15): 「se블록의 링크된오디오 오프셋 움직이는거
      // 라이브로 타임라인쪽 블록에서 보이도록」 — shown, not written: OK writes
      // it below, and the window's close lets the showing go either way.
      onOffsetsShown: (offsets) =>
          sounds.showAudioClipOffsets(layerId, offsets),
    ),
  ).whenComplete(session.laneVerbs.endLaneEditPreview);
  if (result != null) {
    _writeSeEntry(
      session,
      (layerId: layerId, at: at, panelStart: panelStart),
      result,
      commit,
    );
  }
}

/// What the window's OK writes of [line], which stands on its row in a panel
/// that starts at `panelStart` of the track.
void _writeSeEntry(
  EditorSessionManager session,
  ({LayerId layerId, SeLineAt at, int panelStart}) line,
  SeInstanceDialogResult result,
  void Function(String dialogue, SeEntryFields fields) commit,
) {
  final (:layerId, :at, :panelStart) = line;
  final sounds = session.audioClips;
  final seName = result.seName.isEmpty ? null : result.seName;
  // ↩️Each write was a step of its own: an OK that moved two sounds took
  // three undos to take back (검증/메인PC 12-15, card F-710). One OK, one
  // undo — what every window's save is ([HistoryManager.runAsOneStep]).
  session.historyManager.runAsOneStep('Edit SE', () {
    // SE edits never hit the link-conflict flow (duplicates allowed).
    commit(result.dialogue, (
      seName: seName,
      seTypes: result.seTypes,
      spacing: result.spacing,
      reading: result.reading,
    ));
    // ⚠️The offsets and gains BEFORE the unlink: a token is the clip's
    // index, and taking a sound off shifts every index after it.
    for (final MapEntry(key: token, value: offset)
        in result.audioOffsets.entries) {
      sounds.setAudioClipOffset(layerId, token, offset);
    }
    for (final MapEntry(key: token, value: gain)
        in result.audioGains.entries) {
      sounds.setAudioClipGain(layerId, token, gain);
    }
    if (result.unlinkedAudioTokens.isNotEmpty) {
      sounds.unlinkAudioClipsFromLayer(layerId, result.unlinkedAudioTokens);
    }
    // Last: the timeline's door writes the line it stands in, which a line
    // moved away is not.
    session.seEntries.placeSeLine(
      layerId,
      at,
      start: panelStart + result.place.start,
      length: result.place.length,
    );
  });
}

/// Instruction cells: covered cells edit/delete the covering event in the
/// dialog; EMPTY cells create a default one-frame event DIRECTLY (UI-R25 #2).
/// The vocabulary editor is reachable from the picker.
/// The instruction dialog, opened on a span that already exists.
///
/// ⛔BOTH EDITORS PASS THE SAME SIX FIELDS off the covering span — the
/// camera row's events and the transition row's — so a field added to the
/// dialog would otherwise have to be remembered in two places, and the
/// one that forgot would silently open on a blank.
///
/// The set and the span travel together because neither means anything
/// alone: an instruction id is only readable against its own set.
///
/// ⚠️[span]`.editsSet` is NOT decoration: the camera editor offers a way
/// into the instruction set and the transition editor does not, and
/// folding them without carrying that would have grown the transition
/// dialog a button nobody asked for.
Future<InstructionEventDialogResult?> _showInstructionEditor(
  BuildContext context,
  EditorSessionManager session,
  Axis previewAxis,
  ({
    CameraInstructionSet set,
    InstructionEvent covering,
    bool editsSet,
    InstructionEvent Function(InstructionEvent draft)? namedByItsCuts,
    bool offersNoMark,
  })
  span,
) => showDialogVerb<InstructionEventDialogResult>(
  context,
  (dialogContext) => InstructionEventDialog(
    instructionSet: span.set,
    initialInstructionId: span.covering.instructionId,
    initialText: span.covering.text,
    initialValueA: span.covering.valueA,
    initialValueB: span.covering.valueB,
    initialStrength: span.covering.strength,
    editing: true,
    onEditInstructionSet: span.editsSet
        ? () => _editInstructionSet(dialogContext, session)
        : null,
    previewAxis: previewAxis,
    namedByItsCuts: span.namedByItsCuts,
    offersNoMark: span.offersNoMark,
  ),
);

/// THE INSTRUCTION SPAN FLOW, once: an empty cell CREATES, a covered one
/// opens the editor, and the editor's answer either deletes the span or
/// replaces it with the fields it hands back.
///
/// ↩️An empty cell creates only when the row hands over a `create` — the
/// double tap's and the ＋'s doors do; the Edit button's door hands over none,
/// and an empty cell there is nothing to edit (F-105, 유저 2026-09-12 「기존
/// 로직대로 법 통일하고 삭제」 · 2026-09-15 「통일 — 편집 버튼은 빈 칸에서
/// 꺼진다」).
///
/// Every difference between the two rows that wear it — which span finder
/// answers, which set the picker reads, whether the vocabulary editor is
/// offered, where the length comes from, and the three session verbs — is
/// a value or a collaborator passed in. Nothing here chooses between two
/// behaviours: a fourth step added to this sequence lands on both rows,
/// which is the whole point of it being one sequence.
typedef _SpanRow = ({
  MapEntry<int, InstructionEvent>? covering,
  CameraInstructionSet set,
  bool editsSet,
  InstructionEvent Function(InstructionEvent draft)? namedByItsCuts,
  bool offersNoMark,
  void Function()? create,
  void Function() remove,
  int Function(InstructionEvent covering) length,
  FutureOr<void> Function(InstructionEvent event) commit,
});

Future<void> _editSpanInstance(
  BuildContext context,
  EditorSessionManager session,
  Axis previewAxis,
  _SpanRow row,
) async {
  final covering = row.covering;
  if (covering == null) {
    row.create?.call();
    return;
  }
  final result = await _showInstructionEditor(context, session, previewAxis, (
    set: row.set,
    covering: covering.value,
    editsSet: row.editsSet,
    namedByItsCuts: row.namedByItsCuts,
    offersNoMark: row.offersNoMark,
  ));
  if (result == null) {
    return;
  }
  if (result.delete) {
    row.remove();
    return;
  }
  final instructionId = result.instructionId;
  if (instructionId == null && !row.offersNoMark) {
    return;
  }
  await row.commit(
    InstructionEvent(
      instructionId: instructionId,
      length: row.length(covering.value),
      text: result.text,
      valueA: result.valueA,
      valueB: result.valueB,
      strength: result.strength,
    ),
  );
}

/// The direction row's commit: what the window says, said on the block
/// covering [frameIndex] — and, where it says what another drawing of the
/// row says, the link offered first, listing the drawing the link throws
/// away.
///
/// 🗣️I-72-direction-link (유저 2026-10-08): 「같은이름이라는 규칙을
/// 시작이름,끝이름,지시 세개 같으면 같은 링크로서」 — what a block says is
/// its drawing's name ([linkNameOfWriting]), so this is a rename onto a
/// held name ([_renameSelectedFrame]): Link joins, Cancel writes nothing.
Future<void> Function(InstructionEvent event) _instructionCommit(
  BuildContext context,
  EditorSessionManager session,
  LayerId layerId,
  int frameIndex,
) => (event) async {
  final project = session.repository.requireProject();
  final shown = switch (layerAnywhereOrNull(project, layerId)) {
    final layer? => coveringDrawingBlockAt(layer.timeline, frameIndex),
    null => null,
  }?.entry.frameId;
  final held = session.instructionVerbs.upsertInstructionEventAt(
    layerId,
    frameIndex,
    event,
    createLengthFrames: 1,
  );
  if (shown == null || !context.mounted) {
    return;
  }
  await offerLink<FrameId>(
    context,
    held,
    onConflict: (
      subject: (_) => LinkSubject.frames,
      lines: (_) => drawingPlaceLines(
        project,
        layerId,
        [shown],
        framePlace: session.framePlaceLabel,
      ),
      join: (held) => session.instructionVerbs.linkInstructionEventAt(
        layerId,
        frameIndex,
        event,
        held,
      ),
      decline: null,
    ),
  );
};

Future<void> _editInstructionEvent(
  BuildContext context,
  EditorSessionManager session,
  LayerId layerId,
  int frameIndex,
  Axis previewAxis,
) => _editSpanInstance(context, session, previewAxis, (
  covering: session.instructionVerbs.instructionSpanAt(layerId, frameIndex),
  set: session.camera.cameraInstructionSet,
  editsSet: true,
  // A direction's writing is the user's: its ends are what the camera does.
  namedByItsCuts: null,
  // A direction block stands without a mark — the span that says nothing
  // (I-72-block-without-instruction).
  offersNoMark: true,
  // F-105: this is the Edit button's door too — an empty direction cell is
  // created by the double tap's fork and the ＋ ([createActiveInstance]).
  create: null,
  remove: () => session.instructionVerbs.removeInstructionEventAt(layerId, frameIndex),
  // The direction row's events are one frame each; the cell you opened
  // is the span.
  length: (_) => 1,
  commit: _instructionCommit(context, session, layerId, frameIndex),
));

/// The TRANSITION row's instance: the span at the playhead on the GLOBAL axis.
///
/// The direction row's flow ([_editInstructionEvent]) with three differences,
/// each forced by what a transition IS:
/// - the frame is [EditorSessionManager.editingGlobalFrame], the one
///   track-global reader — a parked playhead sits in a gap with no active cut,
///   and a gap is a legitimate transition partner
/// - the picker's vocabulary is filtered to the 場面転換 terms, and the
///   vocabulary EDITOR is not offered: it commits the whole set, so editing a
///   filtered copy would drop every camera-work term
/// - LENGTH is not taken from the dialog. The grips own it, so a re-pick can
///   never resize a span out from under the boundary it fires across.
///
/// An EMPTY cell creates, exactly as the direction row's does. That is the whole
/// of the user's 2026-08-11 ask: 「프레임생성하는거 행에 버튼만들어서 넣은거같은데,
/// 그게아니라 인스턴스편집버튼으로 작동하도록. 삭제나 그런거 다 똑같이」 — one verb
/// for create, edit and delete, reached from whatever button the rail grows.
///
/// ↩️Withdrawn (유저 2026-09-15: 「참고로 내가 그렇게 편집버튼 하나로 만들고
/// 고친다라고 말했나? … 만약 내가 말했던거라면 철회야」 · 「통일 — 편집 버튼은
/// 빈 칸에서 꺼진다」). This is the Edit button's door now: a covered span
/// opens, an empty frame is nothing to edit. The double tap forks through
/// [activateTransitionSpanCell]; the ＋ creates.
Future<void> editTransitionSpanInstance(
  BuildContext context,
  EditorSessionManager session, {
  int? globalFrame,
  Axis previewAxis = Axis.horizontal,
}) {
  final frame = globalFrame ?? session.editingGlobalFrame;
  final covering = session.transitions.transitionSpanAt(frame);
  return _editSpanInstance(context, session, previewAxis, (
    covering: covering,
    set: session.transitions.transitionInstructionSet,
    editsSet: false,
    // F-229: a transition's targets are certain — the window previews the
    // names its row will show, measured across the span's REAL length (the
    // preview draws a draft of its own), and writes none of them.
    namedByItsCuts: covering == null
        ? null
        : (draft) => session.transitions.names
              .eventShownAt(
                covering.key,
                draft.copyWith(length: covering.value.length),
              )
              .copyWith(length: draft.length),
    // A transition's mark IS the transition — no block stands beside it, so
    // a span with none is the delete the window already offers.
    offersNoMark: false,
    create: null,
    remove: () => session.transitions.removeTransitionSpanAt(frame),
    // LENGTH is not taken from the dialog. The grips own it, so a re-pick
    // can never resize a span out from under the boundary it fires across.
    length: (covering) => covering.length,
    commit: (event) => session.transitions.replaceTransitionEventAt(frame, event),
  ));
}

/// The transition row's DOUBLE TAP (I-9: 「빈 칸이면 만들고, 찬 칸이면
/// 연다」): an empty frame creates the span at the playhead — the first tap of
/// the double already stood there — and a covered one opens through the Edit
/// button's own door.
Future<void> activateTransitionSpanCell(
  BuildContext context,
  EditorSessionManager session, {
  int? globalFrame,
  Axis previewAxis = Axis.horizontal,
}) async {
  final frame = globalFrame ?? session.editingGlobalFrame;
  if (session.transitions.transitionSpanAt(frame) == null) {
    session.transitions.createTransitionSpanAtPlayhead();
    return;
  }
  await editTransitionSpanInstance(
    context,
    session,
    globalFrame: frame,
    previewAxis: previewAxis,
  );
}

/// Opens the vocabulary editor and commits the edited set immediately (its
/// own undo step), so it sticks even when the event dialog is then cancelled.
/// The already-open picker keeps its old list until reopened.
Future<void> _editInstructionSet(
  BuildContext dialogContext,
  EditorSessionManager session,
) => askThenCommit<CameraInstructionSet>(
  dialogContext,
  dialog: (_) =>
      InstructionSetEditorDialog(initialSet: session.camera.cameraInstructionSet),
  commit: session.camera.updateCameraInstructionSet,
);

/// The rename prompt a frame and a lane key ask their name with. Its
/// `extra` is content confirmed with the name — the key window's SIDES —
/// built with the window's own setState so it can show its picks.
Future<String?> _askName(
  BuildContext context,
  ({
    String initialName,
    String? target,
    Widget Function(StateSetter setLocal)? extra,
  })
  prompt,
) => showDialogVerb<String>(
  context,
  (_) => StatefulBuilder(
    builder: (context, setLocal) => RenameFrameDialog(
      initialName: prompt.initialName,
      target: prompt.target,
      extra: prompt.extra?.call(setLocal),
    ),
  ),
);

/// A lane KEY's name — the frame-name flow said of a keyframe, down to the
/// dialog and the confirmation: the same rename prompt, the same
/// [FrameNameConflictDialog] when the name is taken, and joining ADOPTS the
/// value that name already holds instead of imposing this key's (user
/// 2026-08-10: "프레임블록이랑 같은 규칙이면됨").
///
/// An emptied field UN-names the key, which is the only way back to an
/// ordinary unlinked one.
Future<void> _renameLaneKey(
  BuildContext context,
  EditorSessionManager session,
) {
  final lane = session.laneVerbs.laneVerbRange;
  if (lane == null || !session.laneVerbs.canNameLaneKeys) {
    return Future<void>.value();
  }
  final strings = AppText.strings;
  // 🗣️F-17 (유저 2026-09-01): 「해당 키 공용 편집창 손봐서 이름변경이랑
  // 오른쪽에 유니언 타입 변경 두개 존재하도록. 물론 헤더에서 작동시
  // 유니언타입 일괄변경되는건 기존이랑 조작감 동일」. The TYPE opens on what
  // the covered keys agree on — nothing lit when they disagree, the ◉ the
  // header draws for them — and a header's range is all of its members, so
  // a header's pick lands on every member at once.
  // ⛔Only a type the user PICKED is written. The window opens on what the
  // covered keys agree on, and writing that back on the way out would hand
  // the joining key's own type to every key the name reaches — a join
  // ADOPTS (유저 2026-09-12: 「싹다링크해야하는데」 put the type inside the
  // link, so re-stating it is no longer free).
  var picked = const KeyTypePick();
  // F-389: each pick is shown on the screen and the graphs as it is made,
  // by the write the window's OK makes (`previewLaneKeyTypeForSelection`);
  // the window gone, it is dropped.
  void pick(StateSetter setLocal, KeyTypePick next) {
    setLocal(() => picked = next);
    session.laneVerbs.previewLaneKeyTypeForSelection(next);
  }

  // The keys stand still while the window is up: read them once.
  final sides = session.laneVerbs.laneKeySidesForSelection;
  final paths = session.laneVerbs.laneKeyPathsForSelection;
  final roving = session.laneVerbs.laneKeyRovingForSelection;
  final sidesCount = session.laneVerbs.laneKeySidesCountForSelection;
  return nameThenOfferLink<String, String>(
    context,
    ask: () => _askName(context, (
      // What the covered keys already AGREE on; blank when they disagree,
      // the same thing the group header says with its `…`.
      initialName: session.laneVerbs.laneKeyNameForSelection ?? '',
      target: strings.tlKey,
      extra: (setLocal) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A key whose time roves wears no sides: where every key the
          // window covers would, its two rows stand refused — at once as the
          // roving row is picked, and back as it is picked off.
          KeySidesRows(
            sides: sides,
            picked: picked.sides ?? const KeySidesEdit(),
            onPicked: sidesCount(picked.roving)
                ? (edit) => pick(setLocal, picked.copyWith(sides: edit))
                : null,
          ),
          const SizedBox(height: 10),
          KeyPathRow(
            said: [for (final path in paths) path.kind],
            picked: picked.path,
            onPicked: (kind) => pick(setLocal, picked.copyWith(path: kind)),
          ),
          const SizedBox(height: 10),
          // I-89 ④-Q5 (A′ while it is asked): After Effects' Rove Across
          // Time, under the path it rides.
          KeyChoiceRow<bool>(
            label: strings.keyRoving,
            help: strings.keyRovingHelp,
            choices: [
              (
                id: 'rename-key-rove-off',
                word: strings.commonOff,
                value: false,
              ),
              (id: 'rename-key-rove-on', word: strings.commonOn, value: true),
            ],
            said: roving,
            picked: picked.roving,
            onPicked: (roves) =>
                pick(setLocal, picked.copyWith(roving: roves)),
          ),
        ],
      ),
    )),
    // The RANGE form is the only one called: a single key is the one-frame
    // span at the playhead, so naming one and naming five is the same verb
    // (user 2026-08-10, "선택범위로 통하는 조작이 모두 다른것들이랑 동일한
    // 로직"). The covered keys of a lane land on ONE value, which is what a
    // shared name means.
    name: (nextName) {
      final trimmed = nextName.trim();
      return session.laneVerbs.setLaneKeyNamesForSelection(
            trimmed.isEmpty ? null : trimmed,
            pick: picked,
          )
          ? trimmed
          : null;
    },
    onConflict: (
      subject: (_) => LinkSubject.keys,
      // A key names no drawing of its own: the row its lanes are on is
      // where the keys the join re-values sit.
      lines: (_) => rowPlaceLines(
        session.repository.requireProject(),
        lane.layerId,
      ),
      join: (name) =>
          session.laneVerbs.linkLaneKeyNamesForSelection(name, pick: picked),
      // The name stood down; a type the user picked in the same window was
      // still confirmed, so it lands.
      decline: () {
        if (!picked.isEmpty) {
          session.laneVerbs.setLaneKeyTypeForSelection(picked);
        }
      },
    ),
  ).whenComplete(session.laneVerbs.endLaneEditPreview);
}

Future<void> _renameSelectedFrame(
  BuildContext context,
  EditorSessionManager session,
) {
  final layer = session.activeLayer;
  final frame = session.selectedFrame;
  if (layer == null ||
      frame == null ||
      !session.frameVerbs.canRenameFrameAtCurrentFrame) {
    return Future<void>.value();
  }
  return nameThenOfferLink<String, FrameId>(
    context,
    ask: () => _askName(context, (
      initialName: session.selectedFrameName ?? '',
      target: null,
      extra: null,
    )),
    name: session.frameVerbs.renameSelectedFrame,
    onConflict: (
      subject: (_) => LinkSubject.frames,
      // The one frame a single rename links: the one being renamed.
      lines: (_) => drawingPlaceLines(
        session.repository.requireProject(),
        layer.id,
        [frame.id],
        framePlace: session.framePlaceLabel,
      ),
      join: session.frameVerbs.linkSelectedFrame,
      decline: null,
    ),
  );
}

/// 🗣️I-206 — 이름 앞자리 0 제거, pressed on [panel]: the names of its drawings
/// without the zeros before their numbers
/// ([ToolbarPanelContext.leadingZerosPlan]), as ONE undo step.
///
/// A name it gives that a drawing outside the press already holds asks
/// first, as 자동 이름 지정's does — the same notice, listing every drawing
/// a join discards. No window before it: the press is the question, as
/// 링크 붙여넣기's offer (I-71).
Future<void> stripLeadingZerosOn(
  BuildContext context,
  EditorSessionManager session, {
  required ToolbarPanelContext panel,
}) async {
  const step = 'Strip leading zeros from names';
  final naming = session.blockNaming;
  final plan = panel.leadingZerosPlan;
  if (!plan.hasJoins) {
    naming.apply(plan, step: step);
    return;
  }
  await offerLink<AutoNamePlan>(
    context,
    plan,
    onConflict: (
      subject: (_) => LinkSubject.frames,
      lines: (plan) => plan.joinLines,
      join: (plan) => naming.apply(plan, step: step),
      decline: null,
    ),
  );
}

/// 🗣️I-18 — 자동 이름 지정, pressed on [panel]: the window asks the number
/// the first block takes, and the panel's targets are numbered from it.
///
/// The targets are read at the ANSWER, not at the press
/// ([ToolbarPanelContext.autoNameTargets]): the window stood between, and
/// what is numbered is what stands selected when the number is given. A new
/// name held outside the press asks first, listing every drawing a join
/// discards — Link writes the names and the joins as ONE undo step, Cancel
/// writes nothing.
Future<void> autoNameWithWindow(
  BuildContext context,
  EditorSessionManager session, {
  required ToolbarPanelContext panel,
}) {
  final naming = session.blockNaming;
  final strings = AppText.strings;
  final target = switch (panel.autoNameTargets) {
    null => null,
    AutoNameCuts() => strings.tlCut,
    AutoNameFrames() => strings.tlFrame,
  };
  if (target == null) {
    return Future<void>.value();
  }
  return nameThenOfferLink<int, AutoNamePlan>(
    context,
    ask: () => showDialogVerb<int>(
      context,
      (_) => StartNumberWindow(target: target),
    ),
    name: (start) {
      final targets = panel.autoNameTargets;
      if (targets == null) {
        return null;
      }
      final plan = naming.plan(targets, from: start);
      if (plan.hasJoins) {
        return plan;
      }
      naming.apply(plan);
      return null;
    },
    onConflict: (
      subject: (_) => LinkSubject.frames,
      lines: (plan) => plan.joinLines,
      join: naming.apply,
      decline: null,
    ),
  );
}
