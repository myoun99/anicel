import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show
        RenderCustomPaint,
        RenderObject,
        debugOnProfilePaint,
        debugProfilePaintsEnabled;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_cut_blocks_painter.dart'
    show StoryboardCutBlocksPainter;
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineHoverLift, timelineStandingWashColor;
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart'
    show TimelineFrameAxisBox;
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_hover.dart';
import 'package:anicel/src/ui/timeline/timeline_ruler_playhead_writing.dart';
import 'package:anicel/src/ui/widgets/hover_wash.dart' show Wash;

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';
import '../storyboard_cut_block_probe.dart';

/// 🗣️I-211 (유저 2026-12-10): 「프레임 영역의 한 칸에도 호버시 강조색칠하는건
/// 어떻지? 무거워지나?」 — and its Q1's answer: the block under the pointer
/// wears what the block you stand on wears, a cell with none the hover's
/// lift (「아까 호버는 프레임영역의 빈 칸 칠하는것도 물론 있어야해.」), the
/// ruler writes the frame either way, and where you stand nothing doubles.
///
/// 🚨A HOVER MOVES NO BUILD (`HeldHover`): it repaints the layers that draw
/// it and nothing else. 🔬The census this pins: a ruler hover crossing a
/// frame built nothing and painted its writing alone; a conte cut block's,
/// heard by a builder, built the block's buttons again and painted 26
/// render objects of its row.
void main() {
  /// What [move] built and painted, the frame it lands in.
  Future<({List<Widget> rebuilt, List<RenderObject> painted})> census(
    WidgetTester tester,
    Future<void> Function() move,
  ) async {
    final rebuilt = <Widget>[];
    final painted = <RenderObject>[];
    debugOnRebuildDirtyWidget = (element, _) => rebuilt.add(element.widget);
    debugOnProfilePaint = painted.add;
    debugProfilePaintsEnabled = true;
    try {
      await move();
      await tester.pump();
    } finally {
      debugProfilePaintsEnabled = false;
      debugOnProfilePaint = null;
      debugOnRebuildDirtyWidget = null;
    }
    return (rebuilt: rebuilt, painted: painted);
  }

  /// The painters of what [painted] holds — the layers that drew again.
  List<CustomPainter> paintersOf(List<RenderObject> painted) => [
    for (final paint in painted.whereType<RenderCustomPaint>()) ...[
      ?paint.painter,
      ?paint.foregroundPainter,
    ],
  ];

  bool isHoverWash(CustomPainter painter) =>
      '${painter.runtimeType}'.startsWith('_HoverWashPainter');

  testWidgets('🚨built again with its host, the wash is found once', (
    tester,
  ) async {
    final hover = ValueNotifier<TimelineFrameHover?>(
      const (row: null, frame: 3),
    );
    addTearDown(hover.dispose);
    var found = 0;
    Future<void> pump() => tester.pumpWidget(
      TimelineHoverWash(
        hover: hover,
        washOf: (_) {
          found += 1;
          return null;
        },
      ),
    );
    await pump();
    expect(found, greaterThan(0), reason: '⛔전제: asked as it is painted');

    found = 0;
    await pump();

    expect(found, 1);
  });

  group('over the timeline\'s frames', () {
    late EditorSessionManager session;
    late Layer row;
    late Rect rowRect;
    late double cell;

    Future<void> open(WidgetTester tester) async {
      session = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(session.dispose);
      // A row born with its first cel — a block over frame 0 — and stood on
      // elsewhere: the playhead at frame 5, on an empty cell of it.
      session.layerStack.addLayerOfKind(LayerKind.animation);
      row = session.activeLayer!;
      session.selectFrameIndex(5);
      await pumpTimelineHostOn(tester, session);
      final cells = find.byWidgetPredicate(
        (widget) => widget is TimelineFrameCellsRow && widget.layer.id == row.id,
      );
      rowRect = tester.getRect(cells);
      cell = tester
          .widget<TimelineFrameAxisBox>(
            find.descendant(
              of: cells,
              matching: find.byType(TimelineFrameAxisBox),
            ),
          )
          .geometry
          .value
          .frameCellExtent;
    }

    Offset on(int frame) =>
        rowRect.topLeft + Offset(cell * (frame + 0.5), rowRect.height / 2);

    TimelineHoverWash hoverWash(WidgetTester tester) =>
        tester.widget<TimelineHoverWash>(find.byType(TimelineHoverWash));

    Wash? washed(WidgetTester tester) {
      final wash = hoverWash(tester);
      final at = wash.hover.value;
      return at == null ? null : wash.washOf(at);
    }

    int? rulerHover(WidgetTester tester) =>
        (tester
                    .widget<CustomPaint>(
                      find.byKey(
                        const ValueKey<String>(
                          'timeline-ruler-playhead-writing',
                        ),
                      ),
                    )
                    .painter!
                as TimelineRulerPlayheadWritingPainter)
            .hover!
            .value;

    testWidgets('🚨a block wears the standing wash, an empty cell the '
        'hover\'s lift, the cell you stand on nothing more — and the ruler '
        'writes the frame of each', (tester) async {
      await open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: rowRect.bottomRight + const Offset(0, 400));
      await tester.pump();
      expect(washed(tester), isNull, reason: '⛔전제: no pointer, no wash');

      await mouse.moveTo(on(0));
      await tester.pump();
      expect(
        hoverWash(tester).hover.value,
        (frame: 0, row: LayerRowAddress(row.id)),
      );
      expect(rulerHover(tester), 0, reason: '「그 위치의 룰러쪽의 숫자」');
      final block = washed(tester)!;
      final blockLook = block.decoration as BoxDecoration;
      expect(blockLook.color, timelineStandingWashColor);
      expect(
        blockLook.borderRadius,
        isNot(BorderRadius.zero),
        reason: 'the block\'s corner, as the stood block wears it',
      );
      // On the device grid: a frame's edges land on whole pixels.
      expect(block.rect.left, moreOrLessEquals(0, epsilon: 1));
      expect(block.rect.width, moreOrLessEquals(cell, epsilon: 1));

      await mouse.moveTo(on(3));
      await tester.pump();
      expect(rulerHover(tester), 3);
      final empty = washed(tester)!;
      final emptyLook = empty.decoration as BoxDecoration;
      expect(
        emptyLook.color,
        timelineHoverLift(Theme.of(tester.element(find.byType(TimelineHoverWash))).colorScheme),
      );
      expect(emptyLook.borderRadius, isNull, reason: 'a cell is square');
      expect(empty.rect.left, moreOrLessEquals(cell * 3, epsilon: 1));
      expect(empty.rect.width, moreOrLessEquals(cell, epsilon: 1));

      await mouse.moveTo(on(5));
      await tester.pump();
      expect(rulerHover(tester), 5);
      expect(washed(tester), isNull, reason: '「서있는곳이면 … 중첩안됨」');

      await mouse.moveTo(rowRect.bottomRight + const Offset(0, 400));
      await tester.pump();
      expect(hoverWash(tester).hover.value, isNull);
      expect(rulerHover(tester), isNull);
    });

    testWidgets('🚨the frames scrolled under a still pointer: the hover asks '
        'again where it stands, with no move of the mouse', (tester) async {
      await open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: rowRect.bottomRight + const Offset(0, 400));
      await mouse.moveTo(on(3));
      await tester.pump();
      expect(rulerHover(tester), 3, reason: '⛔전제');

      final frames = tester.state<ScrollableState>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
          matching: find.byType(Scrollable),
        ).first,
      );
      frames.position.jumpTo(cell * 2);
      await tester.pump();
      expect(rulerHover(tester), 5, reason: 'two frames slid under it');
      expect(hoverWash(tester).hover.value?.frame, 5);
    });

    testWidgets('🚨the playhead moving under a still hover — a playing tick '
        '— paints no hover wash again', (tester) async {
      await open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: rowRect.bottomRight + const Offset(0, 400));
      await mouse.moveTo(on(3));
      await tester.pump();
      expect(washed(tester), isNotNull, reason: '⛔전제: a wash shown');

      final tick = await census(tester, () async => session.selectFrameIndex(7));
      expect(
        tick.painted,
        isNotEmpty,
        reason: '⛔전제: the playhead\'s frame painted',
      );
      expect(paintersOf(tick.painted).where(isHoverWash), isEmpty);
    });

    testWidgets('🚨the rows laid anew under a still pointer: the hover asks '
        'again which row it stands on', (tester) async {
      await open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: rowRect.bottomRight + const Offset(0, 400));
      await mouse.moveTo(on(3));
      await tester.pump();
      expect(hoverWash(tester).hover.value?.row, LayerRowAddress(row.id));

      session.layerStack.addLayerOfKind(LayerKind.animation);
      await tester.pump();
      final under = find
          .byType(TimelineFrameCellsRow)
          .evaluate()
          .where((element) {
            final box = element.renderObject! as RenderBox;
            return (box.localToGlobal(Offset.zero) & box.size).contains(on(3));
          })
          .map((element) => (element.widget as TimelineFrameCellsRow).layer.id)
          .single;
      expect(under, isNot(row.id), reason: '⛔전제: another row there now');
      expect(hoverWash(tester).hover.value?.row, LayerRowAddress(under));
    });

    testWidgets('🚨crossing a frame builds nothing, and paints its wash and '
        'the ruler\'s writing alone; crossing a row in the same frame leaves '
        'the ruler be', (tester) async {
      await open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: rowRect.bottomRight + const Offset(0, 400));
      await mouse.moveTo(on(2));
      await tester.pump();

      final frame = await census(tester, () => mouse.moveTo(on(3)));
      expect(frame.rebuilt, isEmpty);
      final painters = paintersOf(frame.painted);
      expect(painters.where(isHoverWash), isNotEmpty, reason: '⛔전제: seen');
      expect(
        painters.whereType<TimelineRulerPlayheadWritingPainter>(),
        isNotEmpty,
        reason: '⛔전제: the ruler writes the new frame',
      );
      expect(
        painters.where(
          (painter) =>
              !isHoverWash(painter) &&
              painter is! TimelineRulerPlayheadWritingPainter,
        ),
        isEmpty,
        reason: 'no row, no panel drew again',
      );

      final other = tester
          .getRect(
            find.byWidgetPredicate(
              (widget) =>
                  widget is TimelineFrameCellsRow && widget.layer.id != row.id,
            ).first,
          )
          .center;
      final across = await census(
        tester,
        () => mouse.moveTo(Offset(on(3).dx, other.dy)),
      );
      expect(across.rebuilt, isEmpty);
      expect(
        paintersOf(across.painted).whereType<TimelineRulerPlayheadWritingPainter>(),
        isEmpty,
        reason: 'the same frame: nothing of the ruler moved',
      );
    });
  });

  testWidgets('🚨over the conte\'s cut row: entering a cut builds nothing, '
      'and a frame crossed inside it leaves the cut row\'s paint be', (
    tester,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await pumpStoryboardHostOn(tester, s, pixelsPerFrame: 12);
    final cut = s.requireActiveCut.id.value;
    final block = cutBlockScreenRect(tester, cut);
    expect(block.width, greaterThan(48), reason: '⛔전제: frames to cross');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: block.bottomRight + const Offset(0, 300));
    await tester.pump();

    final enter = await census(tester, () => mouse.moveTo(block.center));
    expect(enter.rebuilt, isEmpty, reason: 'the link buttons stand still');
    expect(
      find
          .byType(TimelineHoverWash)
          .evaluate()
          .map((element) => (element.widget as TimelineHoverWash).hover.value)
          .any((at) => at?.row is TrackRowAddress),
      isTrue,
      reason: '⛔전제: the hover is on the cut row',
    );
    expect(
      paintersOf(enter.painted).whereType<StoryboardCutBlocksPainter>(),
      isEmpty,
      reason: 'its wash lies over the row (F-657-Q2): the blocks hear no '
          'hover',
    );

    final inside = await census(
      tester,
      () => mouse.moveTo(block.center + const Offset(12, 0)),
    );
    expect(inside.rebuilt, isEmpty);
    expect(
      paintersOf(inside.painted).whereType<StoryboardCutBlocksPainter>(),
      isEmpty,
      reason: 'the same cut: its blocks hear no frame of the hover',
    );
  });
}
