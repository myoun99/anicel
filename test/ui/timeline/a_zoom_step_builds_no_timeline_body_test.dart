import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_timeline_grid.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_rows_scroll_body.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_ruler.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_sheet.dart';
import 'package:anicel/src/ui/timeline/timeline_horizontal_scrollbar_rail.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart'
    show TimelineLaneFrameRow;
import 'package:anicel/src/ui/timeline/timeline_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_vertical_scrollbar_rail.dart';
import 'package:anicel/src/ui/timeline/xsheet_timeline_grid.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/scrollable_of.dart';
import '../../helpers/timeline_zoom.dart';

/// 🚨A ZOOM STEP BUILDS NO TIMELINE BODY (F-658 ③, 12-09) — the conte's law
/// (`a_zoom_step_builds_no_conte_body_test`) on the timeline: the grid hears
/// its place's zoom itself, and only what reads the zoom as it builds — the
/// ruler, the sheet, the scrollbar, the frame area — is built by the step.
///
/// 🔬Surface Pro 11, the AMMI OP's timeline, 40 notches: a step built the
/// panel and the grid again — the rail's rows, the rows' model, every
/// layer's lanes — 7.6% of the UI thread's CPU across a step.
void main() {
  /// The app on the timeline, a layer added to its one.
  Future<EditorSessionManager> openTheTimeline(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(initialProject: createDefaultProject()),
      ),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    session.layerStack.addLayer();
    await tester.pumpAndSettle();
    return session;
  }

  /// …and turned to the X-sheet.
  Future<EditorSessionManager> openTheSheet(WidgetTester tester) async {
    final session = await openTheTimeline(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-orientation-toggle-button')),
    );
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('a zoom step builds neither the panel nor the grid, and the '
      'ruler, the sheet, the scrollbar and every row stand at the new zoom', (
    tester,
  ) async {
    await openTheTimeline(tester);

    final rail = find.byKey(
      const ValueKey<String>('timeline-layer-controls-rail'),
    );
    final body = find.byKey(const ValueKey<String>('timeline-scrollable-body'));
    final rows = find.namedWhere(
      (name) =>
          name.startsWith('timeline-row-') &&
          !name.startsWith('timeline-row-cells-'),
    );
    double ruler() => tester.getSize(find.byType(TimelineFrameRuler)).width;
    double cell() =>
        tester.widget<TimelineFrameRuler>(find.byType(TimelineFrameRuler))
            .metrics
            .frameCellWidth;
    final panelBefore = tester.widget(find.byType(TimelinePanel));
    final gridBefore = tester.widget(find.byType(LayerTimelineGrid));
    final railBefore = tester.widget(rail);
    final bodyBefore = tester.widget(body);
    final cellBefore = cell();
    expect(rows, findsWidgets, reason: '⛔전제: rows are on screen');

    await zoomTimelineTo(tester, cellBefore * 2);

    expect(cell(), cellBefore * 2, reason: '⛔전제: it zoomed — the ruler');
    expect(
      tester
          .widget<TimelineRowsGridSheet>(find.byType(TimelineRowsGridSheet))
          .frameCellExtent,
      cellBefore * 2,
      reason: 'the sheet under the rows is at the new zoom',
    );
    expect(
      tester
          .widget<TimelineHorizontalScrollbarRail>(
            find.byKey(const ValueKey<String>('timeline-horizontal-scrollbar')),
          )
          .contentWidth,
      ruler(),
      reason: 'the scrollbar spans the frames as they are laid',
    );
    expect(
      {
        for (final row in rows.evaluate())
          (row.renderObject! as RenderBox).size.width,
      },
      {ruler()},
      reason: 'every row is as long as the ruler (F-244)',
    );
    expect(
      tester.widget(find.byType(TimelinePanel)),
      same(panelBefore),
      reason: 'a step builds no panel',
    );
    expect(
      tester.widget(find.byType(LayerTimelineGrid)),
      same(gridBefore),
      reason: 'nor the grid',
    );
    expect(tester.widget(rail), same(railBefore), reason: 'nor its rail');
    expect(tester.widget(body), same(bodyBefore), reason: 'nor its body');
  });

  testWidgets('on the X-sheet too: a step builds neither the panel nor the '
      'sheet, and its sheet, its scrollbar and every column stand at the '
      'new zoom', (tester) async {
    await openTheSheet(tester);
    final body = find.byKey(
      const ValueKey<String>('xsheet-layer-horizontal-viewport'),
    );
    final columns = find.namedWhere(
      (name) => name.startsWith('xsheet-column-'),
    );
    double cell() => tester
        .widget<TimelineRowsGridSheet>(find.byType(TimelineRowsGridSheet))
        .frameCellExtent;
    double frames() => tester
        .widget<TimelineVerticalScrollbarRail>(
          find.byKey(const ValueKey<String>('xsheet-vertical-scrollbar')),
        )
        .contentHeight;
    final panelBefore = tester.widget(find.byType(TimelinePanel));
    final sheetBefore = tester.widget(find.byType(XSheetTimelineGrid));
    final bodyBefore = tester.widget(body);
    final cellBefore = cell();
    expect(columns, findsWidgets, reason: '⛔전제: columns are on screen');

    await zoomTimelineTo(tester, cellBefore * 2);

    expect(cell(), cellBefore * 2, reason: '⛔전제: it zoomed — the sheet');
    expect(
      {
        for (final column in columns.evaluate())
          (column.renderObject! as RenderBox).size.height,
      },
      {frames()},
      reason: 'every column is as long as the frames the scrollbar spans',
    );
    expect(
      tester.widget(find.byType(TimelinePanel)),
      same(panelBefore),
      reason: 'a step builds no panel',
    );
    expect(
      tester.widget(find.byType(XSheetTimelineGrid)),
      same(sheetBefore),
      reason: 'nor the sheet',
    );
    expect(tester.widget(body), same(bodyBefore), reason: 'nor its body');
  });

  testWidgets('on the X-sheet, a step holds the playhead row where it stood '
      'on screen — and the axis stays where the step put it', (tester) async {
    final session = await openTheSheet(tester);
    final frames = scrollableOf(
      tester,
      find.byKey(const ValueKey<String>('xsheet-frame-vertical-viewport')),
    ).controller!;
    final cellBefore = timelineZoomShown(tester);
    const playhead = 20;
    // Where the playhead cell's middle stands down the view — what the
    // step holds (zoomAnchoredScrollOffset).
    double standing(double cell) => (playhead + 0.5) * cell - frames.offset;
    session.selectFrameIndex(playhead);
    await tester.pumpAndSettle();
    final middle = frames.position.viewportDimension / 2;
    frames.jumpTo((playhead + 0.5) * cellBefore - middle);
    await tester.pumpAndSettle();
    expect(
      standing(cellBefore),
      middle,
      reason: '⛔전제: the playhead row stands in the middle of the view',
    );

    await zoomTimelineTo(tester, cellBefore * 2);

    final cell = timelineZoomShown(tester);
    expect(cell, cellBefore * 2, reason: '⛔전제: it zoomed');
    expect(
      standing(cell),
      closeTo(middle, 1),
      reason: 'the playhead row stands where it stood',
    );
  });

  testWidgets('on the X-sheet, a step out as far as the zoom goes still '
      'papers the view to its bottom edge (UI-R12 #16)', (tester) async {
    await openTheSheet(tester);
    final view = scrollableOf(
      tester,
      find.byKey(const ValueKey<String>('xsheet-frame-vertical-viewport')),
    ).controller!.position;
    double frames() => tester
        .widget<TimelineVerticalScrollbarRail>(
          find.byKey(const ValueKey<String>('xsheet-vertical-scrollbar')),
        )
        .contentHeight;
    final cellBefore = timelineZoomShown(tester);

    await zoomTimelineTo(tester, 0);

    expect(
      timelineZoomShown(tester),
      lessThan(cellBefore),
      reason: '⛔전제: it zoomed out',
    );
    expect(frames(), greaterThanOrEqualTo(view.viewportDimension));
  });

  testWidgets('on the timeline, a step out as far as the zoom goes still '
      'papers the view to its far edge (UI-R12 #16)', (tester) async {
    await openTheTimeline(tester);
    final view = scrollableOf(
      tester,
      find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
    ).controller!.position;
    double frames() => tester
        .widget<TimelineHorizontalScrollbarRail>(
          find.byKey(const ValueKey<String>('timeline-horizontal-scrollbar')),
        )
        .contentWidth;
    final cellBefore = timelineZoomShown(tester);

    await zoomTimelineTo(tester, 0);

    expect(
      timelineZoomShown(tester),
      lessThan(cellBefore),
      reason: '⛔전제: it zoomed out',
    );
    expect(frames(), greaterThanOrEqualTo(view.viewportDimension));
  });

  /// Every widget [finder] finds, in its order.
  List<Widget> widgetsOf(Finder finder) => [
    for (final element in finder.evaluate()) element.widget,
  ];

  /// Whether [after] is [before], widget for widget — no part of it built.
  void expectTheSame(List<Widget> after, List<Widget> before, String what) {
    expect(after, hasLength(before.length), reason: what);
    for (var i = 0; i < before.length; i += 1) {
      expect(after[i], same(before[i]), reason: what);
    }
  }

  /// 🚨Stage 2 (F-658, 12-10): the rows themselves — their body and every
  /// cells row is handed through the step whole, its box reading the
  /// frames as laid; a lane row, which reads the zoom as it builds, hears
  /// the step itself, as the conte's lanes do. ↩️The frame area was built
  /// on the zoom, the rows' body and every row's box with it.
  testWidgets('a step builds no row of the frames — not their body, not a '
      'cells row — and an open layer\'s lane rows stand at the new zoom', (
    tester,
  ) async {
    final session = await openTheTimeline(tester);
    session.layerSwitches.toggleLayerLanes(session.activeLayerId!);
    await tester.pumpAndSettle();
    final rows = find.namedWhere(
      (name) =>
          name.startsWith('timeline-row-') &&
          !name.startsWith('timeline-row-cells-'),
    );
    final cellsRows = find.namedWhere(
      (name) => name.startsWith('timeline-row-') && name.endsWith('-cells'),
    );
    final laneRows = find.byType(TimelineLaneFrameRow);
    final rowsBody = find.byType(TimelineFrameRowsScrollBody);
    final bodyBefore = tester.widget(rowsBody);
    final cellsRowsBefore = widgetsOf(cellsRows);
    final cellBefore = timelineZoomShown(tester);
    expect(cellsRowsBefore, isNotEmpty, reason: '⛔전제: cells rows');
    expect(laneRows, findsWidgets, reason: '⛔전제: a layer\'s lanes are open');

    await zoomTimelineTo(tester, cellBefore * 2);

    expect(timelineZoomShown(tester), cellBefore * 2, reason: '⛔전제: zoomed');
    expect(tester.widget(rowsBody), same(bodyBefore), reason: 'no rows body');
    expectTheSame(widgetsOf(cellsRows), cellsRowsBefore, 'no cells row');
    expect(
      {
        for (final row in tester.widgetList<TimelineLaneFrameRow>(laneRows))
          row.metrics.frameCellWidth,
      },
      {cellBefore * 2},
      reason: 'a lane row stands at the new zoom',
    );
    final ruler = tester.getSize(find.byType(TimelineFrameRuler)).width;
    expect(
      {
        for (final row in rows.evaluate())
          (row.renderObject! as RenderBox).size.width,
      },
      {ruler},
      reason: 'every row, a lane\'s too, is as long as the ruler (F-244)',
    );
  });

  testWidgets('on the X-sheet too: a step builds no column — not their '
      'body, not a cells column — and an open layer\'s lane columns stand '
      'at the new zoom', (tester) async {
    final session = await openTheSheet(tester);
    session.layerSwitches.toggleLayerLanes(session.activeLayerId!);
    await tester.pumpAndSettle();
    final columns = find.namedWhere(
      (name) => name.startsWith('xsheet-column-'),
    );
    final cellsColumns = find.namedWhere(
      (name) => name.startsWith('xsheet-column-') && name.endsWith('-cells'),
    );
    final laneColumns = find.byType(TimelineLaneFrameRow);
    double frames() => tester
        .widget<TimelineVerticalScrollbarRail>(
          find.byKey(const ValueKey<String>('xsheet-vertical-scrollbar')),
        )
        .contentHeight;
    // The columns' body: the row they stand in, built as they are.
    Widget columnsBody() => tester.widget(
      find.ancestor(of: columns.first, matching: find.byType(Row)).first,
    );
    final columnsBodyBefore = columnsBody();
    final cellsColumnsBefore = widgetsOf(cellsColumns);
    final cellBefore = timelineZoomShown(tester);
    expect(cellsColumnsBefore, isNotEmpty, reason: '⛔전제: cells columns');
    expect(laneColumns, findsWidgets, reason: '⛔전제: lanes are open');

    await zoomTimelineTo(tester, cellBefore * 2);

    expect(timelineZoomShown(tester), cellBefore * 2, reason: '⛔전제: zoomed');
    expect(columnsBody(), same(columnsBodyBefore), reason: 'no columns body');
    expectTheSame(widgetsOf(cellsColumns), cellsColumnsBefore, 'no column');
    expect(
      {
        for (final row in tester.widgetList<TimelineLaneFrameRow>(laneColumns))
          row.metrics.frameCellWidth,
      },
      {cellBefore * 2},
      reason: 'a lane column stands at the new zoom',
    );
    expect(
      {
        for (final column in columns.evaluate())
          (column.renderObject! as RenderBox).size.height,
      },
      {frames()},
      reason: 'every column, a lane\'s too, is as long as the frames',
    );
  });
}
