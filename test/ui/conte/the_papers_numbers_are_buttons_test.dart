import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart' as film;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineStandingWashColor;
import 'package:anicel/src/ui/widgets/hover_wash.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint, RendererBinding;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_conte_paper.dart';
import '../../helpers/a_conte_with_words.dart';
import '../../helpers/frame_census.dart';

/// 🗣️F-756 (유저 2026-12-30): 「컷번호쪽을 제대로 버튼처럼 … 평소엔 지금이랑
/// 똑같은데 호버하면 버튼모양대로 뭔가 반투명한 바탕이 되고 커서도 손가락커서
/// … 버튼은 제대로 컷번호만 버튼으로. 초수변경도 똑같음 … 제대로 둘이 버튼
/// 나누게 … 대사나 내용쪽도 호버시 뭔가 바탕색 … 제대로 층 나눠서」.
///
/// The film: a of two panels [0, 4) and [4, 8), c [8, 16) of one, d [16, 24)
/// with no conte ([aConteWithWords]) — four rows; one line of dialogue, over
/// a's second panel.
void main() {
  Project withALine() {
    final base = aConteWithWords();
    return base.copyWith(
      tracks: [
        base.tracks.single.copyWith(
          seLayers: [
            film.Layer(
              id: const LayerId('se'),
              name: 'S1',
              kind: LayerKind.se,
              frames: [
                Frame(id: const FrameId('line'), duration: 1, name: 'はい'),
              ],
              timeline: {
                5: const TimelineExposure.drawing(FrameId('line'), length: 2),
              },
            ),
          ],
        ),
      ],
    );
  }

  Future<TestGesture> aMouse(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await tester.pump();
    return mouse;
  }

  /// What the page's hover layers show, each on the screen.
  List<Wash> washed(WidgetTester tester) => [
    for (final element in find.byType(HoverWash<String>).evaluate())
      if (element.widget case HoverWash<String>(
        :final hover,
        :final washOf,
      ))
        if (hover.value case final at?)
          if (washOf(at) case final wash?)
            (
              rect: wash.rect.shift(
                (element.findRenderObject()! as RenderBox).localToGlobal(
                  Offset.zero,
                ),
              ),
              decoration: wash.decoration,
            ),
  ];

  MouseCursor? cursorOf(WidgetTester tester) => RendererBinding
      .instance
      .mouseTracker
      .debugDeviceActiveCursor(1);

  const buttons = [
    'conte-name-of-a-0',
    'conte-panel-length-of-a-0',
    'conte-panel-length-of-a-1',
    'conte-cut-length-of-a-1',
    'conte-cut-length-of-c-0',
  ];

  testWidgets('🎯at rest the paper wears nothing; a number hovered wears the '
      'lift in a button\'s shape and the finger, and nothing once left', (
    tester,
  ) async {
    await pumpContePaper(tester);
    final mouse = await aMouse(tester);
    expect(washed(tester), isEmpty);

    for (final button in buttons) {
      final box = tester.getRect(keyed(button));
      await mouse.moveTo(box.center);
      await tester.pump();
      final wash = washed(tester).single;
      expect(wash.rect, rectMoreOrLessEquals(box, epsilon: 0.01));
      final look = wash.decoration as ShapeDecoration;
      expect(look.color, hoverLiftOf(Colors.black));
      expect(look.shape, isA<RoundedSuperellipseBorder>());
      expect(cursorOf(tester), SystemMouseCursors.click, reason: button);
      expect(tester.takeException(), isNull, reason: 'it paints');

      await mouse.moveTo(box.bottomCenter + const Offset(0, 4));
      await tester.pump();
      if (button != 'conte-panel-length-of-a-1') {
        expect(washed(tester), isEmpty, reason: 'under $button');
        expect(cursorOf(tester), isNot(SystemMouseCursors.click));
      }
    }
  });

  testWidgets('a button is as large as its words: no box of the paper, and '
      'the last panel\'s two meet between them', (tester) async {
    final (_, page) = await pumpContePaper(tester);
    final m = page.metrics;
    for (final button in buttons) {
      final box = tester.getSize(keyed(button));
      expect(box.height, lessThan(m.rowHeight * 0.15), reason: button);
      expect(box.width, lessThan(m.cutColumnWidth), reason: button);
    }
    final panel = tester.getRect(keyed('conte-panel-length-of-a-1'));
    final cut = tester.getRect(keyed('conte-cut-length-of-a-1'));
    expect(panel.bottom, moreOrLessEquals(cut.top));
  });

  // 「지금 컷번호쪽 제대로 클릭한게아니라 아래쪽 멀리 클릭해도
  // 컷번호변경뜨는데」 — what lies round a number goes to its cell (F-753).
  testWidgets('🎯a press beside a number opens nothing and goes to the cell', (
    tester,
  ) async {
    final (s, page) = await pumpContePaper(tester);
    final m = page.metrics;
    final name = (m.cutColumnLeft + m.cutColumnRight) / 2;
    final time = (m.timeLeft + m.bodyRight) / 2;
    for (final at in [
      Offset(name, m.rowTop(2) + m.rowHeight * 0.25),
      Offset(time, m.rowTop(2) + m.rowHeight * 0.2),
      Offset(time, m.rowTop(2) + m.rowHeight * 0.75),
    ]) {
      s.selectCut(const CutId('d'));
      await tester.pumpAndSettle();
      await pressPaper(tester, at);
      expect(find.byType(Dialog), findsNothing);
      expect(keyed('rename-cut-text-field'), findsNothing);
      expect(s.activeCutOrNull?.id, const CutId('c'), reason: '$at');
    }
  });

  for (final kind in [
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.touch,
  ]) {
    testWidgets('a ${kind.name} pressed on a number and let go off it is '
        'nobody\'s: no window, no cell, and the paper does not move', (
      tester,
    ) async {
      final (s, _) = await pumpContePaper(tester);
      final stoodIn = s.activeCutOrNull?.id;
      final number = keyed('conte-cut-length-of-c-0');
      Future<void> dragFrom(Offset from) async {
        final hand = await tester.startGesture(from, kind: kind);
        for (var step = 0; step < 8; step += 1) {
          // Down: the page stands at the book's end, where the paper goes no
          // further up.
          await hand.moveBy(const Offset(-20, 10));
          await tester.pump();
        }
        await hand.up();
        await tester.pumpAndSettle();
      }

      final box = tester.getRect(number);
      await dragFrom(box.center);
      expect(find.byType(Dialog), findsNothing);
      expect(s.activeCutOrNull?.id, stoodIn);
      expect(tester.getRect(number), box);

      await dragFrom(tester.getCenter(keyed('conte-action-edit-c-0')));
      expect(
        tester.getRect(number).topLeft,
        isNot(box.topLeft),
        reason: '⛔premise: from a cell the same drag moves the paper',
      );
    });
  }

  // The control law measures no distance: a button is let go inside it or
  // out of it, however far the hand went between.
  testWidgets('a hand that goes from one end of a number to the other and '
      'lets go on it has pressed it', (tester) async {
    await pumpContePaper(tester, zoom: 3);
    final box = tester.getRect(keyed('conte-name-of-a-0'));
    expect(
      box.width - 4,
      greaterThan(kTouchSlop),
      reason: '⛔premise: further than a cell of the paper keeps a press',
    );
    final hand = await tester.startGesture(
      box.centerLeft + const Offset(2, 0),
      kind: PointerDeviceKind.mouse,
    );
    await hand.moveTo(box.centerRight - const Offset(2, 0));
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();
    expect(keyed('rename-cut-text-field'), findsOneWidget);
  });

  testWidgets('🎯a cell of words hovered wears the frame area\'s hover: a '
      'block\'s where one stands, the lift where none does', (tester) async {
    await pumpContePaper(tester, film: withALine());
    final mouse = await aMouse(tester);
    for (final (cell, block) in [
      ('conte-dialogue-0-of-a-0', false),
      ('conte-dialogue-0-of-a-1', true),
      ('conte-action-edit-a-0', true),
      ('conte-action-edit-d-0', false),
    ]) {
      final box = tester.getRect(keyed(cell));
      await mouse.moveTo(box.center);
      await tester.pump();
      final wash = washed(tester).single;
      expect(wash.rect, rectMoreOrLessEquals(box, epsilon: 0.01));
      expect(
        wash.decoration,
        BoxDecoration(
          color: block ? timelineStandingWashColor : hoverLiftOf(Colors.black),
        ),
        reason: cell,
      );
    }
  });

  testWidgets('🚨a pointer crossing the paper paints the hover\'s layer '
      'alone, and builds nothing', (tester) async {
    await pumpContePaper(tester, film: withALine());
    final mouse = await aMouse(tester);
    await mouse.moveTo(tester.getCenter(keyed('conte-dialogue-0-of-a-0')));
    await tester.pump();
    for (final next in [
      'conte-dialogue-0-of-a-1',
      'conte-name-of-a-0',
      'conte-action-edit-a-0',
    ]) {
      final to = tester.getCenter(keyed(next));
      // Heard at once and drawn by the frame the census pumps.
      await mouse.moveTo(to);
      final census = await frameCensus(tester, () {});
      expect(census.rebuilt, isEmpty);
      final painters = census.painted.whereType<RenderCustomPaint>();
      expect(painters, isNotEmpty, reason: '⛔premise: the wash moved');
      for (final paint in painters) {
        expect('${paint.painter.runtimeType}', startsWith('_HoverWashPainter'));
      }
    }
  });

  testWidgets('words being typed leave no hover behind them', (tester) async {
    await pumpContePaper(tester);
    final mouse = await aMouse(tester);
    final box = tester.getRect(keyed('conte-action-edit-a-0'));
    await mouse.moveTo(box.center);
    await tester.pump();
    expect(washed(tester), hasLength(1), reason: '⛔premise');
    await mouse.down(box.center);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(keyed('conte-action-field'), findsOneWidget);
    expect(washed(tester), isEmpty);

    await mouse.moveTo(tester.getCenter(keyed('conte-action-edit-barrier')));
    await mouse.down(tester.getCenter(keyed('conte-action-edit-barrier')));
    await mouse.up();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(keyed('conte-action-field'), findsNothing);
    expect(washed(tester), isEmpty);
  });

  testWidgets('with the brush on the paper is the pen\'s: nothing is '
      'hovered', (tester) async {
    await pumpContePaper(tester, brush: true, film: withALine());
    final mouse = await aMouse(tester);
    for (final place in [...buttons, 'conte-dialogue-0-of-a-1']) {
      await mouse.moveTo(tester.getCenter(keyed(place)));
      await tester.pump();
      expect(washed(tester), isEmpty, reason: place);
    }
  });
}
