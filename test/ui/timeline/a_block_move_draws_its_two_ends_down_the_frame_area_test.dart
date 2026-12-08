import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineSelectedFrameBorderColor;
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge;
import 'package:anicel/src/ui/timeline/timeline_frame_cursor_layer.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_section_runs.dart'
    show timelineRowEdgesOf;

/// 🗣️유저 2026-12-01 (card a-block-drag-draws-its-two-ends-down-the-frame-
/// area): 「움직이는 대상 블록 양끝(선택범위로 묶어진 블록 포함) … 세로선
/// 프레임영역에 표시 … 다른블록에 맞닿으면 세로선 강조선으로」 — on the ONE
/// cursor layer the timeline, the x-sheet and the folded row stack: a line
/// down the whole frame area at each end of what the move carries, and a
/// short one on a row that meets its neighbour short of them (Q2).
void main() {
  const metrics = TimelineGridMetrics.defaults;

  Layer drawn(String id, Map<int, String> blocks) => Layer(
    id: LayerId(id),
    name: id,
    frames: [
      for (final name in blocks.values) Frame(id: FrameId(name), duration: 1),
    ],
    timeline: {
      for (final MapEntry(key: start, value: name) in blocks.entries)
        start: TimelineExposure.drawing(
          FrameId(name),
          length: int.parse(name.substring(1)),
        ),
    },
  );

  // Each name is its row's letter and its length. Row a carries a4 from 0
  // onto 6, where it meets n3 at 10; row b carries b2 from 0 onto 6, where
  // it meets m2 at 8 — short of the outer end.
  final a = drawn('a', {0: 'a4', 10: 'n3'});
  final b = drawn('b', {0: 'b2', 8: 'm2'});
  final landed = BlockMoveDragPreview(
    previewLayers: {
      a.id: drawn('a', {6: 'a4', 10: 'n3'}),
      b.id: drawn('b', {6: 'b2', 8: 'm2'}),
    },
  );
  final rows = [
    TimelineDisplayRow.layer(a, layerIndex: 0),
    TimelineDisplayRow.layer(b, layerIndex: 1),
  ];

  Future<void> pump(
    WidgetTester tester, {
    TimelineDragPreview? preview,
    Axis axis = Axis.horizontal,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 800,
          height: 800,
          child: Stack(
            fit: StackFit.expand,
            children: [
              TimelineCursorLayer(
                frameCursor: ValueNotifier<int>(0),
                rows: rows,
                edges: timelineRowEdgesOf(rows, metrics),
                activeLayer: ValueNotifier(a.id),
                currentRow: ValueNotifier<TimelineRowAddress?>(null),
                frameRangeSelection: ValueNotifier(
                  TimelineFrameRangeSelection(
                    layerId: a.id,
                    startIndex: 6,
                    endIndexExclusive: 10,
                    layerIds: [a.id, b.id],
                  ),
                ),
                dragPreview: ValueNotifier<TimelineDragPreview?>(preview),
                frameStartIndex: 0,
                frameEndIndexExclusive: 30,
                leadingFrameSpacerWidth: 0,
                metrics: metrics,
                crossAxisExtent: 2 * metrics.layerRowHeight,
                axis: axis,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  final cell = metrics.frameCellWidth;
  final row = metrics.layerRowHeight;
  Finder line(String key) => find.byKey(ValueKey<String>(key));

  /// A line [thick] on the edge of [frame], [across] (start, extent).
  Rect at(int frame, {required (double, double) across, required int thick}) =>
      Rect.fromLTWH(
        timelineFrameEdge(frame, cell) - thick / 2,
        across.$1,
        thick.toDouble(),
        across.$2,
      );

  /// [key]'s line: its rect from the layer's corner, laid with the frames
  /// along x, and its colour.
  ({Rect rect, Color color}) drawnLine(
    WidgetTester tester,
    String key, {
    Axis axis = Axis.horizontal,
  }) {
    final origin = tester.getTopLeft(find.byType(TimelineCursorLayer));
    final rect = tester.getRect(line(key)).shift(-origin);
    return (
      rect: axis == Axis.horizontal
          ? rect
          : Rect.fromLTWH(rect.top, rect.left, rect.height, rect.width),
      color: tester.widget<ColoredBox>(line(key)).color,
    );
  }

  testWidgets('the ends stand down the whole frame area, the end that meets '
      'its neighbour lit, and the row that meets short of it gets its own', (
    tester,
  ) async {
    await pump(tester, preview: landed);

    final start = drawnLine(tester, 'block-move-start');
    expect(start.rect, at(6, across: (0, 2 * row), thick: 1));
    expect(start.color, timelineSelectedFrameBorderColor);

    final end = drawnLine(tester, 'block-move-end');
    expect(end.rect, at(10, across: (0, 2 * row), thick: 2));
    expect(end.color, AppColors.snapLine);

    final touch = drawnLine(tester, 'block-move-touch-1-8');
    expect(touch.rect, at(8, across: (row, row), thick: 2));
    expect(touch.color, AppColors.snapLine);
  });

  testWidgets('on the x-sheet the frames run down, and the lines across', (
    tester,
  ) async {
    await pump(tester, preview: landed, axis: Axis.vertical);
    final end = drawnLine(tester, 'block-move-end', axis: Axis.vertical);
    expect(end.rect, at(10, across: (0, 2 * row), thick: 2));
  });

  testWidgets('⛔a block the move sent back to a row outside its band is '
      'not one it carries — it meets a neighbour there, and lights nothing', (
    tester,
  ) async {
    // Row a's a4 hops onto row b, where it lands on b4: b4 goes back to
    // row a, on its own frames, beside n2 — and the band is row b's alone.
    final hopRows = [
      TimelineDisplayRow.layer(drawn('a', {0: 'a4', 4: 'n2'}), layerIndex: 0),
      TimelineDisplayRow.layer(drawn('b', {0: 'b4'}), layerIndex: 1),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 800,
            child: Stack(
              fit: StackFit.expand,
              children: [
                TimelineCursorLayer(
                  frameCursor: ValueNotifier<int>(0),
                  rows: hopRows,
                  edges: timelineRowEdgesOf(hopRows, metrics),
                  activeLayer: ValueNotifier(b.id),
                  currentRow: ValueNotifier<TimelineRowAddress?>(null),
                  frameRangeSelection: ValueNotifier(
                    TimelineFrameRangeSelection(
                      layerId: b.id,
                      startIndex: 0,
                      endIndexExclusive: 4,
                    ),
                  ),
                  dragPreview: ValueNotifier<TimelineDragPreview?>(
                    BlockMoveDragPreview(
                      previewLayers: {
                        a.id: drawn('a', {0: 'b4', 4: 'n2'}),
                        b.id: drawn('b', {0: 'a4'}),
                      },
                    ),
                  ),
                  frameStartIndex: 0,
                  frameEndIndexExclusive: 30,
                  leadingFrameSpacerWidth: 0,
                  metrics: metrics,
                  crossAxisExtent: 2 * metrics.layerRowHeight,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(
      tester.widget<ColoredBox>(line('block-move-end')).color,
      timelineSelectedFrameBorderColor,
      reason: 'a4 meets nothing on row b',
    );
  });

  testWidgets('no drag in flight draws no ends', (tester) async {
    await pump(tester);
    expect(line('block-move-start'), findsNothing);
    expect(line('block-move-end'), findsNothing);
  });
}
