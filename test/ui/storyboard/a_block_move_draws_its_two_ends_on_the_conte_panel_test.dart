import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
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
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineSelectedFrameBorderColor;

import '../../helpers/storyboard_host.dart';
import '../storyboard_conte_row_probe.dart';

/// 🗣️유저 2026-12-01 (card a-block-drag-draws-its-two-ends-down-the-frame-
/// area): 「지금은 특히 콘티패널에서 줌당기면 맞닿았는지 1코마 떨어져있는지
/// 분간이안가서」 — the conte panel draws a block move's ends by the
/// timeline's law and lines, on the track's axis: plain one frame short of
/// the neighbour, lit where it meets it.
const _track = 'ends-track';
const _rider = '$_track-conte+1';

/// How far off a frame's edge a line may stand: the rail lays an edge on
/// a whole pixel ([timelineFrameEdge]) — far less than the frame a hand
/// tells the lines apart by.
const _edge = 1 / 6;

Layer _row(String id, Map<int, int> blocks, {LayerId? ridesOn}) => Layer(
  id: LayerId(id),
  name: id,
  kind: LayerKind.storyboard,
  attachedToLayerId: ridesOn,
  attachedPlacement: AttachedPlacement.above,
  attachedMode: AttachedMode.free,
  frames: [
    for (final start in blocks.keys)
      Frame(id: FrameId('$id-$start'), duration: 1),
  ],
  timeline: {
    for (final MapEntry(key: start, value: length) in blocks.entries)
      start: TimelineExposure.drawing(FrameId('$id-$start'), length: length),
  },
);

/// One cut of three panels of five, [0,15); over its conte a free row
/// holding [1,4) and [9,11).
Project _project() => Project(
  id: const ProjectId('ends-project'),
  name: 'Ends',
  createdAt: DateTime.utc(2026, 12, 5),
  tracks: [
    Track(
      id: const TrackId(_track),
      name: 'Video',
      cuts: [
        Cut(
          id: const CutId('one'),
          name: 'one',
          duration: 15,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            _row('one-conte', {0: 5, 5: 5, 10: 5}),
            _row(
              'one-over',
              {1: 3, 9: 2},
              ridesOn: const LayerId('one-conte'),
            ),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  double ppf(WidgetTester tester) => tester
      .widget<StoryboardPanel>(find.byType(StoryboardPanel))
      .pixelsPerFrame;

  Offset at(WidgetTester tester, num frame) {
    final rect = conteRowRect(tester, _rider);
    return Offset(rect.left + (frame + 0.5) * ppf(tester), rect.center.dy);
  }

  Finder line(String key) => find.byKey(ValueKey<String>(key));

  /// [key]'s line: where it stands along the rail, in frames from the
  /// rider row's start, and its colour.
  ({double frame, Color color}) drawn(WidgetTester tester, String key) {
    final rect = tester.getRect(line(key));
    return (
      frame: (rect.center.dx - conteRowRect(tester, _rider).left) /
          ppf(tester),
      color: tester.widget<ColoredBox>(line(key)).color,
    );
  }

  testWidgets('a free block carried one frame short of its neighbour draws '
      'its ends plain; a frame on, the end that meets it is lit', (
    tester,
  ) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    // A sweep from inside [1,4) — a press on a block's first frame takes
    // its lead edge.
    final sweep = await tester.startGesture(
      at(tester, 3),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await sweep.moveTo(at(tester, 2));
    await tester.pump();
    await sweep.up();
    await tester.pumpAndSettle();
    final band = session.trackFrameRangeSelection.value;
    expect(
      (band?.startFrame, band?.endFrameExclusive),
      (1, 4),
      reason: '⛔전제: the band holds the free block',
    );
    expect(line('block-move-start'), findsNothing, reason: 'no drag yet');

    final hand = await tester.startGesture(
      at(tester, 2),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < 2; step += 1) {
      await hand.moveBy(Offset(2 * ppf(tester), 0));
      await tester.pump();
    }
    // [5,8): a frame short of [9,11).
    expect(drawn(tester, 'block-move-start').frame, closeTo(5, _edge));
    final short = drawn(tester, 'block-move-end');
    expect(short.frame, closeTo(8, _edge));
    expect(short.color, timelineSelectedFrameBorderColor);

    await hand.moveBy(Offset(ppf(tester), 0));
    await tester.pump();
    // [6,9): it meets [9,11).
    final met = drawn(tester, 'block-move-end');
    expect(met.frame, closeTo(9, _edge));
    expect(met.color, AppColors.snapLine);
    expect(
      drawn(tester, 'block-move-start').color,
      timelineSelectedFrameBorderColor,
    );

    await hand.up();
    await tester.pumpAndSettle();
    expect(line('block-move-end'), findsNothing, reason: 'the drag let go');
  });
}
