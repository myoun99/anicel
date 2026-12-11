import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show
        endAcross,
        extentAlong,
        offsetAlong,
        partAcross,
        partAlong,
        startAcross;
import 'package:anicel/src/ui/timeline/timeline_frame_ruler_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_scrub.dart'
    show TimelineFrameScrubArea;
import 'package:anicel/src/ui/timeline/timeline_glyph_cache.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/timeline_ruler_playhead_writing.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️I-209 (유저 2026-12-09): 「조작감 개선 명목. 룰러에 호버하면 호버한곳
/// 초/코마 보여주고싶음. 현재 재생헤드의 숫자 보여주는 방식 그대로면될듯.
/// 강조색하고, 생략된곳이면 보여주고 이런거 통일적용. 그러고 룰러
/// 클릭시작해서 드래그할때는 같이 안따라옴. 마지막 클릭했던 자리에 이 호버
/// 텍스트표시가 남아있음. 이 카드는 클튜를 참고하고 생각한것임.」
///
/// The hover's pair is the playhead's writing at another frame, by the one
/// function ([timelineRulerPlayheadWriting]); the frame is the one scrub's
/// every ruler presses through — the timeline's across, the X-sheet's rail
/// down, the storyboard's.
void main() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF3F6E8C));

  TimelineRulerScale scaleOf({double cell = 24}) => TimelineRulerScale(
    axis: Axis.horizontal,
    frameStartIndex: 0,
    frameEndIndexExclusive: 120,
    playbackFrameCount: 120,
    leadingFrameSpacer: 0,
    crossExtent: 28,
    metrics: TimelineGridMetrics.defaults.copyWith(frameCellWidth: cell),
    colorScheme: scheme,
    face: const TextStyle(),
    numberType: TimelineFrameRulerPainter.numberType,
    secondsFontSize: 9,
  );

  String textOf(TimelineGlyphPlacement glyph) => glyph.painter.plainText;

  ({
    List<TimelineGlyphPlacement> pair,
    List<Rect> covered,
    List<TimelineGlyphPlacement> standing,
  })
  writing(TimelineRulerScale scale, int? frame, int? hover) =>
      timelineRulerPlayheadWriting(
        scale: scale,
        frame: frame,
        layout: TimelineFrameRulerPainter.glyphsAt,
        hover: hover,
      );

  group('the hover\'s pair', () {
    test('is the playhead\'s writing at its frame — bold, in the accent, '
        'where the strip writes nothing — before the playhead\'s', () {
      final scale = scaleOf(cell: 8);
      expect(
        TimelineFrameRulerPainter.glyphsAt(scale, 8, current: false),
        isEmpty,
        reason: '⛔premise: the strip leaves frame 9 unwritten',
      );

      final written = writing(scale, 90, 8);

      expect(written.pair.map(textOf), ['9', '0', '91', '3']);
      for (final glyph in written.pair.take(2)) {
        final style = glyph.painter.text!.style!;
        expect(style.fontWeight, FontWeight.w700);
        expect(style.color, scheme.primary);
      }
    });

    test('takes the strip\'s own writing under it down, whole, as the '
        'playhead\'s does', () {
      final scale = scaleOf(cell: 48);
      expect(scale.labelEveryFrames, 1, reason: '⛔premise: every frame');
      final own = TimelineFrameRulerPainter.glyphsAt(
        scale,
        60,
        current: false,
      ).singleWhere((glyph) => textOf(glyph) == '61').rect;

      final written = writing(scale, 10, 60);

      expect(written.covered, contains(own));
      expect(
        written.standing.map((glyph) => glyph.rect),
        isNot(contains(own)),
      );
    });

    test('stands down where it touches the playhead\'s — 「현재 인덱스 '
        '텍스트를 우선으로 표시」 (I-16)', () {
      final scale = scaleOf(cell: 8);
      final alone = writing(scale, 30, null).pair.map(textOf).toList();
      final beside = writing(scale, 30, 31).pair;
      expect(
        [
          for (final glyph in beside)
            for (final playhead in writing(scale, 30, null).pair)
              if (glyph != playhead && glyph.rect.overlaps(playhead.rect))
                textOf(glyph),
        ],
        isEmpty,
        reason: 'nothing written over the playhead\'s pair',
      );
      expect(beside.map(textOf).skip(beside.length - 2), alone);
    });

    test('at the playhead\'s own frame is the playhead\'s pair alone; with '
        'no playhead, it is written alone', () {
      final scale = scaleOf();
      expect(
        writing(scale, 30, 30).pair.map(textOf),
        writing(scale, 30, null).pair.map(textOf),
      );
      expect(writing(scale, null, 40).pair.map(textOf), ['41', '1']);
    });
  });

  group('on every ruler, a pointer hovering', () {
    // The press area each ruler stands in — the conte's carries no key of
    // its own: the area around its ruler — and the frame area under it.
    for (final (panel, host, strip, writingKey, axis, area, frames) in [
      (
        "the timeline's ruler",
        _Host.timeline,
        find.byKey(const ValueKey<String>('timeline-frame-ruler-scrub-area')),
        'timeline-ruler-playhead-writing',
        Axis.horizontal,
        find.byKey(const ValueKey<String>('timeline-frame-grid-area')),
        find.byKey(const ValueKey<String>('timeline-frame-scroll-viewport')),
      ),
      (
        "the x-sheet's rail",
        _Host.xsheet,
        find.byKey(const ValueKey<String>('xsheet-frame-rail-scrub-area')),
        'xsheet-rail-playhead-writing',
        Axis.vertical,
        find.byKey(const ValueKey<String>('xsheet-frame-vertical-viewport')),
        find.byKey(const ValueKey<String>('xsheet-frame-vertical-viewport')),
      ),
      (
        "the storyboard's ruler",
        _Host.storyboard,
        find
            .ancestor(
              of: find.byKey(const ValueKey<String>('storyboard-ruler')),
              matching: find.byType(TimelineFrameScrubArea),
            )
            .first,
        'timeline-ruler-playhead-writing',
        Axis.horizontal,
        find.byKey(
          const ValueKey<String>('storyboard-timeline-horizontal-viewport'),
        ),
        find.byKey(
          const ValueKey<String>('storyboard-timeline-horizontal-viewport'),
        ),
      ),
    ]) {

      TimelineRulerPlayheadWritingPainter painter(WidgetTester tester) =>
          tester
                  .widget<CustomPaint>(
                    find.descendant(
                      of: strip,
                      matching: find.byKey(ValueKey<String>(writingKey)),
                    ),
                  )
                  .painter!
              as TimelineRulerPlayheadWritingPainter;

      int? hovered(WidgetTester tester) => painter(tester).hover!.value;

      Future<void> open(WidgetTester tester) async {
        final session = EditorSessionManager(
          initialProject: createDefaultProject(),
        );
        addTearDown(session.dispose);
        session.repository.updateCutDuration(
          cutId: session.repository
              .requireProject()
              .tracks
              .first
              .cuts
              .first
              .id,
          duration: 200,
        );
        switch (host) {
          case _Host.timeline:
            await pumpTimelineHostOn(tester, session);
          case _Host.xsheet:
            await pumpTimelineHostOn(
              tester,
              session,
              surface: const Size(900, 1000),
              orientation: TimelineOrientation.vertical,
            );
          case _Host.storyboard:
            await pumpStoryboardHostOn(
              tester,
              session,
              surface: const Size(1400, 700),
            );
        }
        expect(
          extentAlong(axis, tester.getSize(strip)),
          greaterThan(300),
          reason: '⛔premise: room for the moves on the strip',
        );
      }

      /// [along] pixels on from the strip's middle, halfway across it.
      Offset at(WidgetTester tester, double along) {
        final middle = tester.getRect(strip).center;
        return offsetAlong(
          axis,
          along: partAlong(axis, middle) + along,
          across: partAcross(axis, middle),
        );
      }

      /// Off the frames: beside the strip, on the side away from the frame
      /// area — which hovers the frames too (I-211-Q1).
      Offset off(WidgetTester tester) {
        final rect = tester.getRect(strip);
        final framesAfter =
            partAcross(axis, tester.getRect(area).center) >
            partAcross(axis, rect.center);
        return offsetAlong(
          axis,
          along: partAlong(axis, rect.center),
          across: framesAfter
              ? startAcross(axis, rect) - 60
              : endAcross(axis, rect) + 60,
        );
      }

      /// Lets the ruler's double click give up on the last press (its
      /// window is the cells' one gate).
      Future<void> outlastTheDoubleClick(WidgetTester tester) =>
          tester.pump(const Duration(milliseconds: 500));

      testWidgets('$panel writes the frame it stands on; a press holds it '
          'there while the drag moves the playhead, and the next hover '
          'moves it again', (tester) async {
        await open(tester);
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: off(tester));
        addTearDown(mouse.removePointer);
        await tester.pump();
        expect(hovered(tester), isNull, reason: '⛔premise: none there');

        await mouse.moveTo(at(tester, -100));
        expect(
          tester
              .renderObject<RenderCustomPaint>(
                find.descendant(
                  of: strip,
                  matching: find.byKey(ValueKey<String>(writingKey)),
                ),
              )
              .debugNeedsPaint,
          isTrue,
          reason: 'the writing layer repaints as the hover moves',
        );
        await tester.pump();
        final pressedAt = hovered(tester);
        expect(pressedAt, isNotNull);
        expect(painter(tester).writtenHover(), pressedAt);
        expect(
          painter(tester).writtenFrame(),
          isNot(pressedAt),
          reason: '⛔premise: the playhead elsewhere',
        );

        await mouse.down(at(tester, -100));
        await tester.pump();
        expect(painter(tester).writtenFrame(), pressedAt, reason: 'scrubbed');
        expect(
          painter(tester).writtenHover(),
          isNull,
          reason: "the playhead's own frame: its pair is written there",
        );
        await mouse.moveTo(at(tester, 100));
        await tester.pump();
        expect(
          painter(tester).writtenFrame(),
          isNot(pressedAt),
          reason: '⛔premise: the drag moved the playhead',
        );
        expect(hovered(tester), pressedAt, reason: '「같이 안따라옴」');
        expect(painter(tester).writtenHover(), pressedAt);

        await mouse.up();
        await tester.pump();
        expect(hovered(tester), pressedAt, reason: '「마지막 클릭했던 자리에」');

        await mouse.moveTo(at(tester, 0));
        await tester.pump();
        expect(hovered(tester), allOf(isNotNull, isNot(pressedAt)));

        await mouse.moveTo(off(tester));
        await tester.pump();
        expect(hovered(tester), isNull, reason: 'it left the frames');
        expect(painter(tester).writtenHover(), isNull);
        await outlastTheDoubleClick(tester);
      });

      // 🗣️I-211-Q1 (유저 2026-12-10): 「프레임영역에 호버해도(빈칸이든
      // 블록이든) 이번에 만든 룰러 호버 시각적피드백 적용하도록. 즉 프레임쪽
      // 빈칸 호버해도 그 위치의 룰러쪽의 숫자 강조색됨. 법통일해서」.
      testWidgets('$panel writes the frame a pointer hovers over the frame '
          'area too — the ruler\'s and the area\'s one hover', (tester) async {
        await open(tester);
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: const Offset(-10, -10));
        addTearDown(mouse.removePointer);
        // Over the first row, as far along the area as its middle.
        final rect = tester.getRect(area);
        Offset over(double along) => offsetAlong(
          axis,
          along: partAlong(axis, rect.center) + along,
          across: startAcross(axis, rect) + 8,
        );

        await mouse.moveTo(over(-100));
        await tester.pump();
        final first = hovered(tester);
        expect(first, isNotNull);
        expect(painter(tester).writtenHover(), first);

        await mouse.moveTo(over(100));
        await tester.pump();
        expect(hovered(tester), allOf(isNotNull, greaterThan(first!)));

        await mouse.moveTo(const Offset(-10, -10));
        await tester.pump();
        expect(hovered(tester), isNull, reason: 'it left the frames');
      });

      // 🗣️F-701 (유저 2026-12-12): 「규칙 나눠서 룰러 드래그중엔 지금처럼
      // 강조텍스트 누른자리 멈추고, 프레임쪽 드래그(선택범위 작동)이면
      // 호버색이랑 강조텍스트 움직이도록」.
      testWidgets('$panel: a drag begun on the frame area takes the hover '
          'along with the hand — over the area, along the ruler, and off '
          'the frames; a finger\'s writes none', (tester) async {
        await open(tester);
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: const Offset(-10, -10));
        addTearDown(mouse.removePointer);
        final rect = tester.getRect(area);
        Offset over(double along) => offsetAlong(
          axis,
          along: partAlong(axis, rect.center) + along,
          across: startAcross(axis, rect) + 8,
        );
        await mouse.moveTo(over(-100));
        await tester.pump();
        final pressedAt = hovered(tester);
        expect(pressedAt, isNotNull, reason: '⛔premise');

        await mouse.down(over(-100));
        await tester.pump();
        await mouse.moveTo(over(100));
        await tester.pump();
        final dragged = hovered(tester);
        expect(
          dragged,
          allOf(isNotNull, greaterThan(pressedAt!)),
          reason: '「호버색이랑 강조텍스트 움직이도록」',
        );
        expect(painter(tester).writtenHover(), dragged);

        await mouse.moveTo(at(tester, -100));
        await tester.pump();
        final onTheRuler = hovered(tester);
        expect(onTheRuler, isNotNull, reason: 'the hand is on the ruler');
        await mouse.moveTo(at(tester, 100));
        await tester.pump();
        expect(
          hovered(tester),
          allOf(isNotNull, greaterThan(onTheRuler!)),
          reason: 'the hand is followed, wherever the drag takes it',
        );

        await mouse.moveTo(off(tester));
        await tester.pump();
        expect(hovered(tester), isNull, reason: 'off the frames, none');
        await mouse.moveTo(off(tester) + const Offset(4, 4));
        await tester.pump();
        expect(
          hovered(tester),
          isNull,
          reason: 'and none while the hand moves on off them',
        );
        await mouse.up();
        await tester.pump();
        expect(hovered(tester), isNull);

        await outlastTheDoubleClick(tester);
        final finger = await tester.startGesture(over(-100));
        await finger.moveTo(over(100));
        await tester.pump();
        expect(hovered(tester), isNull, reason: 'a finger does not hover');
        await finger.up();
        await outlastTheDoubleClick(tester);
      });

      testWidgets('$panel: over frames scrolled before the pointer came, the '
          'frame area names the frame the ruler names at the same place', (
        tester,
      ) async {
        await open(tester);
        final scroll = tester.state<ScrollableState>(
          find.descendant(of: frames, matching: find.byType(Scrollable)).first,
        );
        scroll.position.jumpTo(scroll.position.pixels + 120);
        await tester.pump();
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: const Offset(-10, -10));
        addTearDown(mouse.removePointer);
        final along = partAlong(axis, tester.getRect(area).center);
        await mouse.moveTo(
          offsetAlong(
            axis,
            along: along,
            across: startAcross(axis, tester.getRect(area)) + 8,
          ),
        );
        await tester.pump();
        final onTheArea = hovered(tester);
        await mouse.moveTo(
          offsetAlong(
            axis,
            along: along,
            across: partAcross(axis, tester.getRect(strip).center),
          ),
        );
        await tester.pump();
        expect(onTheArea, allOf(isNotNull, hovered(tester)));
      });

      testWidgets('$panel: the frames scrolled under a still pointer on it, '
          'the frame it writes follows — with no move of the mouse', (
        tester,
      ) async {
        await open(tester);
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: off(tester));
        addTearDown(mouse.removePointer);
        await mouse.moveTo(at(tester, -100));
        await tester.pump();
        final before = hovered(tester);
        expect(before, isNotNull, reason: '⛔premise');

        final scroll = tester.state<ScrollableState>(
          find.descendant(of: frames, matching: find.byType(Scrollable)).first,
        );
        scroll.position.jumpTo(scroll.position.pixels + 120);
        await tester.pump();
        expect(hovered(tester), greaterThan(before!));
        expect(painter(tester).writtenHover(), hovered(tester));
      });

      testWidgets('$panel: a press let go off the frames takes the hover '
          'with it; a finger writes none', (tester) async {
        await open(tester);
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: at(tester, -104));
        addTearDown(mouse.removePointer);
        await mouse.moveTo(at(tester, -100));
        await tester.pump();
        expect(hovered(tester), isNotNull, reason: '⛔premise');

        await mouse.down(at(tester, -100));
        await tester.pump();
        await mouse.moveTo(off(tester));
        await tester.pump();
        final held = hovered(tester);
        expect(held, isNotNull, reason: 'held while pressed');
        await mouse.moveTo(at(tester, 60));
        await tester.pump();
        expect(hovered(tester), held, reason: 'back on the strip, still held');
        await mouse.moveTo(off(tester));
        await tester.pump();
        await mouse.up();
        await tester.pump();
        expect(hovered(tester), isNull);

        await outlastTheDoubleClick(tester);
        await tester.tapAt(at(tester, 100));
        await tester.pump();
        expect(hovered(tester), isNull, reason: 'a finger does not hover');
        await outlastTheDoubleClick(tester);
      });
    }
  });
}

/// Where a ruler stands: the timeline's tab across or turned to the
/// X-sheet, or the conte's.
enum _Host { timeline, xsheet, storyboard }
