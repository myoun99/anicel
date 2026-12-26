import 'dart:ui' show FramePhase, FrameTiming;

import 'package:anicel/src/native/os_input_trace.dart';
import 'package:anicel/src/native/pointer_stamps.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart';
import 'package:anicel/src/ui/debug/pointer_clock.dart';
import 'package:anicel/src/ui/debug/press_times.dart';
import 'package:anicel/src/ui/debug/press_trace.dart';
import 'package:anicel/src/ui/input/control_press_claim.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/text_finders.dart';

/// 🗣️F-748 (유저 2026-12-25, an iPad and its Pencil): the canvas's zoom
/// buttons pressed in quick succession answer late, and a finger's do not.
/// The inspector says of each press on a control where its time went — a
/// pen's beside a finger's, ten of each — so ten presses of each hand on
/// that iPad say which of the five places it is late in.
void main() {
  setUpAll(loadTheAppFaces);

  /// The OS's clock, and the wall's, both this test's.
  late int now;

  setUp(() {
    now = 5000000;
    PointerClock.debugNow = () => now;
    PressTimes.debugWall = () => 900000000 + now;
  });

  tearDown(() {
    InputInspector.reset();
    PointerClock.debugNow = null;
    PointerClock.forget();
    PressTimes.debugWall = null;
  });

  const button = ValueKey<String>('button');

  /// The inspector shown over a button that does [press] — acting as it is
  /// pressed where [onDown], a rail's.
  Future<void> pumpButton(
    WidgetTester tester, {
    VoidCallback? press,
    bool onDown = false,
  }) async {
    InputInspector.visible.value = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            SizedBox(
              height: 40,
              child: InputInspectorHost(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: PressFireScope(
                    fireOn: onDown ? PressFire.down : PressFire.upInside,
                    child: ControlPressClaim(
                      onPressed: press,
                      child: const ColoredBox(
                        key: button,
                        color: Color(0xFF123456),
                        child: SizedBox(width: 60, height: 40),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const Expanded(
              child: Align(
                alignment: Alignment.topLeft,
                child: InputInspectorPanel(),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
  }

  Duration stamped(int micros) => Duration(microseconds: micros);

  var pointers = 100;

  /// A press on the button by [kind]: stamped down at [now] and heard
  /// [downWaits] after, held [held], its lift heard [upWaits] after.
  Future<void> pressBy(
    WidgetTester tester,
    PointerDeviceKind kind, {
    int downWaits = 3000,
    int held = 80000,
    int upWaits = 5000,
    int moves = 0,
    int packets = 0,
  }) async {
    final at = tester.getCenter(find.byKey(button));
    final down = now;
    final pointer = pointers += 1;
    final hand = await tester.createGesture(kind: kind, pointer: pointer);
    now = down + downWaits;
    await hand.downWithCustomEvent(
      at,
      PointerDownEvent(
        kind: kind,
        pointer: pointer,
        position: at,
        timeStamp: stamped(down),
      ),
    );
    for (var move = 0; move < moves; move += 1) {
      await hand.moveBy(const Offset(1, 0), timeStamp: stamped(down + 1000));
    }
    now = down + held + upWaits;
    PointerClock.handled(points: 1, micros: packets);
    await hand.up(timeStamp: stamped(down + held));
  }

  /// What the panel's row [row] says, cell by cell.
  List<String?> rowOf(WidgetTester tester, int row) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(
        of: find
            .descendant(
              of: find.byKey(
                const ValueKey<String>('input-inspector-presses'),
              ),
              matching: find.byType(Row),
            )
            .at(row),
        matching: find.anyText(),
      ),
    ))
      text.data,
  ];

  final nothing = List.filled(6, '-');

  testWidgets('🎯a pen\'s press stands beside a finger\'s, each with how long '
      'every step of it took', (tester) async {
    await pumpButton(tester, press: () => now += 7000);
    expect(rowOf(tester, 1), ['1', ...nothing, ...nothing]);

    // What came before it is not dealt with meanwhile.
    PointerClock.handled(points: 9, micros: 400000);
    await pressBy(
      tester,
      PointerDeviceKind.stylus,
      downWaits: 12000,
      upWaits: 41000,
      moves: 2,
      packets: 6000,
    );
    await pressBy(tester, PointerDeviceKind.touch, held: 60000);
    await tester.pump();

    expect(rowOf(tester, 0), hasLength(PressTimes.widths.length));
    expect(rowOf(tester, 1), [
      '1',
      ...['12', '41', '7', '-', '-', '2/6'],
      ...['3', '5', '7', '-', '-', '0/0'],
    ]);
    expect(rowOf(tester, 2), ['2', ...nothing, ...nothing]);
    expect(InputInspectorPanel.textLines(), contains(
      '1  12  41  7  -  -  2/6  3  5  7  -  -  0/0',
    ));

    await pressBy(tester, PointerDeviceKind.invertedStylus, upWaits: 9000);
    await tester.pump();
    expect(rowOf(tester, 2).sublist(1, 4), ['3', '9', '7']);

    InputInspector.clear();
    await tester.pump();
    expect(rowOf(tester, 1), ['1', ...nothing, ...nothing], reason: '⟲');
  });

  testWidgets('two fingers down at once: each lift is its own press\'s', (
    tester,
  ) async {
    await pumpButton(tester, press: () {});
    final at = tester.getCenter(find.byKey(button));
    final fingers = [
      for (final pointer in [31, 32])
        await tester.startGesture(at, pointer: pointer),
    ];
    now += 6000;
    final lifted = stamped(now - 6000);
    await fingers.first.up(timeStamp: lifted);
    now += 3000;
    await fingers.last.up(timeStamp: lifted);
    await tester.pump();

    expect([for (final nth in [1, 2]) rowOf(tester, nth)[8]], ['6', '9']);
  });

  testWidgets('🎯the newest ten of each hand are kept, and the last row says '
      'the middle one of each column', (tester) async {
    await pumpButton(tester, press: () {});
    for (final waits in [90, 80, 7, 30, 4, 12, 3, 5, 11, 6, 9, 10]) {
      await pressBy(tester, PointerDeviceKind.touch, upWaits: waits * 1000);
    }
    await pressBy(tester, PointerDeviceKind.stylus, upWaits: 77000);
    await tester.pump();

    expect(
      [
        for (var nth = 1; nth <= PressTimes.kept; nth += 1)
          rowOf(tester, nth)[8],
      ],
      ['7', '30', '4', '12', '3', '5', '11', '6', '9', '10'],
    );
    expect(rowOf(tester, 1)[2], '77', reason: 'the pen\'s keep their own');
    final middle = rowOf(tester, PressTimes.kept + 1);
    expect(middle[0], 'mid');
    expect([middle[2], middle[8]], ['77', '9']);
  });

  testWidgets('🎯what the OS says of the same touch parts a wait in two: till '
      'it handed it to the app, and from there on', (tester) async {
    Future<void> osSays(String action, int stamp, int handed) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        OsInputTrace.channel.name,
        OsInputTrace.channel.codec.encodeMethodCall(
          MethodCall('heard', {
            'stream': 'pen',
            'tool': 'pencil',
            'action': action,
            't': stamp ~/ 1000,
            'stamp': stamp,
            'handed': handed,
          }),
        ),
        (_) {},
      );
    }

    await pumpButton(tester, press: () {});
    final down = now;
    // Of the touch before the app heard it, of the lift after.
    await osSays('DOWN', down, down + 2000);
    await osSays('DOWN', down - 1, down + 99000);
    await pressBy(
      tester,
      PointerDeviceKind.stylus,
      downWaits: 12000,
      upWaits: 41000,
    );
    await tester.pump();
    expect(rowOf(tester, 1).sublist(1, 3), ['2+10', '41']);

    await osSays('UP', down + 80000, down + 80000 + 38000);
    await tester.pump();
    expect(rowOf(tester, 1).sublist(1, 3), ['2+10', '38+3']);

    // Hidden, the OS's words are dropped.
    InputInspector.visible.value = false;
    await osSays('DOWN', down, down + 5000);
    InputInspector.visible.value = true;
    expect(PressTimes.rows()[1][1], '2+10');
  });

  /// A frame as the engine tells it: begun at the wall's [began], up [took]
  /// after.
  FrameTiming frame(int began, {required int took}) => FrameTiming(
    vsyncStart: 100,
    buildStart: 100,
    buildFinish: 200,
    rasterStart: 300,
    rasterFinish: 100 + took,
    rasterFinishWallTime: began + took,
  );

  testWidgets('🎯the frame that shows a press is the first begun after it '
      'did what it does, and the picture the first put up', (tester) async {
    await pumpButton(tester, press: () {});
    PressTrace.pictureWentUp();
    await pressBy(tester, PointerDeviceKind.stylus);
    final acted = PressTimes.debugWall!();
    await tester.pump();
    expect(rowOf(tester, 1).sublist(3, 6), ['0', '-', '-']);

    // As the engine tells them.
    final told = tester.binding.platformDispatcher.onReportTimings!;
    told([
      frame(acted - 5000, took: 30000),
      frame(acted, took: 21000),
      frame(acted + 16000, took: 9000),
    ]);
    told([frame(acted + 90000, took: 5000)]);
    await tester.pump();
    expect(rowOf(tester, 1).sublist(3, 6), ['0', '21', '-']);

    now += 33000;
    PressTrace.pictureWentUp();
    now += 50000;
    PressTrace.pictureWentUp();
    await tester.pump();

    expect(rowOf(tester, 1).sublist(3, 6), ['0', '21', '33']);
  });

  testWidgets('a rail\'s button acts as it is pressed: what it did is timed '
      'from its touch', (tester) async {
    await pumpButton(tester, press: () => now += 8000, onDown: true);
    await pressBy(tester, PointerDeviceKind.stylus, downWaits: 4000);
    await tester.pump();

    expect(rowOf(tester, 1).sublist(1, 4), ['4', '5', '8']);
  });

  testWidgets('a dead button\'s press did nothing', (tester) async {
    await pumpButton(tester);
    await pressBy(tester, PointerDeviceKind.stylus);
    await tester.pump();

    expect(rowOf(tester, 1).sublist(1, 5), ['3', '5', '-', '-']);
  });

  testWidgets('a press that did nothing says so, and a mouse\'s is not kept', (
    tester,
  ) async {
    await pumpButton(tester, press: () {});
    // Past any wait believed: these are stamped by a clock that starts at
    // nothing.
    now = 2 * PointerClock.believableWaitMicros;
    final at = tester.getCenter(find.byKey(button));
    final off = await tester.startGesture(at, kind: PointerDeviceKind.stylus);
    await off.moveBy(const Offset(0, 300));
    await off.up();
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump();

    expect(rowOf(tester, 1), [
      '1',
      ...['-', '-', '-', '-', '-', '1/0'],
      ...nothing,
    ]);
    expect(rowOf(tester, 2), ['2', ...nothing, ...nothing]);
  });

  testWidgets('🎯hidden, the inspector hears no press', (tester) async {
    await pumpButton(tester, press: () {});
    expect(PressTrace.sink, isNotNull);
    expect(PressTrace.pictureSink, isNotNull);

    InputInspector.visible.value = false;
    expect(PressTrace.sink, isNull);
    expect(PressTrace.pictureSink, isNull);
    await pressBy(tester, PointerDeviceKind.stylus);

    InputInspector.visible.value = true;
    await tester.pump();
    expect(rowOf(tester, 1), ['1', ...nothing, ...nothing]);
  });

  testWidgets('no cell is laid on two lines, at the longest it says', (
    tester,
  ) async {
    await pumpButton(tester, press: () => now += 2000000);
    for (final kind in [PointerDeviceKind.stylus, PointerDeviceKind.touch]) {
      final down = now;
      for (final (stamp, handed) in [(down, 1500000), (down + 3000000, 0)]) {
        PressTimes.handed((
          stamp: stamp,
          waited: handed,
          within: null,
          sooner: null,
        ));
      }
      await pressBy(
        tester,
        kind,
        downWaits: 2900000,
        held: 3000000,
        upWaits: 3000000,
        moves: 120,
      );
    }
    await tester.pump();

    final cells = tester.renderObjectList<RenderParagraph>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('input-inspector-presses')),
        matching: find.anyRichText(),
      ),
    );
    expect(rowOf(tester, 1)[1], '999+999');
    expect(cells, hasLength(12 * PressTimes.widths.length));
    final line = cells.first.size.height;
    expect(
      [
        for (final cell in cells)
          if (cell.size.height != line) cell.text.toPlainText(),
      ],
      isEmpty,
    );
  });

  test('a wait is read by the clock the OS stamps a pointer by', () {
    PointerClock.debugNow = null;
    final stamp = pointerStampMicros();
    expect(PointerClock.waited(stamp), inInclusiveRange(0, 1000000));
    expect(PointerClock.waited(stamp + 5000000), isNull, reason: 'to come');
    expect(
      PointerClock.waited(stamp - PointerClock.believableWaitMicros - 1),
      isNull,
    );
  });

  test('⛔premise: a frame\'s phases are on one clock and its wall another', () {
    final told = frame(700, took: 50);
    expect(told.timestampInMicroseconds(FramePhase.rasterFinish), 150);
    expect(told.timestampInMicroseconds(FramePhase.rasterFinishWallTime), 750);
  });
}
