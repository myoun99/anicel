import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show endAcross, offsetAlong, partAlong;
import 'package:anicel/src/ui/timeline/layer_rail_window.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart';
import 'package:anicel/src/ui/timeline/layer_timeline_grid.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart'
    show PropertyLaneRow, TimelineDisplayRow;
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show TimelineGridSheetPainter, timelineStandingGround;
import 'package:anicel/src/ui/timeline/timeline_grid_sheet.dart'
    show TimelineRowsGridSheet;
import 'package:anicel/src/ui/timeline/timeline_horizontal_scrollbar_rail.dart';

import '../helpers/app_icon_button_probe.dart';
import '../helpers/exposure_of.dart';
import '../helpers/the_classic_rail.dart';
import 'timeline/timeline_cell_probe.dart';
import 'timeline/timeline_ruler_probe.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_range_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_ruler.dart'
    show TimelineFrameRuler;
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_cut_end_handle.dart'
    show TimelineCutEndDragCallbacks;
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart'
    show TimelineDragPreview;
import 'package:anicel/src/ui/timeline/timeline_playhead.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_hooks.dart';
import 'package:anicel/src/ui/timeline/xsheet_timeline_grid.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';

import '../helpers/named_finders.dart';
import '../helpers/dots_at.dart';
import '../helpers/cel_of.dart' show celNamed;

/// Classic 48×52 geometry for this file's pixel oracles (the slim 24×28
/// default is pinned in timeline_grid_metrics_test) — and the rail they
/// were drawn beside ([classicRailWidth]): the frame windows below are what
/// is left of a surface after it. The rail's own width is pinned there too
/// (519 since tool-settings-panel-tidy, 2026-10-10 — the lane values' hands).
const _testMetrics = TimelineGridMetrics(
  frameCellWidth: 48,
  layerRowHeight: 52,
  layerControlsWidth: classicRailWidth,
);

/// A vertical scroll gesture anchored inside the FRAME GRID.
///
/// The rail is a sticky overlay OUTSIDE the vertical scrollable, so a
/// gesture landing on it scrolls nothing. That never mattered while the
/// rail was narrower than the scrollable's centre; R27 #6 widened it past
/// that point, so these tests say where they press instead of relying on
/// a centre that happens to miss the rail.
Future<void> _dragFrameGridVertically(WidgetTester tester, double dy) async {
  final area = find.byKey(const ValueKey<String>('timeline-frame-grid-area'));
  await tester.dragFrom(
    tester.getTopLeft(area) + const Offset(20, 20),
    Offset(0, dy),
  );
  await tester.pumpAndSettle();
}

final Matcher _isInsideTestRoot = isA<Rect>()
    .having((rect) => rect.left, 'left', greaterThanOrEqualTo(0))
    .having((rect) => rect.top, 'top', greaterThanOrEqualTo(0))
    .having((rect) => rect.right, 'right', lessThanOrEqualTo(800))
    .having((rect) => rect.bottom, 'bottom', lessThanOrEqualTo(600));

Future<void> _scrollFrameGridUntilKeyVisible(
  WidgetTester tester,
  ValueKey<String> key,
) async {
  // Cell keys are painter-probed now (UI-R9 #12b): visibility = the
  // painter window contains the frame AND its global rect fits the root.
  final cell = parseTimelineCellKey(key.value);
  final viewport = find.byKey(
    const ValueKey<String>('timeline-frame-scroll-viewport'),
  );
  final testRootSize = tester.view.physicalSize / tester.view.devicePixelRatio;
  final testRootRect = Offset.zero & testRootSize;

  for (var attempt = 0; attempt < 20; attempt += 1) {
    if (timelineCellInWindow(tester, cell.layerId, cell.frameIndex)) {
      final targetRect = timelineCellGlobalRect(
        tester,
        cell.layerId,
        cell.frameIndex,
      );
      if (testRootRect.contains(targetRect.topLeft) &&
          testRootRect.contains(targetRect.bottomRight)) {
        return;
      }
    }

    // Scroll gestures WALL at the built extent (UI-R12 #16) — step past
    // it the contract's way: the ruler edge-pan's overshoot jump, which
    // materializes the frames the view needs.
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: viewport, matching: find.byType(Scrollable)),
        )
        .position;
    position.jumpTo(position.maxScrollExtent + 240);
    await tester.pump();
  }

  fail('Expected $key to be rendered inside the test root after scrolling.');
}

void main() {
  testWidgets(
    'vertical scrollbar does not read unsettled scroll metrics on first pump',
    (tester) async {
      final layers = List<Layer>.generate(
        12,
        (index) => _layer(id: 'layer-${index + 1}', name: 'Layer ${index + 1}'),
      );

      await tester.pumpWidget(_grid(layers: layers, playbackFrameCount: 40));

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('timeline-vertical-scrollbar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('timeline-vertical-scrollbar-thumb')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'sticky frame ruler lays out full content width without overflow',
    (tester) async {
      // The rail widened to 372 (R3 #8 → R4 #9), 434 (R27 #6, the blend
      // column) and 443 (the OPAC column); keep the frame viewport NARROW
      // but non-degenerate so the ruler layout is still exercised.
      await tester.binding.setSurfaceSize(const Size(514, 260));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_grid(playbackFrameCount: 96));

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('timeline-frame-ruler')),
        findsOneWidget,
      );
      expect(timelineRulerPaintFinder(), findsOneWidget);
    },
  );

  testWidgets('renders fixed layer controls rail and frame scroll structure', (
    tester,
  ) async {
    await tester.pumpWidget(_grid());

    final stickyHeader = find.byKey(
      const ValueKey<String>('timeline-sticky-header-row'),
    );
    final rail = find.byKey(
      const ValueKey<String>('timeline-layer-controls-rail'),
    );
    final scrollbarArea = find.byKey(
      const ValueKey<String>('timeline-scrollbar-area'),
    );
    final horizontalScrollbar = find.byKey(
      const ValueKey<String>('timeline-horizontal-scrollbar'),
    );
    final scrollbarViewport = find.byKey(
      const ValueKey<String>('timeline-horizontal-scrollbar-viewport'),
    );
    final viewport = find.byKey(
      const ValueKey<String>('timeline-frame-scroll-viewport'),
    );
    final content = find.byKey(
      const ValueKey<String>('timeline-frame-scroll-content'),
    );
    final frameRuler = find.byKey(
      const ValueKey<String>('timeline-frame-ruler'),
    );
    final frameHeaderRow = timelineRulerPaintFinder();
    final frameGridArea = find.byKey(
      const ValueKey<String>('timeline-frame-grid-area'),
    );
    final bottomScrollbarRail = find.byKey(
      const ValueKey<String>('timeline-bottom-scrollbar-rail'),
    );
    // The rail's own bar took the left spacer's place on the bottom line
    // (rail-window round): the rail is scrollable now, so the strip under
    // it is a scrollbar rather than a blank.
    final railScrollbar = find.byKey(
      const ValueKey<String>('timeline-rail-scrollbar'),
    );
    final railSplitter = find.byKey(
      const ValueKey<String>('timeline-rail-splitter'),
    );
    final horizontalScrollbarTrack = find.byKey(
      const ValueKey<String>('timeline-horizontal-scrollbar-track'),
    );
    final horizontalScrollbarThumb = find.byKey(
      const ValueKey<String>('timeline-horizontal-scrollbar-thumb'),
    );
    final verticalScrollbar = find.byKey(
      const ValueKey<String>('timeline-vertical-scrollbar'),
    );
    final verticalScrollbarTrack = find.byKey(
      const ValueKey<String>('timeline-vertical-scrollbar-track'),
    );
    final verticalScrollbarThumb = find.byKey(
      const ValueKey<String>('timeline-vertical-scrollbar-thumb'),
    );
    final verticalScrollbarBottomSpacer = find.byKey(
      const ValueKey<String>('timeline-vertical-scrollbar-bottom-spacer'),
    );
    final verticalScrollViewport = find.byKey(
      const ValueKey<String>('timeline-vertical-scroll-viewport'),
    );

    expect(stickyHeader, findsOneWidget);
    expect(rail, findsOneWidget);
    expect(scrollbarArea, findsOneWidget);
    expect(horizontalScrollbar, findsOneWidget);
    expect(scrollbarViewport, findsOneWidget);
    expect(viewport, findsOneWidget);
    expect(content, findsOneWidget);
    expect(frameRuler, findsOneWidget);
    expect(frameHeaderRow, findsOneWidget);
    expect(frameGridArea, findsOneWidget);
    expect(bottomScrollbarRail, findsOneWidget);
    expect(railScrollbar, findsOneWidget);
    expect(railSplitter, findsOneWidget);
    expect(horizontalScrollbarTrack, findsOneWidget);
    expect(horizontalScrollbarThumb, findsOneWidget);
    expect(verticalScrollbar, findsOneWidget);
    expect(verticalScrollbarTrack, findsOneWidget);
    // Two layers fit, and the thumb stands all the same (🗣️F-697, 유저
    // 2026-12-12 「타임라인/콘티패널의 스크롤바만 예외로 안차도 항상
    // 보이도록」). ↩️F-692 left the lane empty (12-10 to 12-12).
    expect(verticalScrollbarThumb, findsOneWidget);
    expect(verticalScrollbarBottomSpacer, findsOneWidget);
    expect(verticalScrollViewport, findsOneWidget);
    expect(find.text('Layer 1'), findsOneWidget);
    expect(find.text('Layer 2'), findsOneWidget);
    expect(
      find.descendant(
        of: stickyHeader,
        matching: find.byKey(const ValueKey<String>('legend-layer')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: rail,
        matching: find.byKey(const ValueKey<String>('legend-layer')),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: viewport,
        matching: find.byKey(const ValueKey<String>('legend-layer')),
      ),
      findsNothing,
    );
    expect(find.descendant(of: viewport, matching: rail), findsNothing);
    expect(
      find.descendant(of: scrollbarViewport, matching: viewport),
      findsOneWidget,
    );
    expect(
      find.descendant(of: verticalScrollViewport, matching: rail),
      findsOneWidget,
    );
    expect(
      find.descendant(of: verticalScrollViewport, matching: frameGridArea),
      findsOneWidget,
    );
    expect(
      find.descendant(of: horizontalScrollbar, matching: bottomScrollbarRail),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: bottomScrollbarRail,
        matching: horizontalScrollbarTrack,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: bottomScrollbarRail,
        matching: horizontalScrollbarThumb,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: railScrollbar, matching: horizontalScrollbarTrack),
      findsNothing,
    );
    expect(
      find.descendant(of: railScrollbar, matching: horizontalScrollbarThumb),
      findsNothing,
    );
    // The rail's names fit its window, and its bar stands a thumb all the
    // same, as the two rails beside it do (🗣️F-697, 유저 2026-12-12).
    expect(
      tester
          .getSize(
            find.byKey(const ValueKey<String>('timeline-rail-scrollbar-thumb')),
          )
          .width,
      tester.getSize(railScrollbar).width,
    );
    expect(
      find.descendant(of: frameGridArea, matching: content),
      findsOneWidget,
    );
    expect(find.descendant(of: content, matching: frameRuler), findsNothing);
    expect(
      find.descendant(of: frameRuler, matching: frameHeaderRow),
      findsOneWidget,
    );
    expect(
      find.descendant(of: content, matching: bottomScrollbarRail),
      findsNothing,
    );
    expect(
      tester.getTopLeft(bottomScrollbarRail).dy,
      greaterThan(tester.getTopLeft(frameGridArea).dy),
    );

    // The frame, left to right:
    //   [rail window][5 splitter][layer-axis bar][frame cells]
    // — F-459 (user, 2026-10-23): 「세로 스크롤바, 예전처럼 역시
    // 레이어영역이랑 프레임 사이에 … 초+코마버튼도 동일. 위치는 현재
    // 레이어영역 스플리터의 오른쪽」. ↩️F-409 had it at the far right.
    final grid = tester.getRect(scrollbarArea);
    final gridLeft = grid.left;
    final railRect = tester.getRect(rail);
    final frameGridAreaRect = tester.getRect(frameGridArea);
    final railScrollbarRect = tester.getRect(railScrollbar);
    final splitterRect = tester.getRect(railSplitter);
    final bottomRailRect = tester.getRect(bottomScrollbarRail);
    final horizontalScrollbarRect = tester.getRect(horizontalScrollbar);
    final verticalScrollbarRect = tester.getRect(verticalScrollbar);
    final verticalBottomSpacerRect = tester.getRect(
      verticalScrollbarBottomSpacer,
    );
    final corner = tester.getRect(
      find.byKey(
        const ValueKey<String>('timeline-time-display-toggle-button'),
      ),
    );
    final bar = _testMetrics.verticalScrollbarWidth;

    // Untouched, the rail window is the rail's NATURAL width — nothing is
    // cut until the user drags the splitter.
    expect(railRect.left, moreOrLessEquals(gridLeft));
    expect(railRect.width, moreOrLessEquals(classicRailWidth));
    expect(splitterRect.left, moreOrLessEquals(railRect.right));
    expect(splitterRect.width, moreOrLessEquals(5));
    expect(verticalScrollbarRect.left, moreOrLessEquals(splitterRect.right));
    expect(verticalScrollbarRect.width, moreOrLessEquals(bar));
    expect(
      frameGridAreaRect.left,
      moreOrLessEquals(verticalScrollbarRect.right),
    );
    expect(frameGridAreaRect.right, moreOrLessEquals(grid.right));
    expect(
      [corner.left, corner.right, corner.bottom],
      [
        moreOrLessEquals(verticalScrollbarRect.left),
        moreOrLessEquals(verticalScrollbarRect.right),
        moreOrLessEquals(verticalScrollbarRect.top),
      ],
      reason: 'the corner over the bar',
    );
    expect(
      verticalBottomSpacerRect.left,
      moreOrLessEquals(verticalScrollbarRect.left),
    );
    expect(verticalBottomSpacerRect.width, moreOrLessEquals(bar));
    // The rail's own bar sits under the rail and stops at the splitter.
    expect(railScrollbarRect.left, moreOrLessEquals(railRect.left));
    expect(railScrollbarRect.width, moreOrLessEquals(railRect.width));
    expect(bottomRailRect.left, moreOrLessEquals(frameGridAreaRect.left));
    expect(bottomRailRect.width, moreOrLessEquals(frameGridAreaRect.width));
    expect(
      horizontalScrollbarRect.left,
      greaterThanOrEqualTo(railScrollbarRect.right),
    );
    expect(horizontalScrollbarRect.left, moreOrLessEquals(bottomRailRect.left));
    expect(
      horizontalScrollbarRect.width,
      moreOrLessEquals(bottomRailRect.width),
    );
    expect(
      horizontalScrollbarRect.left,
      moreOrLessEquals(verticalBottomSpacerRect.right),
      reason: 'the room under the bar stands before the frame bar',
    );
    expect(horizontalScrollbarRect.right, moreOrLessEquals(grid.right));
    expect(
      tester.getRect(horizontalScrollbarTrack).width,
      moreOrLessEquals(bottomRailRect.width),
    );

    expect(timelineHeaderInWindow(tester, 0), isTrue);
    expect(
      find.named('timeline-layer-visibility-layer-1'),
      findsOneWidget,
    );
    expect(
      find.named('timeline-layer-opacity-layer-1'),
      findsOneWidget,
    );
  });

  testWidgets('the splitter cuts the legend and the rows at the same edge', (
    tester,
  ) async {
    // The user's rule: "the legend and the rows are one body". A narrowed
    // window must therefore end at ONE x — R6a shipped the failure this
    // pins against, clipping the legend while scaling the header down.
    final rail = LayerRailExtent();
    addTearDown(rail.dispose);
    await tester.pumpWidget(_grid(railExtent: rail));

    final railBody = find.byKey(
      const ValueKey<String>('timeline-layer-controls-rail'),
    );
    final legend = find.byKey(const ValueKey<String>('legend-layer'));
    final frameGridArea = find.byKey(
      const ValueKey<String>('timeline-frame-grid-area'),
    );
    final gridLeft = tester
        .getRect(find.byKey(const ValueKey<String>('timeline-scrollbar-area')))
        .left;
    final wideFrameArea = tester.getRect(frameGridArea).width;

    rail.resizeBy(-243, naturalExtent: classicRailWidth);
    await tester.pump();

    // The window is 200 wide; the rail INSIDE it never moved or shrank. It
    // opens the grid: the layer axis's bar stands at the far right (F-409).
    expect(tester.getSize(railBody).width, moreOrLessEquals(classicRailWidth));
    final windowRight = gridLeft + 200;
    expect(
      tester.getRect(find.byType(LayerRailWindow).first).right,
      moreOrLessEquals(windowRight),
    );
    // Both windows — the legend's and the rows' — end at that same x.
    for (final window in tester.widgetList<LayerRailWindow>(
      find.byType(LayerRailWindow),
    )) {
      expect(
        tester.getRect(find.byWidget(window)).right,
        moreOrLessEquals(windowRight),
        reason: 'every rail window is cut at the same edge',
      );
    }
    // The legend is still laid out whole (cut, not repacked).
    expect(tester.getRect(legend).left, greaterThanOrEqualTo(gridLeft));
    // And the frame cells took the width the rail gave up.
    expect(
      tester.getRect(frameGridArea).width,
      moreOrLessEquals(wideFrameArea + 243),
    );
    expect(
      tester
          .getRect(find.byKey(const ValueKey<String>('timeline-rail-splitter')))
          .left,
      moreOrLessEquals(windowRight),
    );
    // And the rail's own bar is as long as the window it drives — kept as
    // it was built, it reached on under the frames (I-57, 10-14).
    expect(
      tester
          .getSize(
            find.byKey(const ValueKey<String>('timeline-rail-scrollbar')),
          )
          .width,
      moreOrLessEquals(200),
    );
  });

  testWidgets('keeps header and add-layer cell sticky during vertical scroll', (
    tester,
  ) async {
    final manyLayers = List<Layer>.generate(
      30,
      (index) => _layer(id: 'layer-${index + 1}', name: 'Layer ${index + 1}'),
    );

    await tester.pumpWidget(_grid(layers: manyLayers, playbackFrameCount: 48));

    final addLayer = find.byKey(const ValueKey<String>('legend-layer'));
    final firstLayerRow = find.named('timeline-layer-row-layer-4');
    final firstFrameRow = find.named('timeline-frame-row-area-layer-4');

    final initialAddLayerTop = tester.getTopLeft(addLayer).dy;
    final initialFrameHeaderTop = timelineHeaderGlobalRect(tester, 0).top;
    final initialLayerRowTop = tester.getTopLeft(firstLayerRow).dy;
    final initialFrameRowTop = tester.getTopLeft(firstFrameRow).dy;

    // Layer-4's row stays on screen through the scroll below: the grid
    // builds no row past its viewport (2026-10-28), so layer-1's is gone.
    await _dragFrameGridVertically(tester, -100);

    expect(
      tester.getTopLeft(addLayer).dy,
      moreOrLessEquals(initialAddLayerTop),
    );
    expect(
      timelineHeaderGlobalRect(tester, 0).top,
      moreOrLessEquals(initialFrameHeaderTop),
    );
    expect(tester.getTopLeft(firstLayerRow).dy, lessThan(initialLayerRowTop));
    expect(tester.getTopLeft(firstFrameRow).dy, lessThan(initialFrameRowTop));
    expect(
      (tester.getTopLeft(firstLayerRow).dy -
              tester.getTopLeft(firstFrameRow).dy)
          .abs(),
      lessThan(0.1),
    );
  });

  testWidgets('🚨F-202: under the app\'s scroll behaviour a pull down the '
      'frames still scrolls the rows — the rows and the frames are ONE '
      'surface, and the frames hold no press against the rows', (
    tester,
  ) async {
    final manyLayers = List<Layer>.generate(
      30,
      (index) => _layer(id: 'layer-${index + 1}', name: 'Layer ${index + 1}'),
    );
    await tester.pumpWidget(
      _grid(
        layers: manyLayers,
        playbackFrameCount: 48,
        scrollBehavior: const AppScrollBehavior(),
      ),
    );
    final frames = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('timeline-frame-scroll-viewport'),
            ),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    expect(
      frames.maxScrollExtent,
      greaterThan(0),
      reason: '⛔fixture premise: the frames scroll too, so they are a '
          'scroller running across the rows',
    );
    final firstFrameRow = find.named('timeline-frame-row-area-layer-4');
    final before = tester.getTopLeft(firstFrameRow).dy;

    await _dragFrameGridVertically(tester, -100);

    expect(tester.getTopLeft(firstFrameRow).dy, lessThan(before));
  });

  testWidgets(
    'a SUB-CELL frame scroll rebuilds no cells; a cell crossing re-windows '
    '(UI-R9 #12a: pixels are free, buckets re-window)',
    (tester) async {
      await tester.pumpWidget(_grid(playbackFrameCount: 48));

      ScrollPosition framePosition() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(
                const ValueKey<String>('timeline-frame-scroll-viewport'),
              ),
              matching: find.byType(Scrollable),
            ),
          )
          .position;

      // Painted rows (UI-R9 #12b → UI-R15): row identity = the row's
      // CustomPaint widget instance (cells are paint, not widgets).
      Widget rowPaint() => tester.widget(
        find.named('timeline-row-cells-layer-1'),
      );

      framePosition().jumpTo(2);
      await tester.pump();

      final beforeSubCell = rowPaint();
      framePosition().jumpTo(10); // Sub-cell: 48px cells, same bucket.
      await tester.pump();
      expect(
        identical(rowPaint(), beforeSubCell),
        isTrue,
        reason: 'sub-cell pixels rebuild nothing',
      );

      // Crosses cell boundaries, and a span's, where the window moves.
      final span = timelineFrameWindowSpanFor(48);
      framePosition().jumpTo(span * 48.0);
      await tester.pump();
      // PRO-TIMELINE contract (UI-R15): a cell crossing rebuilds NOTHING
      // either — the painter windows itself off the live offset, so the
      // widget instance survives every scroll and only the PAINT window
      // follows the offset.
      expect(
        identical(rowPaint(), beforeSubCell),
        isTrue,
        reason: 'crossings are repaint-only now — no rebuild at all',
      );
      expect(
        timelineCellInWindow(tester, 'layer-1', span),
        isTrue,
        reason: 'the paint window followed the offset',
      );
      expect(
        timelineCellInWindow(tester, 'layer-1', 0),
        isFalse,
        reason:
            'scrolled-out cells left the paint window (48px cells, '
            'a span on, overscan 2)',
      );
    },
  );

  testWidgets(
    'the endless frame extent walls in-range scrolls, grows on the ruler '
    'pan OVERSHOOT, and SHRINKS back home (UI-R12 #16 contract)',
    (tester) async {
      await tester.pumpWidget(_grid(playbackFrameCount: 12));

      double railContentWidth() => tester
          .widget<TimelineHorizontalScrollbarRail>(
            find.byKey(const ValueKey<String>('timeline-horizontal-scrollbar')),
          )
          .contentWidth;

      ScrollPosition framePosition() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(
                const ValueKey<String>('timeline-frame-scroll-viewport'),
              ),
              matching: find.byType(Scrollable),
            ),
          )
          .position;

      final baseWidth = railContentWidth();
      int rulerFrames() => tester
          .widget<TimelineFrameRuler>(find.byType(TimelineFrameRuler))
          .frameEndIndexExclusive;
      final baseFrames = rulerFrames();
      // IN-RANGE scrolling (what the scrollbar and wheel can reach) never
      // grows the axis: the built cells are the wall.
      for (var hop = 0; hop < 4; hop += 1) {
        framePosition().jumpTo(framePosition().maxScrollExtent);
        await tester.pump();
      }
      expect(
        railContentWidth(),
        baseWidth,
        reason: 'scroll cannot extend the axis (UI-R12 #16)',
      );

      // The ruler edge-pan OVERSHOOTS the built extent (the one growth
      // path) — the growth listener materializes what the view needs.
      for (var hop = 0; hop < 3; hop += 1) {
        framePosition().jumpTo(framePosition().maxScrollExtent + 200);
        await tester.pump();
      }
      final grownWidth = railContentWidth();
      expect(grownWidth, greaterThan(baseWidth));
      final grownFrames = rulerFrames();
      expect(
        grownFrames,
        greaterThan(baseFrames),
        reason: 'the ruler is built for the room grown',
      );

      // Scrolling home releases the materialized tail (discrete jump =
      // immediate shrink; the hysteresis only holds sub-viewport
      // releases): past-content cells vanish once out of view.
      framePosition().jumpTo(0);
      await tester.pump();
      expect(railContentWidth(), lessThan(grownWidth));
      expect(
        rulerFrames(),
        lessThan(grownFrames),
        reason: 'and the ruler is built for the room let go',
      );
    },
  );

  testWidgets(
    'shrinking the row content under a deep scroll re-anchors to the top '
    '(UI-R9 #9: lane collapse used to leave a stale offset inflating the '
    'leading spacer — sections rendered pushed down)',
    (tester) async {
      final manyLayers = List<Layer>.generate(
        30,
        (index) => _layer(id: 'layer-${index + 1}', name: 'Layer ${index + 1}'),
      );
      await tester.pumpWidget(
        _grid(layers: manyLayers, playbackFrameCount: 48),
      );

      final firstLayerRow = find.named('timeline-layer-row-layer-1');
      final initialTop = tester.getTopLeft(firstLayerRow).dy;

      // Scroll deep into the tall content...
      await _dragFrameGridVertically(tester, -900);
      expect(firstLayerRow, findsNothing, reason: 'scrolled out of window');

      // ...then the content SHRINKS (the lane-collapse shape: fewer rows
      // under an unchanged pixel offset).
      await tester.pumpWidget(
        _grid(layers: manyLayers.take(3).toList(), playbackFrameCount: 48),
      );
      await tester.pumpAndSettle();

      expect(firstLayerRow, findsOneWidget);
      expect(
        tester.getTopLeft(firstLayerRow).dy,
        moreOrLessEquals(initialTop),
        reason: 'the window re-anchors to the top, no inflated spacer',
      );
    },
  );

  // D32 (2026-08-18): the grid sits UNDER the rows — an opaque beat line
  // used to glow over the blue paper blocks. I-44: and it is ONE sheet —
  // the rows' grounds, every frame line and every seam — so the blocks are
  // what lies over it, and no block carries a line of its own.
  testWidgets('D32: the grid sheet paints BEFORE the rows', (tester) async {
    await tester.pumpWidget(_grid(playbackFrameCount: 24));

    final order = tester.allElements.toList();
    final sheetIndex = order.indexWhere(
      (element) =>
          element.widget is CustomPaint &&
          (element.widget as CustomPaint).painter is TimelineGridSheetPainter,
    );
    final rowsIndex = order.indexWhere(
      (element) => nameOf(element) == 'timeline-row-cells-layer-1',
    );
    expect(sheetIndex, greaterThanOrEqualTo(0));
    expect(rowsIndex, greaterThanOrEqualTo(0));
    expect(
      sheetIndex,
      lessThan(rowsIndex),
      reason:
          'Stack paints children in order: the sheet first means the '
          'blocks sit over the lines, not the lines over the blocks',
    );
  });

  // A5 (2026-08-17): 「레이어 드래그 중 스크롤 발생 시 드래그 풀림」. The
  // recognizer lives in the row's State; when the layer-axis window slid
  // past the dragged row, the row unmounted and the grip silently released
  // — no onEnd, no onCancel, a leaked session verb. Two halves: the held
  // row is PINNED into the built slice (same key, State survives), and a
  // true unmount (layer deleted, panel torn down) lands the operation via
  // the R12-③ dispose backstop the sibling drag gestures already carry.
  group('A5: a row drag survives the rail scrolling past its row', () {
    ScrollPosition verticalPosition(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(
                  const ValueKey<String>('timeline-vertical-scroll-viewport'),
                ),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    List<Layer> manyLayers() => List<Layer>.generate(
      30,
      (index) => _layer(id: 'layer-${index + 1}', name: 'Layer ${index + 1}'),
    );

    TimelineRowDragHooks hooks({
      required List<String> events,
      required List<int> slots,
      required bool inSelection,
    }) => TimelineRowDragHooks(
      drag: ValueNotifier<LayerRowDragState?>(null),
      onBegin: (_) => events.add('begin'),
      onUpdate: (_, slot, {pointer}) => slots.add(slot),
      onRowTarget: (_, slot, _) => slots.add(slot),
      onEffectUpdate: (_, _, _) {},
      onEnd: () => events.add('end'),
      onCancel: () => events.add('cancel'),
      isInRowSelection: (_) => inSelection,
      onSelectBegin: (_) => events.add('selectBegin'),
      onSelectEnd: () => events.add('selectEnd'),
    );

    testWidgets('the held row stays built and the MOVE keeps tracking', (
      tester,
    ) async {
      final events = <String>[];
      final slots = <int>[];
      await tester.pumpWidget(
        _grid(
          layers: manyLayers(),
          playbackFrameCount: 48,
          rowDragHooks: hooks(events: events, slots: slots, inSelection: true),
        ),
      );

      final row = find.named('timeline-layer-row-layer-1');
      final gesture = await tester.startGesture(
        tester.getCenter(row),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, 26));
      await tester.pump();
      expect(events, contains('begin'));

      // The rail scrolls far past the dragged row (well beyond the ±2-row
      // overscan) — the shape of the auto-pan and of a concurrent scroll.
      final position = verticalPosition(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();

      expect(
        find.named('timeline-rail-row-layer-1-row'),
        findsOneWidget,
        reason: 'A5: the held row is pinned into the built slice',
      );

      final slotsBefore = slots.length;
      await gesture.moveBy(const Offset(0, 52));
      await tester.pump();
      expect(
        slots.length,
        greaterThan(slotsBefore),
        reason: 'the recognizer is still alive and tracking',
      );

      await gesture.up();
      await tester.pump();
      expect(
        events.where((event) => event == 'end'),
        hasLength(1),
        reason: 'one gesture, one commit — the backstop must not double it',
      );
      expect(events, isNot(contains('cancel')));
    });

    // D42: what the jumps here stand in for — the reach itself pans the
    // rows, across the frame axis: down the timeline's rail, along the
    // sheet's headers. And the caret walks on with them.
    testWidgets('a MOVE held at the rows\' far edge pans them and the caret '
        'keeps walking — on the timeline and on the X-sheet', (
      tester,
    ) async {
      for (final axis in Axis.values) {
        final horizontal = axis == Axis.horizontal;
        final events = <String>[];
        final slots = <int>[];
        final rowDragHooks = hooks(
          events: events,
          slots: slots,
          inSelection: true,
        );
        if (horizontal) {
          await tester.pumpWidget(
            _grid(
              layers: manyLayers(),
              playbackFrameCount: 48,
              rowDragHooks: rowDragHooks,
            ),
          );
        } else {
          final cursor = ValueNotifier<int>(0);
          addTearDown(cursor.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 600,
                  height: 260,
                  child: XSheetTimelineGrid(
                    hooks: TimelineGridHooks(
                      activeLayer: ValueNotifier(const LayerId('layer-1')),
                      frameCursor: cursor,
                      playbackFrameCount: 48,
                      exposureStateForLayer: (_, _) =>
                          TimelineCellExposureState.uncovered,
                      onSelectLayer: (_) {},
                      onSelectFrame: (_) {},
                      onToggleLayerVisibility: (_) {},
                      onLayerOpacityChanged: (_, _) {},
                      onToggleLayerTimesheet: (_) {},
                      onLayerMarkSelected: (_, _) {},
                      rowDragHooks: rowDragHooks,
                    ),
                    layers: manyLayers(),
                  ),
                ),
              ),
            ),
          );
        }

        // Held by its name, which is the row's on both grids — the sheet's
        // header is a stack of controls, and a press on one is the
        // control's.
        final name = find.named(
          '${horizontal ? 'timeline' : 'xsheet'}-layer-name-layer-1',
        );
        final rows = Scrollable.of(tester.element(name), axis: flipAxis(axis));
        final box = rows.context.findRenderObject()! as RenderBox;
        final view = box.localToGlobal(Offset.zero) & box.size;
        final start = tester.getCenter(name);
        final gesture = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(offsetAlong(axis, along: 0, across: 26));
        await tester.pump();
        expect(events, contains('begin'), reason: '$axis');
        expect(rows.position.pixels, 0, reason: '$axis: nothing panned yet');

        await gesture.moveTo(
          offsetAlong(
            axis,
            along: partAlong(axis, start),
            across: endAcross(axis, view) - 6,
          ),
        );
        await tester.pump();
        final atEdge = rows.position.pixels;
        final slotAtEdge = slots.last;
        expect(atEdge, greaterThan(0), reason: '$axis: the reach pans');

        for (var step = 0; step < 8; step += 1) {
          final nudge = step.isEven ? 1.0 : -1.0;
          await gesture.moveBy(offsetAlong(axis, along: 0, across: nudge));
          await tester.pump();
        }
        expect(rows.position.pixels, greaterThan(atEdge), reason: '$axis');
        expect(
          slots.last,
          isNot(slotAtEdge),
          reason: '$axis: the caret walks on over the rows the pan brought',
        );

        await gesture.up();
        await tester.pump();
      }
    });

    // 🚨FROM EVERY ROW A SELECT DRAG CAN START ON — the held row is the
    // press's, move or select ([HeldRowPin]). 🔬The rows that cannot MOVE
    // (a camera's, a transition's: F-16) and the lane rows that head no fx
    // chain were built with no grip to take, so a window sliding past one
    // let its select drag go (a-select-drag-from-an-unmovable-row-keeps-
    // its-grip, 10-24).
    final lane = transformGroupHeaderLane;
    final starts =
        <String, ({List<Layer> layers, bool lanes, String press, String held})>{
      'a layer row': (
        layers: manyLayers(),
        lanes: false,
        press: 'timeline-layer-row-layer-1',
        held: 'timeline-rail-row-layer-1-row',
      ),
      for (final kind in const [LayerKind.camera, LayerKind.transition])
        'a ${kind.name} row': (
          layers: [
            _layer(id: 'layer-1', name: 'Layer 1', kind: kind),
            ...manyLayers().skip(1),
          ],
          lanes: false,
          press: 'timeline-layer-row-layer-1',
          held: 'timeline-rail-row-layer-1-row',
        ),
      'a lane row that heads no chain': (
        layers: manyLayers(),
        lanes: true,
        press: 'timeline-rail-row-layer-1-${lane.laneId}',
        held: 'timeline-rail-row-layer-1-${lane.laneId}',
      ),
    };
    for (final MapEntry(key: start, value: fixture) in starts.entries) {
      testWidgets('the anchor row of a SELECT drag survives the same way — '
          'from $start', (tester) async {
        final events = <String>[];
        final spans = <int>[];
        await tester.pumpWidget(
          _grid(
            layers: fixture.layers,
            playbackFrameCount: 48,
            rowDragHooks: hooks(
              events: events,
              slots: <int>[],
              inSelection: false,
            ),
            onRowSelectionSpan: (_, rowDelta) => spans.add(rowDelta),
            expandedLaneLayerIds: fixture.lanes
                ? {const LayerId('layer-1')}
                : <LayerId>{},
            lanesForLayer: fixture.lanes
                ? (layer) => layer.id == const LayerId('layer-1')
                      ? [lane]
                      : const []
                : null,
          ),
        );

        final held = find.named(fixture.held);
        expect(held, findsOneWidget, reason: 'fixture: $start is drawn');
        final gesture = await tester.startGesture(
          tester.getCenter(find.named(fixture.press)),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(const Offset(0, 26));
        await tester.pump();
        expect(events, contains('selectBegin'));

        final position = verticalPosition(tester);
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
        expect(
          held,
          findsOneWidget,
          reason: 'A5: the held row is pinned into the built slice',
        );

        final spansBefore = spans.length;
        await gesture.moveBy(const Offset(0, 52));
        await tester.pump();
        expect(
          spans.length,
          greaterThan(spansBefore),
          reason: 'the select drag keeps growing its span across the scroll',
        );

        await gesture.up();
        await tester.pump();
        expect(events.where((event) => event == 'selectEnd'), hasLength(1));
      });
    }

    testWidgets('a TRUE unmount mid-move lands the drop instead of leaking '
        'the session verb (R12-③ backstop)', (tester) async {
      final events = <String>[];
      await tester.pumpWidget(
        _grid(
          layers: manyLayers(),
          playbackFrameCount: 48,
          rowDragHooks: hooks(
            events: events,
            slots: <int>[],
            inSelection: true,
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(
          find.named('timeline-layer-row-layer-1'),
        ),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, 26));
      await tester.pump();
      expect(events, contains('begin'));

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();

      expect(
        events.where((event) => event == 'end'),
        hasLength(1),
        reason: 'the unmounted drag commits after the frame, exactly once',
      );
      expect(events, isNot(contains('cancel')));
      await gesture.up();
    });

    testWidgets('a TRUE unmount mid-select settles the selection', (
      tester,
    ) async {
      final events = <String>[];
      await tester.pumpWidget(
        _grid(
          layers: manyLayers(),
          playbackFrameCount: 48,
          rowDragHooks: hooks(
            events: events,
            slots: <int>[],
            inSelection: false,
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(
          find.named('timeline-layer-row-layer-1'),
        ),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, 26));
      await tester.pump();
      expect(events, contains('selectBegin'));

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();

      expect(events.where((event) => event == 'selectEnd'), hasLength(1));
      await gesture.up();
    });
  });

  testWidgets(
    'keeps layer controls and frame rows vertically aligned for many layers',
    (tester) async {
      final manyLayers = List<Layer>.generate(
        30,
        (index) => _layer(id: 'layer-${index + 1}', name: 'Layer ${index + 1}'),
      );

      await tester.pumpWidget(
        _grid(layers: manyLayers, playbackFrameCount: 48),
      );

      final layerRow = find.named('timeline-layer-row-layer-24');
      final frameRow = find.named('timeline-frame-row-area-layer-24');

      // The layer axis is virtualized: scroll until layer-24's rows enter
      // the window (rail and grid share the same slice). Driven through
      // the position rather than a gesture — the assertion is about the
      // SLICE the rail and grid agree on, and a fling would sail past it.
      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(
                    const ValueKey<String>('timeline-vertical-scroll-viewport'),
                  ),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .jumpTo(23 * 52.0);
      await tester.pumpAndSettle();

      expect(layerRow, findsOneWidget);
      expect(frameRow, findsOneWidget);
      expect(
        (tester.getTopLeft(layerRow).dy - tester.getTopLeft(frameRow).dy).abs(),
        lessThan(0.1),
      );

      final frameGridArea = find.byKey(
        const ValueKey<String>('timeline-frame-grid-area'),
      );
      final dragStart = tester.getTopLeft(frameGridArea) + const Offset(20, 20);

      await tester.dragFrom(dragStart, const Offset(0, -520));
      await tester.pumpAndSettle();

      expect(layerRow, findsOneWidget);
      expect(frameRow, findsOneWidget);
      expect(
        (tester.getTopLeft(layerRow).dy - tester.getTopLeft(frameRow).dy).abs(),
        lessThan(0.1),
      );
    },
  );

  testWidgets('horizontal scrolling keeps layer controls rail mounted', (
    tester,
  ) async {
    await tester.pumpWidget(_grid(playbackFrameCount: 48));

    await tester.drag(
      find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('timeline-layer-controls-rail')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('legend-layer')), findsOneWidget);
    expect(
      find.named('timeline-layer-row-layer-1'),
      findsOneWidget,
    );
  });

  testWidgets('virtualizes large frame counts with spacer geometry', (
    tester,
  ) async {
    await tester.pumpWidget(_grid(playbackFrameCount: 100000));

    // Painted rows AND the painted ruler (UI-R9 #12b → UI-R13 #1): both
    // are ONE CustomPaint whose window carries the virtualization facts
    // the old spacer/cell keys pinned.
    expect(
      find.named('timeline-row-cells-layer-1'),
      findsOneWidget,
    );
    expect(timelineHeaderInWindow(tester, 0), isTrue);
    expect(timelineCellInWindow(tester, 'layer-1', 0), isTrue);
    expect(timelineHeaderInWindow(tester, 99999), isFalse);
    expect(timelineCellInWindow(tester, 'layer-1', 99999), isFalse);

    // UI-R15: the PAINT windows (offset-derived) stay tiny however large
    // the document — the widget bounds are the full extent by design.
    final headerWindow = timelineRulerPainter(tester).scale.visibleWindow();
    final cellWindow = timelineRowCellsPainterFor(
      tester,
      'layer-1',
    ).visibleFrameWindow();

    expect(
      headerWindow.endIndexExclusive - headerWindow.startIndex,
      lessThan(100),
    );
    expect(cellWindow.endIndexExclusive - cellWindow.startIndex, lessThan(100));
  });

  testWidgets('horizontal scroll changes virtualized frame range', (
    tester,
  ) async {
    await tester.pumpWidget(_grid(playbackFrameCount: 100000));

    expect(timelineHeaderInWindow(tester, 100), isFalse);
    expect(timelineCellInWindow(tester, 'layer-1', 100), isFalse);

    await tester.drag(
      find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
      const Offset(-4800, 0),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('timeline-layer-controls-rail')),
      findsOneWidget,
    );
    expect(timelineHeaderInWindow(tester, 100), isTrue);
    expect(timelineCellInWindow(tester, 'layer-1', 100), isTrue);
    expect(timelineHeaderInWindow(tester, 0), isFalse);
  });

  testWidgets('minimum visible frame cells still extends small frame counts', (
    tester,
  ) async {
    await tester.pumpWidget(
      _grid(
        playbackFrameCount: 3,
        layers: [_layer(id: 'layer-1', name: 'Layer 1')],
      ),
    );

    expect(timelineHeaderInWindow(tester, 3), isTrue);
    expect(timelineCellInWindow(tester, 'layer-1', 3), isTrue);
  });

  testWidgets(
    'work-area frame header tap selects visible outside-playback frame',
    (tester) async {
      final selectedFrameIndices = <int>[];

      await tester.pumpWidget(
        _grid(
          playbackFrameCount: 3,
          layers: [_layer(id: 'layer-1', name: 'Layer 1')],
          onSelectFrame: selectedFrameIndices.add,
        ),
      );

      await tester.tapAt(timelineHeaderGlobalRect(tester, 3).center);

      expect(selectedFrameIndices, isNotEmpty);
      expect(selectedFrameIndices.last, 3);
    },
  );

  testWidgets('renders layer kind icons before layer names', (tester) async {
    await tester.pumpWidget(
      _grid(
        layers: [
          _layer(id: 'layer-1', name: 'Layer 1'),
          _layer(id: 'layer-2', name: 'Layer 2', kind: LayerKind.storyboard),
        ],
      ),
    );

    // The kind icon is its OWN type button now (UI-R24 #7) — a control
    // separate from the name area.
    IconData? kindIcon(String id) => tester
        .appIconButton(
          find.named('timeline-layer-type-button-$id'),
        )
        .icon;
    expect(kindIcon('layer-1'), Icons.filter_outlined);
    expect(kindIcon('layer-2'), Icons.auto_stories_outlined);
    expect(find.bySemanticsLabel('Animation layer'), findsOneWidget);
    expect(find.bySemanticsLabel('Storyboard layer'), findsOneWidget);
    expect(
      find.descendant(
        of: find.named('timeline-layer-name-layer-1'),
        matching: find.named('timeline-layer-type-button-layer-1'),
      ),
      findsNothing,
      reason: 'the name area no longer carries the icon',
    );
    expect(find.text('Layer 1'), findsOneWidget);
    expect(find.text('Layer 2'), findsOneWidget);
  });

  testWidgets('the legend LAYER heading is plain now (R4 #3): tapping it '
      'opens nothing', (tester) async {
    await tester.pumpWidget(_grid());
    await tester.tap(
      find.byKey(const ValueKey<String>('legend-layer')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('legend-layer-add')),
      findsNothing,
    );
  });

  testWidgets('visibility button calls callback', (tester) async {
    LayerId? toggledLayerId;

    await tester.pumpWidget(
      _grid(onToggleLayerVisibility: (layerId) => toggledLayerId = layerId),
    );
    await tester.tap(
      find.named('timeline-layer-visibility-layer-2'),
    );

    expect(toggledLayerId, const LayerId('layer-2'));
  });

  testWidgets('opacity control calls callback', (tester) async {
    LayerId? changedLayerId;
    double? changedOpacity;

    await tester.pumpWidget(
      _grid(
        onLayerOpacityChanged: (layerId, opacity) {
          changedLayerId = layerId;
          changedOpacity = opacity;
        },
      ),
    );
    await tester.drag(
      find.named('timeline-layer-opacity-layer-1'),
      const Offset(-30, 0),
    );

    expect(changedLayerId, const LayerId('layer-1'));
    expect(changedOpacity, isNotNull);
  });

  testWidgets('renders frame headers and cells', (tester) async {
    await tester.pumpWidget(_grid());

    expect(timelineHeaderInWindow(tester, 0), isTrue);
    expect(timelineCellInWindow(tester, 'layer-1', 0), isTrue);
    expect(timelineCellInWindow(tester, 'layer-2', 0), isTrue);
  });

  testWidgets('tapping frame ruler header selects zero-based frame index', (
    tester,
  ) async {
    int? selectedFrameIndex;

    await tester.pumpWidget(
      _grid(onSelectFrame: (frameIndex) => selectedFrameIndex = frameIndex),
    );

    await tester.tapAt(timelineHeaderGlobalRect(tester, 3).center);

    expect(selectedFrameIndex, 3);
  });

  testWidgets('the resting extent is the cut and ONE comma: no runway '
      'headers exist past it, however far scrolling reaches (UI-R12 #16, '
      'F-174)', (tester) async {
    // Same frame-viewport width as when the rail was 220px wide, so the
    // scroll offsets below keep exercising the same frame windows.
    await tester.binding.setSurfaceSize(const Size(953, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_grid(playbackFrameCount: 24, width: 953));

    expect(timelineHeaderInWindow(tester, 0), isTrue);

    await tester.drag(
      find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
      const Offset(-520, 0),
    );
    await tester.pumpAndSettle();
    expect(
      timelineHeaderInWindow(tester, 23),
      isTrue,
      reason: 'the cut\'s last cell',
    );
    expect(
      timelineHeaderInWindow(tester, 24),
      isTrue,
      reason:
          'F-174 「엔드라인+1콤마」: the one comma past the end line is '
          'part of the resting extent, so the scrollbar shows the line',
    );
    // Where the axis ends, not where the strip's paint stops: a strip laid
    // in its rows' window box draws its window whole, past the end too, as
    // a row does (Q8; card conte-sideways-scroll-build-spikes, 11-16).
    int axisEnd() =>
        timelineRulerPainter(tester).scale.frameEndIndexExclusive;
    expect(
      axisEnd(),
      25,
      reason:
          'past the allowance, cells exist only while visible/materialized '
          '(UI-R12 #16) — scrolling never creates them',
    );

    await tester.drag(
      find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
      const Offset(-1200, 0),
    );
    await tester.pumpAndSettle();
    expect(
      axisEnd(),
      25,
      reason: 'the scroll walls at the built extent',
    );
  });

  // 🔬an-eye-toggle-holds-the-ui-thread (11-18, step 3c): the ruler keeps
  // itself while what it draws stands. Where no のりしろ is asked the cut's
  // length is the one fact a trim moves — the cursor here is one, as the
  // app's is.
  testWidgets('a new cut length reaches the ruler\'s end line with no '
      'のりしろ asked', (tester) async {
    final cursor = ValueNotifier<int>(0);
    addTearDown(cursor.dispose);
    TimelineFrameRuler ruler() =>
        tester.widget(find.byType(TimelineFrameRuler));
    await tester.pumpWidget(_grid(playbackFrameCount: 12, frameCursor: cursor));
    final frames = ruler().frameEndIndexExclusive;

    await tester.pumpWidget(_grid(playbackFrameCount: 16, frameCursor: cursor));

    expect(
      ruler().frameEndIndexExclusive,
      frames,
      reason: '⛔premise: the room the ruler is built for stands',
    );
    expect(ruler().playbackFrameCount, 16);
  });

  // 🔬an-eye-toggle-holds-the-ui-thread (11-18, step 3c): ...and each
  // thing the ruler draws, moved alone on a living grid, builds it again.
  // ⚠️A fact the ruler drops is a row here that goes red. Its height is its
  // rows' (`layerRowHeight`), which moves the metrics with it.
  group('the ruler hears each thing it draws, alone:', () {
    final trim = TimelineCutEndDragCallbacks(
      cutId: const CutId('cut-1'),
      onBegin: () => true,
      onUpdate: (_) {},
      onEnd: () {},
      onCancel: () {},
    );
    final moves =
        <
          String,
          Widget Function(
            ValueNotifier<int> cursor,
            ValueNotifier<TimelineDragPreview?> channel,
          )
        >{
          'its cell (a zoom)': (cursor, _) => _grid(
            playbackFrameCount: 400,
            frameCursor: cursor,
            metrics: _testMetrics.copyWith(frameCellWidth: 40),
          ),
          'the rate it counts': (cursor, _) => _grid(
            playbackFrameCount: 400,
            frameCursor: cursor,
            projectFrameRate: const ProjectFrameRate.integer(30),
          ),
          'its ready signal': (cursor, channel) => _grid(
            playbackFrameCount: 400,
            frameCursor: cursor,
            frameReadySignal: channel,
          ),
          'how it counts': (cursor, _) => _grid(
            playbackFrameCount: 400,
            frameCursor: cursor,
            rulerView: FrameRulerView.secondsPlusFrames,
          ),
          'its pages': (cursor, _) => _grid(
            playbackFrameCount: 400,
            frameCursor: cursor,
            sheetPages: const TimelineRulerPages.every(144),
          ),
          'a drag\'s channel': (cursor, channel) => _grid(
            playbackFrameCount: 400,
            frameCursor: cursor,
            dragPreview: channel,
          ),
          'a trim\'s hooks': (cursor, _) => _grid(
            playbackFrameCount: 400,
            frameCursor: cursor,
            cutEndDrag: trim,
          ),
        };
    for (final MapEntry(key: name, value: moved) in moves.entries) {
      testWidgets(name, (tester) async {
        final cursor = ValueNotifier<int>(0);
        addTearDown(cursor.dispose);
        final channel = ValueNotifier<TimelineDragPreview?>(null);
        addTearDown(channel.dispose);
        TimelineFrameRuler ruler() =>
            tester.widget(find.byType(TimelineFrameRuler));
        Widget still() => _grid(playbackFrameCount: 400, frameCursor: cursor);
        await tester.pumpWidget(still());
        final kept = ruler();
        await tester.pumpWidget(still());
        expect(
          identical(ruler(), kept),
          isTrue,
          reason: '⛔premise: the same facts keep it',
        );

        await tester.pumpWidget(moved(cursor, channel));

        expect(
          ruler().frameEndIndexExclusive,
          kept.frameEndIndexExclusive,
          reason: '⛔premise: the room it is built for stands',
        );
        expect(identical(ruler(), kept), isFalse);
      });
    }
  });

  testWidgets('renders cut end boundary after playback frames', (tester) async {
    await tester.pumpWidget(_grid(playbackFrameCount: 24));

    final boundary = find.byKey(
      const ValueKey<String>('timeline-cut-end-boundary'),
    );
    final rulerBoundary = find.byKey(
      const ValueKey<String>('timeline-cut-end-boundary-ruler'),
    );
    expect(boundary, findsOneWidget);
    expect(rulerBoundary, findsOneWidget);

    final contentLeft = tester
        .getTopLeft(
          find.byKey(const ValueKey<String>('timeline-frame-scroll-content')),
        )
        .dx;
    final boundaryLeft = tester.getTopLeft(boundary).dx;
    expect(boundaryLeft - contentLeft, 24 * 48);
    expect(tester.getTopLeft(rulerBoundary).dx, boundaryLeft);
  });

  testWidgets('keeps ruler/body aligned after viewport widens', (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_grid(width: 500, playbackFrameCount: 12));
    await tester.drag(
      find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
      const Offset(-2400, 0),
    );
    await tester.pumpAndSettle();

    await tester.binding.setSurfaceSize(const Size(4600, 320));
    await tester.pumpWidget(_grid(width: 4600, playbackFrameCount: 12));
    await tester.pump();
    await tester.pump();

    // The endless frame axis grew a runway past the scrolled offset, so
    // widening no longer clamps the offset back — return to the origin
    // and check ruler/body alignment through the relayout.
    await tester.drag(
      find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
      const Offset(2400, 0),
    );
    await tester.pumpAndSettle();

    final frameGridArea = find.byKey(
      const ValueKey<String>('timeline-frame-grid-area'),
    );

    expect(timelineHeaderInWindow(tester, 10), isTrue);
    expect(timelineCellInWindow(tester, 'layer-1', 10), isTrue);
    final cellRect = timelineCellGlobalRect(tester, 'layer-1', 10);
    expect(
      cellRect.left,
      moreOrLessEquals(timelineHeaderGlobalRect(tester, 10).left, epsilon: 1),
    );
    expect(cellRect.left, lessThan(tester.getTopRight(frameGridArea).dx));
  });

  testWidgets(
    'keeps ruler and body cut boundaries aligned after horizontal scroll',
    (tester) async {
      await tester.pumpWidget(_grid(playbackFrameCount: 24));

      await tester.drag(
        find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
        const Offset(-900, 0),
      );
      await tester.pumpAndSettle();

      final bodyBoundary = find.byKey(
        const ValueKey<String>('timeline-cut-end-boundary'),
      );
      final rulerBoundary = find.byKey(
        const ValueKey<String>('timeline-cut-end-boundary-ruler'),
      );
      expect(bodyBoundary, findsOneWidget);
      expect(rulerBoundary, findsOneWidget);
      expect(
        tester.getTopLeft(rulerBoundary).dx,
        moreOrLessEquals(tester.getTopLeft(bodyBoundary).dx),
      );
    },
  );

  testWidgets(
    'authored data outside playback is visible inside visible range',
    (tester) async {
      await tester.pumpWidget(
        _grid(
          playbackFrameCount: 24,
          exposureStateForLayer: (_, frameIndex) => frameIndex == 45
              ? TimelineCellExposureState.drawingStart
              : TimelineCellExposureState.uncovered,
          celForLayer: (_, frameIndex) =>
              celNamed(frameIndex == 45 ? 'A45' : null),
        ),
      );

      const cellKey = ValueKey<String>('timeline-cell-layer-1-45');
      await _scrollFrameGridUntilKeyVisible(tester, cellKey);

      expect(timelineCellInWindow(tester, 'layer-1', 45), isTrue);
      expect(timelineCellModel(tester, 'layer-1', 45).glyph, 'A45');
    },
  );

  testWidgets(
    'authored data outside visible range is hidden until visible range includes it',
    (tester) async {
      await tester.pumpWidget(
        _grid(
          playbackFrameCount: 5,
          exposureStateForLayer: (_, frameIndex) => frameIndex == 45
              ? TimelineCellExposureState.drawingStart
              : TimelineCellExposureState.uncovered,
          celForLayer: (_, frameIndex) =>
              celNamed(frameIndex == 45 ? 'A45' : null),
        ),
      );

      // At rest the window covers the first ~9 cells only — frame 45 sits
      // outside it (the -2400 scroll-away is gone: scrolls WALL at the
      // built extent now, UI-R12 #16, so far-off cells hide by simply not
      // being in the window).
      expect(timelineCellInWindow(tester, 'layer-1', 45), isFalse);
      expect(find.text('A45'), findsNothing);

      await tester.pumpWidget(
        _grid(
          playbackFrameCount: 24,
          exposureStateForLayer: (_, frameIndex) => frameIndex == 45
              ? TimelineCellExposureState.drawingStart
              : TimelineCellExposureState.uncovered,
          celForLayer: (_, frameIndex) =>
              celNamed(frameIndex == 45 ? 'A45' : null),
        ),
      );
      const cellKey = ValueKey<String>('timeline-cell-layer-1-45');
      await _scrollFrameGridUntilKeyVisible(tester, cellKey);

      expect(timelineCellInWindow(tester, 'layer-1', 45), isTrue);
      expect(timelineCellModel(tester, 'layer-1', 45).glyph, 'A45');
    },
  );

  testWidgets(
    'outside-playback visible cell and header taps select their real frames',
    (tester) async {
      final selectedFrameIndices = <int>[];

      await tester.pumpWidget(
        _grid(onSelectFrame: selectedFrameIndices.add, playbackFrameCount: 24),
      );

      // Past-cut cells materialize through the ruler pan's overshoot
      // (UI-R12 #16: scroll gestures wall at the built extent) — step the
      // extent out until the target cells land INSIDE the test root.
      ScrollPosition framePosition() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(
                const ValueKey<String>('timeline-frame-scroll-viewport'),
              ),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      // From where the view stands, as the edge pan moves it
      // (`edgeAutoPanOvershoot`): a growth builds a screen ahead of the view
      // now (card a-live-dock-frame-costs-a-whole-draw-Q4), so the built end
      // is no longer where the view stands.
      Future<void> materializeBy(double overshoot) async {
        framePosition().jumpTo(framePosition().pixels + overshoot);
        await tester.pumpAndSettle();
      }

      framePosition().jumpTo(framePosition().maxScrollExtent);
      await tester.pumpAndSettle();
      await materializeBy(200);

      expect(timelineCellInWindow(tester, 'layer-1', 24), isTrue);
      expect(timelineCellGlobalRect(tester, 'layer-1', 24), _isInsideTestRoot);
      await tapTimelineCell(tester, 'layer-1', 24);

      await materializeBy(400);
      await materializeBy(400);

      expect(timelineHeaderInWindow(tester, 40), isTrue);
      final headerRect = timelineHeaderGlobalRect(tester, 40);
      expect(headerRect, _isInsideTestRoot);
      await tester.tapAt(headerRect.center);

      expect(selectedFrameIndices, isNotEmpty);
      expect(selectedFrameIndices, contains(24));
      expect(selectedFrameIndices.last, 40);
    },
  );

  testWidgets('clicking different ruler positions selects different frames', (
    tester,
  ) async {
    final selectedFrameIndices = <int>[];

    // 372 rail (R4 #9) + classic 48px cells: the default 800px surface no
    // longer reaches frame 9's ruler slot. The grid takes the whole wide
    // surface — at its own 900 default, frame 9 sat 1px inside the window
    // until the OPAC column took 9 more.
    await tester.binding.setSurfaceSize(const Size(1080, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _grid(
        onSelectFrame: selectedFrameIndices.add,
        playbackFrameCount: 20,
        width: 1080,
      ),
    );

    final scrubArea = find.byKey(
      const ValueKey<String>('timeline-frame-ruler-scrub-area'),
    );
    final scrubAreaTopLeft = tester.getTopLeft(scrubArea);

    await tester.tapAt(scrubAreaTopLeft + const Offset(12, 20));
    await tester.tapAt(scrubAreaTopLeft + const Offset(48 * 4 + 12, 20));
    await tester.tapAt(scrubAreaTopLeft + const Offset(48 * 9 + 12, 20));

    expect(selectedFrameIndices, containsAllInOrder(<int>[0, 4, 9]));
    expect(selectedFrameIndices.toSet(), containsAll(<int>{0, 4, 9}));
  });

  testWidgets('ruler tap updates stateful current frame selection', (
    tester,
  ) async {
    var currentFrameIndex = 0;

    // Wide surface: see 'clicking different ruler positions…' above.
    await tester.binding.setSurfaceSize(const Size(1080, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          return _grid(
            currentFrameIndex: currentFrameIndex,
            playbackFrameCount: 20,
            width: 1080,
            onSelectFrame: (frameIndex) {
              setState(() => currentFrameIndex = frameIndex);
            },
          );
        },
      ),
    );

    final scrubArea = find.byKey(
      const ValueKey<String>('timeline-frame-ruler-scrub-area'),
    );
    await tester.tapAt(
      tester.getTopLeft(scrubArea) + const Offset(48 * 9 + 12, 20),
    );
    await tester.pump();

    expect(currentFrameIndex, 9);
    // The current header reads by TINT only — no red-border machinery. The
    // tint is painted by the ruler's cursor OVERLAY: the static strip is
    // cursor-independent now, so a seek never re-records its labels.
    expect(timelineRulerTintedFrame(tester), 9);
    // I-16: and the playhead writes its own pair on that same header.
    expect(timelineRulerWrittenFrame(tester), 9);
  });

  testWidgets('dragging frame ruler scrub area scrubs changed frames', (
    tester,
  ) async {
    final selectedFrameIndices = <int>[];

    await tester.pumpWidget(
      _grid(onSelectFrame: selectedFrameIndices.add, playbackFrameCount: 20),
    );

    final scrubArea = find.byKey(
      const ValueKey<String>('timeline-frame-ruler-scrub-area'),
    );
    final start = tester.getTopLeft(scrubArea) + const Offset(48 + 8, 20);
    final gesture = await tester.startGesture(start);

    await gesture.moveBy(const Offset(48 * 4, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(selectedFrameIndices, containsAllInOrder(<int>[1, 5]));
    expect(selectedFrameIndices.last, 5);
  });

  testWidgets('frame ruler scrub respects horizontal scroll offset', (
    tester,
  ) async {
    final selectedFrameIndices = <int>[];

    await tester.pumpWidget(
      _grid(
        onSelectFrame: selectedFrameIndices.add,
        playbackFrameCount: 100000,
      ),
    );

    await tester.drag(
      find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
      const Offset(-4800, 0),
    );
    await tester.pumpAndSettle();

    final scrubArea = find.byKey(
      const ValueKey<String>('timeline-frame-ruler-scrub-area'),
    );
    await tester.tapAt(tester.getTopLeft(scrubArea) + const Offset(10, 20));

    expect(selectedFrameIndices.last, greaterThanOrEqualTo(99));
  });

  testWidgets('frame ruler scrub clamps selected frame to visible range', (
    tester,
  ) async {
    final selectedFrameIndices = <int>[];

    await tester.pumpWidget(
      _grid(onSelectFrame: selectedFrameIndices.add, playbackFrameCount: 3),
    );

    final scrubArea = find.byKey(
      const ValueKey<String>('timeline-frame-ruler-scrub-area'),
    );
    final scrubAreaRect = tester.getRect(scrubArea);

    await tester.tapAt(scrubAreaRect.centerRight - const Offset(1, 0));

    expect(selectedFrameIndices.last, greaterThanOrEqualTo(3));
    expect(selectedFrameIndices.last, lessThan(27));
  });

  testWidgets('selecting a cell selects layer and frame', (tester) async {
    LayerId? selectedLayerId;
    int? selectedFrameIndex;

    await tester.pumpWidget(
      _grid(
        onSelectLayer: (layerId) => selectedLayerId = layerId,
        onSelectFrame: (frameIndex) => selectedFrameIndex = frameIndex,
      ),
    );

    await tapTimelineCell(tester, 'layer-1', 3);

    expect(selectedLayerId, const LayerId('layer-1'));
    expect(selectedFrameIndex, 3);
  });

  testWidgets('selects layer from row controls', (tester) async {
    LayerId? selectedLayerId;

    await tester.pumpWidget(
      _grid(onSelectLayer: (layerId) => selectedLayerId = layerId),
    );

    await tester.tap(
      find.named('timeline-layer-name-layer-2'),
    );

    expect(selectedLayerId, const LayerId('layer-2'));
  });

  testWidgets('selects layer from layer row label area', (tester) async {
    LayerId? selectedLayerId;

    await tester.pumpWidget(
      _grid(onSelectLayer: (layerId) => selectedLayerId = layerId),
    );

    await tester.tap(
      find.named('timeline-layer-name-layer-2'),
    );

    expect(selectedLayerId, const LayerId('layer-2'));
  });

  testWidgets('shows drawing marker', (tester) async {
    await tester.pumpWidget(
      _grid(
        layers: _layersWith(layer2: {2: _block('layer-2', 1)}),
        exposureStateForLayer: exposureOf,
      ),
    );

    expect(timelineCellModel(tester, 'layer-2', 2).mark, unnamedDrawingMark);
    expect(timelineCellModel(tester, 'layer-2', 3).mark, isNot(unnamedDrawingMark));
  });

  testWidgets('shows held exposure marker', (tester) async {
    await tester.pumpWidget(
      _grid(
        layers: _layersWith(layer2: {1: _block('layer-2', 2)}),
        exposureStateForLayer: exposureOf,
      ),
    );

    expect(
      timelineCellModel(tester, 'layer-2', 2).semanticsLabel,
      'held exposure',
    );
  });

  testWidgets('only the first cell of an empty run shows the timesheet X', (
    tester,
  ) async {
    await tester.pumpWidget(_grid());

    expect(timelineCellModel(tester, 'layer-2', 0).glyph, 'X');
    expect(timelineCellModel(tester, 'layer-2', 2).glyph, '');
  });

  testWidgets('shows inbetween mark inside a hold', (tester) async {
    await tester.pumpWidget(
      _grid(
        layers: _layersWith(
          layer2: {
            1: _block('layer-2', 3, dots: [1]),
          },
        ),
        exposureStateForLayer: exposureOf,
      ),
    );

    expect(timelineCellModel(tester, 'layer-2', 2).mark, InbetweenMark.two);
    expect(
      timelineCellModel(tester, 'layer-2', 2).semanticsLabel,
      'inbetween mark 2',
    );
  });

  testWidgets('empty cells show no drawing markers', (tester) async {
    await tester.pumpWidget(_grid());

    expect(timelineCellModel(tester, 'layer-1', 2).mark, isNot(unnamedDrawingMark));
    expect(timelineCellModel(tester, 'layer-1', 2).semanticsLabel, isNull);
  });

  testWidgets('playhead appears for visible current frame', (tester) async {
    await tester.pumpWidget(_grid(currentFrameIndex: 3));

    expect(
      find.byKey(const ValueKey<String>('timeline-playhead')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-playhead-column')),
      findsOneWidget,
    );
  });

  testWidgets('playhead does not appear for non-visible current frame', (
    tester,
  ) async {
    await tester.pumpWidget(
      _grid(currentFrameIndex: 5000, playbackFrameCount: 100000),
    );

    expect(
      find.byKey(const ValueKey<String>('timeline-playhead')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-playhead-column')),
      findsNothing,
    );
  });

  testWidgets('playhead follows horizontal scroll range', (tester) async {
    await tester.pumpWidget(
      _grid(currentFrameIndex: 100, playbackFrameCount: 100000),
    );

    expect(
      find.byKey(const ValueKey<String>('timeline-playhead')),
      findsNothing,
    );

    await tester.drag(
      find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
      const Offset(-4800, 0),
    );
    await tester.pumpAndSettle();

    expect(timelineHeaderInWindow(tester, 100), isTrue);
    expect(
      find.byKey(const ValueKey<String>('timeline-playhead')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('timeline-playhead-column')),
      findsOneWidget,
    );
  });

  testWidgets('playhead column keeps full frame width with one layer', (
    tester,
  ) async {
    await tester.pumpWidget(
      _grid(
        currentFrameIndex: 3,
        layers: [_layer(id: 'layer-1', name: 'Layer 1')],
      ),
    );

    final column = find.byKey(
      const ValueKey<String>('timeline-playhead-column'),
    );

    expect(column, findsOneWidget);
    // The playhead tint spans the grid's CONTENT extent, not a per-row
    // number (rows are no longer uniformly tall once a section collapses
    // to its slim strip) — and that content is the ROWS' extent, which
    // with one layer is one row (D43-2's refusal, pinned below).
    expect(tester.getSize(column).width, 48);
    expect(
      tester.getSize(column).height,
      tester
          .getSize(
            find.byKey(const ValueKey<String>('timeline-scrollable-body')),
          )
          .height,
    );
    expect(tester.getSize(column).height, 52);

    expect(
      tester
          .widget<ColoredBox>(
            find.descendant(of: column, matching: find.byType(ColoredBox)),
          )
          .color,
      timelinePlayheadWashColor,
    );
  });

  testWidgets('⛔D43-2: the content stops at the ROWS — the space past the '
      'last row is not the grid\'s to fill (유저 확정 2026-08-21)', (tester) async {
    // 🚨A previous version floored this at the body's viewport, so the
    // overlay stretched into the empty region below the rows. 유저:
    // 「레이어가 없는곳에 그리드를 만들란게아니야. 행이 없는곳은 지금까지처럼
    // 그리드 없어도 되고 행이 있는데 블록이 없는곳에 그리드가 없단거야」 —
    // the report was about the empty cells INSIDE a row, and stretching the
    // content answered a question nobody asked.
    //
    // ⇒ pinned as a REFUSAL so the same well-meant fix cannot come back:
    // the content is the rows' extent, and the grid rules the rows it is
    // handed — the empty cells' lines included (I-44: the sheet's, drawn
    // on the rows' own grounds) — and nothing past them.
    await tester.pumpWidget(
      _grid(
        layers: [_layer(id: 'layer-1', name: 'Layer 1')],
      ),
    );

    final sheet = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is TimelineGridSheetPainter,
    );
    expect(sheet, findsOneWidget);
    final body = tester.getSize(
      find.byKey(const ValueKey<String>('timeline-scrollable-body')),
    );
    expect(
      tester.getSize(sheet).height,
      body.height,
      reason: 'the sheet still fills the content it lives in',
    );
    expect(
      body.height,
      52,
      reason: 'and that content is ONE row tall — not the region\'s height',
    );
    final rows = (tester.widget<CustomPaint>(sheet).painter!
            as TimelineGridSheetPainter)
        .rows
        .rows;
    expect(
      rows.fold<double>(0, (extent, row) => extent + row.extent),
      body.height,
      reason: 'every row it rules is a row that exists',
    );
  });

  testWidgets('playhead does not affect frame header tap', (tester) async {
    int? selectedFrameIndex;

    await tester.pumpWidget(
      _grid(
        currentFrameIndex: 3,
        onSelectFrame: (frameIndex) => selectedFrameIndex = frameIndex,
      ),
    );

    await tester.tapAt(timelineHeaderGlobalRect(tester, 3).center);

    expect(selectedFrameIndex, 3);
  });

  testWidgets('playhead does not affect frame cell selection', (tester) async {
    LayerId? selectedLayerId;
    int? selectedFrameIndex;

    await tester.pumpWidget(
      _grid(
        currentFrameIndex: 3,
        onSelectLayer: (layerId) => selectedLayerId = layerId,
        onSelectFrame: (frameIndex) => selectedFrameIndex = frameIndex,
      ),
    );

    await tapTimelineCell(tester, 'layer-1', 3);

    expect(selectedLayerId, const LayerId('layer-1'));
    expect(selectedFrameIndex, 3);
  });

  testWidgets('current frame header uses plain text', (tester) async {
    await tester.pumpWidget(_grid(currentFrameIndex: 3));

    expect(
      timelineHeaderModel(tester, 3).label,
      '4',
      reason: 'the plain one-based number, no playhead glyph',
    );
  });

  testWidgets('current frame header keeps tint without red outline', (
    tester,
  ) async {
    await tester.pumpWidget(_grid(currentFrameIndex: 3));

    // Selection reads by the TINT alone — there is no selected-border path
    // anywhere. The tint rides the ruler's cursor overlay.
    expect(timelineRulerTintedFrame(tester), 3);
    expect(timelineRulerWrittenFrame(tester), 3);
  });

  testWidgets('named drawing start displays name and mark has priority', (
    tester,
  ) async {
    await tester.pumpWidget(
      _grid(
        layers: _layersWith(layer2: {2: _block('layer-2', 1)}),
        exposureStateForLayer: exposureOf,
        celForLayer: (layer, frameIndex) => celNamed(
          layer.id == const LayerId('layer-2') && frameIndex == 2
              ? 'A1'
              : null,
        ),
      ),
    );

    expect(timelineCellModel(tester, 'layer-2', 2).glyph, 'A1');

    await tester.pumpWidget(
      _grid(
        layers: _layersWith(
          layer2: {
            1: _block('layer-2', 3, dots: [1]),
          },
        ),
        exposureStateForLayer: exposureOf,
        celForLayer: (layer, frameIndex) => celNamed(
          layer.id == const LayerId('layer-2') && frameIndex == 2
              ? 'A1'
              : null,
        ),
      ),
    );

    expect(timelineCellModel(tester, 'layer-2', 2).mark, InbetweenMark.two);
  });

  testWidgets('marks only the active current cell as selected', (tester) async {
    await tester.pumpWidget(_grid(currentFrameIndex: 2));

    // The selection ring lives on the cursor layer (cells are
    // cursor-independent by design) and sits exactly over the active
    // layer's current cell.
    final ring = find.byKey(const ValueKey<String>('timeline-selected-cell'));
    expect(ring, findsOneWidget);
    expect(
      tester.getTopLeft(ring),
      timelineCellGlobalRect(tester, 'layer-1', 2).topLeft,
    );
    expect(
      find.named('timeline-selected-layer'),
      findsOneWidget,
    );
    expect(timelineCellInWindow(tester, 'layer-1', 2), isTrue);
    expect(timelineCellInWindow(tester, 'layer-2', 2), isTrue);
  });

  testWidgets('selected cell preserves symbol display priority', (
    tester,
  ) async {
    await tester.pumpWidget(
      _grid(
        exposureStateForLayer: (layer, frameIndex) =>
            layer.id == const LayerId('layer-1') && frameIndex == 0
            ? TimelineCellExposureState.drawingStart
            : TimelineCellExposureState.uncovered,
      ),
    );
    expect(timelineCellModel(tester, 'layer-1', 0).mark, unnamedDrawingMark);

    await tester.pumpWidget(
      _grid(
        exposureStateForLayer: (layer, frameIndex) =>
            layer.id == const LayerId('layer-1') && frameIndex == 0
            ? TimelineCellExposureState.uncovered
            : TimelineCellExposureState.uncovered,
      ),
    );
    expect(timelineCellModel(tester, 'layer-1', 0).glyph, 'X');

    await tester.pumpWidget(
      _grid(
        exposureStateForLayer: (layer, frameIndex) =>
            layer.id == const LayerId('layer-1') && frameIndex == 0
            ? TimelineCellExposureState.drawingStart
            : TimelineCellExposureState.uncovered,
        celForLayer: (layer, frameIndex) => celNamed(
          layer.id == const LayerId('layer-1') && frameIndex == 0
              ? 'A1'
              : null,
        ),
      ),
    );
    expect(timelineCellModel(tester, 'layer-1', 0).glyph, 'A1');

    await tester.pumpWidget(
      _grid(
        exposureStateForLayer: (layer, frameIndex) =>
            layer.id == const LayerId('layer-1') && frameIndex == 0
            ? TimelineCellExposureState.markTwoHeld
            : TimelineCellExposureState.uncovered,
        celForLayer: (layer, frameIndex) => celNamed(
          layer.id == const LayerId('layer-1') && frameIndex == 0
              ? 'A1'
              : null,
        ),
      ),
    );
    expect(timelineCellModel(tester, 'layer-1', 0).mark, InbetweenMark.two);
  });

  testWidgets('drawing exposure cells keep divider-safe block radius rules', (
    tester,
  ) async {
    await tester.pumpWidget(
      _grid(
        exposureStateForLayer: (_, frameIndex) => switch (frameIndex) {
          0 => TimelineCellExposureState.drawingStart,
          1 || 2 => TimelineCellExposureState.held,
          _ => TimelineCellExposureState.uncovered,
        },
      ),
    );

    final startDecoration = _cellDecoration(tester, 'timeline-cell-layer-1-0');
    final middleDecoration = _cellDecoration(tester, 'timeline-cell-layer-1-1');
    final endDecoration = _cellDecoration(tester, 'timeline-cell-layer-1-2');

    expect(
      startDecoration.borderRadius,
      const BorderRadius.horizontal(left: Radius.circular(6)),
    );
    expect(middleDecoration.borderRadius, BorderRadius.zero);
    expect(
      endDecoration.borderRadius,
      const BorderRadius.horizontal(right: Radius.circular(6)),
    );
    expect(startDecoration.border, isA<Border>());
    expect(middleDecoration.border, isA<Border>());
    expect(endDecoration.border, isA<Border>());
  });

  testWidgets('block cells keep divider-safe radius rules', (tester) async {
    await tester.pumpWidget(
      _grid(
        layers: _layersWith(
          layer1: {4: _block('layer-1', 3)},
          layer2: {4: _block('layer-2', 3)},
        ),
        exposureStateForLayer: exposureOf,
      ),
    );

    expect(
      _cellDecoration(tester, 'timeline-cell-layer-1-4').borderRadius,
      const BorderRadius.horizontal(left: Radius.circular(6)),
    );
    expect(
      _cellDecoration(tester, 'timeline-cell-layer-1-5').borderRadius,
      BorderRadius.zero,
    );
    expect(
      _cellDecoration(tester, 'timeline-cell-layer-1-6').borderRadius,
      const BorderRadius.horizontal(right: Radius.circular(6)),
    );
    final startBorder =
        _cellDecoration(tester, 'timeline-cell-layer-1-4').border! as Border;
    expect(startBorder.top.color, startBorder.right.color);
    expect(startBorder.top.color, startBorder.bottom.color);
    expect(startBorder.top.color, startBorder.left.color);
  });

  testWidgets('body frame content width stays aligned with ruler width', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(2000, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _grid(
        width: 2000,
        playbackFrameCount: 12,
        currentFrameIndex: 2,
        layers: _layersWith(layer1: {2: _block('layer-1', 3)}),
        exposureStateForLayer: exposureOf,
      ),
    );

    final expectedFrameRange = TimelineFrameRange.fromPlaybackDuration(
      playbackFrameCount: 12,
      minimumVisibleFrameCells: _testMetrics.minimumVisibleFrameCells,
    );

    // UI-R12 #16: the viewport papers itself — with the 2000px surface
    // wider than the base cells, the rendered extent is the FILL count.
    final fillFrames = endlessViewportFillFrames(
      viewportExtent:
          2000 -
          _testMetrics.layerControlsWidth -
          LayerRailSplitter.thickness -
          _testMetrics.verticalScrollbarWidth,
      frameCellExtent: _testMetrics.frameCellWidth,
    );
    expect(
      fillFrames,
      greaterThan(expectedFrameRange.visibleFrameCount),
      reason: '⛔premise: what is left beside the rail outreaches the cells',
    );
    final expectedContentWidth =
        math.max(expectedFrameRange.visibleFrameCount, fillFrames) *
        _testMetrics.frameCellWidth;
    final content = find.byKey(
      const ValueKey<String>('timeline-frame-scroll-content'),
    );

    expect(tester.getSize(content).width, closeTo(expectedContentWidth, 1.0));
    expect(
      timelineCellGlobalRect(tester, 'layer-1', 0).left,
      closeTo(timelineHeaderGlobalRect(tester, 0).left, 1.0),
    );
  });

  testWidgets(
    'previous block end before a new drawingStart gets right radius',
    (tester) async {
      await tester.pumpWidget(
        _grid(
          exposureStateForLayer: (layer, frameIndex) {
            if (layer.id != const LayerId('layer-1')) {
              return TimelineCellExposureState.uncovered;
            }
            return switch (frameIndex) {
              6 => TimelineCellExposureState.drawingStart,
              7 || 8 || 9 => TimelineCellExposureState.held,
              10 => TimelineCellExposureState.drawingStart,
              _ => TimelineCellExposureState.uncovered,
            };
          },
        ),
      );

      expect(
        _cellDecoration(tester, 'timeline-cell-layer-1-9').borderRadius,
        const BorderRadius.horizontal(right: Radius.circular(6)),
      );
      expect(
        _cellDecoration(tester, 'timeline-cell-layer-1-10').borderRadius,
        const BorderRadius.all(Radius.circular(6)),
      );
    },
  );

  testWidgets(
    'visible authored data outside playback still renders as a block',
    (tester) async {
      await tester.pumpWidget(
        _grid(
          playbackFrameCount: 24,
          exposureStateForLayer: (_, frameIndex) => switch (frameIndex) {
            45 => TimelineCellExposureState.drawingStart,
            46 => TimelineCellExposureState.held,
            _ => TimelineCellExposureState.uncovered,
          },
        ),
      );

      await _scrollFrameGridUntilKeyVisible(
        tester,
        const ValueKey<String>('timeline-cell-layer-1-45'),
      );

      expect(
        _cellDecoration(tester, 'timeline-cell-layer-1-45').borderRadius,
        const BorderRadius.horizontal(left: Radius.circular(6)),
      );
      expect(
        _cellDecoration(tester, 'timeline-cell-layer-1-46').borderRadius,
        const BorderRadius.horizontal(right: Radius.circular(6)),
      );
    },
  );

  testWidgets('the ACTIVE-row wash is the grid sheet\'s ground, never cell '
      'or row paint (UI-R21 #2, I-44): exactly the active row carries it', (
    tester,
  ) async {
    await tester.pumpWidget(_grid());
    final context = tester.element(find.byType(LayerTimelineGrid));
    final scheme = Theme.of(context).colorScheme;
    final sheet = tester.widget<TimelineRowsGridSheet>(
      find.byType(TimelineRowsGridSheet),
    );
    final grounds = (tester
            .widget<CustomPaint>(
              find.descendant(
                of: find.byType(TimelineRowsGridSheet),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter! as TimelineGridSheetPainter)
        .rows
        .rows;
    Color groundOf(String layerId) => grounds[sheet.rows.indexWhere(
      (row) => !row.isLane && row.layer.id.value == layerId,
    )].ground!;
    final host = scheme.surfaceContainerHighest;

    // _grid pins layer-1 active.
    expect(groundOf('layer-1'), timelineStandingGround(host, scheme));
    expect(groundOf('layer-2'), host);

    // ⛔And the row lays no ground of its own: the underlay it used to carry
    // buried the grid under it (D43-2's whole story).
    final wash = timelineActiveRowWashColor(scheme);
    for (final layerId in ['layer-1', 'layer-2']) {
      expect(
        tester
            .widgetList<ColoredBox>(
              find.descendant(
                of: find.named('timeline-frame-row-area-$layerId'),
                matching: find.byType(ColoredBox),
              ),
            )
            .where((box) => box.color == wash || box.color == scheme.surface),
        isEmpty,
      );
    }
  });

  testWidgets('I-44: a row\'s paper stands on the panel\'s ground — the '
      'painter is handed the law\'s, which unworked paper is pre-blended '
      'onto', (tester) async {
    await tester.pumpWidget(_grid());
    final context = tester.element(find.byType(LayerTimelineGrid));
    expect(
      timelineRowCellsPainterFor(tester, 'layer-1').paperGround,
      Theme.of(context).colorScheme.surfaceContainerHighest,
      reason: 'without it an unworked block stays translucent and the grid '
          'sheet under the row shows through it',
    );
  });

  test('cell paper keeps covered cells paper-white; empty cells paint '
      'NOTHING (the grid sheet owns the ground, UI-R21 #2 → I-44)', () {
    expect(
      timelineCellPaper(TimelineCellExposureState.held),
      timelineDrawingHeldColor,
    );
    // UI-R20 #7: the block head's dark silhouette is GONE — a run is one
    // sheet of paper, start and hold alike.
    expect(
      timelineCellPaper(TimelineCellExposureState.drawingStart),
      timelineDrawingStartColor,
    );
    expect(timelineDrawingStartColor, timelineDrawingHeldColor);
    for (final mark in InbetweenMark.values) {
      expect(
        timelineCellPaper(TimelineCellExposureState.markHeld(mark)),
        timelineDrawingHeldColor,
        reason: 'a dotted cell keeps its block\'s paper, either mark',
      );
    }
    // UI-R21 #2: empties are TRANSPARENT — the substrate carries no
    // per-row state, so switching the active layer re-rasters nothing.
    expect(
      timelineCellPaper(TimelineCellExposureState.uncovered),
      Colors.transparent,
    );
    // ⑲: a labelled layer's blocks are its label's colour.
    const label = Color(0xFF55AA77);
    expect(
      timelineCellPaper(TimelineCellExposureState.held, paper: label),
      label,
    );
  });
}

BoxDecoration _cellDecoration(WidgetTester tester, String key) {
  // Drawing-row cells are PAINTED now (UI-R9 #12b): the decoration reads
  // resolve through the painter probe instead of a widget tree.
  final cell = parseTimelineCellKey(key);
  return timelineCellDecoration(tester, cell.layerId, cell.frameIndex);
}

Widget _grid({
  int currentFrameIndex = 0,
  ValueNotifier<int>? frameCursor,
  Listenable? frameReadySignal,
  ProjectFrameRate projectFrameRate = ProjectFrameRate.fps24,
  FrameRulerView rulerView = FrameRulerView.frames,
  TimelineRulerPages? sheetPages,
  ValueListenable<TimelineDragPreview?>? dragPreview,
  TimelineCutEndDragCallbacks? cutEndDrag,
  int playbackFrameCount = 12,
  double width = 900,
  TimelineGridMetrics metrics = _testMetrics,
  LayerRailExtent? railExtent,
  List<Layer>? layers,
  TimelineCellExposureState Function(Layer layer, int frameIndex)?
  exposureStateForLayer,
  ValueChanged<LayerId>? onSelectLayer,
  ValueChanged<int>? onSelectFrame,
  ValueChanged<LayerId>? onToggleLayerVisibility,
  void Function(LayerId layerId, double opacity)? onLayerOpacityChanged,
  CelForLayer? celForLayer,
  TimelineRowDragHooks? rowDragHooks,
  void Function(List<TimelineDisplayRow> rows, int rowDelta)?
  onRowSelectionSpan,
  ScrollBehavior? scrollBehavior,
  Set<LayerId> expandedLaneLayerIds = const {},
  List<PropertyLaneRow> Function(Layer layer)? lanesForLayer,
}) {
  return MaterialApp(
    scrollBehavior: scrollBehavior,
    home: Scaffold(
      body: SizedBox(
        width: width,
        height: 260,
        child: LayerTimelineGrid(
          hooks: TimelineGridHooks(
            activeLayer: ValueNotifier(const LayerId('layer-1')),
            frameCursor: frameCursor ?? ValueNotifier<int>(currentFrameIndex),
            frameReadySignal: frameReadySignal,
            projectFrameRate: projectFrameRate,
            rulerView: rulerView,
            sheetPages: sheetPages,
            dragPreview: dragPreview,
            cutEndDrag: cutEndDrag,
            playbackFrameCount: playbackFrameCount,
            exposureStateForLayer:
                exposureStateForLayer ??
                (_, _) => TimelineCellExposureState.uncovered,
            celForLayer: celForLayer,
            onSelectLayer: onSelectLayer ?? (_) {},
            onSelectFrame: onSelectFrame ?? (_) {},
            onToggleLayerVisibility: onToggleLayerVisibility ?? (_) {},
            onLayerOpacityChanged: onLayerOpacityChanged ?? (_, _) {},
            onToggleLayerTimesheet: (_) {},
            onLayerMarkSelected: (_, _) {},
            rowDragHooks: rowDragHooks,
            onRowSelectionSpan: onRowSelectionSpan,
            expandedLaneLayerIds: expandedLaneLayerIds,
            lanesForLayer: lanesForLayer,
          ),
          layers: layers ?? _layers,
          metrics: metrics,
          railExtent: railExtent,
        ),
      ),
    ),
  );
}

final _layers = [
  _layer(id: 'layer-1', name: 'Layer 1'),
  _layer(id: 'layer-2', name: 'Layer 2', opacity: 0.5),
];

/// The two rows with [layer1] and [layer2] as their blocks — on the
/// layers, which is where a row reads where its cells change (I-22); a test
/// reads them back with [exposureOf].
List<Layer> _layersWith({
  Map<int, TimelineExposure> layer1 = const {},
  Map<int, TimelineExposure> layer2 = const {},
}) => [
  _layers.first.copyWith(timeline: layer1),
  _layers.last.copyWith(timeline: layer2),
];

/// A block of [layer]'s one cel ([_layer] names it `frame-<n>`).
TimelineExposure _block(
  String layer,
  int length, {
  List<int> dots = const [],
}) => TimelineExposure.drawing(
  FrameId('frame-${layer.split('-').last}'),
  length: length,
  breakdownMarks: dotsAt(dots),
);

Layer _layer({
  required String id,
  required String name,
  double opacity = 1,
  LayerKind kind = LayerKind.animation,
}) {
  final layerNumber = id.split('-').last;

  return Layer(
    id: LayerId(id),
    name: name,
    kind: kind,
    opacity: opacity,
    frames: [
      Frame(id: FrameId('frame-$layerNumber'), duration: 1),
    ],
  );
}
