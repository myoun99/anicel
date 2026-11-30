import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';
import 'timeline_cell_probe.dart';

/// R9 #25 for a block's MOVE: the row it lands on is the row under the
/// hand, counted in the rows as the timeline draws them — and a header
/// graph open between them (I-89 ③), taller than its lanes, is room, no
/// row. ↩️The move counted every row as tall as the one pressed, so a block
/// carried past an open graph onto the row under it landed on the row
/// after that.
///
/// The drawing — a block on its first four frames — over two empty layers;
/// its lanes twirled open under it, and its Transform graph with them.
const _draw = LayerId('draw');
final _header = LaneRowAddress(_draw, transformGroupHeaderLane.laneId);
const _layers = ['draw', 'under-0', 'under-1'];

Layer _layer(String id, {bool block = false, TransformTrack? transform}) =>
    Layer(
      id: LayerId(id),
      name: id,
      frames: [
        if (block) Frame(id: FrameId('$id-0'), duration: 1, strokes: const []),
      ],
      timeline: {
        if (block) 0: TimelineExposure.drawing(FrameId('$id-0'), length: 4),
      },
      transformTrack: transform ?? TransformTrack.empty(),
    );

Project _project() => Project(
  id: const ProjectId('carry'),
  name: 'Carry',
  createdAt: DateTime.utc(2026, 12, 1),
  tracks: [
    Track(
      id: const TrackId('t'),
      name: 'V',
      cuts: [
        Cut(
          id: const CutId('c'),
          name: 'C',
          duration: 24,
          canvasSize: const CanvasSize(width: 640, height: 360),
          camera: CutCamera.empty(),
          layers: [
            // The list runs bottom up: these stand under the drawing.
            _layer('under-1'),
            _layer('under-0'),
            _layer(
              'draw',
              block: true,
              transform: TransformTrack.empty().copyWith(
                rotation: PropertyTrack<double>().withKey(0, 0).withKey(8, 45),
              ),
            ),
          ],
        ),
      ],
    ),
  ],
);

Future<void> _tapNamed(WidgetTester tester, String name) async {
  final button = find.named(name);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// The timeline with the drawing's lanes open — its Transform group's
/// where [group] — and its graph where [graph].
Future<EditorSessionManager> _pump(
  WidgetTester tester, {
  required bool graph,
  bool group = false,
}) async {
  final s = await pumpTimelineHost(
    tester,
    _project(),
    surface: const Size(1400, 1200),
  );
  s.layerSwitches.toggleLayerLanes(_draw);
  await tester.pumpAndSettle();
  final header = transformGroupHeaderLane.laneId;
  if (graph || group) {
    await _tapNamed(tester, 'timeline-lane-group-toggle-draw-$header');
  }
  if (graph) {
    await _tapNamed(tester, 'timeline-lane-group-graph-draw-$header');
  }
  return s;
}

/// The row strip of [layer]'s cells.
Finder _row(String layer) => find.named('timeline-row-cells-$layer');

/// The strip of the drawing's Transform header lane — the one of its lanes
/// left standing while the group's graph is open, over them (I-89 ③).
final _headerLane = find.byKey(
  ValueKey<String>(
    'timeline-lane-range-layer-draw-${transformGroupHeaderLane.laneId}',
  ),
);

/// Frame 2's column on [row], [across] of the way down it.
Offset _at(WidgetTester tester, Finder row, double across) {
  final strip = tester.getRect(row);
  return Offset(
    timelineCellCenter(tester, 'draw', 2).dx,
    strip.top + strip.height * across,
  );
}

/// A mouse sweep from the drawing's cell 1 along to its cell 2, and on
/// down to [to]'s.
Future<void> _sweep(WidgetTester tester, Finder to) async {
  final from = timelineCellCenter(tester, 'draw', 1);
  final mouse = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await mouse.moveTo(timelineCellCenter(tester, 'draw', 2));
  await tester.pump();
  await mouse.moveTo(_at(tester, to, 0.5));
  await tester.pump();
  await mouse.up();
  await tester.pumpAndSettle();
}

/// A press at [from] carried straight down to [to]'s height, let go there.
Future<void> _carry(WidgetTester tester, Offset from, Offset to) async {
  final mouse = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await mouse.moveTo(Offset(from.dx, (from.dy + to.dy) / 2));
  await tester.pump();
  await mouse.moveTo(Offset(from.dx, to.dy));
  await tester.pump();
  await mouse.up();
  await tester.pumpAndSettle();
}

/// The drawing's block selected — swept inside it — and carried straight
/// down onto [target]'s row, let go there.
Future<void> _carryOnto(
  WidgetTester tester,
  EditorSessionManager s,
  String target,
) async {
  await _sweep(tester, _row('draw'));
  expect(
    s.frameRangeSelection.value?.coversLayer(_draw),
    isTrue,
    reason: '⛔전제',
  );
  await _carry(
    tester,
    _at(tester, _row('draw'), 0.5),
    _at(tester, _row(target), 0.5),
  );
}

/// Which layer holds the drawing's block now.
String _holder(EditorSessionManager s) => [
  for (final id in _layers)
    if (s.requireActiveCut.layers
            .byId(LayerId(id))!
            .timeline[0]
            ?.frameId ==
        const FrameId('draw-0'))
      id,
].single;

/// Each layer's blocks and Rotation keys, by where they start.
List<String> _laid(EditorSessionManager s) => [
  for (final id in _layers)
    if (s.requireActiveCut.layers.byId(LayerId(id)) case final layer?)
      '$id: blocks ${layer.timeline.keys.toList()} · Rotation keys '
          '${layer.transformTrack.rotation.keys.keys.toList()}',
];

void main() {
  testWidgets('🎯a block carried past the open graph onto the row under it '
      'lands on that row', (tester) async {
    final s = await _pump(tester, graph: true);
    final drawn = timelineCellGlobalRect(tester, 'draw', 2);
    final under = timelineCellGlobalRect(tester, 'under-0', 2);
    expect(
      under.top - drawn.bottom,
      greaterThan(4 * drawn.height),
      reason: '⛔전제: the lanes and the graph between the two rows',
    );

    await _carryOnto(tester, s, 'under-0');

    expect(_holder(s), 'under-0');
  });

  testWidgets('…and onto the row after it, on that one', (tester) async {
    final s = await _pump(tester, graph: true);

    await _carryOnto(tester, s, 'under-1');

    expect(_holder(s), 'under-1');
  });

  testWidgets('with the lanes alone open — rows of one height — the same '
      'carry lands where it always did', (tester) async {
    final s = await _pump(tester, graph: false);

    await _carryOnto(tester, s, 'under-0');

    expect(_holder(s), 'under-0');
  });

  // The graph is room, no row: the same carry — pressed and let go at the
  // same place in their rows — lands as it does with the graph shut. Where
  // in its row the hand pressed counts as it does there too: pressed low
  // and let go high in the row past the graph, the carry falls short of it
  // by R27 #12's deadband, as it does with the graph shut.
  for (final (pressed, letGo, under) in [
    (0.5, 0.5, 'under-0'),
    (0.9, 0.4, null),
  ]) {
    final at = 'pressed $pressed down its row and let go $letGo down the '
        'row past the graph';
    testWidgets('$at, a block lands as with the graph shut', (tester) async {
      Future<String> carried({required bool graph}) async {
        final s = await _pump(tester, group: true, graph: graph);
        await _sweep(tester, _row('draw'));
        await _carry(
          tester,
          _at(tester, _row('draw'), pressed),
          _at(tester, _row('under-0'), letGo),
        );
        return _holder(s);
      }

      final open = await carried(graph: true);
      expect(open, await carried(graph: false));
      if (under != null) expect(open, under);
    });

    // H20: a band over the row and its lanes, pressed on a lane, counts its
    // rows from that lane — in the rows as drawn too. The lane is the
    // group's header, over its open graph.
    testWidgets('a band over the row and its lanes, carried by its header '
        'lane — $at — lands as with the graph shut', (tester) async {
      Future<(String, List<String>)> carried({required bool graph}) async {
        final s = await _pump(tester, group: true, graph: graph);
        await _sweep(tester, _headerLane);
        expect(
          s.frameRangeSelection.value?.coversRow(_header),
          isTrue,
          reason: '⛔전제: the band holds the header lane',
        );
        await _carry(
          tester,
          _at(tester, _headerLane, pressed),
          _at(tester, _row('under-0'), letGo),
        );
        return (_holder(s), _laid(s));
      }

      final (holder, laid) = await carried(graph: true);
      final (shutHolder, shutLaid) = await carried(graph: false);
      expect(laid, shutLaid);
      expect(holder, shutHolder);
      if (under != null) {
        expect(
          holder,
          under,
          reason: 'the block under the hand, its rows counted from the lane',
        );
      }
    });
  }
}
