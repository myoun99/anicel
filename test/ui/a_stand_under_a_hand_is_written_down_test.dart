import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_stands.dart';
import 'package:anicel/src/services/diagnostics/kept_log.dart';
import 'package:anicel/src/ui/stand_watch.dart';

import '../helpers/settle_async.dart';

/// 🎯Card the-app-halts-for-two-seconds-just-after-the-pen-is-down: while a
/// hand is on the app this isolate says it has its turns, and what a stand
/// told is written — and a pen that says nothing while it is down, which
/// looks the same to the hand.
void main() {
  final beats = <bool>[];
  String? told;

  File log() => File(standLog.path);
  File jobs() => File(longJobLog.path);
  void clear() {
    for (final file in [log(), jobs()]) {
      if (file.existsSync()) {
        file.deleteSync();
      }
    }
  }

  setUp(() {
    beats.clear();
    told = null;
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
    StandWatch.debugForget();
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
    StandWatch.install(build: '1227');
    hears.route(const PointerHoverEvent());
    expect(beats, isEmpty);

    StandWatch.install();
    hears.route(const PointerHoverEvent());
    expect(beats, [true]);
    await tester.pump(StandWatch.rest);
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

  testWidgets('a frame that took long under a hand is written, with which of '
      'its threads it took', (tester) async {
    FrameTiming frame({required int build, required int raster}) =>
        FrameTiming(
          vsyncStart: 0,
          buildStart: 0,
          buildFinish: build * 1000,
          rasterStart: build * 1000,
          rasterFinish: (build + raster) * 1000,
          rasterFinishWallTime: 0,
        );
    StandWatch.drawn([frame(build: 900, raster: 900)]);
    expect(await written(tester), isEmpty, reason: 'no hand is on it');

    StandWatch.heard(const PointerHoverEvent());
    StandWatch.drawn([frame(build: 199, raster: 199)]);
    expect(await written(tester), isEmpty);
    StandWatch.drawn([
      frame(build: 4, raster: 200),
      frame(build: 5, raster: 6),
      frame(build: 200, raster: 7),
    ]);
    final lines = await written(tester);
    expect(lines.first, endsWith('a frame took long'));
    expect(lines, hasLength(4));
    expect(lines[2], endsWith('build 4 ms raster 200 ms'));
    expect(lines[3], endsWith('build 200 ms raster 7 ms'));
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
}
