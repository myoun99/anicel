import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/layout/device_grid.dart';
import 'package:anicel/src/ui/timeline/timeline_cut_end_handle.dart'
    show TimelineNoriShiro;
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge, timelineFrameEdgeOnTheGrid;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_ruler_cut_end_boundary.dart';
import 'package:anicel/src/ui/timeline/timeline_ruler_norishiro_boundary.dart';

/// 🗣️cut-blocks-need-a-line-between-them (검증/서피스 2026-12-02): 「줌아웃한
/// 꼴에서 맞닿은 두 컷의 틈 사이 가운데에 물리 1px 회색 이음」. The last block
/// on a row ends on the device grid (timelineFrameEdgeOnTheGrid), so the
/// marks that stand where the film stops stand there too — or, half a device
/// pixel apart at 1.25 · 1.5 · 1.75, the red line ate into the block's end
/// parting (12-03, BFAC86). The three rulers' end line, its flag and the
/// のりしろ marks over it are drawn here, the rows' by the frame grid stack.
void main() {
  const cell = 3.0;
  const metrics = TimelineGridMetrics(
    frameCellWidth: cell,
    layerRowHeight: 30,
    layerControlsWidth: 0,
    verticalScrollbarWidth: 0,
  );

  /// [child] laid on a [ratio] screen.
  Widget on(double ratio, Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(devicePixelRatio: ratio),
      child: SizedBox(
        width: 200,
        height: 30,
        child: Stack(children: [child]),
      ),
    ),
  );

  /// Where the last block ending after [frames] frames is painted at
  /// [ratio] — the row's answer.
  double blockEnd(int frames, double ratio) => timelineFrameEdgeOnTheGrid(
    timelineFrameEdge(frames, cell),
    cell,
    DeviceGrid(ratio),
  );

  // 7 frames of 3px end at 21 — 26.25, 31.5 and 36.75 device pixels: off
  // the grid at each ratio; 9 end at 27 — 33.75, 40.5, 47.25.
  for (final ratio in [1.25, 1.5, 1.75]) {
    testWidgets('at $ratio, the end line and its flag stand where the last '
        'block ends', (tester) async {
      await tester.pumpWidget(
        on(ratio, const RulerEndLine(playbackFrameCount: 7, metrics: metrics)),
      );
      final line = tester.widget<TimelineRulerCutEndBoundary>(
        find.byType(TimelineRulerCutEndBoundary),
      );
      expect(line.left, closeTo(blockEnd(7, ratio), 1e-9));
      final device = line.left * ratio;
      expect(
        (device - device.roundToDouble()).abs(),
        lessThan(1e-9),
        reason: 'on a device pixel\'s edge, not $device',
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('ruler-end-flag'))).dx,
        closeTo(line.left, 1e-9),
        reason: 'the flag is flown from the line',
      );
    });

    testWidgets('at $ratio, the のりしろ handle runs from the end line to '
        'the drawn end, both where those blocks end', (tester) async {
      TimelineNoriShiro margin() => (drawnFrameCount: 9, label: '');
      await tester.pumpWidget(
        on(
          ratio,
          TimelineRulerNoriShiro(
            dragPreview: null,
            cutId: null,
            playbackFrameCount: 7,
            noriShiro: margin,
            metrics: metrics,
          ),
        ),
      );
      final mark = tester.widget<TimelineRulerNoriShiroBoundary>(
        find.byType(TimelineRulerNoriShiroBoundary),
      );
      expect(mark.cutEnd, closeTo(blockEnd(7, ratio), 1e-9));
      expect(mark.drawnEnd, closeTo(blockEnd(9, ratio), 1e-9));
    });
  }
}
