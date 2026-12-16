import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/pill_subject.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️F-715-Q1 (유저 2026-12-16 → 「담는다」): 「범위 복사 · 잘라내기가
/// 트랜지션 스팬도 담고, 붙여넣기는 그 자리(트랙 축)에 다시 놓는다. 붙일
/// 곳에서 안 맞는 스팬(O.L 인데 컷 경계가 없음 등)은 무시」 — F-715's band
/// over the camera, transition and direction rows takes the spans it holds
/// on the track's transition row, and a paste puts them back as far from
/// where it starts; one that would not fit is left out.
void main() {
  Layer rowOf(EditorSessionManager s, LayerKind kind) =>
      s.requireActiveCut.layers.firstWhere((layer) => layer.kind == kind);

  Map<int, InstructionEvent> transitionsOf(EditorSessionManager s) =>
      Map.of(s.activeTrack.transitionLayer.instructions);

  /// The default project with an F.O four frames long at frame 1 of its
  /// one cut — a fade, which the cut may edit.
  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.transitions.updateTransitionInstructions({
      1: const InstructionEvent(instructionId: 'fo', length: 4),
    });
    expect(s.activeTrack.cuts, hasLength(1), reason: '⛔전제: one cut');
    expect(
      s.transitions.transitionSpansOfTrack(s.activeTrack.id).single.mark,
      CameraInstructionMarkType.fo,
      reason: '⛔전제: the term reads as an F.O',
    );
    return s;
  }

  /// A band swept from the direction row at [from] to [to] over the
  /// camera, transition and direction rows, standing on the direction row.
  TimelineToolbarPanelContext bandOver(
    EditorSessionManager s, {
    required int from,
    required int to,
  }) {
    final direction = rowOf(s, LayerKind.instruction).id;
    s.standOnRow(LayerRowAddress(direction), frameIndex: from);
    s.updateFrameRangeSelectionDrag(
      layerId: direction,
      anchorIndex: from,
      headIndex: to,
      spanRows: [
        LayerRowAddress(rowOf(s, LayerKind.camera).id),
        LayerRowAddress(s.activeTrack.transitionLayer.id),
        LayerRowAddress(direction),
      ],
    );
    expect(s.frameRangeSelection.value, isNotNull, reason: '⛔전제');
    return TimelineToolbarPanelContext(s);
  }

  /// Standing on the direction row at [frame], no band up.
  TimelineToolbarPanelContext standAt(EditorSessionManager s, int frame) {
    s.clearFrameRangeSelection();
    s.standOnRow(
      LayerRowAddress(rowOf(s, LayerKind.instruction).id),
      frameIndex: frame,
    );
    return TimelineToolbarPanelContext(s);
  }

  test('🚨a band holding a fade on the transition row cuts it — and the '
      'paste puts it back as far from where it stands, in ONE undo', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    final pill = bandOver(s, from: 0, to: made.length + 2);
    expect((pill.canCopyFrame, pill.canCutRun), (true, true));

    pill.cutRun();
    expect(transitionsOf(s), isEmpty);

    final steps = s.historyManager.undoCount;
    standAt(s, 5).pasteIndependentFrame();
    expect(transitionsOf(s), {6: made});
    expect(s.historyManager.undoCount, steps + 1);
    s.undo();
    expect(transitionsOf(s), isEmpty);
  });

  // F-715 「불가능한 행이나 상황이면 무시」 — mutant Q3: the row refusing the
  // cells once it is a landing, a synced row with no block to hang them
  // in, lights the paste by its spans as one refusing before does.
  test('a paste whose cells its row refuses still lays its spans', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    final mirror = mirrorsOn(s, drawingRow(s, const []), 1).single;
    bandOver(s, from: 0, to: made.length + 2).cutRun();
    expect(transitionsOf(s), isEmpty, reason: '⛔전제');

    s.clearFrameRangeSelection();
    s.standOnRow(LayerRowAddress(mirror), frameIndex: 10);
    final pill = TimelineToolbarPanelContext(s);
    expect(pill.canPasteIndependentFrame, isTrue);
    pill.pasteIndependentFrame();
    expect(transitionsOf(s), {11: made});
  });

  // 🔬검증/메인PC 12-17 (card three-band-paste-doors-no-pin-sees-after-f-
  // 715 ①): the link's door asks the same — its row refusing the cells,
  // the spans light it.
  test('a linked paste whose cells its row refuses still lays its spans', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    final mirror = mirrorsOn(s, drawingRow(s, const []), 1).single;
    bandOver(s, from: 0, to: made.length + 2).cutRun();

    s.clearFrameRangeSelection();
    s.standOnRow(LayerRowAddress(mirror), frameIndex: 10);
    final pill = TimelineToolbarPanelContext(s);
    expect(pill.canPasteLinkedFrame, isTrue);
    pill.pasteLinkedFrame();
    expect(transitionsOf(s), {11: made});
  });

  test('a span that would lie over one standing there is left out', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    bandOver(s, from: 0, to: made.length + 2).copyFrame();

    standAt(s, 1).pasteIndependentFrame();
    expect(transitionsOf(s), {1: made}, reason: 'the one it would cover');
  });

  test('a fade that would reach past its cut\'s end is left out', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    bandOver(s, from: 0, to: made.length + 2).copyFrame();

    // Its first frame two short of the end: four frames reach past it.
    final nearEnd = s.requireActiveCut.duration - 3;
    standAt(s, nearEnd).pasteIndependentFrame();
    expect(transitionsOf(s), {1: made});
  });

  test('over a band that sweeps the row, a paste puts its spans in place of '
      'the ones it holds', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    bandOver(s, from: 0, to: made.length + 2).copyFrame();
    final other = made.length + 6;
    s.transitions.updateTransitionInstructions({
      ...transitionsOf(s),
      other: const InstructionEvent(instructionId: 'fo', length: 2),
    });

    bandOver(
      s,
      from: other - 1,
      to: other + made.length,
    ).pasteIndependentFrame();
    expect(transitionsOf(s), {1: made, other: made});
  });

  // 🔬검증/메인PC 12-17 (③): 「선택이 있으면 갈아끼우기」 — the band's spans
  // go even where every span the paste brings is left out.
  test('over a band that sweeps the row, a paste whose spans are all left '
      'out still takes the ones it holds', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    bandOver(s, from: 0, to: made.length + 2).copyFrame();
    final nearEnd = s.requireActiveCut.duration - 3;
    s.transitions.updateTransitionInstructions({
      ...transitionsOf(s),
      nearEnd: const InstructionEvent(instructionId: 'fo', length: 2),
    });

    // The fade would start at nearEnd and reach past the cut's end.
    bandOver(
      s,
      from: nearEnd - 1,
      to: s.requireActiveCut.duration - 1,
    ).pasteIndependentFrame();
    expect(transitionsOf(s), {1: made});
  });

  test('an O.L the cut draws but does not edit stays where it is', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    final overlap = InstructionEvent(instructionId: 'ol', length: made.length);
    s.transitions.updateTransitionInstructions({1: overlap});

    final pill = bandOver(s, from: 0, to: made.length + 2);
    pill.cutRun();
    expect(transitionsOf(s), {1: overlap});
  });

  test('in a cut after the first, the band reads its cells where they stand '
      'on the track', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    s.cutVerbs.createCut();
    final start = s.activeCutGlobalStartFrame;
    expect(start, greaterThan(0), reason: '⛔전제: a cut after the first');
    s.transitions.updateTransitionInstructions({start + 1: made});

    bandOver(s, from: 0, to: made.length + 2).cutRun();
    expect(transitionsOf(s), isEmpty);
    standAt(s, 5).pasteIndependentFrame();
    expect(transitionsOf(s), {start + 6: made});
  });

  test('the storyboard\'s band over the conte and the transition row takes '
      'the spans it holds on the track\'s axis', () {
    const made = InstructionEvent(instructionId: 'fo', length: 4);
    late LayerId conte;
    final s = sessionOf((s) => conte = conteRow(s, [2, 4]));
    s.transitions.updateTransitionInstructions({1: made});
    final track = s.activeTrack.id;
    final conteOnTrack = LayerRowAddress(trackConteRowId(track));
    s.selectLayer(conte);
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: track,
      anchorRow: conteOnTrack,
      rows: [
        conteOnTrack,
        LayerRowAddress(s.activeTrack.transitionLayer.id),
      ],
      startFrame: 0,
      endFrameExclusive: 6,
    );
    final pill = StoryboardToolbarPanelContext(s);
    expect((pill.canCopyFrame, pill.canCutRun), (true, true));

    pill.cutRun();
    expect(transitionsOf(s), isEmpty);
    s.trackFrameRangeSelection.value = null;
    s.standOnRow(LayerRowAddress(conte), frameIndex: 10);
    TimelineToolbarPanelContext(s).pasteIndependentFrame();
    expect(transitionsOf(s), {11: made});
  });

  /// The storyboard's band over the transition row alone, from 0 to 5 —
  /// the press stood on the row, as a sweep there stands it.
  StoryboardToolbarPanelContext sweptOnTheRail(EditorSessionManager s) {
    final row = LayerRowAddress(s.activeTrack.transitionLayer.id);
    s.standOnRow(row, panel: WorkingPanel.storyboard, globalFrameIndex: 0);
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: s.activeTrack.id,
      anchorRow: row,
      startFrame: 0,
      endFrameExclusive: 6,
    );
    return StoryboardToolbarPanelContext(s);
  }

  test('🚨the storyboard\'s band over the transition row alone: copy, cut '
      'and delete all answer it — and a paste on the row puts the span '
      'back', () {
    final s = session();
    final made = transitionsOf(s)[1]!;
    final pill = sweptOnTheRail(s);
    expect(
      (pill.canCopyFrame, pill.canCutRun, pill.deleteSubject),
      (true, true, PillSubject.cells),
    );
    pill.cutRun();
    expect(transitionsOf(s), isEmpty);

    s.trackFrameRangeSelection.value = null;
    s.standOnRow(
      LayerRowAddress(s.activeTrack.transitionLayer.id),
      panel: WorkingPanel.storyboard,
      globalFrameIndex: 10,
    );
    expect(pill.canPasteIndependentFrame, isTrue);
    pill.pasteIndependentFrame();
    expect(transitionsOf(s), {11: made});

    final deleted = session();
    sweptOnTheRail(deleted).deleteSelectionSubject();
    expect(transitionsOf(deleted), isEmpty, reason: 'what the cut takes');
  });


  test('an O.L the storyboard\'s band took goes down from the storyboard\'s '
      'paste — the cut\'s leaves it out, the cut not editing it', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.cutVerbs.createCut();
    final boundary = s.activeCutGlobalStartFrame;
    final end = boundary + s.requireActiveCut.duration;
    const overlap = InstructionEvent(instructionId: 'ol', length: 4);
    s.transitions.updateTransitionInstructions({boundary - 2: overlap});
    final row = LayerRowAddress(s.activeTrack.transitionLayer.id);
    s.standOnRow(
      row,
      panel: WorkingPanel.storyboard,
      globalFrameIndex: boundary - 3,
    );
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: s.activeTrack.id,
      anchorRow: row,
      startFrame: boundary - 3,
      endFrameExclusive: boundary + 3,
    );
    StoryboardToolbarPanelContext(s).cutRun();
    expect(transitionsOf(s), isEmpty, reason: '⛔전제: the rail takes it');

    // Over the cut's end, where it would fire: one frame from the band's
    // first, as it was.
    standAt(s, end - 3 - boundary).pasteIndependentFrame();
    expect(transitionsOf(s), isEmpty, reason: 'the cut edits no O.L');

    s.standOnRow(
      row,
      panel: WorkingPanel.storyboard,
      globalFrameIndex: end - 3,
    );
    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    expect(transitionsOf(s), {end - 2: overlap});
  });
}
