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
import 'package:anicel/src/models/ruler_marker.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/layout/device_grid_scroll_controller.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timeline/timeline_cut_end_handle.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️H104 (유저 2026-11-30): 「엔드라인 드래그로 옮길때 타임라인이 스크롤
/// 안따라감?」 — the grip an end line and a ruler's marker are dragged by
/// (`WholeFramesGrip`) counted the hand's travel and panned nothing, while
/// every other frame drag followed the edge (F-15, 유저 2026-08-24:
/// 「룰러랑 동일로직으로 보이는영역 넘어가면 스크롤하는거? 따라가는거
/// 적용」).
///
/// Every mount of the grip, by a real pull in a window that stands as it
/// was opened: the timeline's end line across and down the X-sheet, the
/// conte panel's, and a ruler's marker — which stands outside its frames'
/// scrollable and pans the one it follows.
void main() {
  Project project(int frames) => Project(
    id: const ProjectId('edge'),
    name: 'Edge',
    createdAt: DateTime.utc(2026, 11, 30),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('cut'),
            name: 'a',
            duration: frames,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(id: const LayerId('cel'), name: 'A', frames: const []),
            ],
          ),
        ],
      ),
    ],
  );

  const timelineEnd = ValueKey<String>('timeline-cut-end-handle');
  const conteEnd = ValueKey<String>('storyboard-cut-end-handle');
  const conteTrackRow = ValueKey<String>('storyboard-track-row-track');

  /// The scrollable [inIt] stands in along [axis], and its view on the
  /// screen.
  ({ScrollPosition position, Rect view}) scrollOf(
    WidgetTester tester,
    Finder inIt,
    Axis axis,
  ) {
    final scrollable = Scrollable.of(tester.element(inIt), axis: axis);
    final box = scrollable.context.findRenderObject()! as RenderBox;
    return (
      position: scrollable.position,
      view: box.localToGlobal(Offset.zero) & box.size,
    );
  }

  /// How long a cut ends about 60px short of the far edge of the view its
  /// frames are shown in — read off a cut [probed] frames long, whose end
  /// line is [end], on frames [cell] px long.
  int framesToNearTheEdge(
    WidgetTester tester,
    Finder end,
    Axis axis, {
    required int probed,
    required double cell,
  }) {
    final view = scrollOf(tester, end, axis).view;
    final start = partAlong(axis, tester.getCenter(end)) - probed * cell;
    final frames = ((partAlong(axis, view.bottomRight) - 60 - start) / cell)
        .floor();
    expect(frames, greaterThan(probed), reason: '⛔premise');
    return frames;
  }

  /// Pulls [grip] to 4px short of the far edge of the view [inFrames]
  /// scrolls in — 20px into its edge band — holds the hand still there,
  /// and says how far the hand went and how far the frames scrolled under
  /// it.
  ///
  /// 🗣️H104 ❌ (검증/서피스 2026-12-04): held still in the band, the frames
  /// flowed on under the hand till it let go — moves that go nowhere come on
  /// to a still hand, and each of them panned.
  ///
  /// The hand takes [grip] at its middle, or level with [across] where only
  /// part of it can be taken.
  Future<({TestGesture gesture, double travelled, double scrolled})>
  pullToTheEdgeAndHold(
    WidgetTester tester,
    Finder grip,
    Finder inFrames,
    Axis axis, {
    double? across,
  }) async {
    final scroll = scrollOf(tester, inFrames, axis);
    final middle = tester.getCenter(grip);
    final from = offsetAlong(
      axis,
      along: partAlong(axis, middle),
      across: across ?? partAcross(axis, middle),
    );
    final travelled =
        partAlong(axis, scroll.view.bottomRight) - 4 - partAlong(axis, from);
    expect(travelled, greaterThan(24), reason: '⛔premise');
    final before = scroll.position.pixels;
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(offsetAlong(axis, along: travelled, across: 0));
    await tester.pump();
    final scrolled = scroll.position.pixels - before;
    for (var still = 0; still < 3; still += 1) {
      await gesture.moveBy(Offset.zero);
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(
      scroll.position.pixels - before,
      scrolled,
      reason: 'a hand held still holds the frames still',
    );
    return (gesture: gesture, travelled: travelled, scrolled: scrolled);
  }

  for (final orientation in TimelineOrientation.values) {
    final axis = orientation == TimelineOrientation.horizontal
        ? Axis.horizontal
        : Axis.vertical;
    const probed = 2;

    /// The timeline open on a cut whose end line stands near the far edge
    /// of its view, how long that cut is and how long a frame.
    Future<({EditorSessionManager session, int frames, double cell})> open(
      WidgetTester tester,
    ) async {
      await pumpTimelineHost(tester, project(probed), orientation: orientation);
      final end = find.byKey(timelineEnd);
      final cell = tester.widget<TimelineCutEndDragHandle>(end).cellExtent;
      final frames = framesToNearTheEdge(
        tester,
        end,
        axis,
        probed: probed,
        cell: cell,
      );
      final session = await pumpTimelineHost(
        tester,
        project(frames),
        orientation: orientation,
      );
      return (session: session, frames: frames, cell: cell);
    }

    testWidgets('the timeline\'s end line pulled to the edge of the view '
        'scrolls the frames under the hand, and the cut ends as far on as '
        'the hand and the frames went together — held still there, they '
        'hold — ${orientation.name}', (
      tester,
    ) async {
      final (:session, :frames, :cell) = await open(tester);
      final grip = find.byKey(timelineEnd);

      final pull = await pullToTheEdgeAndHold(tester, grip, grip, axis);
      expect(pull.scrolled, moreOrLessEquals(20, epsilon: 1));
      expect(
        session.dragPreview.value,
        isA<CutTrimDragPreview>().having(
          (preview) => preview.previewDurations[const CutId('cut')],
          'the cut\'s length under the drag',
          frames + ((pull.travelled + pull.scrolled) / cell).round(),
        ),
      );
      await pull.gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a ruler\'s marker pulled to the edge of the view scrolls '
        'the frames its ruler follows, and stands as far on as the hand and '
        'the frames went together — held still there, they hold — '
        '${orientation.name}', (tester) async {
      final (:session, :frames, :cell) = await open(tester);
      final cut = RulerMarkerHolder.cut(session.activeCutId!);
      final markers = RulerMarkers.settled([
        RulerMarker(start: frames - 2, text: 'm'),
      ]);
      session.rulerMarkers.setMarkers(cut, markers);
      await tester.pump();
      final ribbon = find.descendant(
        of: find.byKey(
          ValueKey<String>(
            orientation == TimelineOrientation.horizontal
                ? 'timeline-ruler-markers'
                : 'xsheet-rail-markers',
          ),
        ),
        matching: find.byKey(const ValueKey<String>('ruler-marker-0')),
      );
      final inFrames = find.byKey(timelineEnd);
      expect(
        Scrollable.maybeOf(tester.element(ribbon), axis: axis)?.position,
        isNot(scrollOf(tester, inFrames, axis).position),
        reason: '⛔premise: the ruler stands outside its frames\' scrollable',
      );

      final pull = await pullToTheEdgeAndHold(tester, ribbon, inFrames, axis);
      expect(pull.scrolled, moreOrLessEquals(20, epsilon: 1));
      expect(
        session.dragPreview.value,
        RulerMarkerDragPreview(
          holder: cut,
          markers: markers.moved(
            0,
            ((pull.travelled + pull.scrolled) / cell).round(),
          ),
        ),
      );
      await pull.gesture.up();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('the conte panel\'s end line pulled to the edge of the view '
      'scrolls the frames under the hand — past the last one built — and '
      'the movie ends as far on as the hand and the frames went together — '
      'held still there, they hold', (
    tester,
  ) async {
    const probed = 2;
    const cell = 24.0;
    await pumpStoryboardHost(tester, project(probed), pixelsPerFrame: cell);
    final grip = find.byKey(conteEnd);
    final frames = framesToNearTheEdge(
      tester,
      grip,
      Axis.horizontal,
      probed: probed,
      cell: cell,
    );
    final session = await pumpStoryboardHost(
      tester,
      project(frames),
      pixelsPerFrame: cell,
    );
    final built = scrollOf(tester, grip, Axis.horizontal).position;
    expect(
      built.maxScrollExtent - built.pixels,
      lessThan(20),
      reason: '⛔premise: fewer frames are built past the view than the pull '
          'scrolls by',
    );

    // Taken level with the track's row: the room between the rows and the
    // words row shows no end line and takes no hand
    // (the-conte-foot-room-shows-no-playhead-or-film-end).
    final pull = await pullToTheEdgeAndHold(
      tester,
      grip,
      grip,
      Axis.horizontal,
      across: tester.getCenter(find.byKey(conteTrackRow)).dy,
    );
    expect(pull.scrolled, moreOrLessEquals(20, epsilon: 1));
    expect(
      session.dragPreview.value,
      MovieEndDragPreview(
        trailingFrames: ((pull.travelled + pull.scrolled) / cell).round(),
      ),
    );
    await pull.gesture.up();
    await tester.pumpAndSettle();
  });

  // What a panel stands in may scroll along the frames' axis too — a dock's
  // list of panels down, a panel's own body — and it is the nearest
  // scrollable above a ruler. And a ruler may follow a scroll across its
  // frames as well, nearer the grip than the one along them.
  testWidgets('🚨a grip on a ruler pans the frames the ruler follows — not '
      'the scrollable its panel stands in, the nearest above it — and '
      'counts what they went', (tester) async {
    final framesScroll = ScrollController();
    addTearDown(framesScroll.dispose);
    final around = ScrollController();
    addTearDown(around.dispose);
    final across = ScrollController();
    addTearDown(across.dispose);
    final counted = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 120,
            child: SingleChildScrollView(
              controller: around,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: 500,
                height: 120,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    height: 120,
                    child: Column(
                      children: [
                        SizedBox(
                          height: 20,
                          child: ScrollFollower(
                            controller: framesScroll,
                            axisDirection: AxisDirection.right,
                            child: ScrollFollower(
                              controller: across,
                              axisDirection: AxisDirection.down,
                              child: Stack(
                                children: [
                                  Positioned(
                                    left: 250,
                                    width: 12,
                                    top: 0,
                                    bottom: 0,
                                    child: WholeFramesGrip(
                                      axis: Axis.horizontal,
                                      cellExtent: 10,
                                      onBegin: (_) => true,
                                      onUpdate: counted.add,
                                      onEnd: () {},
                                      onCancel: () {},
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 80,
                          child: SingleChildScrollView(
                            controller: framesScroll,
                            scrollDirection: Axis.horizontal,
                            child: const SizedBox(width: 2000, height: 80),
                          ),
                        ),
                        SizedBox(
                          height: 20,
                          child: SingleChildScrollView(
                            controller: across,
                            child: const SizedBox(width: 300, height: 500),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(around.position.maxScrollExtent, 200, reason: '⛔premise');

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(WholeFramesGrip)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    // From 256 to 296: 20px into the band at the edge of a view 300 wide.
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();

    expect(framesScroll.offset, 20);
    expect(around.offset, 0);
    expect(across.offset, 0);
    expect(counted.last, 6, reason: '40 of the hand and 20 of the frames');
    await gesture.up();
    await tester.pump();
  });
}
