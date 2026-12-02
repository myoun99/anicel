import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart';
import 'package:anicel/src/ui/timeline/layer_plate_words.dart'
    show RenderLabelPlate;
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/widgets/row_plate.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️I-187 (유저 2026-12-01): 「레이어를 크게 펼쳐서 보는 버튼 … 위치는
/// 테이크랑 fx펼침의 사이」 — and 2026-12-02: 3배(84) (Q5), the controls on
/// the first line (Q3 R2: 「R1 컨트롤은 첫 줄 그대로」), and 「레이어를
/// 구분짓는 가로선을 제대로 영역 아래에 오게」 (Q3's memo).
void main() {
  tearDown(debugClearValueControlPointers);

  Project project() => Project(
    id: const ProjectId('big'),
    name: 'Big',
    createdAt: DateTime.utc(2026, 12, 2),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'V',
        cuts: [
          Cut(
            id: const CutId('c'),
            name: 'C',
            duration: 12,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              for (var i = 0; i < 5; i += 1)
                Layer(
                  id: LayerId('l$i'),
                  name: 'L$i',
                  frames: const [],
                  mark: const LayerMark(process: LayerProcess.layout),
                ),
            ],
          ),
        ],
      ),
    ],
  );

  Rect rectOf(WidgetTester tester, String name) =>
      tester.getRect(find.named(name));

  testWidgets('🚨the button stands the row three rows tall — its rail row, '
      'its cells and the rows under it all on the one ledger — its controls '
      'on the first line and its plate, the line under it, the whole row; '
      'and stands it back', (tester) async {
    final s = await pumpTimelineHost(
      tester,
      project(),
      surface: const Size(870, 446),
    );
    final small = rectOf(tester, 'timeline-layer-row-l3');
    final height = small.height;
    expect(height, timelineLayerRowHeight, reason: '⛔전제: a row at 1×');

    await tester.tap(find.named('timeline-big-row-l3'));
    await tester.pumpAndSettle();
    expect(s.railView.bigRowIds.value, {const LayerId('l3')});

    final row = rectOf(tester, 'timeline-layer-row-l3');
    expect(row.height, height * timelineBigRowRows);
    expect(rectOf(tester, 'timeline-row-l3-cells').height, row.height);
    expect(
      tester
          .widget<TimelineFrameCellsRow>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is TimelineFrameCellsRow &&
                  widget.layer.id == const LayerId('l3'),
            ),
          )
          .crossAxisExtent,
      row.height,
      reason: 'its blocks are drawn the whole row tall — not in a 28 slot '
          'with the rest of the row empty',
    );
    expect(
      rectOf(tester, 'timeline-layer-row-l2').top,
      row.bottom,
      reason: 'the row under it moved down by the two rows it grew',
    );
    final plate = tester.getRect(
      find.descendant(
        of: find.named('timeline-layer-row-l3'),
        matching: find.byType(RowPlate),
      ),
    );
    expect(
      plate,
      row,
      reason: 'the plate — and the line at its foot — stands the whole row',
    );
    final button = rectOf(tester, 'timeline-big-row-l3');
    expect(
      button.center.dy,
      closeTo(row.top + height / 2, 1),
      reason: 'the controls keep the first line, under the hand that pressed',
    );

    await tester.tap(find.named('timeline-big-row-l3'));
    await tester.pumpAndSettle();
    expect(s.railView.bigRowIds.value, isEmpty);
    expect(rectOf(tester, 'timeline-layer-row-l3').height, height);
  });

  testWidgets('🚨a big row\'s colour label stands the whole row in its own '
      'slot and writes its name out; a small row\'s keeps its line and its '
      'short name (I-187-Q7 memo 「띠는 레이어 길이만큼」, Q9 「줄이지 않은 '
      '이름」)', (tester) async {
    final s = await pumpTimelineHost(
      tester,
      project(),
      surface: const Size(870, 446),
    );
    const process = LayerProcess.layout;
    expect(
      layerStepLabel(process),
      isNot(layerStepAbbrev(process)),
      reason: '⛔전제: the name and its short form differ',
    );
    List<String> wordsOn(String row) => tester
        .renderObject<RenderLabelPlate>(
          find.descendant(
            of: find.named('timeline-layer-mark-$row'),
            matching: find.byType(LayerMarkPlate),
          ),
        )
        .words
        .map((word) => word.text)
        .toList();
    final smallMark = rectOf(tester, 'timeline-layer-mark-l3');
    expect(wordsOn('l3'), [layerStepAbbrev(process)]);

    s.railView.bigRowIds.value = {const LayerId('l3')};
    await tester.pumpAndSettle();

    final row = rectOf(tester, 'timeline-layer-row-l3');
    final mark = rectOf(tester, 'timeline-layer-mark-l3');
    expect(
      mark.left,
      smallMark.left,
      reason: 'it keeps its slot — nothing after it moves',
    );
    expect(mark.width, smallMark.width);
    expect(mark.top, closeTo(row.top, 1));
    expect(mark.bottom, closeTo(row.bottom, 1), reason: 'the whole row');
    expect(wordsOn('l3'), [layerStepLabel(process)]);
    expect(
      wordsOn('l2'),
      [layerStepAbbrev(process)],
      reason: 'a small row beside it keeps the short name',
    );
  });

  testWidgets('🚨the button is a swipe column: a drag down from it stands '
      'the rows it crosses (「버튼이면 다 가능하도록」)', (tester) async {
    final s = await pumpTimelineHost(
      tester,
      project(),
      surface: const Size(870, 446),
    );
    final start = tester.getCenter(find.named('timeline-big-row-l4'));
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 16));
    // Each row it stands grows under the finger, as a twirl's lanes slide
    // the rows down: the finger is walked to the next row's own middle.
    for (final next in ['l3', 'l2']) {
      final target = tester.getCenter(find.named('timeline-layer-row-$next'));
      await gesture.moveTo(Offset(start.dx, target.dy));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      s.railView.bigRowIds.value.length,
      greaterThan(1),
      reason: 'the swipe stood more than the row it started on',
    );
  });

  testWidgets('the sheet stands a big row as a column three columns wide',
      (tester) async {
    final s = await pumpTimelineHost(
      tester,
      project(),
      orientation: TimelineOrientation.vertical,
    );
    final width = rectOf(tester, 'xsheet-column-l3-cells').width;
    s.railView.bigRowIds.value = {const LayerId('l3')};
    await tester.pumpAndSettle();
    expect(
      rectOf(tester, 'xsheet-column-l3-cells').width,
      width * timelineBigRowRows,
    );
    expect(
      rectOf(tester, 'xsheet-layer-row-l3').width,
      width * timelineBigRowRows,
      reason: 'and its header stood up with it',
    );
  });
}
