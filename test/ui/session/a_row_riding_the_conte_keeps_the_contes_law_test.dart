import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';

import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_coverage.dart'
    show timelineKeptByItsEnd;
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// 🗣️F-650 (유저 2026-12-05): 「콘티레이어의 프리 어태치 레이어 … 컷길이
/// 넘어서 만들수있는 구조인데, 일단 넘어서 만들어지는게 로컬이랑 글로벌이랑
/// 어긋나니 … 일반 콘티 레이어랑 법 통일. 항상 컷 끝까지 길이를 가진다던가
/// 그런 규칙들 싹 통일적용」 — an attach row takes its base's kind, and a row
/// riding the conte keeps the conte's law: it tiles its cut, its last edge
/// is the cut's end, and no frame of it stands outside the cut. The same
/// row riding a cel layer is timed like any drawing row (UI-R21 #3).
///
/// ↩️I-73 (2026-10-08) had taken the riders out of that law, and a free
/// one's blocks ran on past the cut's end — drawn by the cut's own
/// timeline, not by the track's conte.
void main() {
  /// A free attach row holding [blocks] — `start: length`.
  Layer rider(String id, LayerKind kind, String base, Map<int, int> blocks) =>
      Layer(
        id: LayerId(id),
        name: id,
        kind: kind,
        attachedToLayerId: LayerId(base),
        attachedPlacement: AttachedPlacement.above,
        attachedMode: AttachedMode.free,
        frames: [
          for (final start in blocks.keys)
            Frame(id: FrameId('$id-$start'), duration: 1),
        ],
        timeline: {
          for (final MapEntry(key: start, value: length) in blocks.entries)
            start: TimelineExposure.drawing(
              FrameId('$id-$start'),
              length: length,
            ),
        },
      );

  /// A row of [kind] holding [blocks], standing by itself.
  Layer row(String id, LayerKind kind, Map<int, int> blocks) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: [
      for (final start in blocks.keys)
        Frame(id: FrameId('$id-$start'), duration: 1),
    ],
    timeline: {
      for (final MapEntry(key: start, value: length) in blocks.entries)
        start: TimelineExposure.drawing(FrameId('$id-$start'), length: length),
    },
  );

  Cut cutOf(String id, int duration, List<Layer> layers) => Cut(
    id: CutId(id),
    name: id,
    duration: duration,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: layers,
  );

  EditorSessionManager sessionOf(List<Cut> cuts) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('riders'),
        name: 'Riders',
        createdAt: DateTime.utc(2026, 12, 5),
        tracks: [Track(id: const TrackId('t1'), name: 'V1', cuts: cuts)],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  /// One twelve-frame cut: a cel layer and the conte, each with a free
  /// attach row riding it — four frames, then the rest of the cut.
  EditorSessionManager oneCut() => sessionOf([
    cutOf('a', 12, [
      row('cel', LayerKind.animation, {0: 12}),
      rider('on-cel', LayerKind.animation, 'cel', {0: 4, 4: 8}),
      row('conte', LayerKind.storyboard, {0: 12}),
      rider('on-conte', LayerKind.storyboard, 'conte', {0: 4, 4: 8}),
    ]),
  ]);

  Cut cutNamed(EditorSessionManager session, String id) => session.repository
      .requireProject()
      .tracks
      .single
      .cuts
      .firstWhere((cut) => cut.id == CutId(id));

  /// [id]'s real blocks in [cut] as `start+length`.
  List<String> blocksOf(
    EditorSessionManager session,
    String id, {
    String cut = 'a',
  }) => [
    for (final entry
        in cutNamed(session, cut).layers
            .firstWhere((layer) => layer.id == LayerId(id))
            .timeline
            .entries)
      if (!entry.value.ghost) '${entry.key}+${entry.value.length}',
  ];

  int lengthOf(EditorSessionManager session, [String cut = 'a']) =>
      cutNamed(session, cut).duration;

  void standOn(EditorSessionManager session, String id, int frame) {
    session.selectLayer(LayerId(id));
    session.selectFrameIndex(frame);
    expect(session.activeLayerId, LayerId(id), reason: 'fixture: standing');
  }

  test('the row riding the conte is a covering row, as the conte is — the '
      'row riding a cel layer is not', () {
    final layers = cutNamed(oneCut(), 'a').layers;
    Layer named(String id) =>
        layers.firstWhere((layer) => layer.id == LayerId(id));
    expect(layerCoversWithoutGaps(named('on-conte')), isTrue);
    expect(layerCoversWithoutGaps(named('conte')), isTrue);
    expect(
      layerCoversWithoutGaps(named('on-cel')),
      isFalse,
      reason: 'LIVENESS: the question tells a drawing row from a covering one',
    );
  });

  test('🚨a comma set on a block of it moves the cut\'s end, as the conte\'s '
      'own does — and the conte follows the cut', () {
    final shorter = oneCut();
    standOn(shorter, 'on-conte', 4);
    shorter.edgeDrag.setCommaForTimelineCursor(6);
    expect(blocksOf(shorter, 'on-conte'), ['0+4', '4+6']);
    expect(lengthOf(shorter), 10);
    expect(blocksOf(shorter, 'conte'), ['0+10']);

    final longer = oneCut();
    standOn(longer, 'on-conte', 4);
    longer.edgeDrag.setCommaForTimelineCursor(10);
    expect(blocksOf(longer, 'on-conte'), ['0+4', '4+10']);
    expect(lengthOf(longer), 14);
    expect(blocksOf(longer, 'conte'), ['0+14']);

    final onCel = oneCut();
    standOn(onCel, 'on-cel', 4);
    onCel.edgeDrag.setCommaForTimelineCursor(6);
    expect(
      lengthOf(onCel),
      12,
      reason: 'LIVENESS: a row riding a cel layer leaves the cut alone',
    );
  });

  test('🚨an edge dragged on a block of it moves the cut\'s end — alone, and '
      'inside a selection', () {
    for (final selected in const [false, true]) {
      final session = oneCut();
      standOn(session, 'on-conte', 4);
      if (selected) {
        session.frameRangeSelection.value = const TimelineFrameRangeSelection(
          layerId: LayerId('on-conte'),
          startIndex: 4,
          endIndexExclusive: 12,
        );
      }
      expect(
        session.edgeDrag.beginExposureEdgeDrag(
          layerId: const LayerId('on-conte'),
          blockStartIndex: 4,
          edge: TimelineBlockEdge.end,
        ),
        isTrue,
        reason: 'fixture: its last edge drags',
      );
      session.edgeDrag.updateExposureEdgeDrag(-2);
      session.edgeDrag.endExposureEdgeDrag();

      final why = selected ? 'inside a selection' : 'alone';
      expect(blocksOf(session, 'on-conte'), ['0+4', '4+6'], reason: why);
      expect(lengthOf(session), 10, reason: why);
    }
  });

  test('🚨a band over the conte and the row riding it, an edge dragged on — '
      'the cut takes the furthest end the two rows reach, whichever is '
      'gripped and whichever has more blocks', () {
    const three = {0: 4, 4: 4, 8: 4};
    const two = {0: 6, 6: 6};
    for (final (conte, onConte) in const [(two, three), (three, two)]) {
      for (final gripped in const ['conte', 'on-conte']) {
        final session = sessionOf([
          cutOf('a', 12, [
            row('conte', LayerKind.storyboard, conte),
            rider('on-conte', LayerKind.storyboard, 'conte', onConte),
          ]),
        ]);
        standOn(session, gripped, 0);
        session.frameRangeSelection.value = TimelineFrameRangeSelection(
          layerId: LayerId(gripped),
          startIndex: 0,
          endIndexExclusive: 12,
          layerIds: const [LayerId('on-conte'), LayerId('conte')],
        );
        expect(
          session.edgeDrag.beginExposureEdgeDrag(
            layerId: LayerId(gripped),
            blockStartIndex: 0,
            edge: TimelineBlockEdge.end,
          ),
          isTrue,
          reason: 'fixture: the edge drags',
        );
        session.edgeDrag.updateExposureEdgeDrag(1);
        session.edgeDrag.endExposureEdgeDrag();

        final why = 'the conte ${conte.length} blocks, gripped on $gripped';
        expect(
          lengthOf(session),
          15,
          reason: '$why: three blocks grown a frame each end at 15, two at 14',
        );
        expect(
          blocksOf(session, conte.length == 3 ? 'conte' : 'on-conte'),
          ['0+5', '5+5', '10+5'],
          reason: why,
        );
        expect(
          blocksOf(session, conte.length == 3 ? 'on-conte' : 'conte'),
          ['0+7', '7+8'],
          reason: '$why: the shorter row holds to the cut',
        );
      }
    }
  });

  test('🚨the conte\'s last comma stops at the last division of a row riding '
      'it — a frame left to its last block, as to the conte\'s own panel', () {
    final session = oneCut();
    standOn(session, 'conte', 0);
    session.edgeDrag.setCommaForTimelineCursor(2);

    expect(lengthOf(session), 5);
    expect(blocksOf(session, 'conte'), ['0+5']);
    expect(blocksOf(session, 'on-conte'), ['0+4', '4+1']);
  });

  test('🚨its own comma reads its floor off the row as the comma leaves it — '
      'a division it moved in no longer holds the cut out', () {
    final session = sessionOf([
      cutOf('a', 5, [
        row('conte', LayerKind.storyboard, {0: 5}),
        rider('on-conte', LayerKind.storyboard, 'conte', {0: 4, 4: 1}),
      ]),
    ]);
    standOn(session, 'on-conte', 0);
    session.edgeDrag.setCommaForTimelineCursor(1);

    expect(blocksOf(session, 'on-conte'), ['0+1', '1+1']);
    expect(lengthOf(session), 2, reason: 'not its division at 4, as it stood');
    expect(blocksOf(session, 'conte'), ['0+2']);
  });

  test('every frame gate answers for it what it answers for the conte', () {
    // Where the two rows' blocks stand alike: the first head, and inside.
    for (final frame in const [0, 2, 5, 9]) {
      final answers = <String, List<bool>>{};
      for (final id in const ['on-conte', 'conte']) {
        final session = oneCut();
        standOn(session, id, frame);
        answers[id] = [
          session.frameVerbs.canCreateDrawingAtCurrentFrame,
          session.exposureVerbs.canBlankExposureAtCurrentFrame,
        ];
      }
      expect(
        answers['on-conte'],
        answers['conte'],
        reason: 'frame $frame: [add a frame, X]',
      );
    }
    // At a head of its own a frame is refused, as at a head of the conte's
    // (F-151) — and added on the row riding the cel layer (LIVENESS).
    final onConte = oneCut();
    standOn(onConte, 'on-conte', 4);
    expect(onConte.frameVerbs.canCreateDrawingAtCurrentFrame, isFalse);
    final onCel = oneCut();
    standOn(onCel, 'on-cel', 4);
    expect(onCel.frameVerbs.canCreateDrawingAtCurrentFrame, isTrue);
  });

  test('🚨its blocks never move past the cut\'s end, nor before its start',
      () {
    void move(EditorSessionManager session, int start, int end, int by) {
      session.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: const LayerId('on-conte'),
        startIndex: start,
        endIndexExclusive: end,
      );
      expect(
        session.rangeMove.beginFrameRangeMoveDrag(const LayerId('on-conte')),
        isTrue,
        reason: 'fixture: [$start, $end) by $by',
      );
      session.rangeMove.updateFrameRangeMoveDrag(frameDelta: by);
      session.rangeMove.endFrameRangeMoveDrag();
    }

    final on = oneCut();
    standOn(on, 'on-conte', 0);
    move(on, 0, 4, 20);
    expect(blocksOf(on, 'on-conte'), ['0+8', '8+4']);
    expect(lengthOf(on), 12, reason: 'the cut is where it was');

    final back = oneCut();
    standOn(back, 'on-conte', 4);
    move(back, 4, 12, -20);
    expect(blocksOf(back, 'on-conte'), ['0+8', '8+4']);
  });

  group('a cut\'s lead edge', () {
    /// Two glued cuts of twelve: `a` holds one panel with a row riding it
    /// divided at 4 and 8; `b` holds two panels of six with a row riding
    /// them divided at 2 and 8.
    EditorSessionManager twoCuts() => sessionOf([
      cutOf('a', 12, [
        row('a-conte', LayerKind.storyboard, {0: 12}),
        rider('a-over', LayerKind.storyboard, 'a-conte', {0: 4, 4: 4, 8: 4}),
      ]),
      cutOf('b', 12, [
        row('b-conte', LayerKind.storyboard, {0: 6, 6: 6}),
        rider('b-over', LayerKind.storyboard, 'b-conte', {0: 2, 2: 6, 8: 4}),
      ]),
    ]);

    void trim(EditorSessionManager session, int by) {
      expect(
        session.edgeDrag.beginCutEdgeDrag(
          cutId: const CutId('b'),
          edge: TimelineBlockEdge.start,
        ),
        isTrue,
        reason: 'fixture: b\'s lead edge drags',
      );
      session.edgeDrag.updateCutEdgeDrag(by);
      session.edgeDrag.endCutEdgeDrag();
    }

    test('🚨drawn in, it keeps the row riding the conte over the panels it '
        'was drawn on — what it passes whole is gone', () {
      final session = twoCuts();
      trim(session, 3);

      expect(lengthOf(session, 'b'), 9);
      expect(blocksOf(session, 'b-conte', cut: 'b'), ['0+3', '3+6']);
      expect(
        blocksOf(session, 'b-over', cut: 'b'),
        ['0+5', '5+4'],
        reason: 'its block at 8 stays over the panel at 6',
      );
    });

    test('🚨drawn out, the row riding the conte moves on with the panels, its '
        'first block reaching back over the frames it adds', () {
      final session = twoCuts();
      trim(session, -2);

      expect(lengthOf(session, 'b'), 14);
      expect(blocksOf(session, 'b-conte', cut: 'b'), ['0+8', '8+6']);
      expect(blocksOf(session, 'b-over', cut: 'b'), ['0+4', '4+6', '10+4']);
    });

    test('the block it cuts into keeps the rest, its dots on the frames they '
        'stood on', () {
      final kept = timelineKeptByItsEnd(
        {
          0: const TimelineExposure.drawing(
            FrameId('held'),
            length: 6,
            breakdownMarks: {4: InbetweenMark.two},
          ),
          6: const TimelineExposure.drawing(FrameId('next'), length: 2),
        },
        conteStart: 0,
        by: -2,
      );

      expect([...kept.keys], [0, 4]);
      expect(kept[0]!.length, 4);
      expect(kept[0]!.breakdownOffsets, [2]);
    });

    // ↩️It stopped at the last division of that row, until I-237 (유저
    // 2026-12-22: 「앞으로 당겨서 앞에거 없앨수있게」).
    test('🚨drawn out over the cut in front, the row riding that one\'s conte '
        'loses the block past its end, and has it back on the undo', () {
      final session = twoCuts();
      trim(session, -5);

      expect(lengthOf(session, 'a'), 7);
      expect(lengthOf(session, 'b'), 17);
      expect(blocksOf(session, 'a-over'), ['0+4', '4+3']);
      expect(
        cutNamed(session, 'a').layers
            .firstWhere((layer) => layer.id == const LayerId('a-over'))
            .frames
            .length,
        2,
        reason: 'its cel with it, as a frame block\'s (F-136)',
      );

      session.undo();
      expect(lengthOf(session, 'a'), 12);
      expect(blocksOf(session, 'a-over'), ['0+4', '4+4', '8+4']);
    });
  });

  test('an IMAGE row\'s kind answers for every row of it — a row riding it '
      'among them', () {
    Layer image(String id, {String? ridesOn}) => Layer(
      id: LayerId(id),
      name: id,
      kind: LayerKind.image,
      attachedToLayerId: ridesOn == null ? null : LayerId(ridesOn),
      attachedPlacement: AttachedPlacement.above,
      frames: const [],
      timeline: const {},
    );

    expect(layerCoversWithoutGaps(image('bg')), isTrue);
    expect(layerCoversWithoutGaps(image('bg+1', ridesOn: 'bg')), isTrue);
  });
}
