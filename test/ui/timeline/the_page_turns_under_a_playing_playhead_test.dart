import 'package:flutter/foundation.dart' show ValueListenable;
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
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/layer_timeline_grid.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_cut_end_handle.dart'
    show TimelineNoriShiro;
import 'package:anicel/src/ui/timeline/timeline_edge_auto_pan.dart'
    show nextPageScrollOffset;
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart'
    show timelineFrameWindowBucketOf;
import 'package:anicel/src/ui/timeline/timeline_grid_hooks.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_horizontal_scrollbar_rail.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart'
    show TimelineRowCellsPainter;
import 'package:anicel/src/ui/timeline/xsheet_timeline_grid.dart';

/// 🚨★★★**F-110 (유저 2026-09-12)**: 「재생시에도 플레이헤드 밖 나갈때
/// 스크롤하도록. **룰러 드래그랑은 다르게 다음 페이지? 로 간다는 느낌**임.
/// 뭐냐면 넘어가면 **룰러가 왼쪽에 오도록 스크롤바 한번만 이동**」.
///
/// Before this round NOTHING scrolled on a playback tick — the reveal walk
/// answered the arrow keys and nothing else — so the playhead simply left
/// the window and stayed gone.
///
/// 🧪**Four cells per surface, and the third is the one that says this is a
/// SECOND law rather than a setting on the first**:
/// ① a tick that carries the playhead out of the window turns the page, and
///    the playhead's own frame stands at the window's START;
/// ② the next tick, still inside that window, does not move it AT ALL —
///    which is what 「스크롤바 한번만 이동」 means and what a nearest-edge
///    walk would get wrong on every single frame;
/// ③ the same move with NOTHING PLAYING does not scroll at all. A hand's
///    seek is the walk's business, and the walk arrives on its own tick.
/// ④ the LAST page turns too, past where the built cells end (F-225, 유저
///    2026-09-29: 「언제든 넘어가도록 통일」) — the frame axis is endless, and
///    the page was held to the cells already built.
/// ⑤ the rows are told where the NEXT turn stands the axis — the same law
///    asked ahead, for a run of every frame the cut is drawn for: what a
///    run bakes that page's tiles for while it plays this one.
///
/// ⛔**All three surfaces, not the one that was easiest to mount.** The rail
/// runs its frames across, the x-sheet runs them DOWN, and the storyboard
/// runs a global strip — 「전 가족 × 전 인터랙션」, and a law kept in one
/// place is only kept if every caller asks it.
void main() {
  Layer layer(String id, LayerKind kind) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: kind == LayerKind.animation
        ? [Frame(id: FrameId('$id-cel'), duration: 1)]
        : const [],
    timeline: const {},
  );

  final layers = <Layer>[
    for (var i = 0; i < 6; i += 1) layer('draw-$i', LayerKind.animation),
  ];

  const cell = 20.0;
  const frames = 400;

  /// ⛔ASKED OF THE SCROLLABLE, not of the widget that builds it. A test
  /// that names `SingleChildScrollView` pins the spelling of a viewport
  /// rather than the scroll, and the timeline's frame axis has already
  /// changed which kind of viewport it mounts once.
  ScrollPosition positionOf(WidgetTester tester, String key) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(ValueKey<String>(key)),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  TimelineGridHooks hooks({
    required ValueListenable<int> cursor,
    required ValueListenable<int?> playback,
    TimelineNoriShiro Function()? noriShiro,
  }) => TimelineGridHooks(
    activeLayer: ValueNotifier(const LayerId('draw-0')),
    frameCursor: cursor,
    playbackFrame: playback,
    playbackFrameCount: frames,
    noriShiro: noriShiro,
    exposureStateForLayer: (_, _) => TimelineCellExposureState.uncovered,
    onSelectLayer: (_) {},
    onSelectFrame: (_) {},
    onToggleLayerVisibility: (_) {},
    onLayerOpacityChanged: (_, _) {},
    onToggleLayerTimesheet: (_) {},
    onLayerMarkSelected: (_, _) {},
  );

  /// The cells, driven through whatever the surface calls its cursor.
  /// [move] puts the playhead on a frame; [axis] reads the frame axis.
  Future<void> walkTheCells({
    required ValueNotifier<int?> playing,
    required Future<void> Function(int frame) move,
    required ScrollPosition Function() axis,
  }) async {
    double offset() => axis().pixels;
    expect(offset(), 0, reason: 'the fixture starts at the window start');

    // ③ FIRST, while nothing plays: the same move that pages below does
    // nothing here.
    await move(90);
    expect(
      offset(),
      0,
      reason: 'with nothing playing a cursor move is the WALK\'s business',
    );

    // ① now playing — the page turns and the playhead stands at the start.
    playing.value = 90;
    await move(91);
    expect(
      offset(),
      91 * cell,
      reason: 'the playhead\'s frame stands at the window start',
    );

    // ② the next tick is inside that window: nothing moves.
    final settled = offset();
    await move(92);
    expect(
      offset(),
      settled,
      reason: '「스크롤바 한번만 이동」 — a tick inside the window moves '
          'nothing at all',
    );

    // ④ the sheet's LAST page (F-225, 「언제든 넘어가도록 통일」): the page
    // turns past where the built cells end, and the playhead's frame still
    // stands at the window's start.
    final builtMax = axis().maxScrollExtent;
    final last = (builtMax / cell).floor() + 1;
    expect(last * cell, greaterThan(builtMax), reason: 'premise: past it');
    await move(last);
    expect(
      offset(),
      last * cell,
      reason: '↩️the page stopped at the end of the cells built before it, '
          'short of the playhead\'s frame',
    );
  }

  /// A run of the cut plays every frame it is DRAWN for (F-227) — here
  /// sixty past the red line.
  const drawn = frames + 60;

  /// The rows [tester] shows that bake their cells as tiles.
  List<TimelineRowCellsPainter> tiledRows(WidgetTester tester) => [
    for (final paint in tester.widgetList<CustomPaint>(
      find.byType(CustomPaint),
    ))
      if (paint.painter case final TimelineRowCellsPainter row
          when row.tileStore != null)
        row,
  ];

  /// ⑤ The rows that bake their cells as tiles are told where a run's NEXT
  /// turn stands [axis] — by one asker for all of them, however many builds
  /// laid them, so a warm-up asks it once — and the run it asks for is the
  /// drawn one: on the last page built, a run to the red line wraps to the
  /// first, and this one turns on. [show] lays the surface over its rows.
  Future<void> rowsAreToldTheNextTurn(
    WidgetTester tester, {
    required Future<void> Function(List<Layer> shown) show,
    required ScrollPosition Function() axis,
  }) async {
    await show(layers);
    axis().jumpTo(axis().maxScrollExtent);
    await tester.pump();
    int turnsTo({required int runFrames}) => timelineFrameWindowBucketOf(
      offset: nextPageScrollOffset(
        (offset: axis().pixels, viewport: axis().viewportDimension),
        extent: cell,
        runSteps: runFrames,
      ),
      cellExtent: cell,
    );
    expect(turnsTo(runFrames: frames), 0, reason: '⛔premise: it wraps here');
    expect(turnsTo(runFrames: drawn), isNot(0), reason: '⛔premise: turns on');

    final rows = tiledRows(tester);
    expect(rows, isNotEmpty, reason: '⛔premise: rows that bake tiles');
    expect(
      {for (final row in rows) row.nextPage},
      hasLength(1),
      reason: 'one asker for every row the axis lays',
    );
    expect(rows.first.nextPage?.call()?.bucket, turnsTo(runFrames: drawn));

    // One row's layer comes back new: that row is laid again and the rest
    // are kept, so the rows are of two builds.
    await show([layer('draw-0', LayerKind.animation), ...layers.skip(1)]);
    final again = tiledRows(tester);
    expect(again.where(rows.contains), isNotEmpty, reason: '⛔premise: kept');
    expect(
      again.where((row) => !rows.contains(row)),
      isNotEmpty,
      reason: '⛔premise: a row laid again',
    );
    expect(
      {for (final row in again) row.nextPage},
      hasLength(1),
      reason: 'rows laid in two builds still share the one asker',
    );
  }

  testWidgets('the rail turns its page under a playing playhead, once per '
      'window, and not at all without one', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cursor = ValueNotifier<int>(0);
    final playing = ValueNotifier<int?>(null);
    addTearDown(cursor.dispose);
    addTearDown(playing.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LayerTimelineGrid(
            hooks: hooks(cursor: cursor, playback: playing),
            layers: layers,
            metrics: TimelineGridMetrics.defaults.copyWith(
              frameCellWidth: cell,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await walkTheCells(
      playing: playing,
      move: (frame) async {
        cursor.value = frame;
        await tester.pump();
      },
      axis: () => positionOf(tester, 'timeline-frame-scroll-viewport'),
    );
  });

  testWidgets('🚨the page turns on the frame AFTER the one that carried the '
      'playhead out — that frame shows the film frame, not the turn', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cursor = ValueNotifier<int>(0);
    final playing = ValueNotifier<int?>(90);
    addTearDown(cursor.dispose);
    addTearDown(playing.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LayerTimelineGrid(
            hooks: hooks(cursor: cursor, playback: playing),
            layers: layers,
            metrics: TimelineGridMetrics.defaults.copyWith(
              frameCellWidth: cell,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    double offset() =>
        positionOf(tester, 'timeline-frame-scroll-viewport').pixels;

    // The playhead carried out of the page by a frame's own tick, as a run
    // carries it — and the page read where that frame ends, before anything
    // that frame asked to happen after it.
    double? atTheEndOfThatFrame;
    tester.binding
      ..addPostFrameCallback((_) => atTheEndOfThatFrame = offset())
      ..scheduleFrameCallback((_) => cursor.value = 91);
    await tester.pump();

    expect(
      atTheEndOfThatFrame,
      0,
      reason: 'the frame that moved the playhead did not also move every '
          'row\'s window',
    );
    expect(offset(), 91 * cell, reason: 'and the page turned after it');
  });

  testWidgets('the x-sheet turns its page the same way, down its own axis', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cursor = ValueNotifier<int>(0);
    final playing = ValueNotifier<int?>(null);
    addTearDown(cursor.dispose);
    addTearDown(playing.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: XSheetTimelineGrid(
            hooks: hooks(cursor: cursor, playback: playing),
            layers: layers,
            metrics: XSheetTimelineGrid.defaultMetrics.copyWith(
              frameCellWidth: cell,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await walkTheCells(
      playing: playing,
      move: (frame) async {
        cursor.value = frame;
        await tester.pump();
      },
      axis: () => positionOf(tester, 'xsheet-frame-vertical-viewport'),
    );
  });

  testWidgets('🚨the rail\'s rows are told where a run\'s next turn stands '
      'the axis', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cursor = ValueNotifier<int>(0);
    final playing = ValueNotifier<int?>(null);
    addTearDown(cursor.dispose);
    addTearDown(playing.dispose);

    // One host's hooks for both builds: a host's callbacks are its own, the
    // same from one build to the next.
    final grid = hooks(
      cursor: cursor,
      playback: playing,
      noriShiro: () => (drawnFrameCount: drawn, label: ''),
    );

    await rowsAreToldTheNextTurn(
      tester,
      show: (shown) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LayerTimelineGrid(
                hooks: grid,
                layers: shown,
                metrics: TimelineGridMetrics.defaults.copyWith(
                  frameCellWidth: cell,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      },
      axis: () => positionOf(tester, 'timeline-frame-scroll-viewport'),
    );
  });

  testWidgets('🚨the x-sheet\'s columns are told where a run\'s next turn '
      'stands the axis', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cursor = ValueNotifier<int>(0);
    final playing = ValueNotifier<int?>(null);
    addTearDown(cursor.dispose);
    addTearDown(playing.dispose);

    final grid = hooks(
      cursor: cursor,
      playback: playing,
      noriShiro: () => (drawnFrameCount: drawn, label: ''),
    );

    await rowsAreToldTheNextTurn(
      tester,
      show: (shown) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: XSheetTimelineGrid(
                hooks: grid,
                layers: shown,
                metrics: XSheetTimelineGrid.defaultMetrics.copyWith(
                  frameCellWidth: cell,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      },
      axis: () => positionOf(tester, 'xsheet-frame-vertical-viewport'),
    );
  });

  testWidgets('the storyboard strip turns its page on the GLOBAL frame', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final playhead = ValueNotifier<int?>(0);
    final playing = ValueNotifier<int?>(null);
    addTearDown(playhead.dispose);
    addTearDown(playing.dispose);
    final project = Project(
      id: const ProjectId('page-project'),
      name: 'Page',
      createdAt: DateTime.utc(2026, 9, 12),
      tracks: [
        Track(
          id: const TrackId('page-track'),
          name: 'Video',
          cuts: [
            Cut(
              id: const CutId('page-cut'),
              name: 'Page Cut',
              duration: frames,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: const [],
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoryboardPanel(
            project: project,
            stoodCut: ValueNotifier<CutId?>(const CutId('page-cut')),
            pixelsPerFrame: cell,
            playheadFrame: playhead,
            playbackFrame: playing,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // ⚠️The strip has no keyed viewport of its own; its scrollbar rail is
    // handed the very controller the panel scrolls, so that is what the
    // axis is read off.
    await walkTheCells(
      playing: playing,
      move: (frame) async {
        playhead.value = frame;
        await tester.pump();
      },
      axis: () => tester
          .widget<TimelineHorizontalScrollbarRail>(
            find.byKey(
              const ValueKey<String>('storyboard-horizontal-scrollbar'),
            ),
          )
          .controller
          .position,
    );
  });
}
