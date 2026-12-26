import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/stroke_times.dart';
import 'package:anicel/src/native/app_stands.dart';
import 'package:anicel/src/native/qa_display_timing.dart';
import 'package:anicel/src/native/qa_pen_points.dart';
import 'package:anicel/src/services/diagnostics/kept_log.dart';
import 'package:anicel/src/ui/held_pointer.dart';
import 'package:anicel/src/ui/stand_watch.dart';

import '../helpers/settle_async.dart';

/// 🎯Card the-app-halts-for-two-seconds-just-after-the-pen-is-down: while a
/// hand is on the app this isolate says it has its turns, and what a stand
/// told is written — and a pen that says nothing while it is down, which
/// looks the same to the hand.
void main() {
  final beats = <bool>[];
  String? told;
  final screen = _Screen();

  File log() => File(standLog.path);
  File jobs() => File(longJobLog.path);
  File heardLog() => File(penHeardLog.path);
  File timesLog() => File(strokeTimesLog.path);
  void clear() {
    for (final file in [log(), jobs(), heardLog(), timesLog()]) {
      if (file.existsSync()) {
        file.deleteSync();
      }
    }
  }

  setUp(() {
    beats.clear();
    told = null;
    screen.age = 0;
    StandWatch.display = () => screen;
    AppStands.debugBeat = ({required more}) {
      beats.add(more);
      final now = told;
      told = null;
      return now;
    };
    clear();
  });
  tearDown(() {
    AppStands.debugBeat = null;
    AppStands.debugCursor = null;
    HeldPointer.debugNow = null;
    StandWatch.debugForget();
    StrokeTimes.debugForget();
    clear();
  });

  PointerEvent pen(int ms, {bool down = true}) => down
      ? PointerMoveEvent(
          kind: PointerDeviceKind.stylus,
          timeStamp: Duration(milliseconds: ms),
        )
      : PointerHoverEvent(
          kind: PointerDeviceKind.stylus,
          timeStamp: Duration(milliseconds: ms),
        );

  /// What the log says, once the writes under way have landed: the disk
  /// answers in real time, and what goes on after it runs in the test's.
  Future<List<String>> written(WidgetTester tester, [File? file]) async {
    var landed = false;
    unawaited(KeptLog.debugLanded.then((_) => landed = true));
    expect(await settleAsync(tester, () => landed), isTrue);
    final asked = file ?? log();
    return asked.existsSync() ? asked.readAsLinesSync() : const [];
  }

  testWidgets('🚨 a build a release stamped watches nothing; one made on '
      'this machine does, on Windows', (tester) async {
    final hears = GestureBinding.instance.pointerRouter;
    addTearDown(() {
      SchedulerBinding.instance.removeTimingsCallback(StandWatch.drawn);
      hears.removeGlobalRoute(StandWatch.heard);
    });
    void stroke() => StrokeTimes.pressed(
      by: 'stylus',
      size: 5,
      at: Duration(microseconds: StrokeTimes.now),
    );
    StandWatch.install(build: '1227');
    hears.route(const PointerHoverEvent());
    expect(beats, isEmpty);
    stroke();
    expect(StrokeTimes.told(), isEmpty);

    StandWatch.install();
    hears.route(const PointerHoverEvent());
    expect(beats, [true]);
    // And how late its strokes are seen is written, the hand gone.
    void drawn() {
      stroke();
      StrokeTimes.queued();
      StrokeTimes.stepped();
      StrokeTimes.goesUp()!(StrokeTimes.now);
    }

    drawn();
    expect(await written(tester, timesLog()), isEmpty);
    await tester.pump(StandWatch.rest);
    final lines = await written(tester, timesLog());
    expect(lines.first, endsWith('how late the strokes were seen'));
    expect(lines[3], startsWith('the run by stylus: 1 pictures, '));
    expect(lines[4], contains(' stylus, 5.0 px, 1 steps '));
    expect(lines, hasLength(5));

    hears.route(const PointerHoverEvent());
    await tester.pump(StandWatch.rest);
    expect(
      await written(tester, timesLog()),
      lines,
      reason: 'a hand that drew nothing',
    );

    // Under the switches tried here, and which of them they were under.
    addTearDown(() {
      QaPenPoints.byReports = false;
      QaPenPoints.cursorAlong = false;
    });
    QaPenPoints.byReports = true;
    QaPenPoints.cursorAlong = true;
    hears.route(const PointerHoverEvent());
    drawn();
    await tester.pump(StandWatch.rest);
    final under = await written(tester, timesLog());
    expect(under, hasLength(lines.length + 7));
    expect(under[10], startsWith("by the tablet's own reports: "));
    expect(under[11], 'the cursor goes along with the pen');
  }, skip: !Platform.isWindows);

  /// The hand gone, and the watch with it.
  Future<void> handGone(WidgetTester tester) => tester.pump(StandWatch.rest);

  testWidgets('it beats from a pointer\'s first word till a rest after its '
      'last, and says then that none follows', (tester) async {
    expect(beats, isEmpty);
    StandWatch.heard(const PointerHoverEvent());
    expect(beats, [true], reason: 'the first word is a turn itself');

    await tester.pump(StandWatch.every);
    await tester.pump(StandWatch.every);
    expect(beats, [true, true, true]);

    await tester.pump(StandWatch.rest);
    expect(beats.last, isFalse);
    expect(beats.where((more) => !more), hasLength(1));
    final sofar = beats.length;
    await tester.pump(const Duration(seconds: 5));
    expect(beats, hasLength(sofar), reason: 'nothing runs with no hand on it');

    StandWatch.heard(const PointerHoverEvent());
    expect(beats.last, isTrue);
    await handGone(tester);
  });

  testWidgets('a word of a pointer\'s puts the rest off', (tester) async {
    StandWatch.heard(const PointerHoverEvent());
    for (var word = 0; word < 4; word += 1) {
      await tester.pump(StandWatch.rest * 0.75);
      StandWatch.heard(const PointerHoverEvent());
    }
    expect(beats, everyElement(isTrue));
    await handGone(tester);
  });

  testWidgets('what a stand told is written, line by line', (tester) async {
    StandWatch.heard(const PointerHoverEvent());
    told = 'app at 201 ms\nfaults 3\napp stood 640 ms\n';
    await tester.pump(StandWatch.every);

    final lines = await written(tester);
    expect(lines.first, endsWith('a thread stood'));
    expect(lines.sublist(2), [
      'app at 201 ms',
      'faults 3',
      'app stood 640 ms',
    ]);
    expect(jobs().existsSync(), isFalse);
    await handGone(tester);
  });

  testWidgets('🚨what the engine drew and keeps unsent is written while it '
      'stands, once a stand, with what it says of itself', (tester) async {
    var stood = StandWatch.longFrame - const Duration(milliseconds: 1);
    var asked = 0;
    StandWatch.leftOpen = () => (
      stood: stood,
      says: () {
        asked += 1;
        return 'left open +200000 as-one=1\nsubmit #7 unfinished\n';
      },
    );
    StandWatch.heard(const PointerHoverEvent());
    await tester.pump(StandWatch.every);
    expect(await written(tester), isEmpty, reason: 'a step on its way');

    stood = StandWatch.longFrame;
    await tester.pump(StandWatch.every);
    final lines = await written(tester);
    expect(lines.first, endsWith('the engine kept what was drawn'));
    expect(lines.sublist(2), [
      'for 200 ms',
      'left open +200000 as-one=1',
      'submit #7 unfinished',
    ]);
    stood *= 3;
    await tester.pump(StandWatch.every);
    expect(await written(tester), lines, reason: 'the same stand');
    expect(asked, 1);

    stood = Duration.zero;
    await tester.pump(StandWatch.every);
    stood = StandWatch.longFrame;
    await tester.pump(StandWatch.every);
    expect(await written(tester), hasLength(lines.length * 2));
    await handGone(tester);
  });

  testWidgets('the engine\'s jobs that took long are written apart, and put '
      'out no stand of the app\'s — one told with it stays beside it', (
    tester,
  ) async {
    StandWatch.heard(const PointerHoverEvent());
    told = 'engine at 201 ms\nengine stood 640 ms\n';
    await tester.pump(StandWatch.every);
    expect(
      (await written(tester, jobs())).sublist(2),
      ['engine at 201 ms', 'engine stood 640 ms'],
    );
    expect(log().existsSync(), isFalse);

    told = 'engine at 201 ms\napp at 203 ms\n';
    await tester.pump(StandWatch.every);
    expect(
      (await written(tester)).sublist(2),
      ['engine at 201 ms', 'app at 203 ms'],
    );
    await handGone(tester);
  });

  testWidgets('a frame that took long under a hand is written, with where '
      'the time went', (tester) async {
    FrameTiming frame({
      int begun = 0,
      int build = 4,
      int queue = 0,
      int raster = 6,
    }) => FrameTiming(
      vsyncStart: 0,
      buildStart: begun * 1000,
      buildFinish: (begun + build) * 1000,
      rasterStart: (begun + build + queue) * 1000,
      rasterFinish: (begun + build + queue + raster) * 1000,
      rasterFinishWallTime: 0,
    );
    StandWatch.drawn([frame(build: 900, raster: 900)]);
    expect(await written(tester), isEmpty, reason: 'no hand is on it');

    StandWatch.heard(const PointerHoverEvent());
    StandWatch.drawn([frame(begun: 50, build: 50, queue: 50, raster: 49)]);
    expect(await written(tester), isEmpty);
    StandWatch.drawn([
      frame(raster: 196),
      frame(),
      frame(begun: 300),
      frame(queue: 400),
    ]);
    final lines = await written(tester);
    expect(lines.first, endsWith('a frame took long'));
    expect(lines, hasLength(5));
    expect(
      lines[2],
      endsWith('begun after 0 ms build 4 ms raster 196 ms of 200 ms'),
    );
    expect(
      lines[3],
      endsWith('begun after 300 ms build 4 ms raster 6 ms of 310 ms'),
    );
    expect(
      lines[4],
      endsWith('begun after 0 ms build 4 ms raster 6 ms of 410 ms'),
    );
    await handGone(tester);
  });

  testWidgets('a frame asked for that did not begin is written once it has, '
      'one that came in time is not', (tester) async {
    StandWatch.heard(const PointerHoverEvent());
    Future<void> frameAfter(int beats) async {
      SchedulerBinding.instance.scheduleFrame();
      await tester.pump(StandWatch.every * beats);
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
      await tester.pump(StandWatch.every);
    }

    await frameAfter(3);
    expect(await written(tester), isEmpty);
    await frameAfter(6);
    final lines = await written(tester);
    expect(lines.first, endsWith('a frame asked for was not begun'));
    expect(lines.last, 'for 300 ms');
    await frameAfter(3);
    expect(await written(tester), lines);

    // None asked for is none waited for, and frames that come one after
    // another are no one frame's wait.
    await tester.pump(StandWatch.every * 8);
    for (var frame = 0; frame < 8; frame += 1) {
      SchedulerBinding.instance.scheduleFrame();
      await tester.pump(StandWatch.every);
    }
    await tester.pump(StandWatch.every);
    expect(await written(tester), lines);
    await handGone(tester);
  });

  testWidgets('a screen that had no beat is written once they come again, '
      'one a frame late is not', (tester) async {
    Future<void> looked(int age) {
      screen.age = age;
      return tester.pump(StandWatch.every);
    }

    StandWatch.heard(const PointerHoverEvent());
    await looked(-7);
    await looked(99);
    await looked(3);
    expect(await written(tester), isEmpty);
    await looked(100);
    await looked(150);
    screen.says = false;
    await looked(3);
    expect(await written(tester), isEmpty, reason: 'it does not say');
    screen.says = true;
    await looked(3);
    final lines = await written(tester);
    expect(lines.first, endsWith('the screen had no beat'));
    expect(lines.last, 'for 150 ms');
    await looked(4);
    expect(await written(tester), lines);
    await looked(100);
    await looked(4);
    expect((await written(tester)).last, 'for 100 ms');
    await handGone(tester);
  });

  test('the screen\'s beats are the engine\'s word of them', () {
    StandWatch.debugForget();
    expect(StandWatch.display(), same(QaDisplayTiming.instance));
    expect(StandWatch.display(), Platform.isWindows ? isNotNull : isNull);
  });

  testWidgets('a cursor that stood under a held pen or mouse is written, '
      'one under a finger or a hover is not', (tester) async {
    var now = Duration.zero;
    HeldPointer.debugNow = () => now;
    AppStands.debugCursor = () => (x: 7, y: 7, flags: 1);
    var late = [9, 0, 0, 0, 0, 0, 0, 1];
    StandWatch.penHeard = () => late;
    void stroke(PointerDeviceKind kind, {bool cancelled = false}) {
      StandWatch.heard(PointerDownEvent(pointer: 4, kind: kind));
      // Another pointer's word is none of its.
      StandWatch.heard(
        PointerHoverEvent(kind: kind, position: const Offset(900, 0)),
      );
      now += const Duration(milliseconds: 250);
      late = [late.first + 3, 0, 0, 0, 0, 0, 0, late.last + 1];
      StandWatch.heard(
        PointerMoveEvent(
          pointer: 4,
          kind: kind,
          position: const Offset(40, 0),
        ),
      );
      StandWatch.heard(
        cancelled
            ? PointerCancelEvent(pointer: 4, kind: kind)
            : PointerUpEvent(pointer: 4, kind: kind),
      );
    }

    stroke(PointerDeviceKind.touch);
    expect(await written(tester), isEmpty);
    stroke(PointerDeviceKind.mouse);
    stroke(PointerDeviceKind.stylus, cancelled: true);
    final lines = await written(tester);
    expect(lines.first, endsWith('a held pointer and the cursor parted'));
    String stood(String kind) =>
        'cursor stood 250 ms from 0 ms after the press while the $kind went '
        '40 px, cursor flags 1';
    expect(
      lines.where((line) => line.startsWith('cursor ')),
      [stood('mouse'), stood('stylus')],
    );
    expect(
      lines.where((line) => line.startsWith('the pen was heard')),
      ['the pen was heard: within 1 ms 3, later 1'],
      reason: 'the pen\'s own alone, since its press',
    );
    await handGone(tester);
  });

  testWidgets('a press whose lift never came is written as the next comes', (
    tester,
  ) async {
    var now = Duration.zero;
    HeldPointer.debugNow = () => now;
    AppStands.debugCursor = () => (x: 7, y: 7, flags: 1);
    const pen = PointerDeviceKind.stylus;
    StandWatch.heard(const PointerDownEvent(pointer: 4, kind: pen));
    now += const Duration(milliseconds: 120);
    StandWatch.heard(
      const PointerMoveEvent(pointer: 4, kind: pen, position: Offset(0, 50)),
    );
    expect(await written(tester), isEmpty);
    StandWatch.heard(const PointerDownEvent(pointer: 5, kind: pen));
    expect(
      (await written(tester)).last,
      'cursor stood 120 ms from 0 ms after the press while the stylus went '
      '50 px, cursor flags 1',
    );
    await handGone(tester);
  });

  testWidgets('between its words a held pointer is looked at with each beat', (
    tester,
  ) async {
    var (now, x) = (Duration.zero, 0);
    HeldPointer.debugNow = () => now;
    AppStands.debugCursor = () => (x: x, y: 7, flags: 1);
    StandWatch.heard(
      const PointerDownEvent(pointer: 4, kind: PointerDeviceKind.mouse),
    );
    for (var beat = 0; beat < 4; beat += 1) {
      now += StandWatch.every;
      x += 30;
      await tester.pump(StandWatch.every);
    }
    StandWatch.heard(
      const PointerUpEvent(pointer: 4, kind: PointerDeviceKind.mouse),
    );
    expect(
      (await written(tester)).last,
      'mouse stood 200 ms from 0 ms after the press while the cursor went '
      '120 px, cursor flags 1',
    );
    await handGone(tester);
  });

  testWidgets('a pen held down that said nothing is written, one that '
      'hovered or was lifted is not', (tester) async {
    [
      pen(0, down: false),
      pen(5000, down: false),
      pen(5010),
      pen(5990),
      pen(6000, down: false),
      pen(9000),
    ].forEach(StandWatch.heard);
    expect(await written(tester), isEmpty);

    StandWatch.heard(pen(10000));
    final lines = await written(tester);
    expect(lines.first, endsWith('a pen held down said nothing'));
    expect(lines.last, 'for 1000 ms');
    await handGone(tester);
  });

  testWidgets('how late the pen was heard is written once the hand is gone, '
      'and again where twice as many were', (tester) async {
    var late = [600, 300, 60, 30, 6, 2, 0, 1];
    StandWatch.penHeard = () => late;
    Future<List<String>> afterAHand() async {
      StandWatch.heard(const PointerHoverEvent());
      await handGone(tester);
      return written(tester, heardLog());
    }

    expect(await afterAHand(), isEmpty, reason: '999: too few to tell by');
    late = [601, 300, 60, 30, 6, 2, 0, 1];
    final told = await afterAHand();
    expect(told.first, endsWith('how late the pen was heard'));
    expect(told.skip(2), [
      '1000 messages',
      'within 1 ms 601',
      'within 2 ms 300',
      'within 4 ms 60',
      'within 8 ms 30',
      'within 16 ms 6',
      'within 32 ms 2',
      'within 64 ms 0',
      'later 1',
    ]);

    late = [1600, 300, 60, 30, 6, 2, 0, 1];
    expect(await afterAHand(), told, reason: '1999');
    late = [1601, 300, 60, 30, 6, 2, 0, 1];
    expect((await afterAHand()).skip(told.length + 2).first, '2000 messages');
    expect(await written(tester), isEmpty, reason: 'nothing stood');
  });
}

/// A screen whose last beat was [age] ms ago.
class _Screen implements DisplayTiming {
  int age = 0;
  bool says = true;

  @override
  int get nowMicros => 5000000;

  @override
  VblankGrid? vblankGrid() => says
      ? (
          vblankMicros: 0,
          periodMicros: 6944.4,
          composedVblankMicros: nowMicros - age * 1000,
          composedEveryMicros: 6944.4,
        )
      : null;

  @override
  void waitUntil(int micros) {}

  @override
  bool composeEveryVblank({required bool on}) => false;
}
