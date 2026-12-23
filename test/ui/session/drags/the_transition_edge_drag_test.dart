import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/ui/session/drags/transition_edge_drag.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

/// The transition row's edge drag — the FIRST drag session, and the one
/// that had no test naming it (the audit's untested-file pass,
/// 2026-09-05).
void main() {
  Layer transitionRow(Map<int, InstructionEvent> instructions) => Layer(
    id: const LayerId('tr'),
    name: 'transition',
    frames: const [],
    timeline: const {},
    kind: LayerKind.transition,
    instructions: instructions,
  );

  InstructionEvent span(int length) =>
      InstructionEvent(instructionId: 'fade', length: length);

  ({
    TransitionEdgeDrag? drag,
    ValueNotifier<TimelineDragPreview?> preview,
    List<({Map<int, InstructionEvent> instructions, String description})>
    commits,
  })
  open({
    Layer? layer,
    int spanStartIndex = 4,
    TimelineBlockEdge edge = TimelineBlockEdge.end,
    LayerId? layerId,
    bool Function(Layer row)? keepsCameraKeys,
  }) {
    final preview = ValueNotifier<TimelineDragPreview?>(null);
    addTearDown(preview.dispose);
    final commits =
        <({Map<int, InstructionEvent> instructions, String description})>[];
    return (
      drag: TransitionEdgeDrag.begin(
        layer: layer ?? transitionRow({4: span(6)}),
        spanStartIndex: spanStartIndex,
        edge: edge,
        layerId: layerId,
        preview: preview,
        // The cut's form stands out by name, so a case can tell which of the
        // two forms it is reading.
        formsOf: (row) =>
            (shown: row.copyWith(name: 'in the cut'), global: row),
        keepsCameraKeys: keepsCameraKeys ?? (_) => true,
        camerasCarriedBy: (_) => const {},
        commitInstructions: (instructions, {required description}) =>
            commits.add((instructions: instructions, description: description)),
      ),
      preview: preview,
      commits: commits,
    );
  }

  /// The row as the drag would leave it, on the global axis — the form the
  /// storyboard's strip draws.
  Layer? inFlight(ValueNotifier<TimelineDragPreview?> preview) =>
      timelineDragPreviewGlobalLayerFor(preview.value, const LayerId('tr'));

  test('a step publishes the row\'s two forms in the SE rows\' shape — the '
      'cut\'s for the timeline, the track\'s for the storyboard', () {
    final session = open();

    session.drag!.update(3);

    expect(
      timelineDragPreviewLayerFor(
        session.preview.value,
        const LayerId('tr'),
      )?.name,
      'in the cut',
    );
    expect(inFlight(session.preview)?.instructions[4]?.length, 9);
  });

  test('⛔no span starts there — no object, no drag', () {
    expect(open(spanStartIndex: 99).drag, isNull);
  });

  test('🚨a grip belonging to ANOTHER track\'s row is refused rather than '
      'silently retiming this track\'s span — every verb here is '
      'active-track scoped', () {
    expect(open(layerId: const LayerId('somebody-else')).drag, isNull);
  });

  test('the row\'s own id is accepted', () {
    expect(open(layerId: const LayerId('tr')).drag, isNotNull);
  });

  test('dragging the END edge out lengthens the span, live', () {
    final session = open();

    session.drag!.update(3);

    expect(inFlight(session.preview)?.instructions[4]?.length, 9);
    expect(session.commits, isEmpty, reason: 'nothing lands mid-drag');
  });

  test('dragging the START edge moves where the span begins', () {
    final session = open(edge: TimelineBlockEdge.start);

    session.drag!.update(2);

    final instructions = inFlight(session.preview)!.instructions;
    expect(instructions.containsKey(4), isFalse);
    expect(instructions[6]?.length, 4);
  });

  // I-179 (유저 2026-11-19): 「블록을 사용하는거라면 모든것에 법 통일적용」.
  test('the START edge pulled back past its span takes it — and the span '
      'glued in front follows the edge, in one step', () {
    final session = open(
      layer: transitionRow({0: span(4), 4: span(6), 12: span(3)}),
      edge: TimelineBlockEdge.start,
    );

    session.drag!.update(6);
    expect(inFlight(session.preview)!.instructions, {
      0: span(10),
      12: span(3),
    });

    session.drag!.commit();
    expect(session.commits.single.instructions, {0: span(10), 12: span(3)});
  });

  // I-237 (유저 2026-12-22), the way back's mirror.
  test('the START edge pulled forward past the span in front takes it', () {
    final session = open(
      layer: transitionRow({0: span(4), 4: span(6), 12: span(3)}),
      edge: TimelineBlockEdge.start,
    );

    session.drag!.update(-4);
    expect(inFlight(session.preview)!.instructions, {
      0: span(10),
      12: span(3),
    });

    session.drag!.commit();
    expect(session.commits.single.instructions, {0: span(10), 12: span(3)});
  });

  test('commit lands ONE step with its own description, from the drag\'s '
      'stored after-state', () {
    final session = open();

    session.drag!.update(3);
    session.drag!.commit();

    expect(session.commits.single.instructions[4]?.length, 9);
    expect(session.commits.single.description, 'Resize transition');
    expect(session.preview.value, isNull, reason: 'the closer clears it');
  });

  test('🚨a delta that lands on NO CHANGE commits nothing', () {
    final session = open();

    session.drag!.update(3);
    session.drag!.update(0);
    session.drag!.commit();

    expect(session.commits, isEmpty);
    expect(session.preview.value, isNull);
  });

  test('dragging the end edge all the way IN floors the span at one frame '
      '— a transition with no frames is not a transition', () {
    final session = open();

    session.drag!.update(-999);
    session.drag!.commit();

    expect(session.commits.single.instructions[4]?.length, 1);
  });

  test('a drag whose clamp lands back on the same span commits nothing', () {
    // ⚠️It is the SHIFT that answers here: it returns null rather than an
    // equal map (`instruction_span_editing`, pinned by its own test), so
    // the commit's `after == _before` clause never fires. The clause stays
    // as the drag's own guard against that contract moving — measured
    // unreachable 2026-09-05, and the drag says so at its site.
    final session = open(layer: transitionRow({4: span(1)}));

    session.drag!.update(-5);
    session.drag!.commit();

    expect(session.commits, isEmpty);
    expect(session.preview.value, isNull);
  });

  test('🚨an edge that would draw a cut past its camera keys stops short of '
      'them — on the nearest step back that does not (I-73-camera-row-Q7)', () {
    // The track's cuts keep their keys while the span keeps 4 frames.
    final session = open(
      keepsCameraKeys: (row) => row.instructions[4]!.length >= 4,
    );

    session.drag!.update(-1);
    expect(inFlight(session.preview)?.instructions[4]?.length, 5);
    session.drag!.update(-5);
    expect(
      inFlight(session.preview)?.instructions[4]?.length,
      4,
      reason: 'held at the floor, not at the last step',
    );
    session.drag!.update(-999);
    expect(inFlight(session.preview)?.instructions[4]?.length, 4);

    session.drag!.commit();
    expect(session.commits.single.instructions[4]?.length, 4);
  });

  test('an edge already at the floor lands nothing when pushed in', () {
    final session = open(
      keepsCameraKeys: (row) => row.instructions[4]!.length >= 6,
    );

    session.drag!.update(-3);
    session.drag!.commit();

    expect(session.preview.value, isNull);
    expect(session.commits, isEmpty);
  });

  test('cancel drops the preview and touches no history', () {
    final session = open();

    session.drag!.update(3);
    session.drag!.cancel();

    expect(session.commits, isEmpty);
    expect(session.preview.value, isNull);
  });
}
