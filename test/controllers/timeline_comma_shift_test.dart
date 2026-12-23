import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/timeline_controller.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/project_repository.dart';
import '../helpers/dots_at.dart';

/// Comma edge shifts. The TRAILING edge pushes: glued chains ride along
/// preserving their commas, separated blocks absorb the empty ("X") gap
/// first and move only on contact. The LEAD edge trades instead (I-21,
/// 유저 2026-09-12, 「프리미어 프로처럼」): it moves ONE boundary, spends
/// the gap in front before asking the block in front for frames, and takes
/// what it passes whole, either way (I-179 · I-237). Marks keep
/// to their block's END either way: 🗣️F-519 (유저 2026-10-31) 「앞엣지를
/// 움직일때 같이움직이는데. 이게아니라 뒤엣지 움직일때 같이움직이도록」.
///
/// ⚠️The rule itself is `models/block_run_lead_edge.dart`, and its cases
/// are pinned there; these are the frame axis reading the same answer.
void main() {
  group('end edge', () {
    test('growing into an empty gap consumes X cells and leaves the next '
        'block in place', () {
      // A[0,2) .. gap(2) .. B[4,6)
      final harness = _Harness({0: _drawing('a', 2), 4: _drawing('b', 2)});

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.end, delta: 1);

      harness.expectTimeline({0: _drawing('a', 3), 4: _drawing('b', 2)});
    });

    test('growing past the gap pushes the separated block by the overlap '
        'only', () {
      final harness = _Harness({0: _drawing('a', 2), 4: _drawing('b', 2)});

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.end, delta: 4);

      harness.expectTimeline({0: _drawing('a', 6), 6: _drawing('b', 2)});
    });

    test('growing pushes a glued chain rigidly, preserving commas and '
        'inner gaps beyond it absorb the push', () {
      // A[0,2) B[2,3) .. gap(1) .. C[4,5)
      final harness = _Harness({
        0: _drawing('a', 2),
        2: _drawing('b', 1),
        4: _drawing('c', 1),
      });

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.end, delta: 2);

      // B glued to A follows +2; C's 1-frame gap absorbs one, then C moves.
      harness.expectTimeline({
        0: _drawing('a', 4),
        4: _drawing('b', 1),
        5: _drawing('c', 1),
      });
    });

    test('shrinking pulls the glued chain along but leaves separated '
        'blocks behind', () {
      // A[0,3) B[3,4) .. gap .. C[6,7)
      final harness = _Harness({
        0: _drawing('a', 3),
        3: _drawing('b', 1),
        6: _drawing('c', 1),
      });

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.end, delta: -2);

      harness.expectTimeline({
        0: _drawing('a', 1),
        1: _drawing('b', 1),
        6: _drawing('c', 1),
      });
    });

    test('shrinking clamps at one frame', () {
      final harness = _Harness({0: _drawing('a', 2)});

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.end, delta: -5);

      harness.expectTimeline({0: _drawing('a', 1)});
    });

    test('the last block grows freely (its end is the timeline extent)', () {
      final harness = _Harness({0: _drawing('a', 1)});

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.end, delta: 3);

      harness.expectTimeline({0: _drawing('a', 4)});
    });
  });

  group('start edge', () {
    test('growing backward into empty space only changes its own comma', () {
      // gap(2) then A[2,4): the user's "앞이 비어있으면 자기 콤마만".
      final harness = _Harness({2: _drawing('a', 2)});

      harness.shift(blockStart: 2, edge: TimelineBlockEdge.start, delta: -2);

      harness.expectTimeline({0: _drawing('a', 4)});
    });

    test('growing backward TAKES FRAMES FROM THE BLOCK IN FRONT — its head '
        'never moves (I-21)', () {
      // A[1,4) .. gap(2) .. B[6,8): grow B's front by 3. The empty space
      // pays the first 2 and A pays the last 1 — A keeps its start at 1
      // and simply ends a frame earlier.
      final harness = _Harness({1: _drawing('a', 3), 6: _drawing('b', 2)});

      harness.shift(blockStart: 6, edge: TimelineBlockEdge.start, delta: -3);

      harness.expectTimeline({1: _drawing('a', 2), 3: _drawing('b', 5)});
    });

    // 🗣️I-237 (유저 2026-12-22): 「블록 앞엣지로 뒤로 밀어서 뒤에거
    // 없앨수있듯이, 앞으로 당겨서 앞에거 없앨수있게」.
    test('pulled forward past the block in front it takes it, its cel with '
        'it, and sweeps on to the row\'s first frame', () {
      // A[1,2) B[2,4) .. gap .. C[6,8)
      final harness = _Harness({
        1: _drawing('a', 1),
        2: _drawing('b', 2),
        6: _drawing('c', 2),
      });

      harness.shift(blockStart: 6, edge: TimelineBlockEdge.start, delta: -4);
      harness.expectTimeline({1: _drawing('a', 1), 2: _drawing('c', 6)});
      expect(
        [for (final frame in harness.layer.frames) frame.id.value],
        ['a', 'c'],
      );

      harness.shift(blockStart: 2, edge: TimelineBlockEdge.start, delta: -99);
      harness.expectTimeline({0: _drawing('c', 8)});

      harness.history.undo();
      harness.history.undo();
      harness.expectTimeline({
        1: _drawing('a', 1),
        2: _drawing('b', 2),
        6: _drawing('c', 2),
      });
      expect(harness.layer.frames, hasLength(3), reason: 'cels and all');
    });

    test('shrinking from the front HANDS ITS FRAMES to the block in front '
        '(I-21) — the pair trades across the boundary', () {
      // A[0,1) B[1,4): shrink B's front by 2 → A grows to 3, B's end holds.
      final harness = _Harness({0: _drawing('a', 1), 1: _drawing('b', 3)});

      harness.shift(blockStart: 1, edge: TimelineBlockEdge.start, delta: 2);

      harness.expectTimeline({0: _drawing('a', 3), 3: _drawing('b', 1)});
    });

    test('shrinking from the front leaves a separated preceding block and '
        'opens X cells', () {
      // A[0,1) .. gap .. B[3,6)
      final harness = _Harness({0: _drawing('a', 1), 3: _drawing('b', 3)});

      harness.shift(blockStart: 3, edge: TimelineBlockEdge.start, delta: 2);

      harness.expectTimeline({0: _drawing('a', 1), 5: _drawing('b', 1)});
    });

    test('front shrink holds at one frame until it passes the block', () {
      final harness = _Harness({0: _drawing('a', 3)});

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.start, delta: 2);

      harness.expectTimeline({2: _drawing('a', 1)});
    });
  });

  // I-179 (유저 2026-11-19): 「앞엣지를 뒤로 당기면 지금 1코마째에서
  // 멈추지만, 자기 자신 없애고 뒤의 블록들도 없앨수있게 … 앞에 붙었던
  // 블록은 여전히 그에 맞춰 따라와서 결과적으로 코마가 늘어남」.
  group('a lead edge pulled past its block', () {
    test('takes the block, and its cel with it', () {
      final harness = _Harness({0: _drawing('a', 3)});

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.start, delta: 9);

      harness.expectTimeline({});
      expect(harness.layer.frames, isEmpty);
    });

    test('sweeps on through the blocks behind, the glued one in front '
        'following the edge', () {
      // A[0,2) B[2,4) C[4,6) .. gap .. D[8,9): B's front pulled 3 passes
      // B whole and stands in C.
      final harness = _Harness({
        0: _drawing('a', 2),
        2: _drawing('b', 2),
        4: _drawing('c', 2),
        8: _drawing('d', 1),
      });

      harness.shift(blockStart: 2, edge: TimelineBlockEdge.start, delta: 3);

      harness.expectTimeline({
        0: _drawing('a', 5),
        5: _drawing('c', 1),
        8: _drawing('d', 1),
      });
      expect(
        [for (final frame in harness.layer.frames) frame.id.value],
        ['a', 'c', 'd'],
      );
    });

    test('goes no further than the row\'s last frame', () {
      final harness = _Harness({
        0: _drawing('a', 2),
        2: _drawing('b', 2),
        4: _drawing('c', 2),
        8: _drawing('d', 1),
      });

      expect(
        harness.controller.clampExposureEdgeDelta(
          layer: harness.layer,
          blockStartIndex: 2,
          edge: TimelineBlockEdge.start,
          delta: 99,
        ),
        7,
        reason: 'from frame 2 to the row\'s last frame, 9',
      );

      harness.shift(blockStart: 2, edge: TimelineBlockEdge.start, delta: 99);

      harness.expectTimeline({0: _drawing('a', 9)});
    });

    test('opens the gap in front of a block it is not glued to', () {
      // A[0,1) .. gap .. B[3,5) C[5,6)
      final harness = _Harness({
        0: _drawing('a', 1),
        3: _drawing('b', 2),
        5: _drawing('c', 1),
      });

      harness.shift(blockStart: 3, edge: TimelineBlockEdge.start, delta: 2);

      harness.expectTimeline({0: _drawing('a', 1), 5: _drawing('c', 1)});
    });

    test('leaves a cel the row still shows elsewhere (F-136)', () {
      // A[0,2)=x B[2,4)=y C[4,6)=x — sweeping B and C leaves x, shown by A.
      final harness = _Harness({
        0: _drawing('x', 2),
        2: _drawing('y', 2),
        4: _drawing('x', 2),
      });

      harness.shift(blockStart: 2, edge: TimelineBlockEdge.start, delta: 4);

      harness.expectTimeline({0: _drawing('x', 6)});
      expect(
        [for (final frame in harness.layer.frames) frame.id.value],
        ['x'],
      );
    });

    test('is one undo step, cels and all', () {
      final harness = _Harness({0: _drawing('a', 2), 2: _drawing('b', 2)});

      harness.shift(blockStart: 2, edge: TimelineBlockEdge.start, delta: 2);
      harness.expectTimeline({0: _drawing('a', 4)});

      harness.history.undo();
      harness.expectTimeline({0: _drawing('a', 2), 2: _drawing('b', 2)});
      expect(
        [for (final frame in harness.layer.frames) frame.id.value],
        ['a', 'b'],
      );
    });
  });

  group('marks (block-owned breakdown dots)', () {
    test('a dot rides the tail edge, and a block pushed keeps its own', () {
      // A[0,4) with a dot at offset 2, glued B[4,6) with a dot at offset 1.
      final harness = _Harness({
        0: _drawing('a', 4, dots: [2]),
        4: _drawing('b', 2, dots: [1]),
      });

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.end, delta: 2);

      // A's dot stays two cells from A's end; B is pushed to 6 whole.
      harness.expectTimeline({
        0: _drawing('a', 6, dots: [4]),
        6: _drawing('b', 2, dots: [1]),
      });
    });

    test('a tail drawn back brings its dots, and one that reaches the head '
        'goes', () {
      final harness = _Harness({
        0: _drawing('a', 4, dots: [1, 3]),
      });

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.end, delta: -2);

      harness.expectTimeline({
        0: _drawing('a', 2, dots: [1]),
      });
    });

    test('a dot stands on its cell under the lead edge', () {
      // A[2,8) with dots on cells 5 and 7.
      final harness = _Harness({
        2: _drawing('a', 6, dots: [3, 5]),
      });

      harness.shift(blockStart: 2, edge: TimelineBlockEdge.start, delta: -2);
      harness.expectTimeline({
        0: _drawing('a', 8, dots: [5, 7]),
      });

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.start, delta: 4);
      harness.expectTimeline({
        4: _drawing('a', 4, dots: [1, 3]),
      });
    });

    test('a lead edge coming to a dot takes it', () {
      final harness = _Harness({
        0: _drawing('a', 6, dots: [2, 4]),
      });

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.start, delta: 2);

      harness.expectTimeline({
        2: _drawing('a', 4, dots: [2]),
      });
    });

    test('the block a lead edge trades with moves its tail, so its dots '
        'follow', () {
      // A[0,4) with a dot on cell 3, glued B[4,8) with a dot on cell 5.
      final harness = _Harness({
        0: _drawing('a', 4, dots: [3]),
        4: _drawing('b', 4, dots: [1]),
      });

      harness.shift(blockStart: 4, edge: TimelineBlockEdge.start, delta: -2);

      harness.expectTimeline({
        0: _drawing('a', 2, dots: [1]),
        2: _drawing('b', 6, dots: [3]),
      });
    });
  });

  group('undo', () {
    test('a shift is one undoable command', () {
      final harness = _Harness({0: _drawing('a', 2), 2: _drawing('b', 2)});

      harness.shift(blockStart: 0, edge: TimelineBlockEdge.end, delta: 3);
      expect(harness.history.undoCount, 1);

      harness.history.undo();
      harness.expectTimeline({0: _drawing('a', 2), 2: _drawing('b', 2)});
    });
  });
}

TimelineExposure _drawing(String frameId, int length, {List<int>? dots}) {
  return TimelineExposure.drawing(
    FrameId(frameId),
    length: length,
    breakdownMarks: dotsAt(dots ?? const []),
  );
}

class _Harness {
  _Harness(Map<int, TimelineExposure> timeline) {
    final frames = <Frame>[
      for (final id in {
        for (final entry in timeline.values)
          if (entry.isDrawing) entry.frameId!,
      })
        Frame(id: id, duration: 1),
    ];
    final layer = Layer(
      id: const LayerId('layer-1'),
      name: 'A',
      frames: frames,
      timeline: timeline,
    );
    final cut = Cut(
      id: const CutId('cut-1'),
      name: 'Cut 1',
      layers: [layer],
      duration: 24,
      canvasSize: const CanvasSize(width: 640, height: 360),
    );
    repository = ProjectRepository(
      initialProject: Project(
        id: const ProjectId('project-1'),
        name: 'P',
        createdAt: DateTime(2026),
        tracks: [
          Track(id: const TrackId('track-1'), name: 'T', cuts: [cut]),
        ],
      ),
    );
    controller = TimelineController(
      repository: repository,
      cutId: const CutId('cut-1'),
      historyManager: history,
    );
  }

  late final ProjectRepository repository;
  late final TimelineController controller;
  final history = HistoryManager();

  Layer get layer =>
      repository.currentProject!.tracks.first.cuts.first.layers.first;

  void shift({
    required int blockStart,
    required TimelineBlockEdge edge,
    required int delta,
  }) {
    controller.shiftExposureEdge(
      layerId: const LayerId('layer-1'),
      blockStartIndex: blockStart,
      edge: edge,
      delta: delta,
    );
  }

  void expectTimeline(Map<int, TimelineExposure> expected) {
    expect(Map<int, TimelineExposure>.from(layer.timeline), expected);
    validateTimelineCoverage(layer.timeline);
  }
}
