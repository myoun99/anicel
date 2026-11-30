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
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/lane_graph.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart'
    show laneGroupKey;
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId;

import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';

/// R9 #25 for a block's MOVE, on the S rows: the S row a sound lands on is
/// the one under the hand, counted in the rows as the rail draws them — and
/// an S row's header graph open under its lanes, taller than they are, is
/// room, no row (I-89 ③). ↩️The move counted every row as tall as the one
/// pressed, so a sound carried past an open graph onto the S row under it
/// landed on the one after that.
///
/// Three S rows, top to bottom S3 · S2 · S1: S3's sound on its first two
/// frames, its name tag's lanes and their graph open under it; S2 and S1
/// hold theirs further on.
const _track = TrackId('t');
const _s1 = LayerId('S1');
const _s2 = LayerId('S2');
const _s3 = LayerId('S3');
const _cell = 30.0;

Layer _sound(LayerId id, int at) => Layer(
  id: id,
  name: id.value,
  kind: LayerKind.se,
  frames: [
    Frame(
      id: FrameId('${id.value}-f'),
      duration: 2,
      name: id.value,
      strokes: const [],
    ),
  ],
  timeline: {
    at: TimelineExposure.drawing(FrameId('${id.value}-f'), length: 2),
  },
);

Project _project() => Project(
  id: const ProjectId('p'),
  name: 'P',
  createdAt: DateTime.utc(2026, 12, 1),
  tracks: [
    Track(
      id: _track,
      name: 'V',
      cuts: [
        Cut(
          id: const CutId('c'),
          name: 'C',
          duration: 24,
          canvasSize: const CanvasSize(width: 64, height: 64),
          camera: CutCamera.empty(),
          layers: [
            Layer(
              id: const LayerId('conte'),
              name: 'Conte',
              kind: LayerKind.storyboard,
              frames: const [],
            ),
          ],
        ),
      ],
      // Slot 0 sits just above the V row: the last is the top.
      seLayers: [_sound(_s1, 10), _sound(_s2, 10), _sound(_s3, 0)],
    ),
  ],
);

final _s1Row = find.byKey(const ValueKey<String>('storyboard-se-row-0-1'));
final _s2Row = find.byKey(const ValueKey<String>('storyboard-se-row-0-2'));
final _s3Row = find.byKey(const ValueKey<String>('storyboard-se-row-0-3'));
/// S3's name tag header lane — the one of its lanes left standing while
/// the group's graph is open, over them (I-89 ③).
final _s3Header = find.byKey(
  const ValueKey<String>('storyboard-se-lane-row-0-3-$seNameTagGroupLaneId'),
);

/// [frame]'s column on [strip], [across] of the way down it.
Offset _at(
  WidgetTester tester,
  Finder strip,
  int frame, [
  double across = .5,
]) {
  final rect = tester.getRect(strip);
  return Offset(
    tester.getRect(_s3Row).left + _cell * frame + _cell / 2,
    rect.top + rect.height * across,
  );
}

List<int> _sounds(EditorSessionManager s, LayerId id) => s
    .activeTrack
    .seLayers
    .firstWhere((layer) => layer.id == id)
    .timeline
    .keys
    .toList();

/// Where each S row's sounds stand, top to bottom.
List<List<int>> _laid(EditorSessionManager s) => [
  for (final id in [_s3, _s2, _s1]) _sounds(s, id),
];

void main() {
  /// The panels with S3's name tag lanes open and — where [graph] — their
  /// graph under them, taller than the lanes; S3's sound selected, swept
  /// inside it — on down into its name tag's header lane, where [band].
  Future<EditorSessionManager> open(
    WidgetTester tester, {
    bool graph = true,
    bool band = false,
  }) async {
    final s = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1400, 2000),
      pixelsPerFrame: _cell,
    );
    s.layerSwitches.toggleLayerLanes(_s3);
    await tester.pumpAndSettle();
    await tester.tap(
      find.named('storyboard-lane-group-toggle-S3-$seNameTagGroupLaneId'),
    );
    await tester.pumpAndSettle();
    if (graph) {
      final lanes =
          tester.getRect(_s2Row).top - tester.getRect(_s3Row).bottom;
      s.railView.laneGraphs.value = LaneGraphsView(
        open: {
          laneGroupKey(_s3, seNameTagGroupLaneId): LaneGraph(
            extent: lanes + 6 * tester.getRect(_s3Row).height,
          ),
        },
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(_s2Row).top - tester.getRect(_s3Row).bottom,
        greaterThan(lanes + 4 * tester.getRect(_s3Row).height),
        reason: '⛔전제: the graph stands in room past S3\'s lanes',
      );
    }

    final mouse = await tester.startGesture(
      _at(tester, _s3Row, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await mouse.moveBy(const Offset(_cell, 0));
    await tester.pump();
    if (band) {
      await mouse.moveTo(_at(tester, _s3Header, 1));
      await tester.pump();
    }
    await mouse.up();
    await tester.pumpAndSettle();
    expect(s.trackFrameRangeSelection.value, isNotNull, reason: '⛔전제');
    if (band) {
      expect(
        s.trackFrameRangeSelection.value?.spanRows,
        contains(const LaneRowAddress(_s3, seNameTagGroupLaneId)),
        reason: '⛔전제: the band holds S3\'s header lane',
      );
    }
    return s;
  }

  /// A press on [from], [pressed] of the way down it, carried straight
  /// down to [onto], [letGo] of the way down it, and let go there.
  Future<void> carry(
    WidgetTester tester,
    Finder onto, {
    Finder? from,
    double pressed = .5,
    double letGo = .5,
  }) async {
    final at = _at(tester, from ?? _s3Row, 1, pressed);
    final mouse = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    final to = _at(tester, onto, 1, letGo).dy;
    await mouse.moveTo(Offset(at.dx, (at.dy + to) / 2));
    await tester.pump();
    await mouse.moveTo(Offset(at.dx, to));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
  }

  testWidgets('🎯a sound carried past S3\'s open graph onto the S row under '
      'it lands on that row', (tester) async {
    final s = await open(tester);

    await carry(tester, _s2Row);

    expect(_sounds(s, _s2), unorderedEquals([0, 10]));
    expect(_sounds(s, _s1), [10]);
    expect(_sounds(s, _s3), isEmpty);
  });

  testWidgets('…and on onto the one after it, on that one', (tester) async {
    final s = await open(tester);

    await carry(tester, _s1Row);

    expect(_sounds(s, _s1), unorderedEquals([0, 10]));
    expect(_sounds(s, _s2), [10]);
    expect(_sounds(s, _s3), isEmpty);
  });

  // H20: a band over S3 and its lanes, pressed on a lane, counts its rows
  // from that lane — in the rows as the rail draws them, so the same carry
  // lands as it does with the graph shut. The lane is the group's header,
  // over its open graph. Pressed low in it and let go high in S2, the carry
  // falls short of S2 by R27 #12's deadband either way.
  for (final (pressed, letGo, s2) in [
    (.5, .5, [0, 10]),
    (.9, .4, null),
  ]) {
    testWidgets('a band over S3 and its lanes, carried by its header lane '
        '— pressed $pressed down it and let go $letGo down S2, past the '
        'graph — lands as with the graph shut', (tester) async {
      Future<List<List<int>>> carried({required bool graph}) async {
        final s = await open(tester, graph: graph, band: true);
        await carry(
          tester,
          _s2Row,
          from: _s3Header,
          pressed: pressed,
          letGo: letGo,
        );
        return _laid(s);
      }

      final laid = await carried(graph: true);
      expect(laid, await carried(graph: false));
      if (s2 != null) {
        expect(laid[1], unorderedEquals(s2), reason: 'S2 took the sound');
      }
    });
  }
}
