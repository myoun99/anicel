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
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show TimelineGridSheet;
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_ruler.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart'
    show timelineFrameWindowBucketOf;
import 'package:anicel/src/ui/timeline/timeline_horizontal_scrollbar_rail.dart';

import '../../helpers/conte_track_fixture.dart';
import '../../helpers/storyboard_host.dart' show conteZoomShown;

/// 🚨A ZOOM STEP LAYS THE CONTE'S FRAMES AGAIN AND BUILDS NO BODY (F-658,
/// 12-09) — the timeline rows' law (R28 #4) for the whole panel: the rows
/// hear the frames as laid where they lay out and paint, and what reads the
/// zoom as it builds — the ruler, the sheet, the scrollbar, the end line —
/// is built again by the step alone.
///
/// 🔬Surface Pro 11, the AMMI OP's conte with four big rows: a step built
/// the body again, and its first UI frame was 17.3 · 15.9 ms at the median;
/// with the frames laid and no body built, 13.9 · 13.9 (12-09).
void main() {
  testWidgets('a zoom step builds neither the rail nor the strips, and the '
      'ruler, the sheet, the scrollbar and the end line stand at the new '
      'zoom', (tester) async {
    final zoom = ValueNotifier<double>(12);
    addTearDown(zoom.dispose);
    await tester.binding.setSurfaceSize(const Size(1400, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoryboardPanel(
            project: conteTrackProject(),
            stoodCut: ValueNotifier<CutId?>(const CutId('cut-1')),
            rulerView: FrameRulerView.frames,
            pixelsPerFrame: zoom.value,
            pixelsPerFrameListenable: zoom,
          ),
        ),
      ),
    );
    final rail = find.byKey(
      const ValueKey<String>('storyboard-track-label-rail'),
    );
    final content = find.byKey(
      const ValueKey<String>('storyboard-timeline-scroll-content'),
    );
    final sheet = find.byKey(const ValueKey<String>('storyboard-grid-sheet'));
    final bar = find.byKey(
      const ValueKey<String>('storyboard-horizontal-scrollbar'),
    );
    final endLine = find.byKey(
      const ValueKey<String>('storyboard-cut-end-line'),
    );
    double endLineAlong() =>
        tester.getRect(endLine).left - tester.getRect(content).left;
    final railBefore = tester.widget(rail);
    final contentBefore = tester.widget(content);
    final endBefore = endLineAlong();
    expect(conteZoomShown(tester), 12, reason: '⛔전제');

    zoom.value = 24;
    await tester.pump();

    expect(conteZoomShown(tester), 24, reason: 'the ruler is at the new zoom');
    expect(
      tester.widget<TimelineGridSheet>(sheet).frameCellExtent,
      24,
      reason: 'and so is the sheet under the rows',
    );
    expect(
      tester.widget<TimelineHorizontalScrollbarRail>(bar).contentWidth,
      tester.getSize(content).width,
      reason: 'the scrollbar spans the content as the frames are laid',
    );
    expect(
      endLineAlong(),
      moreOrLessEquals(endBefore * 2, epsilon: 1),
      reason: 'the end line stands where the movie ends at the new zoom',
    );
    expect(
      tester.widget(rail),
      same(railBefore),
      reason: 'a step builds no rail',
    );
    expect(
      tester.widget(content),
      same(contentBefore),
      reason: 'nor the strips: no body is built',
    );
  });

  // The window the rows draw is cut off where the view stands by the cell
  // ([timelineFrameWindowBucketOf]): a step's scroll is followed at the
  // zoom it lands in, as the timeline grid's is.
  testWidgets('a zoom step cuts the rows\' window at the new zoom, as a '
      'scroll there cuts it', (tester) async {
    final zoom = ValueNotifier<double>(12);
    addTearDown(zoom.dispose);
    final axis = ValueNotifier<double>(0);
    addTearDown(axis.dispose);
    await _pumpLong(tester, zoom: zoom, axis: axis);
    _framesView(tester).jumpTo(3000);
    await tester.pump();

    zoom.value = 30;
    await tester.pump();

    final at = _framesView(tester).pixels;
    expect(at, greaterThan(6000), reason: '⛔전제: the leading edge held');
    expect(
      timelineFrameWindowBucketOf(offset: at, cellExtent: 12),
      isNot(timelineFrameWindowBucketOf(offset: at, cellExtent: 30)),
      reason: '⛔전제: the old cell cuts another window there',
    );
    expect(axis.value, at, reason: 'the axis is kept where the view stands');
    expect(_drawnWindow(tester), _windowCut(tester, at));
  });

  // 🗣️H78: another timeline's axes are another place, at its own zoom.
  testWidgets('a place opened at another zoom stands its window cut at that '
      'zoom', (tester) async {
    final here = ValueNotifier<double>(12);
    addTearDown(here.dispose);
    final there = ValueNotifier<double>(30);
    addTearDown(there.dispose);
    final hereAxis = ValueNotifier<double>(0);
    addTearDown(hereAxis.dispose);
    final thereAxis = ValueNotifier<double>(7500);
    addTearDown(thereAxis.dispose);
    await _pumpLong(tester, zoom: here, axis: hereAxis);

    await _pumpLong(tester, zoom: there, axis: thereAxis);

    expect(_framesView(tester).pixels, 7500, reason: '⛔전제: stood there');
    expect(
      timelineFrameWindowBucketOf(offset: 7500, cellExtent: 12),
      isNot(timelineFrameWindowBucketOf(offset: 7500, cellExtent: 30)),
      reason: '⛔전제: the old cell cuts another window there',
    );
    expect(_drawnWindow(tester), _windowCut(tester, 7500));
  });
}

/// A conte of one cut [frames] long, at [zoom] on the place [axis] keeps.
Future<void> _pumpLong(
  WidgetTester tester, {
  required ValueNotifier<double> zoom,
  required ValueNotifier<double> axis,
  int frames = 600,
}) async {
  await tester.binding.setSurfaceSize(const Size(1400, 600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: StoryboardPanel(
          project: Project(
            id: const ProjectId('long'),
            name: 'long',
            createdAt: DateTime.utc(2026, 12, 9),
            tracks: [
              Track(
                id: const TrackId('t'),
                name: 'V',
                cuts: [
                  Cut(
                    id: const CutId('c'),
                    name: 'c',
                    duration: frames,
                    canvasSize: const CanvasSize(width: 64, height: 64),
                    layers: [
                      Layer(
                        id: const LayerId('c-cel'),
                        name: 'A',
                        frames: const [],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          stoodCut: ValueNotifier<CutId?>(const CutId('c')),
          rulerView: FrameRulerView.frames,
          pixelsPerFrame: zoom.value,
          pixelsPerFrameListenable: zoom,
          frameAxisOffset: axis,
        ),
      ),
    ),
  );
}

/// The panel's frame axis — the strips' and the ruler's one position.
ScrollPosition _framesView(WidgetTester tester) => tester
    .stateList<ScrollableState>(
      find.descendant(
        of: find.byType(StoryboardPanel),
        matching: find.byType(Scrollable),
      ),
    )
    .map((state) => state.position)
    .firstWhere(
      (position) =>
          position.axis == Axis.horizontal && position.maxScrollExtent > 0,
    );

/// Where the window the rows draw starts along the frames — the ruler's,
/// as it reads the rows' geometry.
double _drawnWindow(WidgetTester tester) => tester
    .widget<TimelineFrameRuler>(
      find.byKey(const ValueKey<String>('storyboard-frame-ruler')),
    )
    .geometry!
    .value
    .windowOriginPx;

/// Where a scroll standing at [offset] cuts that window at the zoom shown.
double _windowCut(WidgetTester tester, double offset) {
  final cell = conteZoomShown(tester);
  final view = tester
      .widget<TimelineFrameRuler>(
        find.byKey(const ValueKey<String>('storyboard-frame-ruler')),
      )
      .geometry!
      .value
      .viewExtentPx;
  return TimelineFrameGeometry(
    frameCellExtent: cell,
    frameStartIndex: 0,
    frameEndIndexExclusive: 1,
    viewExtentPx: view,
  ).windowedAt(timelineFrameWindowBucketOf(offset: offset, cellExtent: cell))
      .windowOriginPx;
}
