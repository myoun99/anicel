import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart';
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart';

import '../../helpers/exposure_of.dart';
import '../../helpers/grid_shapes_drawn.dart';
import 'timeline_frame_geometry_probe.dart';
import 'timeline_row_chrome_probe.dart';

/// 🚨I-22 ③: THE EDIT CHROME PAINTS WHAT ITS WINDOW SHOWS.
///
/// The storyboard's cut row spans the whole film, and its chrome drew every
/// grip of it whenever it painted — ~900 at ten minutes, when the view at
/// 24px a frame shows about twenty. Measured on the ten-minute film: the
/// chrome's paint was the heaviest item of a playback tick at every zoom
/// (327ms of samples at 24px, 522ms at 0.16px, debug). It takes the row's
/// scroll window now, as the cells under it do (UI-R15), and draws what the
/// window can reach.
///
/// 🚨AND RESOLVES WHAT THE WINDOW CAN REACH — its model holds the grips of
/// the blocks the window meets, no more (card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file, h36).
/// ↩️It resolved every block of the row and the paint kept a few: each
/// window crossing of a playback made the whole film's grips again — 31,500
/// over three storyboard rows of a 1,500-cut file, old garbage for the GC.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  /// [blocks] blocks of four frames, back to back.
  Layer longLayer(int blocks) => Layer(
    id: const LayerId('long'),
    name: 'long',
    frames: [Frame(id: const FrameId('f'), duration: 1)],
    timeline: {
      for (var block = 0; block < blocks; block += 1)
        block * 4: const TimelineExposure.drawing(FrameId('f'), length: 4),
    },
  );

  test('a paint draws the grips its window reaches and none past it — and '
      'a scroll across a span repaints it where the window went', () {
    final layer = longLayer(300);
    final window = ValueNotifier<int>(0);
    final painter = TimelineRowEditChromePainter(
      resolver: TimelineRowChromeResolver(
        gripBlocks: timelineLayerGripBlocks(layer),
        gripIdScope: 'long',
        layer: layer,
        baseLayer: layer,
        crossAxisExtent: 28,
        axis: Axis.horizontal,
        includeRunEdges: false,
      ),
      geometry: testFrameGeometry(
        viewExtentPx: 480,
        frameCellExtent: 24,
        frameEndIndexExclusive: 1200,
      ),
      colorScheme: const ColorScheme.dark(),
      face: const TextStyle(fontSize: 11),
      hoveredId: null,
      operatingId: null,
      draggingGripId: null,
      devicePixelRatio: 1,
      windowBucket: window,
    );
    // The boxes of the grips a paint draws, through the grid's raster.
    Iterable<Rect> drawnGrips() {
      final drawn = listenToGridShapes();
      painter.paint(TestRecordingCanvas(), const Size(1200 * 24, 28));
      return [for (final grip in drawn.grips) grip.rect];
    }

    final atStart = drawnGrips();
    expect(atStart, isNotEmpty, reason: 'premise: the window has grips');
    // A 20-cell viewport's window: its cells and overscan, on to the edge of
    // the span they end in ([timelineFrameWindowFor]).
    ({int startIndex, int endIndexExclusive}) windowAt(int bucket) =>
        timelineFrameWindowFor(
          bucket: bucket,
          cellExtent: 24,
          viewportExtent: 480,
        );
    // The blocks a window's frames meet, each a block of four.
    bool meets(int blockStart, ({int startIndex, int endIndexExclusive}) w) =>
        blockStart + 4 > w.startIndex && blockStart < w.endIndexExclusive;
    expect(
      painter.targets.whereType<TimelineRowGripTarget>().where(
        (grip) => !meets(grip.blockStartIndex, windowAt(0)),
      ),
      isEmpty,
      reason: 'of the 600 edges, the model holds those of the blocks the '
          'window meets — a crossing makes no grip past it',
    );
    expect(
      atStart.where((grip) => grip.left > windowAt(0).endIndexExclusive * 24.0),
      isEmpty,
    );

    var repaints = 0;
    painter.addListener(() => repaints += 1);
    // A bucket halfway along the row's 1,200 frames.
    final halfway = 600 ~/ timelineFrameWindowSpanFor(24);
    window.value = halfway;
    expect(repaints, 1, reason: 'the window moved, so the chrome repaints');
    final later = drawnGrips();
    expect(later, isNotEmpty);
    expect(
      later.where((grip) => grip.right < windowAt(halfway).startIndex * 24.0),
      isEmpty,
      reason: 'the grips behind the window are not drawn',
    );
    final held = painter.targets.whereType<TimelineRowGripTarget>();
    expect(held, isNotEmpty);
    expect(
      held.where((grip) => !meets(grip.blockStartIndex, windowAt(halfway))),
      isEmpty,
      reason: 'the model is the window it went to, not the row',
    );
  });

  test('a row\'s run edges are resolved for the runs its window meets', () {
    // Three hundred runs: a block of four every eight frames.
    final layer = Layer(
      id: const LayerId('runs'),
      name: 'runs',
      frames: [Frame(id: const FrameId('f'), duration: 1, strokes: const [])],
      timeline: {
        for (var run = 0; run < 300; run += 1)
          run * 8: const TimelineExposure.drawing(FrameId('f'), length: 4),
      },
    );
    final painter = TimelineRowEditChromePainter(
      resolver: TimelineRowChromeResolver(
        gripBlocks: timelineLayerGripBlocks(layer),
        gripIdScope: 'runs',
        layer: layer,
        baseLayer: layer,
        crossAxisExtent: 28,
        axis: Axis.horizontal,
        includeRunEdges: true,
      ),
      geometry: testFrameGeometry(
        viewExtentPx: 480,
        frameCellExtent: 24,
        frameEndIndexExclusive: 2400,
      ),
      colorScheme: const ColorScheme.dark(),
      face: const TextStyle(fontSize: 11),
      hoveredId: null,
      operatingId: null,
      draggingGripId: null,
      devicePixelRatio: 1,
      windowBucket: ValueNotifier<int>(0),
    );
    final reached = timelineFrameWindowFor(
      bucket: 0,
      cellExtent: 24,
      viewportExtent: 480,
    ).endIndexExclusive;
    final runs = [
      for (final target in painter.targets)
        if (target case TimelineRowRunAddTarget(:final blockStartIndex))
          blockStartIndex,
    ];
    expect(runs, isNotEmpty, reason: 'premise: the window meets runs');
    expect(
      runs.where((start) => start > reached),
      isEmpty,
      reason: 'of the 300 runs, the model holds the edges of those the '
          'window meets',
    );
  });

  testWidgets('a timeline row hands its chrome the window its cells take', (
    tester,
  ) async {
    final layer = longLayer(300);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1200 * 24,
            height: 52,
            child: TimelineFrameCellsRow(
              layer: layer,
              drawnFrameCount: 1200,
              geometry: testFrameGeometry(
                viewExtentPx: 480,
                frameCellExtent: 24,
                frameEndIndexExclusive: 1200,
              ),
              crossAxisExtent: 52,
              exposureStateForLayer: exposureOf,
              onSelectLayer: (_) {},
              onSelectFrame: (_) {},
              commaDrag: TimelineCommaDragCallbacks(
                onBegin: (_, _, _) => true,
                onUpdate: (_) {},
                onEnd: () {},
                onCancel: () {},
              ),
              windowBucket: ValueNotifier<int>(0),
            ),
          ),
        ),
      ),
    );

    final painter = timelineRowChromePainter(tester, 'long')!;
    // Two edges a block of four, for the blocks the window reaches.
    final reached = timelineFrameWindowFor(
      bucket: 0,
      cellExtent: 24,
      viewportExtent: 480,
    ).endIndexExclusive;
    expect(painter.targetsInWindow, isNotEmpty, reason: 'premise');
    expect(
      painter.targets.length,
      lessThanOrEqualTo(2 * (reached / 4).ceil()),
      reason: 'a 480px view of a 28,800px row reaches a handful of blocks, '
          'and those are all the model holds of its 600 edges',
    );
  });

  testWidgets('the storyboard cut row hands its chrome the window its blocks '
      'take', (tester) async {
    // Sixty cuts of three panels: 180 panels, 360 edges — at 24px a frame
    // the view reaches the first few cuts.
    final project = Project(
      id: const ProjectId('chrome-window'),
      name: 'Chrome window',
      createdAt: DateTime.utc(2026, 9, 27),
      tracks: [
        Track(
          id: const TrackId('t'),
          name: 'Video',
          cuts: [
            for (var cut = 0; cut < 60; cut += 1)
              Cut(
                id: CutId('c$cut'),
                name: 'C$cut',
                duration: 96,
                canvasSize: const CanvasSize(width: 640, height: 360),
                layers: [
                  Layer(
                    id: LayerId('c$cut-sb'),
                    name: 'SB',
                    kind: LayerKind.storyboard,
                    frames: [
                      for (var panel = 0; panel < 3; panel += 1)
                        Frame(
                          id: FrameId('c$cut-p$panel'),
                          duration: 1,
                        ),
                    ],
                    timeline: {
                      for (var panel = 0; panel < 3; panel += 1)
                        panel * 32: TimelineExposure.drawing(
                          FrameId('c$cut-p$panel'),
                          length: 32,
                        ),
                    },
                  ),
                ],
              ),
          ],
        ),
      ],
    );
    await tester.binding.setSurfaceSize(const Size(1900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();

    final painter = timelineRowChromePainter(
      tester,
      't',
      prefix: 'storyboard',
    )!;
    expect(painter.targetsInWindow, isNotEmpty, reason: 'premise');
    expect(
      painter.targets.length,
      lessThan(360 ~/ 4),
      reason: 'of the film\'s 360 edges it holds what the view can reach',
    );
  });
}
