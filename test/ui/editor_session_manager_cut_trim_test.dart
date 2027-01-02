import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/edge_drag.dart';
import 'package:anicel/src/ui/session/cut_verbs.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

void main() {
  /// Two cuts on the default track; returns (session, first id, second id).
  (EditorSessionManager, CutId, CutId) twoCutSession() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    cutVerbsOf(s).createCut();
    final track = s.repository.requireProject().tracks.first;
    return (s, track.cuts[0].id, track.cuts[1].id);
  }

  /// The previewed duration for [cutId], falling back to the repository
  /// (what a preview consumer renders during the drag).
  int previewedDuration(EditorSessionManager s, CutId cutId) {
    final preview = s.dragPreview.value;
    if (preview is CutTrimDragPreview &&
        preview.previewDurations.containsKey(cutId)) {
      return preview.previewDurations[cutId]!;
    }
    return s.cutById(cutId)!.duration;
  }

  /// The previewed leading gap for [cutId], falling back to the repository.
  int previewedGap(EditorSessionManager s, CutId cutId) {
    final preview = s.dragPreview.value;
    if (preview is CutTrimDragPreview &&
        preview.previewGaps.containsKey(cutId)) {
      return preview.previewGaps[cutId]!;
    }
    return s.cutById(cutId)!.leadingGapFrames;
  }

  /// Opens a [frames]-frame gap in front of [cutId] by SLIDING it later —
  /// the move drag, which is the gesture that re-times a cut into its own
  /// free space.
  ///
  /// R10 R4 took this job away from the lead-edge drag: that gesture now
  /// keeps the cuts glued and empties the film's head instead, so it can
  /// no longer be used to plant a gap between two neighbours.
  void openGapBefore(EditorSessionManager s, CutId cutId, int frames) {
    expect(s.cutMove.beginCutMoveDrag(cutId), isTrue);
    s.cutMove.updateCutMoveDrag(frames);
    s.cutMove.endCutMoveDrag();
  }

  /// [cutId]'s committed global start frame on the track layout.
  int layoutStart(EditorSessionManager s, CutId cutId) {
    return buildStoryboardTimelineLayout(
      s.repository.requireProject(),
    ).firstWhere((entry) => entry.cutId == cutId).startFrame;
  }

  /// The previewed cut order for the only track, or null when the live
  /// preview is a re-time rather than a reorder.
  List<CutId>? previewOrderOf(EditorSessionManager s) {
    final preview = s.dragPreview.value;
    if (preview is! CutTrimDragPreview) {
      return null;
    }
    return preview.previewOrder[s.repository.requireProject().tracks.first.id];
  }

  /// A cut-select drag stated the way the panel's gesture states it —
  /// track-global frames inside the anchor and head cuts.
  void selectCutRun(EditorSessionManager s, CutId anchor, CutId head) {
    s.updateStoryboardCutSelectionByFrame(
      anchorGlobalFrame: layoutStart(s, anchor),
      headGlobalFrame: layoutStart(s, head),
    );
  }

  test('end-edge drag previews on the channel and commits one undo', () {
    final (s, first, _) = twoCutSession();
    final before = s.cutById(first)!.duration;
    var notifies = 0;
    s.addListener(() => notifies += 1);

    expect(
      edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.end),
      isTrue,
    );
    edgeDragOf(s).updateCutEdgeDrag(3);
    // The preview rides the channel; the REPOSITORY stays untouched and no
    // session notify fires per step (the drag-lag fix's core invariant).
    expect(previewedDuration(s, first), before + 3);
    expect(s.cutById(first)!.duration, before);
    expect(notifies, 0);

    // Cumulative deltas recompute from the snapshot; a huge negative clamps
    // at one frame.
    edgeDragOf(s).updateCutEdgeDrag(-before - 30);
    expect(previewedDuration(s, first), 1);

    edgeDragOf(s).updateCutEdgeDrag(6);
    expect(previewedDuration(s, first), before + 6);

    edgeDragOf(s).endCutEdgeDrag();
    expect(s.cutById(first)!.duration, before + 6);
    expect(s.dragPreview.value, isNull);
    expect(notifies, 1);

    // ONE undo step for the whole drag.
    s.undo();
    expect(s.cutById(first)!.duration, before);
    s.redo();
    expect(s.cutById(first)!.duration, before + 6);
  });

  test('I-21: the LEAD edge follows the frame axis — the end stays put and '
      'the cut in front TRADES frames, keeping its head', () {
    final (s, first, second) = twoCutSession();
    final firstDuration = s.cutById(first)!.duration;
    final secondDuration = s.cutById(second)!.duration;
    final secondEnd = firstDuration + secondDuration;

    expect(
      edgeDragOf(s).beginCutEdgeDrag(cutId: second, edge: TimelineBlockEdge.start),
      isTrue,
    );

    // ↩️I-21 (유저 2026-09-12) REVERSED WHAT HAPPENS IN FRONT. Rightward,
    // this cut loses frames off its front and the cut it touches TAKES
    // them: the pair trades across the one boundary the hand is holding,
    // the film's head never empties, and nothing else on the track moves.
    edgeDragOf(s).updateCutEdgeDrag(5);
    expect(previewedDuration(s, second), secondDuration - 5);
    expect(
      previewedGap(s, second),
      0,
      reason: 'the two cuts stay glued to each other',
    );
    expect(
      previewedGap(s, first),
      0,
      reason: 'nothing opens at the head of the film any more',
    );
    expect(
      previewedDuration(s, first),
      firstDuration + 5,
      reason: 'the cut in front RESIZES — it kept its head and took the '
          'frames this one gave up',
    );

    // Rightward, the cut keeps one frame until the edge has passed it —
    // then it is gone under the hand (I-179).
    edgeDragOf(s).updateCutEdgeDrag(secondDuration - 1);
    expect(previewedDuration(s, second), 1);
    edgeDragOf(s).updateCutEdgeDrag(secondDuration + 40);
    expect(previewOrderOf(s), [first]);
    expect(previewedDuration(s, first), firstDuration + secondDuration);

    // ↩️Leftward is no longer a wall: the cut in front gives its frames
    // (I-21), down to one — and past that it is gone (I-237).
    edgeDragOf(s).updateCutEdgeDrag(1 - firstDuration);
    expect(previewedDuration(s, first), 1);
    expect(previewedDuration(s, second), secondDuration + firstDuration - 1);
    expect(
      previewedGap(s, first),
      0,
      reason: 'the head of the film never opens — heads are pinned',
    );
    edgeDragOf(s).updateCutEdgeDrag(-999);
    expect(previewOrderOf(s), [second]);
    expect(previewedDuration(s, second), secondDuration + firstDuration);

    edgeDragOf(s).updateCutEdgeDrag(4);
    edgeDragOf(s).endCutEdgeDrag();
    expect(s.cutById(second)!.leadingGapFrames, 0);
    expect(s.cutById(first)!.leadingGapFrames, 0);
    expect(s.cutById(first)!.duration, firstDuration + 4);
    expect(s.cutById(second)!.duration, secondDuration - 4);
    // The cut's END is pinned, so nothing behind it moved.
    expect(layoutStart(s, second) + s.cutById(second)!.duration, secondEnd);

    // ONE undo step restores BOTH lengths.
    s.undo();
    expect(s.cutById(first)!.duration, firstDuration);
    expect(s.cutById(second)!.duration, secondDuration);
    s.redo();
    expect(s.cutById(second)!.duration, secondDuration - 4);
  });

  test('I-21: start-edge leftward growth spends the GAP first and then the '
      'neighbour\'s own frames — nothing in front is pushed', () {
    final (s, first, second) = twoCutSession();

    // Give the FIRST cut a 4-frame lead-in gap. Its START edge trims from
    // the front, which is what opens a lead-in — a move drag cannot, with
    // the second cut packed against it.
    edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.start);
    edgeDragOf(s).updateCutEdgeDrag(4);
    edgeDragOf(s).endCutEdgeDrag();
    expect(layoutStart(s, first), 4);

    final firstDuration = s.cutById(first)!.duration;
    final secondDuration = s.cutById(second)!.duration;
    final secondEnd = layoutStart(s, second) + secondDuration;

    // Grow the SECOND cut's start left by 6. Its own leading gap is 0, so
    // every frame comes out of the cut it touches — which keeps its head
    // at frame 4 and simply becomes shorter.
    edgeDragOf(s).beginCutEdgeDrag(cutId: second, edge: TimelineBlockEdge.start);
    edgeDragOf(s).updateCutEdgeDrag(-6);
    expect(
      previewedGap(s, first),
      4,
      reason: 'the lead-in in FRONT of the first cut is untouched — the '
          'drag never reaches past the block it trades with',
    );
    expect(previewedDuration(s, second), secondDuration + 6);
    expect(previewedDuration(s, first), firstDuration - 6);
    edgeDragOf(s).endCutEdgeDrag();

    expect(s.cutById(first)!.leadingGapFrames, 4);
    expect(layoutStart(s, first), 4, reason: 'its head never moved');
    expect(s.cutById(second)!.duration, secondDuration + 6);
    expect(s.cutById(first)!.duration, firstDuration - 6);
    // The END is pinned, so everything behind it holds still.
    expect(layoutStart(s, second) + s.cutById(second)!.duration, secondEnd);
  });

  test('the FIRST cut start-trims too — its gap is black lead-in and the '
      'rest of the track never moves (end pinned)', () {
    final (s, first, second) = twoCutSession();
    final firstDuration = s.cutById(first)!.duration;
    final secondStart = layoutStart(s, second);

    expect(
      edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.start),
      isTrue,
    );
    edgeDragOf(s).updateCutEdgeDrag(3);
    edgeDragOf(s).endCutEdgeDrag();

    expect(s.cutById(first)!.leadingGapFrames, 3);
    expect(s.cutById(first)!.duration, firstDuration - 3);
    expect(layoutStart(s, first), 3);
    // The follower NEVER moves on a start trim.
    expect(layoutStart(s, second), secondStart);
  });

  test('end-edge growth eats the following gap first — the next cut holds '
      'still until the gap is spent, then gets pushed', () {
    final (s, first, second) = twoCutSession();
    final firstDuration = s.cutById(first)!.duration;

    // Open a 4-frame gap before the second cut.
    openGapBefore(s, second, 4);
    expect(layoutStart(s, second), firstDuration + 4);

    // Grow the first cut by 3: the gap absorbs it, the second cut's start
    // does not move.
    edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.end);
    edgeDragOf(s).updateCutEdgeDrag(3);
    expect(previewedDuration(s, first), firstDuration + 3);
    expect(previewedGap(s, second), 1);
    edgeDragOf(s).endCutEdgeDrag();
    expect(s.cutById(second)!.leadingGapFrames, 1);
    expect(layoutStart(s, second), firstDuration + 4);

    // Grow past the remaining gap: gap 0, the excess pushes the second cut.
    edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.end);
    edgeDragOf(s).updateCutEdgeDrag(3);
    edgeDragOf(s).endCutEdgeDrag();
    expect(s.cutById(second)!.leadingGapFrames, 0);
    expect(layoutStart(s, second), firstDuration + 6);
  });

  test('end-edge shrink with a DETACHED next cut leaves it in place — the '
      'gap absorbs the shrink (R10-⑦: the timeline block language)', () {
    final (s, first, second) = twoCutSession();
    final firstDuration = s.cutById(first)!.duration;

    openGapBefore(s, second, 4);
    final secondStart = layoutStart(s, second);

    edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.end);
    edgeDragOf(s).updateCutEdgeDrag(-2);
    expect(previewedGap(s, second), 6);
    edgeDragOf(s).endCutEdgeDrag();

    expect(s.cutById(first)!.duration, firstDuration - 2);
    expect(s.cutById(second)!.leadingGapFrames, 6);
    expect(
      layoutStart(s, second),
      secondStart,
      reason: 'a detached cut never rides a neighbor\'s trim',
    );
  });

  test('end-edge shrink with an ATTACHED next cut ripples it along (gap '
      'stays 0 — attachment is preserved)', () {
    final (s, first, second) = twoCutSession();
    final firstDuration = s.cutById(first)!.duration;

    edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.end);
    edgeDragOf(s).updateCutEdgeDrag(-3);
    expect(previewedGap(s, second), 0);
    edgeDragOf(s).endCutEdgeDrag();

    expect(s.cutById(first)!.duration, firstDuration - 3);
    expect(s.cutById(second)!.leadingGapFrames, 0);
    expect(layoutStart(s, second), firstDuration - 3);
  });

  // 🗣️유저 2026-09-30 (F-227-ol-trim-Q1): 「경계를 따라간다」 — an O.L rides
  // the boundary it crosses, so a trim of the front cut's end carries it and
  // its のりしろ stay as they were. These two used to pin the opposite: the
  // R4 independence rule, carried over to the transition row once the V
  // transform was gone. R4 stays the V lanes' law (their transform keys are
  // track data a trim never moves); the transition row answers to its own.
  test('a trim of the front cut\'s end carries the O.L across that boundary '
      'with it — three frames stay on each side, and one undo takes both '
      'back', () {
    final (s, first, _) = twoCutSession();
    final duration = s.cutById(first)!.duration;
    s.transitions.updateTransitionInstructions({
      duration - 3: const InstructionEvent(instructionId: 'ol', length: 6),
    });
    final spans = s.activeTrack.transitionLayer.instructions;
    expect(spans.keys, [duration - 3]);

    edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.end);
    edgeDragOf(s).updateCutEdgeDrag(-4);
    edgeDragOf(s).endCutEdgeDrag();

    expect(s.cutById(first)!.duration, duration - 4);
    expect(s.activeTrack.transitionLayer.instructions.keys, [duration - 7]);

    s.undo();
    expect(s.cutById(first)!.duration, duration);
    expect(s.activeTrack.transitionLayer.instructions, spans);

    // Growth carries it forward the same way.
    edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.end);
    edgeDragOf(s).updateCutEdgeDrag(5);
    edgeDragOf(s).endCutEdgeDrag();
    expect(s.cutById(first)!.duration, duration + 5);
    expect(s.activeTrack.transitionLayer.instructions.keys, [duration + 2]);
  });

  test('a lead-edge drag moves the boundary in front of the cut, and the '
      'O.L across it with it', () {
    final (s, first, second) = twoCutSession();
    final secondStart = layoutStart(s, second);
    s.transitions.updateTransitionInstructions({
      secondStart - 2: const InstructionEvent(instructionId: 'ol', length: 4),
    });

    edgeDragOf(s).beginCutEdgeDrag(cutId: second, edge: TimelineBlockEdge.start);
    edgeDragOf(s).updateCutEdgeDrag(5);
    edgeDragOf(s).endCutEdgeDrag();

    // I-21: no emptiness appears at all — the cut in front took the frames.
    expect(s.cutById(first)!.leadingGapFrames, 0);
    expect(s.cutById(second)!.leadingGapFrames, 0);
    expect(
      s.activeTrack.transitionLayer.instructions.keys,
      [secondStart + 3],
      reason: 'the cut in front grew five, and the boundary with it',
    );
  });

  test('cancel drops the preview without touching history or the repo', () {
    final (s, first, _) = twoCutSession();
    final before = s.cutById(first)!.duration;
    final undoDepthProbe = s.canUndo; // createCut is already undoable.

    edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.end);
    edgeDragOf(s).updateCutEdgeDrag(5);
    expect(previewedDuration(s, first), before + 5);
    expect(s.cutById(first)!.duration, before);

    edgeDragOf(s).cancelCutEdgeDrag();
    expect(s.dragPreview.value, isNull);
    expect(s.cutById(first)!.duration, before);
    expect(s.canUndo, undoDepthProbe);

    // Undo now reverts the CUT CREATION, not a phantom trim.
    s.undo();
    expect(s.repository.requireProject().tracks.first.cuts, hasLength(1));
  });

  test('ending an unchanged drag leaves no undo entry', () {
    final (s, first, _) = twoCutSession();

    edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.end);
    edgeDragOf(s).updateCutEdgeDrag(0);
    edgeDragOf(s).endCutEdgeDrag();

    // The only undoable step is still the cut creation.
    s.undo();
    expect(s.repository.requireProject().tracks.first.cuts, hasLength(1));
    expect(s.canUndo, isFalse);
  });

  group('whole-block move drags (R10-④)', () {
    test('a rightward move eats the follower\'s gap and stops at contact — '
        'it never shoves the follower along', () {
      final (s, first, second) = twoCutSession();
      final firstStart = layoutStart(s, first);
      final secondStart = layoutStart(s, second);

      // Open a 3-frame gap before the second cut, then move the FIRST cut
      // right by 5: only 3 frames of free space exist, so it lands there
      // and the second cut does not move at all.
      openGapBefore(s, second, 3);

      expect(s.cutMove.beginCutMoveDrag(first), isTrue);
      s.cutMove.updateCutMoveDrag(5);
      expect(previewedGap(s, first), 3);
      expect(previewedGap(s, second), 0);
      s.cutMove.endCutMoveDrag();

      expect(layoutStart(s, first), firstStart + 3);
      expect(layoutStart(s, second), secondStart + 3);

      // ONE undo restores both gaps.
      s.undo();
      expect(layoutStart(s, first), firstStart);
      expect(layoutStart(s, second), secondStart + 3);
    });

    test('a leftward move consumes its own gap and stops at the '
        'predecessor; the predecessor holds still', () {
      final (s, first, second) = twoCutSession();

      // first: gap 4, second: gap 2.
      edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.start);
      edgeDragOf(s).updateCutEdgeDrag(4);
      edgeDragOf(s).endCutEdgeDrag();
      openGapBefore(s, second, 2);
      final secondStart = layoutStart(s, second);
      final firstStart = layoutStart(s, first);

      // Move the SECOND cut left by 5: its own 2 frames of gap are all it
      // has, so it stops touching the first cut, which never moves.
      expect(s.cutMove.beginCutMoveDrag(second), isTrue);
      s.cutMove.updateCutMoveDrag(-5);
      expect(previewedGap(s, second), 0);
      expect(previewedGap(s, first), 4);
      s.cutMove.endCutMoveDrag();

      expect(layoutStart(s, second), secondStart - 2);
      expect(layoutStart(s, first), firstStart);
    });

    test('a leftward move clamps at the chain\'s total slack (frame 0)', () {
      final (s, first, second) = twoCutSession();
      // No gaps anywhere: the first cut cannot move left at all.
      expect(s.cutMove.beginCutMoveDrag(first), isTrue);
      s.cutMove.updateCutMoveDrag(-10);
      expect(s.dragPreview.value, isNull, reason: 'nothing can change');
      s.cutMove.endCutMoveDrag();
      expect(layoutStart(s, first), 0);
      expect(layoutStart(s, second), s.cutById(first)!.duration);
    });

    test('moving a MIDDLE cut left keeps its follower in place (the gap '
        'behind it grows)', () {
      final (s, first, second) = twoCutSession();
      openGapBefore(s, second, 4);
      final firstDuration = s.cutById(first)!.duration;

      // Move the SECOND (last) cut left by 3 into its own gap.
      s.cutMove.beginCutMoveDrag(second);
      s.cutMove.updateCutMoveDrag(-3);
      s.cutMove.endCutMoveDrag();
      expect(layoutStart(s, second), firstDuration + 1);
    });

    // 🗣️유저 2026-12-30 (a-block-trades-places-by-a-rule-the-hand-expects-Q1
    // → b): 「경계넘으면 방식으로」.
    test('🎯a cut trades places as the hand that holds it comes over the next, '
        'from the frame it went down on', () {
      for (final grab in [2, 9]) {
        final (s, first, second) = twoCutSession();
        final reach = s.cutById(first)!.duration - grab;

        expect(s.cutMove.beginCutMoveDrag(first, grab), isTrue);
        s.cutMove.updateCutMoveDrag(reach - 1);
        expect(previewOrderOf(s), isNull, reason: 'grabbed at $grab');
        s.cutMove.updateCutMoveDrag(reach);
        expect(previewOrderOf(s), [second, first], reason: 'grabbed at $grab');
        s.cutMove.cancelCutMoveDrag();
      }
    });

    test('cancel leaves no trace', () {
      final (s, first, second) = twoCutSession();
      // Room to actually move into.
      openGapBefore(s, second, 10);
      final undoDepthProbe = s.canUndo;

      s.cutMove.beginCutMoveDrag(first);
      s.cutMove.updateCutMoveDrag(7);
      expect(previewedGap(s, first), 7);
      s.cutMove.cancelCutMoveDrag();

      expect(s.dragPreview.value, isNull);
      expect(s.cutById(first)!.leadingGapFrames, 0);
      expect(s.canUndo, undoDepthProbe);
    });
  });

  group('cut range selection (UI-R18 #1, O2c)', () {
    /// Three cuts on the default track.
    (EditorSessionManager, CutId, CutId, CutId) threeCutSession() {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      cutVerbsOf(s).createCut();
      cutVerbsOf(s).createCut();
      final track = s.repository.requireProject().tracks.first;
      return (s, track.cuts[0].id, track.cuts[1].id, track.cuts[2].id);
    }

    test('a selection drag paints a contiguous run in track order, '
        'whichever way it sweeps', () {
      final (s, first, second, third) = threeCutSession();

      selectCutRun(s, first, second);
      expect(s.storyboardRows.storyboardSelectedCutIds, [first, second]);

      // Backwards sweep normalizes; a head dragged off the left edge
      // clamps at frame 0.
      s.updateStoryboardCutSelectionByFrame(
        anchorGlobalFrame: layoutStart(s, third),
        headGlobalFrame: -5,
      );
      expect(s.storyboardRows.storyboardSelectedCutIds, [first, second, third]);

      s.clearStoryboardCutSelection();
      expect(s.storyboardRows.storyboardSelectedCutIds, isEmpty);
    });

    test('a packed run has nowhere to slide: it stops at contact rather '
        'than shoving the follower along', () {
      final (s, first, second, third) = threeCutSession();
      final thirdStart = layoutStart(s, third);

      // No gaps anywhere: the run already touches the third cut, so a
      // small nudge right changes nothing at all (a bigger one would
      // reorder — see below).
      selectCutRun(s, first, second);
      expect(s.cutMove.beginCutMoveDrag(first), isTrue);
      s.cutMove.updateCutMoveDrag(5);
      expect(s.dragPreview.value, isNull);
      s.cutMove.endCutMoveDrag();

      expect(layoutStart(s, first), 0);
      expect(layoutStart(s, second), s.cutById(first)!.duration);
      expect(layoutStart(s, third), thirdStart);
    });

    test('a drag past the neighbour\'s seat REORDERS the track, and '
        'the whole selected run crosses in one undo step', () {
      final (s, first, second, third) = threeCutSession();
      final undoDepthBefore = s.canUndo;

      // [first, second] dragged right past the third cut: the run's seat
      // beyond it is 24 frames of travel (the neighbour's length), and 36
      // is well past it.
      selectCutRun(s, first, second);
      expect(s.cutMove.beginCutMoveDrag(first), isTrue);
      s.cutMove.updateCutMoveDrag(36);
      // The preview already shows the new order.
      expect(previewOrderOf(s), [third, first, second]);
      s.cutMove.endCutMoveDrag();

      expect(
        [
          for (final cut in s.repository.requireProject().tracks.first.cuts)
            cut.id,
        ],
        [third, first, second],
      );
      expect(undoDepthBefore || s.canUndo, isTrue);

      s.undo();
      expect(
        [
          for (final cut in s.repository.requireProject().tracks.first.cuts)
            cut.id,
        ],
        [first, second, third],
      );
    });

    test('a swap leaves the gaps with their POSITIONS — the rear cut takes '
        'over the vacated head instead of jumping to frame 0 (D16)', () {
      final (s, first, second) = twoCutSession();
      // Give the FIRST cut a 5-frame lead-in: its start edge trims from
      // the front, the one gesture that can empty the head of the film.
      edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.start);
      edgeDragOf(s).updateCutEdgeDrag(5);
      edgeDragOf(s).endCutEdgeDrag();
      expect(layoutStart(s, first), 5);
      final firstDuration = s.cutById(first)!.duration;
      final secondDuration = s.cutById(second)!.duration;

      // first's seat past second costs second's length of travel.
      expect(s.cutMove.beginCutMoveDrag(first), isTrue);
      s.cutMove.updateCutMoveDrag(secondDuration);
      s.cutMove.endCutMoveDrag();

      expect(
        [
          for (final cut in s.repository.requireProject().tracks.first.cuts)
            cut.id,
        ],
        [second, first],
      );
      // ⛔The old commit permuted cuts that each kept their OWN gap:
      // second carried its 0 to the head and landed on frame 0 (the
      // 『1번』 jump), with the five empty frames pushed between the two.
      expect(
        layoutStart(s, second),
        5,
        reason: 'the head keeps its five empty frames',
      );
      expect(layoutStart(s, first), 5 + secondDuration);

      // ONE undo step restores the order AND the gaps together.
      s.undo();
      expect(
        [
          for (final cut in s.repository.requireProject().tracks.first.cuts)
            cut.id,
        ],
        [first, second],
      );
      expect(layoutStart(s, first), 5);
      expect(layoutStart(s, second), 5 + firstDuration);
    });

    test('a swapped cut keeps following the hand into the free space past '
        'its seat (UI 08-14 #5, stated in cuts)', () {
      final (s, first, second) = twoCutSession();
      edgeDragOf(s).beginCutEdgeDrag(cutId: first, edge: TimelineBlockEdge.start);
      edgeDragOf(s).updateCutEdgeDrag(5);
      edgeDragOf(s).endCutEdgeDrag();
      final secondDuration = s.cutById(second)!.duration;

      expect(s.cutMove.beginCutMoveDrag(first), isTrue);
      // Three frames past the seat: the swap happened at second's length
      // of travel, and the drag goes on re-timing in the new rank.
      s.cutMove.updateCutMoveDrag(secondDuration + 3);
      s.cutMove.endCutMoveDrag();

      expect(
        [
          for (final cut in s.repository.requireProject().tracks.first.cuts)
            cut.id,
        ],
        [second, first],
      );
      expect(
        layoutStart(s, first),
        5 + secondDuration + 3,
        reason: 'the block is where the hand is, not on its seat',
      );
    });

    // [dragPreview] is DISPLAY, shared by every drag family; any consumer
    // may clear it and another family may overwrite it mid-flight. The
    // commit must read the family's own stored after-state — the invariant
    // the exposure-edge family documents at its after-fields. These three
    // die if endCutMoveDrag goes back to reading the channel.
    test('a re-time commit survives the display channel being cleared', () {
      final (s, first, second) = twoCutSession();
      final firstStart = layoutStart(s, first);
      openGapBefore(s, second, 3);

      expect(s.cutMove.beginCutMoveDrag(first), isTrue);
      s.cutMove.updateCutMoveDrag(5);
      s.dragPreview.value = null; // A consumer dropped the preview.
      s.cutMove.endCutMoveDrag();

      expect(layoutStart(s, first), firstStart + 3);
    });

    test('a reorder commit survives the display channel being cleared', () {
      final (s, first, second, third) = threeCutSession();

      expect(s.cutMove.beginCutMoveDrag(first), isTrue);
      s.cutMove.updateCutMoveDrag(24);
      s.dragPreview.value = null; // A consumer dropped the preview.
      s.cutMove.endCutMoveDrag();

      expect(
        [
          for (final cut in s.repository.requireProject().tracks.first.cuts)
            cut.id,
        ],
        [second, first, third],
      );
    });

    test('a foreign preview on the channel does not leak into the commit',
        () {
      final (s, first, second) = twoCutSession();
      final firstStart = layoutStart(s, first);
      openGapBefore(s, second, 3);

      expect(s.cutMove.beginCutMoveDrag(first), isTrue);
      s.cutMove.updateCutMoveDrag(5);
      // Another family overwrites the shared channel mid-flight.
      s.dragPreview.value = CutTrimDragPreview(
        previewDurations: const {},
        previewGaps: {second: 9},
      );
      s.cutMove.endCutMoveDrag();

      // The commit is this drag's own plan — not the impostor's gaps.
      expect(layoutStart(s, first), firstStart + 3);
      expect(s.cutById(second)!.leadingGapFrames, isNot(9));
    });

    test('with follower slack the run slides INTO the gap: members keep '
        'formation, the follower holds still', () {
      final (s, first, second, third) = threeCutSession();

      // Open a 6-frame gap before the THIRD cut.
      openGapBefore(s, third, 6);
      final thirdStart = layoutStart(s, third);

      selectCutRun(s, first, second);
      expect(s.cutMove.beginCutMoveDrag(second), isTrue);
      s.cutMove.updateCutMoveDrag(4);
      s.cutMove.endCutMoveDrag();

      // The run moved 4 together; the third cut's gap absorbed it all.
      expect(layoutStart(s, first), 4);
      expect(layoutStart(s, second), 4 + s.cutById(first)!.duration);
      expect(layoutStart(s, third), thirdStart);
      expect(s.cutById(third)!.leadingGapFrames, 2);
    });

    test('deleteSelectedCuts removes the run as ONE undo step; deleting '
        'every cut is refused', () {
      final (s, first, second, third) = threeCutSession();

      // Selecting ALL cuts: delete stands down (the project never
      // empties).
      selectCutRun(s, first, third);
      expect(cutVerbsOf(s).canDeleteSelectedCuts, isFalse);
      cutVerbsOf(s).deleteSelectedCuts();
      expect(s.repository.requireProject().tracks.first.cuts.length, 3);

      // A two-cut run deletes in one step and clears the selection.
      selectCutRun(s, first, second);
      expect(cutVerbsOf(s).canDeleteSelectedCuts, isTrue);
      cutVerbsOf(s).deleteSelectedCuts();
      final cutsAfter = s.repository.requireProject().tracks.first.cuts;
      expect([for (final cut in cutsAfter) cut.id], [third]);
      expect(s.storyboardRows.storyboardSelectedCutIds, isEmpty);

      // ONE undo restores both.
      s.undo();
      final cutsRestored = s.repository.requireProject().tracks.first.cuts;
      expect([for (final cut in cutsRestored) cut.id], [first, second, third]);
    });

    test('a cut picked from the gap before it is deleted from there, and the '
        'undo brings it back', () {
      final (s, first, second, third) = threeCutSession();
      openGapBefore(s, third, 4);
      final before = s.repository.requireProject();
      final inTheGap = layoutStart(s, third) - 2;

      // The hand presses the gap — no cut is stood in there — and sweeps
      // on over the cut behind it, which stands in none.
      s.selectGlobalFrame(inTheGap);
      expect(s.activeCutId, isNull);
      s.updateStoryboardCutSelectionByFrame(
        anchorGlobalFrame: inTheGap,
        headGlobalFrame: layoutStart(s, third),
      );
      expect(s.activeCutId, isNull);
      final picked = s.storyboardRows.storyboardSelectedCutIds;
      expect(picked, contains(third));
      expect(picked, isNot(contains(first)));

      cutVerbsOf(s).deleteActiveCut();
      expect(
        [
          for (final cut in s.repository.requireProject().tracks.first.cuts)
            cut.id,
        ],
        [
          for (final cut in [first, second, third])
            if (!picked.contains(cut)) cut,
        ],
      );

      s.undo();
      expect(s.repository.requireProject(), before);
    });

    test('deleteActiveCut routes to the selection while one is live', () {
      final (s, first, second, third) = threeCutSession();
      s.selectCut(third);

      selectCutRun(s, first, second);
      cutVerbsOf(s).deleteActiveCut();

      // The SELECTED run went, not the active cut.
      final cutsAfter = s.repository.requireProject().tracks.first.cuts;
      expect([for (final cut in cutsAfter) cut.id], [third]);
      expect(s.activeCutId, third);
    });
  });
}

/// The collaborator that owns the laws above, under its OWN name.
///
/// 🚨`tool/mutation_run.dart` picks the tests that will witness a mutation by
/// asking which tests IMPORT the file. Round 8 carved ~50 collaborators out of
/// `EditorSessionManager` and every pin still arrived through the session, so
/// 63 of the 71 files under `lib/src/ui/session/` reported UNNAMED and the
/// campaign skipped exactly the code that round wrote. ⛔Widening the runner to
/// transitive reachability was tried and reverted (one small file drew 390
/// namers); a collaborator that holds a law gets a test that names it instead.
CutVerbs cutVerbsOf(EditorSessionManager session) => session.cutVerbs;

/// The collaborator that owns the laws above, under its OWN name.
///
/// 🚨`tool/mutation_run.dart` picks the tests that will witness a mutation by
/// asking which tests IMPORT the file. Round 8 carved ~50 collaborators out of
/// `EditorSessionManager` and every pin still arrived through the session, so
/// 63 of the 71 files under `lib/src/ui/session/` reported UNNAMED and the
/// campaign skipped exactly the code that round wrote. ⛔Widening the runner to
/// transitive reachability was tried and reverted (one small file drew 390
/// namers); a collaborator that holds a law gets a test that names it instead.
EdgeDragVerbs edgeDragOf(EditorSessionManager session) => session.edgeDrag;
