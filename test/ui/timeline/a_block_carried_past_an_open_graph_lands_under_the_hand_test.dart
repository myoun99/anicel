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
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/named_finders.dart';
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

/// The timeline with the drawing's lanes open, and its graph where [graph].
Future<EditorSessionManager> _pump(
  WidgetTester tester, {
  required bool graph,
}) async {
  await tester.binding.setSurfaceSize(const Size(1400, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(home: HomePage(initialProject: _project())),
  );
  await tester.pumpAndSettle();
  await tester.drag(
    find.byKey(const ValueKey<String>('dock-resize-bottom')),
    const Offset(0, -520),
  );
  await tester.pumpAndSettle();
  final s = tester
      .widget<EditorWorkspace>(find.byType(EditorWorkspace))
      .session;
  await _tapNamed(tester, 'timeline-lane-toggle-draw');
  if (graph) {
    await _tapNamed(
      tester,
      'timeline-lane-group-toggle-draw-${transformGroupHeaderLane.laneId}',
    );
    await _tapNamed(
      tester,
      'timeline-lane-group-graph-draw-${transformGroupHeaderLane.laneId}',
    );
  }
  return s;
}

/// The drawing's block selected — swept inside it — and carried straight
/// down onto [target]'s row, let go there.
Future<void> _carryOnto(
  WidgetTester tester,
  EditorSessionManager s,
  String target,
) async {
  final a = timelineCellCenter(tester, 'draw', 1);
  final b = timelineCellCenter(tester, 'draw', 2);
  var gesture = await tester.startGesture(a, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await gesture.moveTo(b);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
  expect(
    s.frameRangeSelection.value?.coversLayer(const LayerId('draw')),
    isTrue,
    reason: '⛔전제',
  );
  final to = timelineCellCenter(tester, target, 2).dy;
  gesture = await tester.startGesture(b, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await gesture.moveTo(Offset(b.dx, (b.dy + to) / 2));
  await tester.pump();
  await gesture.moveTo(Offset(b.dx, to));
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

/// Which layer holds the drawing's block now.
String _holder(EditorSessionManager s) => [
  for (final id in const ['draw', 'under-0', 'under-1'])
    if (s.requireActiveCut.layers
            .byId(LayerId(id))!
            .timeline[0]
            ?.frameId ==
        const FrameId('draw-0'))
      id,
].single;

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
}
