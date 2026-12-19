import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerBlendSlotWidth, layerLaneValueSlotWidth, layerOpacitySlotWidth;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_second.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart'
    show AppScrollbarLane;

void main() {
  group('TimelineGridMetrics', () {
    test('defaults match current LayerTimelineGrid behavior', () {
      const metrics = TimelineGridMetrics.defaults;

      expect(metrics.minimumVisibleFrameCells, 24);
      // 312 → 340 → 372: the wider layer-name column (UI-R3 #8, UI-R4 #9).
      // 372 → 434 (R27 #6): the blend-mode column joined the label.
      // 434 → 443 (text-scale-rail-opac): the opacity column holds OPAC.
      // 443 → 519 (tool-settings-panel-tidy): a lane's value boxes took
      // their ± and pencil, and the rail pays them.
      // 519 → 563 (I-89 ③): a lane's chips and pin for the header graph,
      // and a header's graph button out of them.
      // 563 → 519 (I-89 Q1): a row's own buttons come out of its name.
      // 519 → 461 (F-409): a layer row's name went to two thirds.
      // 461 → 441 (I-177): the S row's Total back to the opacity bar's
      // length, the blend column with it, and the name kept as it was.
      // 441 → 463 (fx-masks-and-mattes-Q4): the track matte's column, and
      // every name kept as it was.
      expect(metrics.layerControlsWidth, 463);
      // 24×28 — the R-toolbar slim round (CSP/TVPaint density).
      expect(metrics.frameCellWidth, 24);
      expect(metrics.layerRowHeight, 28);
      // 14 → 16 (rail-window round): the lane stopped being a leftover
      // gap between the rail and the cells and became a real column.
      // 16 → the thick bar (F-409, 유저 2026-10-19: 「프레임영역의 세로
      // 스크롤바. 지금보다 살짝 더 두꺼운 스크롤바 사용」).
      expect(metrics.verticalScrollbarWidth, AppScrollbarLane.thick);
    });

    test('copyWith rescales only the frame cell extent', () {
      final zoomed = TimelineGridMetrics.defaults.copyWith(frameCellWidth: 24);

      expect(zoomed.frameCellWidth, 24);
      expect(
        zoomed.layerRowHeight,
        TimelineGridMetrics.defaults.layerRowHeight,
      );
      expect(
        zoomed.layerControlsWidth,
        TimelineGridMetrics.defaults.layerControlsWidth,
      );
    });

    test('copyWith can restate the NATURAL rail extent', () {
      // For hosts whose rail costs a different width (the storyboard's
      // has no blend column). Never for the splitter: the window size is
      // a listenable precisely so it stays out of this memo key.
      final narrower = TimelineGridMetrics.defaults.copyWith(
        layerControlsWidth: 372,
      );

      expect(narrower.layerControlsWidth, 372);
      expect(
        narrower.frameCellWidth,
        TimelineGridMetrics.defaults.frameCellWidth,
      );
    });

    test('the stride ladder is the paper timesheet\'s, anchored at frame 1 '
        '(user rule: all → 3f → 6f → 12f → 24f…)', () {
      expect(timelineFrameStrideLadder, [1, 3, 6, 12, 24]);
      expect(
        timelineFrameStrides().take(9),
        [1, 3, 6, 12, 24, 48, 96, 192, 384],
        reason: 'doubling on past the rungs the user named (I-22)',
      );
    });

    // I-22: which rung stands is no longer a threshold on the cell here —
    // each mark asks the ladder for the rung that holds its own extent.
    test('a mark climbs to the densest rung whose span holds it', () {
      expect(timelineStrideHolding(3, 8), 1);
      expect(timelineStrideHolding(8, 8), 1, reason: 'a span that just holds');
      expect(timelineStrideHolding(8.5, 8), 3);
      expect(timelineStrideHolding(30, 8), 6);
      expect(timelineStrideHolding(3, 2.4), 3);
      expect(
        timelineStrideHolding(1000, 1),
        1536,
        reason: 'no top rung: the ten-minute floor needs the ladder to go on',
      );
    });

    test('the seconds climb a pro editor\'s ruler, doubling on past ten '
        'minutes (I-22)', () {
      expect(
        timelineSecondStrideLadder,
        [1, 2, 5, 10, 15, 30, 60, 120, 300, 600],
      );
      expect(timelineSecondsHolding(3, 3), 1);
      expect(timelineSecondsHolding(3.5, 3), 2);
      expect(timelineSecondsHolding(1000, 1), 1200);
    });

    test('a walk over a stride starts on its first frame at or after the '
        'window\'s', () {
      expect(timelineFirstOnStride(0, 6), 0);
      expect(timelineFirstOnStride(1, 6), 6);
      expect(timelineFirstOnStride(6, 6), 6);
      expect(timelineFirstOnStride(7, 6), 12);
      expect(timelineFirstOnStride(7, 1), 7);
    });

    test('custom metrics can be created', () {
      const metrics = TimelineGridMetrics(
        minimumVisibleFrameCells: 12,
        layerControlsWidth: 180,
        frameCellWidth: 32,
        layerRowHeight: 44,
        verticalScrollbarWidth: 12,
      );

      expect(metrics.minimumVisibleFrameCells, 12);
      expect(metrics.layerControlsWidth, 180);
      expect(metrics.frameCellWidth, 32);
      expect(metrics.layerRowHeight, 44);
      expect(metrics.verticalScrollbarWidth, 12);
    });
    test('🚨the rail pays for every word-holding column that grew — a '
        'lane value\'s boxes too (tool-settings-panel-tidy)', () {
      const grown = (
        opacity: layerOpacitySlotWidth + 3,
        blend: layerBlendSlotWidth + 5,
        laneValue: layerLaneValueSlotWidth + 7,
      );
      expect(
        timelineLayerControlsWidthFor(grown),
        timelineLayerControlsWidth + 15,
      );
    });
  });
}
