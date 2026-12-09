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
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineSelectedFrameBorderColor;

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_zoom.dart' show zoomTimelineTo;
import '../storyboard_conte_row_probe.dart';

/// 🗣️유저 2026-12-01 (card a-block-drag-draws-its-two-ends-down-the-frame-
/// area): 「지금은 특히 콘티패널에서 줌당기면 맞닿았는지 1코마 떨어져있는지
/// 분간이안가서」 — the conte panel draws a block move's ends by the
/// timeline's law and lines, on the track's axis: plain one frame short of
/// the neighbour, lit where it meets it.
///
/// ↩️The free block stood on a row riding the conte. F-650 (유저
/// 2026-12-05) tiles that row to its cut as the conte is tiled, so no block
/// of it stands a frame short of another: the S row is the conte panel's
/// row that keeps its gaps, and the row riding the conte answers on its
/// seat — a block carried past its neighbour meets a block at both ends.
const _track = 'ends-track';
const _rider = '$_track-conte+1';
final _sound = find.byKey(const ValueKey<String>('storyboard-se-row-0-1'));

/// How far off a frame's edge a line may stand: the rail lays an edge on
/// a whole pixel ([timelineFrameEdge]) — far less than the frame a hand
/// tells the lines apart by.
const _edge = 1 / 6;

Layer _row(
  String id,
  Map<int, int> blocks, {
  LayerId? ridesOn,
  LayerKind kind = LayerKind.storyboard,
}) => Layer(
  id: LayerId(id),
  name: id,
  kind: kind,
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

/// One cut of three panels of five, [0,15), a row riding its conte divided
/// as they are; under them an S row holding [1,4) and [9,11).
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
              {0: 5, 5: 5, 10: 5},
              ridesOn: const LayerId('one-conte'),
            ),
          ],
        ),
      ],
      seLayers: [
        _row('ends-se', {1: 3, 9: 2}, kind: LayerKind.se),
      ],
    ),
  ],
);

void main() {
  double ppf(WidgetTester tester) => tester
      .widget<StoryboardPanel>(find.byType(StoryboardPanel))
      .pixelsPerFrame;

  /// [frame]'s column on [row], down its middle.
  Offset at(WidgetTester tester, Finder row, num frame) {
    final rect = tester.getRect(row);
    return Offset(rect.left + (frame + 0.5) * ppf(tester), rect.center.dy);
  }

  /// A sweep on [row] from inside a block onto its first frame — which
  /// takes the block whole — and the band it leaves.
  Future<(int?, int?)> sweep(
    WidgetTester tester,
    EditorSessionManager session,
    Finder row,
  ) async {
    final hand = await tester.startGesture(
      at(tester, row, 3),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await hand.moveTo(at(tester, row, 2));
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();
    final band = session.trackFrameRangeSelection.value;
    return (band?.startFrame, band?.endFrameExclusive);
  }

  Finder line(String key) => find.byKey(ValueKey<String>(key));

  /// [key]'s line: where it stands along the rail, in frames from the
  /// track's start, and its colour.
  ({double frame, Color color}) drawn(WidgetTester tester, String key) {
    final rect = tester.getRect(line(key));
    return (
      frame: (rect.center.dx - tester.getRect(_sound).left) / ppf(tester),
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
    expect(
      await sweep(tester, session, _sound),
      (1, 4),
      reason: '⛔전제: the band holds the free block',
    );
    expect(line('block-move-start'), findsNothing, reason: 'no drag yet');

    final hand = await tester.startGesture(
      at(tester, _sound, 2),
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

    // The row riding the conte, on its seat: [0,5) carried past [5,10)
    // lands in its place, meeting a block at either end.
    expect(
      await sweep(tester, session, conteRowFinder(_rider)),
      (0, 5),
      reason: '⛔전제: the band holds the rider''s first block',
    );
    final seat = await tester.startGesture(
      at(tester, conteRowFinder(_rider), 2),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < 3; step += 1) {
      await seat.moveBy(Offset(2 * ppf(tester), 0));
      await tester.pump();
    }
    final landedStart = drawn(tester, 'block-move-start');
    final landedEnd = drawn(tester, 'block-move-end');
    expect(
      [landedStart.frame, landedEnd.frame],
      [closeTo(5, _edge), closeTo(10, _edge)],
    );
    expect([landedStart.color, landedEnd.color], [
      AppColors.snapLine,
      AppColors.snapLine,
    ]);
    await seat.up();
    await tester.pumpAndSettle();
  });

  // 🚨F-658 (12-09): a zoom step builds no body of the panel — the ends
  // hear the zoom themselves, so a zoom pulled mid-move (the very case the
  // user asked them for) lays them at it.
  testWidgets('zoomed mid-move, the ends stand on their frames at the new '
      'zoom', (tester) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    expect(await sweep(tester, session, _sound), (1, 4), reason: '⛔전제');
    final hand = await tester.startGesture(
      at(tester, _sound, 2),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < 2; step += 1) {
      await hand.moveBy(Offset(2 * ppf(tester), 0));
      await tester.pump();
    }
    expect(drawn(tester, 'block-move-start').frame, closeTo(5, _edge));
    final before = ppf(tester);

    await zoomTimelineTo(tester, before / 2);

    final px = conteZoomShown(tester);
    expect(px, closeTo(before / 2, 0.1), reason: '⛔전제: the step landed');
    double frameOf(String key) =>
        (tester.getRect(line(key)).center.dx - tester.getRect(_sound).left) /
        px;
    expect(frameOf('block-move-start'), closeTo(5, _edge));
    expect(frameOf('block-move-end'), closeTo(8, _edge));
    await hand.up();
    await tester.pumpAndSettle();
  });
}
