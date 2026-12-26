import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/input/holds_presses.dart';
import 'package:anicel/src/ui/input/presses_on_hold.dart';

/// [HoldsPresses]: a press on its way is held whole, and all else goes as
/// if nothing stood over what lies under it.
void main() {
  late List<String> heard;
  late PressesOnHold held;
  late bool holds;

  /// The press held last, by its pointer.
  late int last;

  setUp(() {
    heard = [];
    held = PressesOnHold();
    holds = false;
  });

  /// A box that hears everything, moved and at twice its size on the page.
  Future<void> aPage(WidgetTester tester) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 10),
          child: HoldsPresses(
            held: held,
            holds: (_) => holds,
            onHeld: (pointer) {
              heard.add('held');
              last = pointer;
            },
            child: SizedBox(
              width: 200,
              height: 200,
              child: FittedBox(
                child: MouseRegion(
                  cursor: SystemMouseCursors.precise,
                  onEnter: (_) => heard.add('enter'),
                  onExit: (_) => heard.add('exit'),
                  onHover: (event) => heard.add('over ${event.localPosition}'),
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (event) =>
                        heard.add('down ${event.localPosition}'),
                    onPointerMove: (event) =>
                        heard.add('move ${event.localPosition}'),
                    onPointerUp: (_) => heard.add('up'),
                    onPointerCancel: (_) => heard.add('cancel'),
                    onPointerHover: (event) =>
                        heard.add('hover ${event.localPosition}'),
                    onPointerSignal: (event) => heard.add(
                      'wheel ${(event as PointerScrollEvent).scrollDelta.dy} '
                      '${event.localPosition}',
                    ),
                    onPointerPanZoomStart: (_) => heard.add('pan'),
                    onPointerPanZoomUpdate: (event) =>
                        heard.add('pan ${event.localPan}'),
                    onPointerPanZoomEnd: (_) => heard.add('pan over'),
                    child: const SizedBox(width: 100, height: 100),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('🚨a mouse over it is over what lies under it still, and hovers '
      'it as it did', (tester) async {
    await aPage(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(30, 40));
    await mouse.moveTo(const Offset(50, 40));
    final cursors = RendererBinding.instance.mouseTracker;
    expect(heard, [
      'enter',
      'hover ${const Offset(20, 20)}',
      'over ${const Offset(20, 20)}',
    ]);
    heard.clear();

    holds = true;
    await mouse.moveTo(const Offset(70, 40));
    await tester.pump();

    expect(
      heard.toSet(),
      {'hover ${const Offset(30, 20)}', 'over ${const Offset(30, 20)}'},
    );
    expect(heard, hasLength(2));
    expect(
      cursors.debugDeviceActiveCursor(1),
      SystemMouseCursors.precise,
      reason: 'and wears the cursor it wore',
    );
  });

  testWidgets('a press goes nowhere till it is handed on, and then where it '
      'was going, whole', (tester) async {
    await aPage(tester);
    holds = true;
    final pen = await tester.startGesture(const Offset(30, 40));
    await pen.moveTo(const Offset(50, 40));
    await pen.up();
    expect(heard, ['held']);
    expect(held.isDown(last), isFalse);

    holds = false;
    held.handOn(last);
    expect(heard.skip(1), [
      'down ${const Offset(10, 20)}',
      'move ${const Offset(20, 20)}',
      'up',
    ]);
  });

  testWidgets('one still down is handed on once, and hears no word of its '
      'having been held', (tester) async {
    await aPage(tester);
    holds = true;
    final pen = await tester.startGesture(const Offset(30, 40));
    holds = false;
    expect(held.isDown(last), isTrue);
    held.handOn(last);
    await pen.moveTo(const Offset(50, 40));
    await pen.up();
    expect(heard, [
      'held',
      'down ${const Offset(10, 20)}',
      'move ${const Offset(20, 20)}',
      'up',
    ]);
  });

  testWidgets('🚨two fingers down together are held as one hand and go as '
      'they came, and the press after them is its own', (tester) async {
    await aPage(tester);
    holds = true;
    final one = await tester.startGesture(const Offset(30, 40));
    final other = await tester.startGesture(const Offset(60, 40));
    final hand = last;
    await one.moveTo(const Offset(35, 40));
    await one.up();
    expect(heard, ['held'], reason: 'the second is of the hand of the first');
    expect(held.isDown(hand), isTrue, reason: 'the second finger is');
    await other.up();
    expect(held.isDown(hand), isFalse);
    final next = await tester.startGesture(const Offset(90, 40));
    await next.up();
    expect(heard, ['held', 'held'], reason: 'the next press is its own');

    holds = false;
    held.handOn(hand);
    expect(heard.skip(2), [
      'down ${const Offset(10, 20)}',
      'down ${const Offset(25, 20)}',
      'move ${const Offset(12.5, 20)}',
      'up',
      'up',
    ]);
    held.handOn(last);
    expect(heard.skip(7), ['down ${const Offset(40, 20)}', 'up']);
  });

  testWidgets('a wheel and a trackpad go through as they come', (tester) async {
    await aPage(tester);
    Future<List<String>> told() async {
      heard = [];
      final mouse = TestPointer(7, PointerDeviceKind.mouse)
        ..hover(const Offset(30, 40));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 30)));
      final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      await pad.panZoomStart(const Offset(30, 40));
      await pad.panZoomUpdate(const Offset(30, 40), pan: const Offset(0, 8));
      await pad.panZoomEnd();
      return heard;
    }

    final unheld = await told();
    expect(unheld, hasLength(4));
    expect(unheld.first, 'wheel 30.0 ${const Offset(10, 20)}');

    holds = true;
    expect(await told(), unheld);
  });
}
