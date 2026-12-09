import 'package:flutter_test/flutter_test.dart';
import '../helpers/run_edge_fixtures.dart';
import 'package:anicel/src/controllers/timeline_controller.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/ruler_marker.dart' show RulerMarkerColor;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/project_repository.dart';

/// Inbetween dots are BLOCK-OWNED (UI-R9 #8): they live inside a drawing
/// entry as breakdownOffsets (held cells only, offset 1..length-1) and
/// ride every move/copy of the block. A block's HEAD wears its drawing's
/// own mark (I-185 — the drawing's, I-185-Q1). Empty cells take none;
/// ghosts get theirs from the source block.
void main() {
  group('Timeline marks (block-owned breakdown dots)', () {
    test('empty layer has no dot and rejects negative toggle checks', () {
      final fixture = _fixture(_markedTestLayer());

      expect(
        fixture.controller.hasMarkAt(layer: fixture.layer, frameIndex: 2),
        isFalse,
      );
      expect(
        fixture.controller.canToggleMarkAt(
          layer: fixture.layer,
          frameIndex: -1,
        ),
        isFalse,
      );
    });

    test('toggle dot on and off edits the covering block entry in place', () {
      final fixture = _fixture(_markedTestLayer());
      fixture.controller.selectFrameIndex(1);

      fixture.controller.toggleMarkForLayer(
        layerId: const LayerId('layer'),
        mark: InbetweenMark.two,
      );
      var layer = _latestLayer(fixture.repository);
      expect(layer.timeline[0]!.breakdownOffsets, const [1]);
      expect(layer.timeline.keys, [0]);
      expect(layer.frames, hasLength(1));
      expect(
        fixture.controller.hasMarkAt(layer: layer, frameIndex: 1),
        isTrue,
      );

      fixture.controller.toggleMarkForLayer(
        layerId: const LayerId('layer'),
        mark: InbetweenMark.two,
      );
      layer = _latestLayer(fixture.repository);
      expect(layer.timeline[0]!.breakdownOffsets, isEmpty);
      expect(layer.frames, hasLength(1));
    });

    test('🗣️I-130: a cell wears ONE mark — its own button takes it off, the '
        'other button puts the other mark on in its place', () {
      // ⚠️I-130-Q1 asks the user; this is its recommended reading (a).
      final fixture = _fixture(_markedTestLayer());
      fixture.controller.selectFrameIndex(1);
      void press(InbetweenMark mark) => fixture.controller.toggleMarkForLayer(
        layerId: const LayerId('layer'),
        mark: mark,
      );
      Map<int, InbetweenMark> marks() =>
          _latestLayer(fixture.repository).timeline[0]!.breakdownMarks;

      press(InbetweenMark.one);
      expect(marks(), {1: InbetweenMark.one});
      press(InbetweenMark.two);
      expect(marks(), {1: InbetweenMark.two});
      press(InbetweenMark.one);
      expect(marks(), {1: InbetweenMark.one});
      press(InbetweenMark.one);
      expect(marks(), isEmpty);
    });

    test('a mark goes on a block\'s cells — its held cells and its head — '
        'and on no empty cell nor a ghost', () {
      final fixture = _fixture(_markedTestLayer());

      // The head and the held cells inside the block.
      for (final index in [0, 1, 2]) {
        expect(
          fixture.controller.canToggleMarkAt(
            layer: fixture.layer,
            frameIndex: index,
          ),
          isTrue,
          reason: 'index $index',
        );
      }
      // Empty cells have no block to own the dot (author a frame first).
      for (final index in [3, 4, 8]) {
        expect(
          fixture.controller.canToggleMarkAt(
            layer: fixture.layer,
            frameIndex: index,
          ),
          isFalse,
          reason: 'index $index',
        );
      }

      // Ghost blocks are derived: their dots come from the source.
      final ghostLayer = Layer(
        id: const LayerId('ghost-layer'),
        name: 'Ghost layer',
        frames: [
          Frame(id: const FrameId('a'), duration: 2),
        ],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('a'), length: 2),
          2: const TimelineExposure.drawing(
            FrameId('a'),
            length: 2,
            ghostOf: endHoldGhost,
          ),
        },
      );
      expect(
        fixture.controller.canToggleMarkAt(layer: ghostLayer, frameIndex: 3),
        isFalse,
      );

      expect(
        fixture.controller.canToggleMarkAt(layer: ghostLayer, frameIndex: 2),
        isFalse,
        reason: 'a ghost\'s head is its source\'s drawing, not a block',
      );

      // Toggling where it's disallowed is a no-op.
      fixture.controller.selectFrameIndex(4);
      fixture.controller.toggleMarkForLayer(
        layerId: const LayerId('layer'),
        mark: InbetweenMark.two,
      );
      expect(_latestLayer(fixture.repository).timeline.keys, [0]);
    });

    test('🗣️I-185: a press on a head marks its DRAWING — the block keeps no '
        'dot for it — its own button takes it off, the other swaps it', () {
      final fixture = _fixture(_markedTestLayer());
      fixture.controller.selectFrameIndex(0);
      void press(InbetweenMark mark) => fixture.controller.toggleMarkForLayer(
        layerId: const LayerId('layer'),
        mark: mark,
      );
      InbetweenMark? drawingMark() =>
          _latestLayer(fixture.repository).frames.single.headMark;

      press(InbetweenMark.one);
      expect(drawingMark(), InbetweenMark.one);
      final layer = _latestLayer(fixture.repository);
      expect(layer.timeline[0]!.breakdownMarks, isEmpty);
      expect(
        fixture.controller.hasMarkAt(layer: layer, frameIndex: 0),
        isTrue,
      );
      press(InbetweenMark.two);
      expect(drawingMark(), InbetweenMark.two);
      press(InbetweenMark.two);
      expect(drawingMark(), isNull);
    });

    test('🗣️I-185-Q1: the head mark is the drawing\'s — every block that '
        'shows it wears it, and a band over two of its heads marks it once '
        'and takes it off at once', () {
      final layer = Layer(
        id: const LayerId('layer'),
        name: 'Layer',
        frames: [
          Frame(id: const FrameId('a'), duration: 1, name: '1'),
          Frame(id: const FrameId('b'), duration: 1, name: '2'),
        ],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('a'), length: 2),
          2: const TimelineExposure.drawing(FrameId('b'), length: 2),
          4: const TimelineExposure.drawing(FrameId('a'), length: 2),
        },
      );
      final fixture = _fixture(layer);
      final heads = {
        const LayerId('layer'): [0, 4],
      };

      bool allMarked() =>
          fixture.controller.bandFramesAreAllMarked(heads, InbetweenMark.one);

      expect(allMarked(), isFalse);
      fixture.controller.setMarksForFrames(heads, mark: InbetweenMark.one);
      var after = _latestLayer(fixture.repository);
      expect({for (final f in after.frames) f.id.value: f.headMark}, {
        'a': InbetweenMark.one,
        'b': null,
      });
      for (final head in [0, 4]) {
        expect(
          fixture.controller.hasMarkAt(layer: after, frameIndex: head),
          isTrue,
          reason: 'the head at $head shows the drawing',
        );
      }
      expect(
        fixture.controller.hasMarkAt(layer: after, frameIndex: 2),
        isFalse,
      );
      expect(allMarked(), isTrue);

      fixture.controller.setMarksForFrames(heads, mark: null);
      after = _latestLayer(fixture.repository);
      expect(after.frames.every((frame) => frame.headMark == null), isTrue);
    });

    test('dots never affect blocks, canvas resolution, or block length', () {
      final fixture = _fixture(_markedTestLayer());
      fixture.controller.selectFrameIndex(1);
      fixture.controller.toggleMarkForLayer(
        layerId: const LayerId('layer'),
        mark: InbetweenMark.two,
      );

      final layer = _latestLayer(fixture.repository);
      // Dot inside the hold: the covering frame still shows.
      expect(
        fixture.controller.resolveFrameIdForLayer(layer: layer, frameIndex: 1),
        const FrameId('a'),
      );
      expect(
        fixture.controller.effectiveDurationForLayerFrame(
          layer: layer,
          frameId: const FrameId('a'),
        ),
        3,
      );
    });

    test('undo and redo dot add and remove', () {
      final history = HistoryManager();
      final fixture = _fixture(_markedTestLayer(), historyManager: history);
      fixture.controller.selectFrameIndex(2);

      fixture.controller.toggleMarkForLayer(
        layerId: const LayerId('layer'),
        mark: InbetweenMark.two,
      );
      expect(
        _latestLayer(fixture.repository).timeline[0]!.breakdownOffsets,
        const [2],
      );

      history.undo();
      expect(
        _latestLayer(fixture.repository).timeline[0]!.breakdownOffsets,
        isEmpty,
      );

      history.redo();
      expect(
        _latestLayer(fixture.repository).timeline[0]!.breakdownOffsets,
        const [2],
      );

      fixture.controller.toggleMarkForLayer(
        layerId: const LayerId('layer'),
        mark: InbetweenMark.two,
      );
      expect(
        _latestLayer(fixture.repository).timeline[0]!.breakdownOffsets,
        isEmpty,
      );

      history.undo();
      expect(
        _latestLayer(fixture.repository).timeline[0]!.breakdownOffsets,
        const [2],
      );
    });
  });

  group('🗣️I-186: block markers — on a block\'s cells, by the marks\' law', () {
    const noted = BlockMarker(text: 'ここ');
    Layer layerWith(Map<int, BlockMarker> markers) => _markedTestLayer()
        .copyWith(
          timeline: {
            0: TimelineExposure.drawing(
              const FrameId('a'),
              length: 3,
              markers: markers,
            ),
          },
        );
    Map<int, BlockMarker> markers(ProjectRepository repository) =>
        _latestLayer(repository).timeline[0]!.markers;

    test('a marker stands on every cell of a block a person wrote — its '
        'head too, where no dot does — and on no empty cell or ghost', () {
      final fixture = _fixture(_markedTestLayer());
      bool canHold(Layer layer, int frame) =>
          fixture.controller.canHoldMarkerAt(layer: layer, frameIndex: frame);

      for (final frame in [0, 1, 2]) {
        expect(canHold(fixture.layer, frame), isTrue, reason: 'frame $frame');
      }
      for (final frame in [-1, 3, 8]) {
        expect(canHold(fixture.layer, frame), isFalse, reason: 'frame $frame');
      }
      final ghostLayer = _markedTestLayer().copyWith(
        timeline: {
          0: const TimelineExposure.drawing(FrameId('a'), length: 2),
          2: const TimelineExposure.drawing(
            FrameId('a'),
            length: 2,
            ghostOf: endHoldGhost,
          ),
        },
      );
      expect(canHold(ghostLayer, 2), isFalse);
    });

    test('a press puts a marker in its colour on the playhead\'s cell; one in '
        'another colour takes this one and keeps its note; the same colour '
        'takes it off', () {
      final fixture = _fixture(layerWith({1: noted}));
      void press(RulerMarkerColor color) =>
          fixture.controller.toggleMarkerForLayer(
            layerId: const LayerId('layer'),
            frameIndex: fixture.controller.currentFrameIndex,
            color: color,
          );

      fixture.controller.selectFrameIndex(0);
      press(RulerMarkerColor.yellow);
      expect(markers(fixture.repository), {0: const BlockMarker(), 1: noted});

      fixture.controller.selectFrameIndex(1);
      press(RulerMarkerColor.pink);
      expect(markers(fixture.repository)[1], const BlockMarker(
        text: 'ここ',
        color: RulerMarkerColor.pink,
      ));
      press(RulerMarkerColor.pink);
      expect(markers(fixture.repository), {0: const BlockMarker()});
    });

    test('a block window writes the note of the marker its cell holds — and '
        'none where its cell holds none', () {
      final fixture = _fixture(layerWith({1: noted}));
      const renamed = BlockMarker(text: 'あそこ', color: RulerMarkerColor.pink);

      fixture.controller.replaceMarkerOnRowAt(
        const LayerId('layer'),
        1,
        marker: renamed,
      );
      expect(markers(fixture.repository), {1: renamed});

      fixture.controller.replaceMarkerOnRowAt(
        const LayerId('layer'),
        0,
        marker: renamed,
      );
      expect(markers(fixture.repository), {1: renamed});
    });

    test('a band SETS its cells one way, as ONE undo step: all in the colour '
        'clears them, anything else puts it on them all', () {
      final history = HistoryManager();
      final fixture = _fixture(
        layerWith({1: noted}),
        historyManager: history,
      );
      final controller = fixture.controller;
      final band = controller.markerFramesInBand(
        layerIds: const [LayerId('layer')],
        startIndex: 0,
        endIndexExclusive: 5,
      );
      expect(band, {
        const LayerId('layer'): [0, 1, 2],
      });
      expect(
        controller.bandFramesAllHoldMarker(band, RulerMarkerColor.yellow),
        isFalse,
      );

      controller.setMarkersForFrames(band, color: RulerMarkerColor.sky);
      const sky = BlockMarker(color: RulerMarkerColor.sky);
      expect(markers(fixture.repository), {
        0: sky,
        1: noted.copyWith(color: RulerMarkerColor.sky),
        2: sky,
      });
      expect(
        controller.bandFramesAllHoldMarker(band, RulerMarkerColor.sky),
        isTrue,
      );

      controller.setMarkersForFrames(band, color: null);
      expect(markers(fixture.repository), isEmpty);
      history.undo();
      expect(markers(fixture.repository), hasLength(3));
      history.undo();
      expect(markers(fixture.repository), {1: noted});
    });

    // 🗣️I-186-Q3 (유저 2026-12-04): 「다른 블록으로도」 — 「빈곳으로 커서 가면
    // 마지막위치에 마커 멈춰있다가 가능해지면 바뀌는느낌」.
    test('a marker moves to any cell of a block a person wrote — another '
        'block\'s too — as ONE undo step, and onto no empty cell and no '
        'other marker', () {
      final history = HistoryManager();
      final fixture = _fixture(
        _markedTestLayer().copyWith(
          frames: [
            Frame(id: const FrameId('a'), duration: 3),
            Frame(id: const FrameId('b'), duration: 2),
          ],
          timeline: {
            0: const TimelineExposure.drawing(
              FrameId('a'),
              length: 3,
              markers: {1: noted, 2: BlockMarker()},
            ),
            5: const TimelineExposure.drawing(FrameId('b'), length: 2),
          },
        ),
        historyManager: history,
      );
      final controller = fixture.controller;
      const id = LayerId('layer');
      Map<int, Map<int, BlockMarker>> held(Layer layer) => {
        for (final MapEntry(key: start, value: block)
            in layer.timeline.entries)
          if (block.markers.isNotEmpty) start: block.markers,
      };
      Map<LayerId, Layer>? rows(int from, int to) => controller
          .rowsWithMarkerMoved(
            from: (row: id, frame: from),
            to: (row: id, frame: to),
          );
      Layer? moved(int from, int to) => rows(from, to)?[id];

      expect(moved(1, 3), isNull, reason: 'an empty cell');
      expect(moved(1, 2), isNull, reason: 'a cell with a marker of its own');
      expect(moved(0, 6), isNull, reason: 'no marker to move');
      expect(rows(1, 1), isEmpty, reason: 'where it was: nothing moves');
      expect(held(moved(1, 0)!), {
        0: {0: noted, 2: const BlockMarker()},
      }, reason: 'the head');
      expect(held(moved(1, 6)!), {
        0: {2: const BlockMarker()},
        5: {1: noted},
      });

      controller.moveMarker(from: (row: id, frame: 1), to: (row: id, frame: 6));
      expect(held(_latestLayer(fixture.repository)), {
        0: {2: const BlockMarker()},
        5: {1: noted},
      });
      history.undo();
      expect(held(_latestLayer(fixture.repository)), {
        0: {1: noted, 2: const BlockMarker()},
      });
    });
  });
}

const _cutId = CutId('cut');

/// Drawing block [0,3), empty (X) cells from 3 on.
Layer _markedTestLayer() {
  return Layer(
    id: const LayerId('layer'),
    name: 'Layer',
    frames: [Frame(id: const FrameId('a'), duration: 3)],
    timeline: {0: const TimelineExposure.drawing(FrameId('a'), length: 3)},
  );
}

_TimelineMarkFixture _fixture(Layer layer, {HistoryManager? historyManager}) {
  final repository = ProjectRepository(initialProject: _project(layer));
  final controller = TimelineController(
    repository: repository,
    historyManager: historyManager,
    cutId: _cutId,
  );
  return _TimelineMarkFixture(
    repository: repository,
    controller: controller,
    layer: layer,
  );
}

Project _project(Layer layer) {
  return Project(
    id: const ProjectId('project'),
    name: 'Project',
    createdAt: DateTime.utc(2026),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Track',
        cuts: [
          Cut(
            id: _cutId,
            name: 'Cut',
            duration: 1,
            canvasSize: const CanvasSize(width: 100, height: 100),
            layers: [layer],
          ),
        ],
      ),
    ],
  );
}

Layer _latestLayer(ProjectRepository repository) {
  return repository.requireProject().tracks.single.cuts.single.layers.single;
}

class _TimelineMarkFixture {
  const _TimelineMarkFixture({
    required this.repository,
    required this.controller,
    required this.layer,
  });

  final ProjectRepository repository;
  final TimelineController controller;
  final Layer layer;
}
