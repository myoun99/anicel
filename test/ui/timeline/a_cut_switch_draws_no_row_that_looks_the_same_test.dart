import 'package:flutter/rendering.dart' show RenderObject;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';

import '../../helpers/frame_census.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';

/// 🔬Card a-cut-change-lands-in-21-ms (12-13): a cut switch hands every
/// controls row of the same face back whole (I-57 ㉣) — on the user's
/// AMMI_OP every row of every neighbouring cut, 738 of 738 — yet each row
/// was drawn again whole: what the row reads of the layer it stands for
/// (its eyes, its plate) is built again in the row's own layout scope, the
/// scope is laid out again, and a layout paints its whole layer. 752
/// render objects on twelve rows, for nothing on screen changed.
const _first = CutId('first');
const _second = CutId('second');

Layer _drawing(String id, String name) => Layer(
  id: LayerId(id),
  name: name,
  frames: [Frame(id: FrameId('$id-cel'), duration: 1)],
  timeline: const {},
);

/// A cut of rows named [names], their ids spelled from [cut].
Cut _cut(CutId cut, List<String> names) => Cut(
  id: cut,
  name: cut.value,
  duration: 12,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [
    for (final (index, name) in names.indexed)
      _drawing('${cut.value}-$index', name),
  ],
);

/// The grids that stand a layer's controls row — the rail, and the
/// x-sheet's header strip — by the prefix its rows are named with.
const _grids = <(String, TimelineOrientation, String)>[
  ('the timeline', TimelineOrientation.horizontal, 'timeline'),
  ('the x-sheet', TimelineOrientation.vertical, 'xsheet'),
];

/// What draws the controls row of the first cut's layer [index] — the
/// render objects at the ends of its tree: its words, its icons, its
/// plates.
List<RenderObject> _drawn(WidgetTester tester, String prefix, int index) {
  final ends = <RenderObject>[];
  void visit(RenderObject object) {
    var children = 0;
    object.visitChildren((child) {
      children += 1;
      visit(child);
    });
    if (children == 0) {
      ends.add(object);
    }
  }

  visit(tester.renderObject(find.named('$prefix-layer-row-first-$index')));
  return ends;
}

void main() {
  for (final (grid, orientation, prefix) in _grids) {
    group(grid, () {
      Future<
        ({
          List<RenderObject> alike,
          List<RenderObject> other,
          List<RenderObject> painted,
        })
      >
      switchCuts(WidgetTester tester, List<String> second) async {
        final session = await pumpTimelineHost(
          tester,
          Project(
            id: const ProjectId('alike'),
            name: 'Alike',
            createdAt: DateTime.utc(2026, 12, 13),
            tracks: [
              Track(
                id: const TrackId('track'),
                name: 'Video',
                cuts: [
                  _cut(_first, ['Line', 'Color', 'Shadow']),
                  _cut(_second, second),
                ],
                seLayers: const [],
              ),
            ],
          ),
          orientation: orientation,
        );
        final alike = [
          ..._drawn(tester, prefix, 0),
          ..._drawn(tester, prefix, 2),
        ];
        final other = _drawn(tester, prefix, 1);
        expect(alike, isNotEmpty, reason: 'LIVENESS: the rows stand');
        expect(other, isNotEmpty, reason: 'LIVENESS: the rows stand');

        final census = await frameCensus(
          tester,
          () => session.selectCut(_second),
        );
        await tester.pumpAndSettle();
        expect(
          find.named('$prefix-layer-row-second-1'),
          findsOneWidget,
          reason: 'LIVENESS: the rows show the second cut',
        );
        return (alike: alike, other: other, painted: census.painted);
      }

      testWidgets('a row the next cut shows the same is not drawn again', (
        tester,
      ) async {
        final (:alike, :other, :painted) = await switchCuts(tester, [
          'Line',
          'Color',
          'Shadow',
        ]);
        expect(painted.where(alike.contains), isEmpty);
        expect(painted.where(other.contains), isEmpty);
      });

      testWidgets('a row the next cut shows otherwise is drawn again — and '
          'only it', (tester) async {
        final (:alike, :other, :painted) = await switchCuts(tester, [
          'Line',
          'Paint',
          'Shadow',
        ]);
        expect(
          painted.where(other.contains),
          isNotEmpty,
          reason: 'LIVENESS: a census that sees a row drawn again',
        );
        expect(painted.where(alike.contains), isEmpty);
      });
    });
  }
}
