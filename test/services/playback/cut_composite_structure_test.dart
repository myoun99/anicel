import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/playback/cut_composite_structure.dart';
import 'package:anicel/src/services/playback/cut_frame_composite_signature.dart';
import 'package:anicel/src/services/playback/cut_frame_composite_spans.dart';

/// I-22: the rulers ask readiness per span of one picture. The spans must
/// be EXACTLY what asking every frame would give — across the chunk seams
/// they are learned in, from any window start, and past the drawings.
///
/// 🗣️opening-a-cut-holds-the-ui-before-the-band-starts-Q1 = later (유저
/// 2026-12-18): an ask lays no tree. It says what is learned — and the
/// tail, known from the start — and the asker learns the rest a chunk at a
/// time; a cut after an edit says the spans of the cut before it till then.
void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);

  Frame frame(String id) =>
      Frame(id: FrameId(id), duration: 1);

  TimelineExposure drawing(String id, int length) =>
      TimelineExposure.drawing(FrameId(id), length: length);

  /// Every way a picture changes, laid across the 64-frame chunk seams: a
  /// held drawing crossing a seam, a hole, a pose tween over a hold, and a
  /// HIDDEN row whose block reaches furthest — so the authored extent ends
  /// on frames that already show nothing.
  Cut cut() => Cut(
    id: const CutId('cut'),
    name: 'Cut',
    duration: 200,
    canvasSize: canvasSize,
    layers: [
      Layer(
        id: const LayerId('held'),
        name: 'A',
        frames: [frame('a'), frame('b'), frame('c')],
        timeline: {
          0: drawing('a', 70),
          70: drawing('b', 60),
          140: drawing('c', 100),
        },
      ),
      Layer(
        id: const LayerId('tween'),
        name: 'B',
        frames: [frame('t')],
        timeline: {100: drawing('t', 50)},
        transformTrack: TransformTrack(
          keyframes: {
            110: TransformPose(center: CanvasPoint(x: 0, y: 0)),
            120: TransformPose(center: CanvasPoint(x: 10, y: 0)),
          },
        ),
      ),
      Layer(
        id: const LayerId('hidden'),
        name: 'C',
        frames: [frame('h')],
        timeline: {0: drawing('h', 260)},
        isVisible: false,
      ),
    ],
  );

  CutFrameCompositeSignature structureAt(Cut of, int frameIndex) =>
      computeCutFrameCompositeSignature(
        cut: of,
        frameIndex: frameIndex,
        revisionOf: (_, _) => 0,
      );

  /// The answer asking every frame gives.
  List<(int, int)> everyFrame(Cut of, int start, int end) {
    final spans = <(int, int)>[];
    CutFrameCompositeSignature? current;
    for (var frameIndex = start; frameIndex < end; frameIndex += 1) {
      final structure = structureAt(of, frameIndex);
      if (current != null && structure == current) {
        spans.last = (spans.last.$1, frameIndex + 1);
        continue;
      }
      spans.add((frameIndex, frameIndex + 1));
      current = structure;
    }
    return spans;
  }

  /// [of]'s spans in `[start, end)` once every chunk there is learned.
  List<CutFrameCompositeSpan> learnedSpans(Cut of, int start, int end) {
    while (learnCompositeStructureIn(of, start: start, end: end) !=
        StructureLearning.nothingLeft) {}
    final (:spans, :learned) = knownCompositeStructureSpansIn(
      of,
      start: start,
      end: end,
    );
    expect(learned, isTrue);
    return spans;
  }

  List<(int, int)> bounds(Cut of, int start, int end) => [
    for (final span in learnedSpans(of, start, end))
      (span.start, span.endExclusive),
  ];

  List<(int, int)> boundsOf(List<CutFrameCompositeSpan> spans) => [
    for (final span in spans) (span.start, span.endExclusive),
  ];

  test('every window gives exactly the spans asking every frame would', () {
    final held = cut();
    for (final (start, end) in [
      (0, 400),
      (5, 70),
      (63, 65),
      (64, 128),
      (100, 125),
      (239, 262),
      (250, 300),
      (500, 520),
      (0, 1),
    ]) {
      expect(
        bounds(held, start, end),
        everyFrame(held, start, end),
        reason: 'window [$start, $end)',
      );
    }
  });

  test('each span is named by the structure of every frame it holds', () {
    final held = cut();
    for (final span in learnedSpans(held, 0, 300)) {
      expect(span.signature, structureAt(held, span.start));
      expect(span.signature, structureAt(held, span.endExclusive - 1));
    }
  });

  test('the frames past the drawings are ONE span, joined to the stretch '
      'before them that already shows nothing', () {
    final held = cut();

    final tail = learnedSpans(held, 0, 1000000).last;

    expect((tail.start, tail.endExclusive), (240, 1000000));
    expect(tail.signature.nodes, isEmpty);
  });

  test('a ten-minute window resolves the drawings, never the tail', () {
    final held = cut();
    final before = debugCompositeStructureFramesResolved;

    learnedSpans(held, 0, 14400);

    expect(
      debugCompositeStructureFramesResolved - before,
      260,
      reason: 'the authored extent is 260 frames; the other 14,140 are '
          'one span nobody resolves',
    );
  });

  test('a window costs about itself, and a second ask costs nothing', () {
    final long = Cut(
      id: const CutId('long'),
      name: 'Long',
      duration: 10000,
      canvasSize: canvasSize,
      layers: [
        Layer(
          id: const LayerId('held'),
          name: 'A',
          frames: [frame('a')],
          timeline: {0: drawing('a', 10000)},
        ),
      ],
    );
    final before = debugCompositeStructureFramesResolved;

    learnedSpans(long, 5000, 5100);
    final first = debugCompositeStructureFramesResolved - before;
    learnedSpans(long, 5000, 5100);

    expect(first, lessThanOrEqualTo(3 * 64));
    expect(debugCompositeStructureFramesResolved - before, first);
  });

  test('an edited cut is a new instance and is read again', () {
    final held = cut();
    learnedSpans(held, 0, 300);
    final edited = held.copyWith(
      layers: [
        for (final layer in held.layers)
          if (layer.id == const LayerId('held'))
            layer.copyWith(
              timeline: {0: drawing('a', 30), 30: drawing('b', 100)},
            )
          else
            layer,
      ],
    );

    expect(bounds(edited, 0, 300), everyFrame(edited, 0, 300));
    expect(bounds(edited, 0, 300), isNot(bounds(held, 0, 300)));
  });

  test('an ask lays no tree: it says the tail and nothing it has not '
      'learned', () {
    final held = cut();
    final before = debugCompositeStructureFramesResolved;

    final (:spans, :learned) = knownCompositeStructureSpansIn(
      held,
      start: 0,
      end: 400,
    );

    expect(debugCompositeStructureFramesResolved - before, 0);
    expect(learned, isFalse);
    expect(boundsOf(spans), [(260, 400)], reason: 'the authored extent');
    expect(spans.single.signature.nodes, isEmpty);
  });

  test('a learning learns one chunk, and says when there is none left', () {
    final held = cut();
    final before = debugCompositeStructureFramesResolved;

    StructureLearning learnOn() =>
        learnCompositeStructureIn(held, start: 70, end: 140);
    expect(learnOn(), StructureLearning.aChunk);
    expect(debugCompositeStructureFramesResolved - before, 64);
    expect(
      boundsOf(
        knownCompositeStructureSpansIn(held, start: 70, end: 140).spans,
      ),
      everyFrame(held, 70, 128),
      reason: 'chunk [64, 128) is learned; [128, 140) is not said',
    );
    expect(learnOn(), StructureLearning.aChunk);
    expect(learnOn(), StructureLearning.nothingLeft);
    expect(
      boundsOf(
        knownCompositeStructureSpansIn(held, start: 70, end: 140).spans,
      ),
      everyFrame(held, 70, 140),
    );
  });

  // opening-a-cut-holds-the-ui-before-the-band-starts (2026-12-19): a chunk
  // learned in one go stopped the UI thread for as long as its frames took.
  test('a chunk learned says nothing past its own frames, a drawing held '
      'over the seam or not', () {
    // The held row alone: a keyed one makes each frame a stretch of its own.
    final held = cut().copyWith(layers: [cut().layers.first]);
    learnCompositeStructureIn(held, start: 0, end: 64);
    final (:spans, :learned) = knownCompositeStructureSpansIn(
      held,
      start: 0,
      end: 128,
    );
    expect(learned, isFalse);
    expect(boundsOf(spans), [(0, 64)]);
  });

  test('🚨a learning told enough after each frame learns one frame a time, '
      'goes on where it left off, and says nothing of the chunk till it is '
      'whole', () {
    final held = cut();
    for (var learned = 1; learned <= 64; learned += 1) {
      final before = debugCompositeStructureFramesResolved;
      expect(
        knownCompositeStructureSpansIn(held, start: 0, end: 64).learned,
        isFalse,
        reason: 'after ${learned - 1} of its frames',
      );
      expect(
        learnCompositeStructureIn(held, start: 0, end: 64, enough: () => true),
        learned < 64 ? StructureLearning.underWay : StructureLearning.aChunk,
      );
      expect(debugCompositeStructureFramesResolved - before, 1);
    }
    expect(
      boundsOf(knownCompositeStructureSpansIn(held, start: 0, end: 64).spans),
      everyFrame(held, 0, 64),
    );
  });

  Cut editedHolds(Cut held, Map<int, TimelineExposure> timeline) =>
      held.copyWith(
        layers: [
          for (final layer in held.layers)
            if (layer.id == const LayerId('held'))
              layer.copyWith(timeline: timeline)
            else
              layer,
        ],
      );

  test('a cut after an edit says the spans of the cut before it till it '
      'learns its own', () {
    final held = cut();
    final shown = boundsOf(learnedSpans(held, 0, 300));
    final edited = editedHolds(held, {
      0: drawing('a', 30),
      30: drawing('b', 100),
    });
    final before = debugCompositeStructureFramesResolved;

    final (:spans, :learned) = knownCompositeStructureSpansIn(
      edited,
      start: 0,
      end: 300,
      before: held,
    );

    expect(debugCompositeStructureFramesResolved - before, 0);
    expect(learned, isFalse);
    expect(boundsOf(spans), shown);
    expect(bounds(edited, 0, 300), everyFrame(edited, 0, 300));
    expect(everyFrame(edited, 0, 300), isNot(shown), reason: '⛔CONTROL');
  });

  test('a carried span stops where the drawings of the cut after the edit '
      'stop', () {
    final held = cut();
    learnedSpans(held, 0, 300);
    final shorter = held.copyWith(
      layers: [
        for (final layer in held.layers)
          if (layer.id == const LayerId('hidden'))
            layer.copyWith(timeline: {0: drawing('h', 100)})
          else if (layer.id == const LayerId('held'))
            layer.copyWith(timeline: {0: drawing('a', 70)})
          else
            layer,
      ],
    );

    final (:spans, learned: _) = knownCompositeStructureSpansIn(
      shorter,
      start: 0,
      end: 300,
      before: held,
    );

    final tail = spans.last;
    expect(tail.signature.nodes, isEmpty);
    expect(tail.endExclusive, 300);
    expect(tail.start, lessThanOrEqualTo(150), reason: 'its extent is 150');
    for (final span in spans.take(spans.length - 1)) {
      expect(span.endExclusive, lessThanOrEqualTo(150));
    }
  });
}
