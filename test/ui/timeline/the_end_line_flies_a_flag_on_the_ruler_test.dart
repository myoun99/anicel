import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show extentAcross, offsetAlong;
import 'package:anicel/src/ui/timeline/ruler_marker_layer.dart'
    show rulerMarkerBandShare;
import 'package:anicel/src/ui/timeline/timeline_cut_end_handle.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/timeline_ruler_cut_end_boundary.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';
import 'timeline_ruler_probe.dart';

/// 🗣️H106 (유저 2026-11-30): 「엔드라인에 드래그 가능한거처럼 보이는 깃발이라던가
/// 넣기. 그리고 깃발은 룰러 위쪽줄에 위치해서 엔드라인자체가 진짜
/// 깃발처럼보이게. 그리고 룰러쪽도 이제 엔드라인 끌어서 조절가능하게」.
///
/// Every ruler a film stops on — the timeline's across, the X-sheet's rail
/// down, the conte panel's — flies the flag from its end line in the
/// markers' band, past the end, and holds the line by it: a drag there is
/// the line's drag, live and ONE undo, and the ruler under it never scrubs.
/// Driven through the tabs as the workspace hosts them, by real presses.
void main() {
  const flagKey = ValueKey<String>('ruler-end-flag');
  const lineKey = ValueKey<String>('timeline-cut-end-boundary-ruler');

  Project project() => Project(
    id: const ProjectId('flags'),
    name: 'Flags',
    createdAt: DateTime.utc(2026, 12, 1),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Video',
        cuts: [
          for (final name in ['a', 'b'])
            Cut(
              id: CutId('cut-$name'),
              name: name,
              duration: 8,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: [
                Layer(id: LayerId('$name-cel'), name: 'A', frames: const []),
              ],
            ),
        ],
      ),
    ],
  );

  /// The flag and the line a ruler keyed [ruler] shows.
  Finder flagOn(String ruler) => find.descendant(
    of: find.byKey(ValueKey<String>(ruler)),
    matching: find.byKey(flagKey),
  );
  Finder lineOn(String ruler) => find.descendant(
    of: find.byKey(ValueKey<String>(ruler)),
    matching: find.byKey(lineKey),
  );

  /// A point on the flag itself: by its pole, halfway down the markers'
  /// band, whichever way [axis] runs.
  Offset onTheFlag(Rect flag, Axis axis) =>
      flag.topLeft +
      offsetAlong(
        axis,
        along: 3,
        across: extentAcross(axis, flag.size) * rulerMarkerBandShare / 2,
      );

  /// The flag is painted in the markers' band — over [inBand], never over
  /// [pastBand] (by the pole, in the numbers' half, where a flag the ruler's
  /// whole breadth would reach) — in the line's red.
  void expectFlownIn(
    WidgetTester tester,
    Finder flag, {
    required Offset inBand,
    required Offset pastBand,
  }) {
    final topLeft = tester.getTopLeft(flag);
    expect(
      tester.renderObject(flag),
      paints..path(
        color: AppColors.danger,
        includes: [inBand - topLeft],
        excludes: [pastBand - topLeft],
      ),
    );
  }

  /// Lets a double click's window go by, so the next press begins another.
  Future<void> rest(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 500));

  testWidgets('🚨the ruler across flies the flag from its line, in the '
      'markers\' band past the end, and a drag on it is the line\'s: live, '
      'ONE undo — and the playhead stands through it', (tester) async {
    final session = await pumpTimelineHost(tester, project());
    final cut = session.activeCutId!;
    const ruler = 'timeline-frame-ruler';
    final flag = flagOn(ruler);
    expect(flag, findsOneWidget);
    final box = tester.getRect(flag);
    final last = timelineHeaderGlobalRect(tester, 7);
    expect(box.left, moreOrLessEquals(tester.getRect(lineOn(ruler)).left));
    expect(box.left, moreOrLessEquals(last.right), reason: 'past the end');
    expect(box.top, moreOrLessEquals(last.top));
    expect(box.bottom, moreOrLessEquals(last.bottom), reason: 'its breadth');
    expectFlownIn(
      tester,
      flag,
      inBand: onTheFlag(box, Axis.horizontal),
      pastBand: Offset(box.left + 2, box.top + box.height * 0.75),
    );
    // A marker's tail cut into its fly (I-169-Q4 「모양 통일」).
    expectFlownIn(
      tester,
      flag,
      inBand: onTheFlag(box, Axis.horizontal),
      pastBand: Offset(
        box.right - 1,
        box.top + box.height * rulerMarkerBandShare / 2,
      ),
    );

    final stoodOn = session.currentFrameIndex;
    final steps = session.historyManager.undoCount;
    final hand = await tester.startGesture(
      onTheFlag(box, Axis.horizontal),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await hand.moveBy(Offset(last.width * 2 + 2, 0));
    await tester.pump();
    final preview = session.dragPreview.value;
    expect(preview, isA<CutTrimDragPreview>());
    expect((preview! as CutTrimDragPreview).previewDurations[cut], 10);
    expect(
      tester.getRect(lineOn(ruler)).left,
      moreOrLessEquals(timelineHeaderGlobalRect(tester, 9).right),
      reason: 'the line rides the drag',
    );
    expect(
      tester.getRect(flagOn(ruler)).left,
      moreOrLessEquals(tester.getRect(lineOn(ruler)).left),
      reason: 'and its flag with it',
    );
    expect(session.cutById(cut)!.duration, 8, reason: 'nothing lands yet');

    await hand.up();
    await tester.pump();
    expect(session.cutById(cut)!.duration, 10);
    expect(session.historyManager.undoCount, steps + 1);
    expect(session.dragPreview.value, isNull);
    expect(session.currentFrameIndex, stoodOn, reason: 'no scrub');

    session.undo();
    await tester.pump();
    expect(session.cutById(cut)!.duration, 8);
    await rest(tester);
  });

  testWidgets('the numbers\' half by the line is the line\'s too — a tap '
      'there seeks nothing, a drag moves the line — and the last frame\'s '
      'cell before it scrubs as it always did', (tester) async {
    final session = await pumpTimelineHost(tester, project());
    final cut = session.activeCutId!;
    final line = tester.getRect(lineOn('timeline-frame-ruler'));
    final last = timelineHeaderGlobalRect(tester, 7);
    final byTheLine = Offset(line.left + 6, last.bottom - 3);
    final stoodOn = session.currentFrameIndex;
    expect(stoodOn, isNot(7), reason: 'premise');

    await tester.tapAt(byTheLine);
    await tester.pump();
    expect(session.currentFrameIndex, stoodOn, reason: 'the line\'s press');
    await rest(tester);

    final hand = await tester.startGesture(
      byTheLine,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await hand.moveBy(Offset(-(last.width * 3 + 2), 0));
    await tester.pump();
    await hand.up();
    await tester.pump();
    expect(session.cutById(cut)!.duration, 5);
    await rest(tester);

    // The line holds from its own side out: a hair before it is still the
    // last frame's cell — the last of five now.
    final moved = tester.getRect(lineOn('timeline-frame-ruler'));
    await tester.tapAt(Offset(moved.left - 3, last.bottom - 3));
    await tester.pump();
    expect(session.currentFrameIndex, 4, reason: 'the cell before scrubs');
    await rest(tester);
  });

  testWidgets('🚨the X-sheet\'s rail flies it down its leading half, below '
      'the line, and the line is dragged by it along the rail', (
    tester,
  ) async {
    // Tall enough that the pull stays clear of the view's end, where a drag
    // pans the frames on (H104).
    final session = await pumpTimelineHost(
      tester,
      project(),
      orientation: TimelineOrientation.vertical,
      surface: const Size(1400, 1600),
    );
    final cut = session.activeCutId!;
    const rail = 'xsheet-frame-rail-scrub-area';
    final flag = flagOn(rail);
    expect(flag, findsOneWidget);
    final box = tester.getRect(flag);
    final last = xsheetFrameRowGlobalRect(tester, 7);
    expect(box.top, moreOrLessEquals(tester.getRect(lineOn(rail)).top));
    expect(box.top, moreOrLessEquals(last.bottom), reason: 'past the end');
    expectFlownIn(
      tester,
      flag,
      inBand: onTheFlag(box, Axis.vertical),
      pastBand: Offset(box.left + box.width * 0.75, box.top + 2),
    );

    final stoodOn = session.currentFrameIndex;
    final hand = await tester.startGesture(
      onTheFlag(box, Axis.vertical),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await hand.moveBy(Offset(0, last.height * 2 + 2));
    await tester.pump();
    expect(
      (session.dragPreview.value! as CutTrimDragPreview).previewDurations[cut],
      10,
    );
    await hand.up();
    await tester.pump();
    expect(session.cutById(cut)!.duration, 10);
    expect(session.currentFrameIndex, stoodOn, reason: 'no scrub');
    await rest(tester);
  });

  testWidgets('🚨the conte panel\'s ruler flies it from the MOVIE\'s end and '
      'a drag on it is the movie end\'s — as its strips\' line is', (
    tester,
  ) async {
    final session = await pumpStoryboardHost(tester, project());
    const ruler = 'storyboard-frame-ruler';
    final flag = flagOn(ruler);
    expect(flag, findsOneWidget);
    final box = tester.getRect(flag);
    final last = timelineHeaderGlobalRect(tester, 15);
    expect(box.left, moreOrLessEquals(last.right), reason: 'the movie end');
    expectFlownIn(
      tester,
      flag,
      inBand: onTheFlag(box, Axis.horizontal),
      pastBand: Offset(box.left + 2, box.top + box.height * 0.75),
    );

    final stoodOn = session.playheadCursors.trackFrameNow();
    final steps = session.historyManager.undoCount;
    final hand = await tester.startGesture(
      onTheFlag(box, Axis.horizontal),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await hand.moveBy(Offset(last.width * 3 + 1, 0));
    await tester.pump();
    expect(
      session.dragPreview.value,
      const MovieEndDragPreview(trailingFrames: 3),
    );
    expect(
      tester.getRect(lineOn(ruler)).left,
      moreOrLessEquals(timelineHeaderGlobalRect(tester, 18).right),
      reason: 'the line rides the drag',
    );
    await hand.up();
    await tester.pump();
    expect(session.repository.requireProject().trailingFrames, 3);
    expect(session.historyManager.undoCount, steps + 1);
    expect(
      session.playheadCursors.trackFrameNow(),
      stoodOn,
      reason: 'no scrub',
    );
    await rest(tester);
  });

  testWidgets('a line no drag holds still flies its flag, in its place — and '
      'takes no press', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 200,
          height: 30,
          child: Stack(
            children: [
              RulerEndLine(
                playbackFrameCount: 4,
                metrics: TimelineGridMetrics(
                  frameCellWidth: 20,
                  layerRowHeight: 30,
                  layerControlsWidth: 0,
                  verticalScrollbarWidth: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final flag = find.byKey(flagKey);
    expect(flag, findsOneWidget);
    expect(tester.getRect(flag).left, 80);
    expect(
      find.ancestor(of: flag, matching: find.byType(WholeFramesGrip)),
      findsNothing,
    );
    expect(
      find.ancestor(of: flag, matching: find.byType(IgnorePointer)),
      findsWidgets,
    );
  });
}
