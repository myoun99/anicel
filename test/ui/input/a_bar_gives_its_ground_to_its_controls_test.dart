import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/main.dart';
import 'package:anicel/src/ui/canvas/canvas_capsule.dart';
import 'package:anicel/src/ui/input/press_strip.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_command_bar.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/command_pill.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';
import 'package:anicel/src/ui/widgets/page_turn_bar.dart';
import 'package:anicel/src/ui/widgets/transport_bar.dart';

/// 🗣️F-748 (유저 2026-12-23, on an iPad): 「캔버스 알약 줌 확대/축소를
/// 연타하면 제대로 바로바로 반응안하고 씹히거나 느리게 반응할때가있음 …
/// 다양하게 확인」. A small button took a press within its own box and none
/// past it, and the bar's ground round it swallowed the press.
///
/// ⇒ [PressStrip]: the ground of a bar of controls is its controls', the
/// whole height of it, half way to a neighbour — and what it draws stands
/// where it stood.
void main() {
  Finder key(String value) => find.byKey(ValueKey<String>(value));

  group('a bar 40 tall of two buttons 20 across and a number', () {
    late List<String> said;

    Widget button(String name, {bool live = true}) => AppIconButton(
      keyValue: name,
      tooltip: name,
      icon: const Icon(Icons.add),
      size: const AppIconButtonBox(width: 20, height: 20, iconSize: 14),
      onPressed: live ? () => said.add(name) : null,
    );

    /// The bar, its top left at (100, 100): `a` at 10..30, `b` at 50..70, the
    /// dead one at 74..94, the number from 194 — each in the middle of its
    /// height.
    Future<void> pump(WidgetTester tester) {
      said = [];
      return tester.pumpWidget(
        MaterialApp(
          home: Stack(
            children: [
              Positioned(
                left: 100,
                top: 100,
                width: 400,
                height: 40,
                child: PressStrip(
                  child: Row(
                    children: [
                      const SizedBox(width: 10),
                      button('a'),
                      const SizedBox(width: 20),
                      button('b'),
                      const SizedBox(width: 4),
                      button('dead', live: false),
                      const SizedBox(width: 100),
                      DragValueLabel(
                        keyValue: 'number',
                        text: '5',
                        width: 40,
                        onDragDelta: (units) => said.add('moved $units'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    /// A press at [down] of the bar let go at [up].
    Future<List<String>> pressed(
      WidgetTester tester,
      Offset down, {
      Offset? up,
      PointerDeviceKind kind = PointerDeviceKind.touch,
    }) async {
      said.clear();
      const origin = Offset(100, 100);
      final gesture = await tester.startGesture(origin + down, kind: kind);
      if (up != null) {
        await gesture.moveTo(origin + up);
      }
      await gesture.up();
      await tester.pump();
      return [...said];
    }

    testWidgets('gives a press above, below and beside a button to it — and '
        'between two, to the nearer', (tester) async {
      await pump(tester);
      expect(tester.getRect(key('a')), const Rect.fromLTWH(110, 110, 20, 20));
      for (final kind in PointerDeviceKind.values.where(
        (kind) => kind != PointerDeviceKind.trackpad,
      )) {
        for (final (at, button) in const [
          (Offset(20, 20), 'a'),
          (Offset(20, 0), 'a'),
          (Offset(20, 39), 'a'),
          (Offset.zero, 'a'),
          (Offset(39, 20), 'a'),
          (Offset(41, 20), 'b'),
          (Offset(41, 39), 'b'),
          (Offset(60, 1), 'b'),
        ]) {
          expect(
            await pressed(tester, at, kind: kind),
            [button],
            reason: 'a ${kind.name} at $at',
          );
        }
      }
    });

    testWidgets('gives a dead button its own: its neighbour does not answer '
        'for it', (tester) async {
      await pump(tester);
      expect(await pressed(tester, const Offset(84, 2)), isEmpty);
      expect(await pressed(tester, const Offset(73, 20)), isEmpty);
      expect(await pressed(tester, const Offset(71, 20)), ['b']);
    });

    testWidgets('gives nobody a press farther aside than half its height', (
      tester,
    ) async {
      await pump(tester);
      // The number's left edge is 194 of the bar.
      Future<List<String>> draggedFrom(double x) => pressed(
        tester,
        Offset(x, 20),
        up: Offset(x + 6, 20),
      );
      expect(await draggedFrom(175), ['moved 6.0']);
      expect(await draggedFrom(173), isEmpty);
    });

    testWidgets('is a click where it comes up in the same button\'s ground, '
        'and none anywhere else', (tester) async {
      await pump(tester);
      Future<List<String>> upAt(Offset up) =>
          pressed(tester, const Offset(20, 2), up: up);
      expect(await upAt(const Offset(36, 38)), ['a']);
      expect(await upAt(const Offset(44, 2)), isEmpty, reason: 'b\'s ground');
      expect(await upAt(const Offset(60, 20)), isEmpty, reason: 'on b');
      expect(await upAt(const Offset(20, -1)), isEmpty, reason: 'off the bar');
      expect(
        await pressed(tester, const Offset(20, 20), up: const Offset(20, 1)),
        ['a'],
        reason: 'pressed on it, let go over it',
      );
    });

    testWidgets('hands a drag from over a number to the number', (
      tester,
    ) async {
      await pump(tester);
      final gesture = await tester.startGesture(const Offset(314, 101));
      await gesture.moveBy(const Offset(6, 0));
      await tester.pump();
      expect(said, ['moved 6.0']);
      await gesture.up();
    });

    testWidgets('shows a mouse over the ground which button is under it', (
      tester,
    ) async {
      await pump(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(120, 101));
      addTearDown(mouse.removePointer);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('a'), findsOneWidget, reason: 'its tooltip');
    });
  });

  group('every bar of small buttons is one:', () {
    final said = <String>[];
    final rulers = ValueNotifier<FrameRulerView>(FrameRulerView.frames);
    tearDownAll(rulers.dispose);

    AppIconButton verb(String name) => AppIconButton(
      keyValue: name,
      tooltip: name,
      icon: const Icon(Icons.add),
      onPressed: () => said.add(name),
    );

    for (final (name, bar, button, answer) in [
      (
        'a pill lying on the canvas',
        CanvasBarPill(keyValue: 'bar', children: [verb('verb')]),
        'verb',
        'verb',
      ),
      (
        'a pill of the command bar',
        CommandPill(children: [verb('verb')]),
        'verb',
        'verb',
      ),
      (
        'the page turner\'s band',
        SizedBox(
          width: 300,
          height: 28,
          child: PageTurnBar(
            keyPrefix: 'book',
            page: viewerPage(1, 3),
            onTurnTo: (page) => said.add('page $page'),
          ),
        ),
        'book-next-page-button',
        'page 2',
      ),
      (
        'the player\'s buttons',
        SizedBox(
          width: 420,
          child: TransportBar(
            frameCount: 20,
            framesPerSecond: 24,
            rulerView: rulers,
            currentFrame: 3,
            playing: false,
            onSeek: (_) {},
            onStep: (by) => said.add('step $by'),
            onPlayPause: () {},
          ),
        ),
        'transport-step-forward',
        'step 1',
      ),
      (
        'the player\'s span',
        SizedBox(
          width: 420,
          child: TransportBar(
            frameCount: 20,
            framesPerSecond: 24,
            rulerView: rulers,
            currentFrame: 3,
            playing: false,
            onSeek: (_) {},
            onStep: (_) {},
            onPlayPause: () {},
            range: TransportRange(
              inFrame: 2,
              outFrame: 9,
              onChanged: (first, last) => said.add('$first to $last'),
            ),
          ),
        ),
        'transport-in-step-up',
        '3 to 9',
      ),
    ]) {
      testWidgets(name, (tester) async {
        said.clear();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: Center(child: bar)),
          ),
        );
        final strip = tester.getRect(
          find
              .ancestor(of: key(button), matching: find.byType(PressStrip))
              .first,
        );
        final box = tester.getRect(key(button));
        expect(box.top, greaterThan(strip.top), reason: '⛔premise');
        await tester.tapAt(Offset(box.center.dx, strip.top + 0.5));
        await tester.pump();
        expect(said, [answer]);
      });
    }
  });

  testWidgets('in the app, what stands bare on the command bar takes a press '
      'the whole height of a pill beside it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1366, 1024));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const AnicelApp());
    await tester.pumpAndSettle();
    final bar = find.byType(TimelineCommandBar);
    expect(bar, findsOneWidget);
    // Its foot: over its head the dock's own edge is what is pressed.
    double foot() =>
        tester
            .getRect(
              find
                  .descendant(of: bar, matching: find.byType(CommandPill))
                  .first,
            )
            .bottom -
        0.5;

    final number = find.byWidgetPredicate(
      (widget) =>
          widget is DragValueLabel &&
          widget.keyValue == 'timeline-zoom-readout',
    );
    String zoom() => tester.widget<DragValueLabel>(number).text;
    final before = zoom();
    final digits = tester.getRect(number);
    expect(digits.bottom, lessThan(foot()), reason: '⛔premise');
    await tester.dragFrom(
      Offset(digits.center.dx, foot()),
      const Offset(60, 0),
    );
    await tester.pumpAndSettle();
    expect(zoom(), isNot(before));

    // The transport stands on the bar while the panel is folded to it
    // (I-228).
    await tester.tap(key('floating-bottom-collapse'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: bar, matching: key('playback-loop-toggle')),
      findsOneWidget,
      reason: '⛔premise',
    );
    bool loops() => tester
        .widget<AppIconButton>(
          find.ancestor(
            of: key('playback-loop-toggle'),
            matching: find.byType(AppIconButton),
          ),
        )
        .isSelected;

    final loop = tester.getRect(key('playback-loop-toggle'));
    expect(loop.bottom, lessThan(foot()), reason: '⛔premise');
    final looped = loops();
    await tester.tapAt(Offset(loop.center.dx, foot()));
    await tester.pump();
    expect(loops(), !looped);
  });

  testWidgets('in the app, the canvas\'s zoom takes a press the whole height '
      'of its pill', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1366, 1024));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const AnicelApp());
    await tester.pumpAndSettle();
    // The panel's on the floor: no other one shows the zoom's steps.
    final pill = find
        .ancestor(
          of: key('canvas-viewport-zoom-in'),
          matching: find.byType(PressStrip),
        )
        .first;
    String zoom() => tester
        .widgetList<DragValueLabel>(
          find.descendant(of: pill, matching: find.byType(DragValueLabel)),
        )
        .firstWhere((label) => label.keyValue == 'canvas-viewport-zoom-label')
        .text;
    final plus = tester.getRect(key('canvas-viewport-zoom-in'));
    final strip = tester.getRect(pill);
    expect(strip.height, greaterThan(plus.height), reason: '⛔premise');

    // 🔬The ring 검증/서피스 pressed, twenty ways round, its farthest up and
    // down the pill's own edges.
    final reach = strip.height / 2 - 0.5;
    var taken = 0;
    for (var way = 0; way < 20; way += 1) {
      final at = plus.center + Offset.fromDirection(way * math.pi / 10, reach);
      if (at.dx < plus.left) {
        continue;
      }
      final before = zoom();
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(zoom(), isNot(before), reason: 'pressed at ${at - plus.center}');
      taken += 1;
      await tester.tap(key('canvas-viewport-zoom-out'));
      await tester.pumpAndSettle();
    }
    expect(taken, greaterThan(10), reason: '⛔premise');
  });
}
