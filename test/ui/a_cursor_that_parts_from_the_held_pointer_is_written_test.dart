import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_stands.dart';
import 'package:anicel/src/ui/held_pointer.dart';

/// Card the-brush-cursor-stands-at-a-strokes-first-point: the pen-shaped
/// cursor is the system's, so where it stands while the line goes on is
/// said by nothing the app draws — and the other way round, a press the app
/// hears nothing of while the cursor goes.
void main() {
  late List<String> written;
  late Duration now;
  SystemCursorPlace? cursor;

  setUp(() {
    written = [];
    now = const Duration(seconds: 5);
    cursor = (x: 1000, y: 500, flags: 1);
    HeldPointer.debugNow = () => now;
    AppStands.debugCursor = () => cursor;
  });
  tearDown(() {
    HeldPointer.debugNow = null;
    AppStands.debugCursor = null;
  });

  HeldPointer press() => HeldPointer(
    const PointerDownEvent(
      pointer: 3,
      kind: PointerDeviceKind.stylus,
      position: Offset(100, 100),
    ),
    written.add,
  );
  void after(int ms) => now += Duration(milliseconds: ms);
  void cursorAt(int x) => cursor = (x: x, y: 500, flags: 1);
  PointerEvent penAt(double x) => PointerMoveEvent(
    pointer: 3,
    kind: PointerDeviceKind.stylus,
    position: Offset(x, 100),
  );

  test('the two going together say nothing, the cursor a step behind', () {
    final held = press();
    for (var step = 1; step <= 60; step += 1) {
      after(8);
      held.said(penAt(100.0 + step * 5));
      cursorAt(1000 + step * 5);
    }
    held.lifted();
    expect(written, isEmpty);
  });

  test('a cursor that stood where the stroke began is written as it goes on, '
      'from the press and for as long as the pen went', () {
    final held = press();
    for (var step = 1; step <= 100; step += 1) {
      after(8);
      held.said(penAt(100.0 + step * 3));
    }
    // The pen at rest adds nothing to the stand.
    after(400);
    held.looked();
    expect(written, isEmpty, reason: 'it stands still');
    cursorAt(1300);
    held.looked();
    expect(written, [
      'cursor stood 800 ms from 0 ms after the press while the stylus went '
          '300 px, cursor flags 1',
    ]);
    held.lifted();
    expect(written, hasLength(1), reason: 'the pen rested as it came after');
  });

  test('a cursor that never came is written at the lift, with what the '
      'system says of its picture', () {
    final held = press();
    after(200);
    cursor = (x: 1010, y: 500, flags: 2);
    held.said(penAt(110));
    after(100);
    held
      ..said(penAt(130))
      ..lifted();
    expect(written, [
      'cursor stood 100 ms from 200 ms after the press while the stylus went '
          '20 px, cursor flags 2',
    ]);
  });

  test('a pen that went and came back is told by the farthest it was', () {
    final held = press();
    for (final x in [130.0, 160.0, 130.0, 101.0]) {
      after(40);
      held.said(penAt(x));
    }
    held.lifted();
    expect(written, [
      'cursor stood 160 ms from 0 ms after the press while the stylus went '
          '60 px, cursor flags 1',
    ]);
  });

  test('a stand shorter than a tenth of a second, or a pen that trembled in '
      'its place, is none', () {
    var held = press();
    after(99);
    held
      ..said(penAt(400))
      ..lifted();
    held = press();
    for (var step = 0; step < 100; step += 1) {
      after(8);
      held.said(penAt(100.0 + step % 20));
    }
    held.lifted();
    expect(written, isEmpty);
  });

  test('a thread that comes back to all of a stroke at once saw no cursor '
      'stand', () {
    final held = press();
    after(1000);
    cursorAt(1300);
    for (var step = 1; step <= 100; step += 1) {
      held.said(penAt(100.0 + step * 3));
    }
    held.lifted();
    expect(written, isEmpty);
  });

  test('a press nothing is heard of while the cursor goes is written too', () {
    final held = press();
    for (var beat = 1; beat <= 6; beat += 1) {
      after(50);
      cursorAt(1000 + beat * 20);
      held.looked();
    }
    after(150);
    held.looked();
    expect(written, isEmpty);
    held.said(penAt(220));
    expect(written, [
      'stylus stood 300 ms from 0 ms after the press while the cursor went '
          '120 px, cursor flags 1',
    ]);
    held.lifted();
    expect(written, hasLength(1), reason: 'the cursor rested as it came after');
  });

  test('where the system does not say where its cursor is, nothing is', () {
    cursor = null;
    final held = press();
    after(500);
    held
      ..said(penAt(500))
      ..lifted();
    expect(written, isEmpty);
  });
}
