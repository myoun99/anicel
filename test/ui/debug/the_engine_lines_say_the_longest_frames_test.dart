import 'dart:developer' show Timeline;
import 'dart:ffi';
import 'dart:ui' show FrameTiming;

import 'package:ffi/ffi.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/pointer_stamps.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';
import 'package:anicel/src/ui/debug/engine_behind.dart';
import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/pointer_clock.dart';

import '../../helpers/app_faces.dart';

/// 🗣️관제 2026-12-01 (cards the-first-stroke-on-a-cel-just-moved-to-stalls-
/// a-fifth-of-a-second, a-transform-drag-over-folder-rows-draws-a-frame-
/// in-a-third-of-a-second): 「릴리스 · 창 없이 가를 숫자」 · 「최악값이 새로
/// 서는 순간 engine.unfinishedSubmits 를 한 번 찍어 디버그 창 한 줄」.
/// 🔬A first stroke stalled a fifth of a second on the thread that draws
/// the screen, only with the debug window shut; the window, opened once
/// the stall is over, says the longest frames since its reset — Flutter's
/// rasters and the screens' finishes, each with when — and what the
/// engine had sent the GPU at the longest: a raster as long with no
/// screen's frame as long beside it is Flutter's own.
void main() {
  // The engine's own words, as rust/src/submits.rs tells them — its files
  // as Windows and as the others name them.
  const told =
      r'submit #124 at 1764558184300000 src\kernels\grid\lay.rs:7 '
      'dispatches=1 groups=64 heard=+1200 done\n'
      r'submit #125 at 1764558184300100 src\kernels\composite\mod.rs:812 '
      'dispatches=3 groups=4096 heard=+208112 done\n'
      'submit #126 at 1764558184300200 src/kernels/dabs/abi.rs:40 '
      'dispatches=1 groups=8 heard=+3400 done\n'
      r'submit #127 at 1764558184300300 src\kernels\fold\mod.rs:9 '
      'dispatches=1 groups=8 heard=+900 last-done\n'
      r'submit #128 at 1764558184300400 src\kernels\composite\mod.rs:812 '
      'dispatches=0 groups=0 unfinished\n';

  const clock = r'\d\d:\d\d\.\d{3}';

  /// The window's line that begins [head], past it.
  String rowOf(String head) =>
      engineLines().singleWhere((line) => line.startsWith(head)).substring(
        head.length,
      );

  /// The line [by] under the one that begins [head] — what goes on from
  /// it, past the indent it is told so by.
  String rowUnder(String head, {int by = 1}) {
    final lines = engineLines();
    final at = lines.indexWhere((line) => line.startsWith(head));
    for (final under in lines.sublist(at + 1, at + 1 + by)) {
      expect(under, startsWith('        '), reason: 'no row going on: $under');
    }
    return lines[at + by].substring(8);
  }

  FrameTiming timing({required int rasterStart, required int rasterMicros}) =>
      FrameTiming(
        vsyncStart: rasterStart - 3000,
        buildStart: rasterStart - 2500,
        buildFinish: rasterStart - 500,
        rasterStart: rasterStart,
        rasterFinish: rasterStart + rasterMicros,
        rasterFinishWallTime: rasterStart + rasterMicros,
      );

  void forgotten() {
    MeasurementMode.reset();
    FrameStats.reset();
    FrameStats.forgetTheLongest();
    ScreenTexture.debugForgetUps();
    EngineBehind.debugNow = null;
    EngineBehind.debugSubmits = null;
  }

  setUp(forgotten);
  tearDown(forgotten);

  test('its eight lines are there with nothing told, each saying so', () {
    expect(rowOf(' long   input  '), '—');
    expect(rowOf(' long   build  '), '—');
    expect(rowOf(' long   raster '), '—');
    expect(rowOf(' long   screen '), '—');
    expect(rowUnder(' long   screen '), '—');
    expect(rowUnder(' long   screen ', by: 2), '—');
    expect(rowOf(' behind most '), '—');
    expect(rowUnder(' behind most '), '—');
  });

  test("🚨Flutter's longest rasters are kept with the window shut, each "
      'with when it began', () {
    expect(
      MeasurementMode.debugWindow.value,
      isFalse,
      reason: '⛔premise: the window is shut',
    );
    final began = Timeline.now - 2000000;
    final onTheWall = DateTime.now().microsecondsSinceEpoch - 2000000;

    FrameStats.debugRecord([
      timing(rasterStart: began - 300000, rasterMicros: 5000),
      timing(rasterStart: began, rasterMicros: 221400),
      timing(rasterStart: began + 400000, rasterMicros: 43000),
    ]);

    expect(FrameStats.latest.value, isNull, reason: 'shut: nothing published');
    final longest = FrameStats.longestRasters.all;
    expect(longest.map((one) => one.micros), [221400, 43000, 5000]);
    expect(longest.first.what.atMicros, closeTo(onTheWall, 500000));
    expect(longest.first.what.buildMicros, 2000);
    expect(
      rowOf(' long   raster '),
      matches('^221@$clock  43@$clock  5@$clock\$'),
    );
  });

  test('🚨the longest a pointer waited to be dealt with are kept with the '
      'window shut, each with when it was stamped', () {
    expect(
      MeasurementMode.debugWindow.value,
      isFalse,
      reason: '⛔premise: the window is shut',
    );
    final onTheWall = DateTime.now().microsecondsSinceEpoch;

    PointerClock.cameIn(pointerStampMicros() - 4000);
    PointerClock.cameIn(pointerStampMicros() - 583000);
    PointerClock.cameIn(pointerStampMicros() - 236000);

    // ⚠️Each is kept as long as it was plus what this line took to be run,
    // which on a busy machine was 12 ms for the first: read as kept, never as
    // stamped.
    final longest = PointerClock.longestWaits.all;
    expect(longest.map((one) => one.micros), [
      inInclusiveRange(583000, 783000),
      inInclusiveRange(236000, 436000),
      inInclusiveRange(4000, 204000),
    ]);
    expect(longest.first.what.atMicros, closeTo(onTheWall - 583000, 200000));
    final [first, second, third] = [
      for (final one in longest) (one.micros / 1000).round(),
    ];
    expect(
      rowOf(' long   input  '),
      matches('^$first@$clock  $second@$clock  $third@$clock\$'),
    );
  });

  test("a stamp on another clock than a pointer's tells nothing — one at "
      "nothing, as a test's, and one ahead of now", () {
    PointerClock.cameIn(0);
    PointerClock.cameIn(pointerStampMicros() + 5000000);

    expect(PointerClock.longestWaits.all, isEmpty);
    expect(rowOf(' long   input  '), '—');
  });

  test("🚨Flutter's longest builds are kept with the window shut, each with "
      'when it began — what its frames held the UI thread', () {
    expect(
      MeasurementMode.debugWindow.value,
      isFalse,
      reason: '⛔premise: the window is shut',
    );
    final began = Timeline.now - 2000000;
    final onTheWall = DateTime.now().microsecondsSinceEpoch - 2000000;
    FrameTiming built(int buildStart, int buildMicros) => FrameTiming(
      vsyncStart: buildStart - 500,
      buildStart: buildStart,
      buildFinish: buildStart + buildMicros,
      rasterStart: buildStart + buildMicros + 100,
      rasterFinish: buildStart + buildMicros + 1100,
      rasterFinishWallTime: buildStart + buildMicros + 1100,
    );

    FrameStats.debugRecord([
      built(began - 300000, 4000),
      built(began, 118600),
      built(began + 400000, 36000),
    ]);

    final longest = FrameStats.longestBuilds.all;
    expect(longest.map((one) => one.micros), [118600, 36000, 4000]);
    expect(longest.first.what.atMicros, closeTo(onTheWall, 500000));
    expect(
      rowOf(' long   build  '),
      matches('^119@$clock  36@$clock  4@$clock\$'),
    );
  });

  test('a row shows the three longest of the eight kept', () {
    final began = Timeline.now;

    FrameStats.debugRecord([
      for (var at = 1; at <= 10; at += 1)
        timing(rasterStart: began + at, rasterMicros: at * 1000),
    ]);

    expect(
      FrameStats.longestRasters.all.map((one) => one.micros ~/ 1000),
      [10, 9, 8, 7, 6, 5, 4, 3],
    );
    expect(
      rowOf(' long   raster '),
      matches('^10@$clock  9@$clock  8@$clock\$'),
    );
  });

  test("🚨the screens' longest finishes are kept, and of the longest what "
      'its engine had heard finished — the longest out first', () {
    final before = DateTime.now().microsecondsSinceEpoch;
    for (final finish in [9000, 211600, 40000, 3000, 100000, 7000]) {
      ScreenTexture.debugWentUp(
        (draw: 1, finish: finish, show: 1, went: null),
        submits: finish == 211600
            ? told
            : 'submit #1 at 5 a/b.rs:1 dispatches=0 groups=0 '
                  'heard=+999000 last-done\n',
      );
    }

    final longest = ScreenTexture.longestUps.all;
    expect(
      longest.map((one) => one.what.up.finish),
      [211600, 100000, 40000, 9000, 7000, 3000],
    );
    expect(longest.first.what.submits, told);
    expect(
      longest.first.what.atMicros,
      inInclusiveRange(before, DateTime.now().microsecondsSinceEpoch),
    );
    expect(
      rowOf(' long   screen '),
      matches('^212@$clock  100@$clock  40@$clock\$'),
    );
    expect(
      rowUnder(' long   screen '),
      'composite/mod.rs:812 +208  dabs/abi.rs:40 +3',
    );
  });

  test("🚨of the screens' longest frame, its finish is told part by part, "
      "and how many of its engine's submits were not finished then", () {
    ScreenTexture.debugWentUp(
      (
        draw: 1,
        finish: 9000,
        show: 1,
        went: (queued: 1000, polled: 2000, heard: 3000, together: 3000),
      ),
    );
    ScreenTexture.debugWentUp(
      (
        draw: 1,
        finish: 46900,
        show: 1,
        went: (queued: 2400, polled: 6200, heard: 35100, together: 3200),
      ),
      submits: told,
    );

    expect(
      rowUnder(' long   screen ', by: 2),
      'queue 2  gpu 6  heard 35  together 3  unfinished 1',
    );
  });

  test('a finish that said no parts is told so, its submits not finished '
      'counted all the same', () {
    ScreenTexture.debugWentUp(
      (draw: 1, finish: 46900, show: 1, went: null),
      submits: told,
    );

    expect(rowUnder(' long   screen ', by: 2), 'finish —  unfinished 1');
  });

  test('a submit told is read by its place and how long it was out — one '
      'not finished by none, and a line that is no submit not at all', () {
    expect(submitsIn('${told}the graphics device is gone\n\n'), [
      (place: 'grid/lay.rs:7', outMicros: 1200),
      (place: 'composite/mod.rs:812', outMicros: 208112),
      (place: 'dabs/abi.rs:40', outMicros: 3400),
      (place: 'fold/mod.rs:9', outMicros: 900),
      (place: 'composite/mod.rs:812', outMicros: null),
    ]);
    expect(submitsIn(''), isEmpty);
    expect(longestOutIn(''), '—');
    expect(
      longestOutIn('submit #9 at 1 a.rs:3 dispatches=0 groups=0 unfinished\n'),
      '—',
      reason: 'none heard finished',
    );
  });

  test('a place longer than a row holds is shown by its tail, where its '
      'file and line are', () {
    const place =
        'src/kernels/a_long_folder_of_kernels/a_very_long_file_name.rs:1234';

    final shown = longestOutIn(
      'submit #9 at 1 $place dispatches=0 groups=0 heard=+5000 done\n',
    );

    expect(shown, 'y_long_file_name.rs:1234 +5');
    expect(shown, hasLength(placeShown + ' +5'.length));
  });

  test('what an engine tells of its submits is read whole', () async {
    final engine = GpuEngine.onFirstAdapter();
    addTearDown(engine.close);
    final pool = GpuPool(engine, 1 << 30);
    addTearDown(pool.free);
    final tile = calloc<Uint8>(gpuTileBytes);
    addTearDown(() => calloc.free(tile));
    pool.store(pool.cel(), [tile], (tile) => tile);
    await engine.done();

    final lines = engine.unfinishedSubmits
        .split('\n')
        .where((line) => line.isNotEmpty);
    expect(lines, isNotEmpty, reason: '⛔premise: it submitted');
    final read = submitsIn(engine.unfinishedSubmits);
    expect(read, hasLength(lines.length));
    expect(
      read.map((submit) => submit.place),
      everyElement(matches(r'^[^/\\]+/[^/\\]+\.rs:\d+$')),
    );
    expect(read.last.outMicros, isNotNull, reason: 'heard finished');
  });

  group('the most the engine was behind', () {
    const behindSeven =
        'submit #1 at 5 src/kernels/a/one.rs:1 dispatches=0 groups=0 '
        'heard=+7 last-done\n'
        'submit #2 at 5 src/kernels/grid/lay.rs:7 dispatches=0 groups=0 '
        'unfinished\n'
        'submit #3 at 5 src/kernels/dabs/abi.rs:40 dispatches=0 groups=0 '
        'unfinished\n'
        'submit #4 at 5 src/kernels/composite/mod.rs:812 dispatches=0 '
        'groups=0 unfinished\n'
        'submit #5 at 5 src/kernels/dabs/abi.rs:40 dispatches=0 groups=0 '
        'unfinished\n'
        'submit #6 at 5 src/kernels/composite/mod.rs:812 dispatches=0 '
        'groups=0 unfinished\n'
        'submit #7 at 5 src/kernels/fold/mod.rs:9 dispatches=0 groups=0 '
        'unfinished\n'
        'submit #8 at 5 src/kernels/composite/mod.rs:812 dispatches=0 '
        'groups=0 unfinished\n';

    /// A frame built with the engine [behind], saying [submits].
    void aFrameWith(int behind, String submits) {
      EngineBehind.debugNow = () => behind;
      EngineBehind.debugSubmits = () => submits;
      FrameStats.debugFeed([
        timing(rasterStart: Timeline.now, rasterMicros: 1000),
      ]);
      FrameStats.publish();
    }

    test('🚨is kept with what the engine said of its submits then: how '
        'many not finished were made at each place, the most first', () {
      aFrameWith(3, 'submit #1 at 5 a/b.rs:1 dispatches=0 groups=0 unfinished');
      aFrameWith(7, behindSeven);
      aFrameWith(5, 'submit #1 at 5 c/d.rs:2 dispatches=0 groups=0 unfinished');

      expect(FrameStats.behindMost.all.single.micros, 7);
      expect(FrameStats.behindMost.all.single.what.submits, behindSeven);
      expect(rowOf(' behind most '), matches('^7@$clock\$'));
      expect(
        rowUnder(' behind most '),
        'composite/mod.rs:812×3  dabs/abi.rs:40×2',
      );
    });

    test('an engine behind nothing is told of nothing', () {
      aFrameWith(0, behindSeven);

      expect(FrameStats.behindMost.all, isEmpty);
      expect(rowOf(' behind most '), '—');
      expect(rowUnder(' behind most '), '—');
    });
  });

  group('the longest are forgotten', () {
    void threeTold() {
      FrameStats.debugRecord([
        timing(rasterStart: Timeline.now, rasterMicros: 9000),
      ]);
      ScreenTexture.debugWentUp((draw: 1, finish: 8000, show: 1, went: null));
      EngineBehind.debugNow = () => 2;
      EngineBehind.debugSubmits = () => '';
      FrameStats.debugFeed([
        timing(rasterStart: Timeline.now, rasterMicros: 1000),
      ]);
      FrameStats.publish();
      PointerClock.cameIn(pointerStampMicros() - 7000);
      const premise = '⛔premise: each was told';
      expect(PointerClock.longestWaits.all, isNotEmpty, reason: premise);
      expect(FrameStats.longestBuilds.all, isNotEmpty, reason: premise);
      expect(FrameStats.longestRasters.all, isNotEmpty, reason: premise);
      expect(ScreenTexture.longestUps.all, isNotEmpty, reason: premise);
      expect(FrameStats.behindMost.all, isNotEmpty, reason: premise);
    }

    test('🚨not as the window shuts — they are read with it opened after '
        'what they are of', () {
      MeasurementMode.debugWindow.value = true;
      threeTold();

      MeasurementMode.debugWindow.value = false;
      FrameStats.reset();

      expect(PointerClock.longestWaits.all, isNotEmpty);
      expect(FrameStats.longestBuilds.all, isNotEmpty);
      expect(FrameStats.longestRasters.all, isNotEmpty);
      expect(ScreenTexture.longestUps.all, isNotEmpty);
      expect(FrameStats.behindMost.all, isNotEmpty);
    });

    testWidgets("by the window's reset, its lines saying so", (tester) async {
      await loadTheAppFaces();
      FrameStats.install();
      await tester.pumpWidget(
        const MaterialApp(home: DebugWindowHost(child: SizedBox())),
      );
      MeasurementMode.debugWindow.value = true;
      threeTold();
      await tester.pump();
      final lines = find.byKey(DebugWindow.linesKey);
      Finder said(Pattern words) => find.descendant(
        of: lines,
        matching: find.textContaining(words),
      );
      expect(said(RegExp(' long   input  7@$clock')), findsOneWidget);
      expect(said(RegExp(' long   build  2@$clock')), findsOneWidget);
      expect(said(RegExp(' long   raster 9@$clock')), findsOneWidget);
      expect(said(RegExp(' long   screen 8@$clock')), findsOneWidget);
      expect(said(RegExp(' behind most 2@$clock')), findsOneWidget);

      // The engine behind no more: one still behind is told again at the
      // next reading, as it is behind then.
      EngineBehind.debugNow = () => 0;
      await tester.tap(
        find.byKey(const ValueKey<String>('debug-window-reset')),
      );
      await tester.pump();

      expect(PointerClock.longestWaits.all, isEmpty);
      expect(FrameStats.longestBuilds.all, isEmpty);
      expect(FrameStats.longestRasters.all, isEmpty);
      expect(ScreenTexture.longestUps.all, isEmpty);
      expect(FrameStats.behindMost.all, isEmpty);
      expect(said(' long   input  —'), findsOneWidget);
      expect(said(' long   build  —'), findsOneWidget);
      expect(said(' long   raster —'), findsOneWidget);
      expect(said(' long   screen —'), findsOneWidget);
      expect(said(' behind most —'), findsOneWidget);
      // The two rows that go on from the longest screen's, and the one
      // from the most behind's.
      expect(said(RegExp(r'^        —$')), findsNWidgets(3));
    });
  });
}
