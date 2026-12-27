import 'package:anicel/src/native/os_input_trace.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart';
import 'package:anicel/src/ui/debug/pointer_clock.dart';
import 'package:anicel/src/ui/debug/press_times.dart';
import 'package:anicel/src/ui/debug/stroke_waits.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-26 (card every-platforms-pen-is-read-as-near-to-the-tablet-
/// as-it-lets-us): 「펜을 바로 읽는거, 전플랫폼 대응가능인건가?」. How long a
/// stroke's messages waited is said by one law on every platform — and where
/// the OS says when it handed each to the app, how much of it went by inside
/// the app: on iOS, where Flutter's engine keeps some back.
void main() {
  /// The OS's clock, this test's.
  late int now;

  setUp(() {
    now = 5000000;
    PointerClock.debugNow = () => now;
  });

  tearDown(() {
    InputInspector.reset();
    PointerClock.debugNow = null;
  });

  Future<void> pumpArea(WidgetTester tester) async {
    InputInspector.visible.value = true;
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [
            SizedBox(
              height: 200,
              child: InputInspectorHost(child: SizedBox.expand()),
            ),
            Expanded(child: InputInspectorPanel()),
          ],
        ),
      ),
    );
    await tester.pump();
  }

  /// The app hears [event], stamped at [stamp], [waits] after.
  void hears(PointerEvent Function(Duration at) event, int stamp, int waits) {
    now = stamp + waits;
    GestureBinding.instance.handlePointerEvent(
      event(Duration(microseconds: stamp)),
    );
  }

  const place = Offset(50, 50);
  PointerEvent Function(Duration) down(int pointer) =>
      (at) => PointerDownEvent(
        pointer: pointer,
        kind: PointerDeviceKind.stylus,
        position: place,
        timeStamp: at,
      );
  PointerEvent Function(Duration) move(int pointer) =>
      (at) => PointerMoveEvent(
        pointer: pointer,
        kind: PointerDeviceKind.stylus,
        position: place,
        timeStamp: at,
      );
  PointerEvent Function(Duration) up(int pointer) =>
      (at) => PointerUpEvent(
        pointer: pointer,
        kind: PointerDeviceKind.stylus,
        position: place,
        timeStamp: at,
      );

  Future<void> osSays(
    WidgetTester tester,
    String action,
    int stamp,
    int handed, {
    bool? within,
    bool? sooner,
  }) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    OsInputTrace.channel.name,
    OsInputTrace.channel.codec.encodeMethodCall(
      MethodCall('heard', {
        'stream': 'pen',
        'tool': 'pencil',
        'action': action,
        't': stamp ~/ 1000,
        'stamp': stamp,
        'handed': stamp + handed,
        'within': ?within,
        'sooner': ?sooner,
      }),
    ),
    (_) {},
  );

  testWidgets('🎯the strip says how long the newest stroke\'s messages waited, '
      'its place kept while none came', (tester) async {
    await pumpArea(tester);
    String strip() => tester
        .widget<Text>(
          find.byKey(const ValueKey<String>('input-inspector-touch-count')),
        )
        .data!;
    expect(strip(), contains(' heard=- os=- app=- of 0/0 within=- sooner=-'));

    // A hover is no stroke's.
    hears(
      (at) => PointerHoverEvent(
        kind: PointerDeviceKind.stylus,
        position: place,
        timeStamp: at,
      ),
      990000,
      90000,
    );
    hears(down(7), 1000000, 3000);
    // Twenty messages in all, a millisecond longer each.
    for (var nth = 1; nth < 19; nth += 1) {
      hears(move(7), 1000000 + nth * 8000, 3000 + nth * 1000);
    }
    // Another hand's beside it is another's.
    hears(move(8), 1150000, 70000);
    hears(up(7), 1160000, 22000);
    await tester.pump();
    expect(strip(), contains(' heard=13.0/21.0 os=- app=- of 0/20'));
    expect(InputInspectorPanel.textLines(), contains(strip()));

    // The next is by itself, and one stamped by another clock not told of.
    hears(down(9), 2000000, 4000);
    hears(move(9), 2008000, -1);
    await tester.pump();
    expect(strip(), contains(' heard=4.0/4.0 os=- app=- of 0/1'));

    InputInspector.clear();
    await tester.pump();
    expect(strip(), contains(' heard=- os=- app=- of 0/0'), reason: '⟲');
  });

  testWidgets('🎯what the OS says of a message parts its wait in two: till it '
      'handed it to the app, and what went by inside', (tester) async {
    await pumpArea(tester);
    // Of a stroke before: let go of as the next comes down.
    await osSays(tester, 'MOVE', 990000, 50000);
    // Of the press before the app heard it, of the moves after.
    await osSays(tester, 'DOWN', 1000000, 2000);
    hears(down(7), 1000000, 3000);
    hears(move(7), 1008000, 11000);
    hears(move(7), 1016000, 12000);
    await osSays(tester, 'MOVE', 1008000, 2500);
    String waited() => StrokeWaits.said().split(' within=').first;
    expect(waited(), 'heard=11.0/12.0 os=2.5/2.5 app=8.5/8.5 of 2/3');
    await osSays(tester, 'MOVE', 1016000, 3000);
    expect(waited(), 'heard=11.0/12.0 os=2.5/3.0 app=8.5/9.0 of 3/3');

    // Hidden, the OS's words are dropped, and the app's own unheard.
    InputInspector.visible.value = false;
    await osSays(tester, 'MOVE', 1016000, 9000);
    hears(up(7), 1024000, 1000);
    expect(waited(), 'heard=11.0/12.0 os=2.5/3.0 app=8.5/9.0 of 3/3');
  });

  testWidgets('what came of the two asks of iPadOS is said beside, of the '
      "stroke's own messages", (tester) async {
    await pumpArea(tester);
    String told() => StrokeWaits.said().split(' of ').last;
    await osSays(tester, 'DOWN', 1000000, 2000, within: false, sooner: true);
    hears(down(7), 1000000, 3000);
    expect(told(), '1/1 within=0 sooner=1');
    for (final (stamp, within) in [(1008000, true), (1016000, true)]) {
      await osSays(tester, 'MOVE', stamp, 2000, within: within, sooner: false);
      hears(move(7), stamp, 3000);
    }
    // Heard of no hand's here.
    await osSays(tester, 'MOVE', 1020000, 2000, within: true, sooner: true);
    expect(told(), '3/3 within=2 sooner=1');
    // An iPadOS that has no word of it.
    await osSays(tester, 'DOWN', 2000000, 2000);
    hears(down(8), 2000000, 3000);
    expect(told(), '1/1 within=- sooner=-');
  });

  testWidgets('a stroke longer than ten seconds of a pen\'s says those of its '
      'first', (tester) async {
    await pumpArea(tester);
    await osSays(tester, 'DOWN', 1000000, 2000);
    hears(down(7), 1000000, 3000);
    for (var nth = 1; nth <= 2500; nth += 1) {
      StrokeWaits.handed((
        stamp: 1000000 + nth * 4000,
        waited: 1000,
        within: null,
        sooner: null,
      ));
      hears(move(7), 1000000 + nth * 4000, 3000);
    }
    expect(
      StrokeWaits.said(),
      'heard=3.0/3.0 os=1.0/1.0 app=2.0/2.0 of 2400/2400 within=- sooner=-',
    );
  });

  // ⛔Ten presses on a button with a stroke between lost the OS's word of all
  // of them, were a move's kept with theirs.
  testWidgets('a stroke\'s moves push no press\'s words out', (tester) async {
    await pumpArea(tester);
    await osSays(tester, 'DOWN', 1000000, 2000);
    for (var nth = 1; nth <= 8 * PressTimes.kept; nth += 1) {
      await osSays(tester, 'MOVE', 1000000 + nth * 8000, 2000);
    }
    expect(PressTimes.handedAfter(1000000), 2000);
  });
}
