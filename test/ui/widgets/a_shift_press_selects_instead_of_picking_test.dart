import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/input/shift_press.dart';
import 'package:anicel/src/ui/widgets/instant_tap_region.dart';

/// 🗣️I-182 (유저 2026-11-30): 「쉬프트 누른채로 대상레이어 선택하면 현재랑
/// 대상이랑 범위선택하는기능. 이는 범위선택가능한 곳 모두」.
///
/// The one press region every pick goes through says, once, whether a press
/// is a Shift press — and a Shift press SELECTS: it runs the region's Shift
/// action in place of its pick, at the pick's own moment, and its release is
/// no tap (the tap would empty the range it just made). Shift is the key, or
/// a finger resting on the glass beside a pen's or a mouse's press (I-69-Q5,
/// I-136); a finger's own press beside another finger is a pinch, no Shift.
void main() {
  Widget harness({
    required List<String> events,
    bool own = true,
    bool scoped = false,
  }) {
    final region = InstantTapRegion(
      key: const ValueKey<String>('region'),
      onTap: (_) => events.add('pick'),
      onSettledTap: (_) => events.add('settled'),
      onShiftTap: own ? (_) => events.add('shift') : null,
      behavior: HitTestBehavior.opaque,
      child: const SizedBox(width: 200, height: 200),
    );
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: scoped
              ? ShiftPressScope(
                  onShiftPress: () => events.add('scope'),
                  child: region,
                )
              : region,
        ),
      ),
    );
  }

  final region = find.byKey(const ValueKey<String>('region'));

  Future<void> press(
    WidgetTester tester, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
    int pointer = 1,
  }) async {
    final gesture = await tester.startGesture(
      tester.getCenter(region),
      kind: kind,
      pointer: pointer,
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();
  }

  /// A finger resting on the glass, as the app's census hears one.
  void restAFinger(WidgetTester tester) {
    CanvasTouchContacts.noteAppWide(
      const PointerDownEvent(pointer: 77, kind: PointerDeviceKind.touch),
    );
    addTearDown(
      () => CanvasTouchContacts.noteAppWide(
        const PointerUpEvent(pointer: 77, kind: PointerDeviceKind.touch),
      ),
    );
  }

  testWidgets('a mouse press with Shift held runs the Shift action on the '
      'down, and its release settles nothing', (tester) async {
    final events = <String>[];
    await tester.pumpWidget(harness(events: events));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final gesture = await tester.startGesture(
      tester.getCenter(region),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(events, ['shift'], reason: 'the down selects, it does not pick');
    await gesture.up();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(events, ['shift'], reason: 'the release empties nothing');
  });

  testWidgets('without Shift the press picks and settles as ever', (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(harness(events: events));
    await press(tester);
    expect(events, ['pick', 'settled']);
  });

  testWidgets("a finger's Shift press acts on the release, as its pick does", (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(harness(events: events));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final gesture = await tester.startGesture(
      tester.getCenter(region),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    expect(events, isEmpty, reason: 'a finger waits for its release');
    await gesture.up();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(events, ['shift']);
  });

  testWidgets("a pen's press beside a resting finger is a Shift press", (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(harness(events: events));
    restAFinger(tester);
    await press(tester, kind: PointerDeviceKind.stylus);
    expect(events, ['shift']);
  });

  testWidgets("a finger's press beside a resting finger is no Shift press — "
      'the pair is a pinch', (tester) async {
    final events = <String>[];
    await tester.pumpWidget(harness(events: events));
    restAFinger(tester);
    await press(tester, kind: PointerDeviceKind.touch);
    expect(events, ['pick', 'settled']);
  });

  testWidgets('a region with no Shift action of its own takes the scope '
      "around it — a rail row's", (tester) async {
    final events = <String>[];
    await tester.pumpWidget(harness(events: events, own: false, scoped: true));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(tester);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(events, ['scope']);
  });

  testWidgets('with no Shift action at all, Shift changes nothing', (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(harness(events: events, own: false));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(tester);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(events, ['pick', 'settled']);
  });
}
