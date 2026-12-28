import 'dart:developer' show Timeline;
import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuPlaceTook, GpuPlaceWhose;

import 'package:anicel/src/native/pointer_stamps.dart';
import 'package:anicel/src/native/qa_memory.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';
import 'package:anicel/src/ui/debug/engine_behind.dart';
import 'package:anicel/src/ui/debug/engine_stages.dart';
import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/frame_stats_readout.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/pointer_clock.dart';
import 'package:anicel/src/ui/debug/ui_frame_parts.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/text_finders.dart';

/// 🔬The debug window on the Galaxy Tab's screen, 1579x986 logical
/// (🗣️관제 2026-11-24, card one-debug-window-shows-everything: 「갤탭 한
/// 화면에 잘림 없이, 자리 예약」): every line in the app's own face is as
/// wide as its column lets it be, and no column runs past the screen —
/// with every place of the engine's stages it shows told, the longest the
/// window says. On a smaller screen the window is made smaller, never cut.
void main() {
  setUpAll(loadTheAppFaces);

  setUp(() {
    MeasurementMode.reset();
    EngineStages.install();
    FrameStats.install();
    FrameStats.reset();
  });

  tearDown(() {
    MeasurementMode.reset();
    EngineStages.forget();
    FrameStats.reset();
    ScreenTexture.tookAsItWentUp = null;
  });

  testWidgets('every line fits its column and every column the screen', (
    tester,
  ) async {
    await _openAtItsLongest(tester, const Size(1579, 986));

    expect(tester.takeException(), isNull, reason: 'a column ran past');

    // Laid as they are, not made smaller to fit: on this screen the
    // columns are as tall as the window lets them be.
    final body = _body(tester);
    final laid = body.child!.size;
    expect(
      laid.height,
      lessThanOrEqualTo(body.size.height + 0.5),
      reason: 'the columns are ${laid.height.round()} tall in '
          '${body.size.height.round()} — made smaller to fit',
    );
    expect(laid.width, lessThanOrEqualTo(body.size.width + 0.5));

    final clipped = _clipped(tester);
    expect(clipped, isEmpty, reason: clipped.join('\n'));
  });

  testWidgets('on a smaller screen the columns are laid as on the Galaxy '
      'Tab and made smaller, no line cut', (tester) async {
    await _openAtItsLongest(tester, const Size(1000, 700));

    expect(tester.takeException(), isNull, reason: 'a column ran past');
    final body = _body(tester);
    expect(body.child!.size.width, 1579);
    expect(body.size.width, lessThan(1579));

    final clipped = _clipped(tester);
    expect(clipped, isEmpty, reason: clipped.join('\n'));
  });
}

final _window = find.byKey(const ValueKey<String>('debug-window'));

RenderFittedBox _body(WidgetTester tester) =>
    tester.renderObject<RenderFittedBox>(
      find.byKey(const ValueKey<String>('debug-window-body')),
    );

/// The window open on a screen of [size], with the stages at their
/// longest: more places than are shown, each with the widest figures a
/// frame is likely to say.
Future<void> _openAtItsLongest(WidgetTester tester, Size size) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // The OS's mappings at their longest: every one the engine names, each
  // a long path.
  QaMemory.debugMappings = () => [
    for (var at = 0; at < mappingsNamed; at += 1)
      '/data/app/~~${'x' * 22}==/com.myoun.anicel-${'y' * 22}==/lib/arm64/'
          'libmapping_$at.so 1234.5',
    'read 123 ms',
  ].join('  ');
  addTearDown(() => QaMemory.debugMappings = null);

  await tester.pumpWidget(
    // No theme: the window sets its own face (DebugType), whatever the
    // app's theme says.
    const MaterialApp(home: DebugWindowHost(child: SizedBox())),
  );
  MeasurementMode.debugWindow.value = true;
  await tester.pump();

  // Every kind, asks among them: their lines fill as the places' do.
  GpuPlaceTook place(int at) => (
    whose: GpuPlaceWhose.values[at % GpuPlaceWhose.values.length],
    place: 'packages/gpu_engine/rust/src/kernels/composite/a_place_$at.rs:'
        '${1000 + at}',
    times: 125,
    micros: 123456 + at,
    longest: 98765,
    groups: 123456,
  );
  EngineStages.wentUp((draw: 12345, finish: 234567, show: 3456, went: null), [
    for (
      var at = 0;
      at < 3 * (EngineStages.placesShown + EngineStages.asksShown);
      at += 1
    )
      place(at),
  ]);
  // The regions that retook at their longest: more than the row names,
  // each with the widest figures (F-656).
  for (var at = 0; at < 2 * FrameStatsLines.regionsTold + 10; at += 1) {
    StillRaster.debugTook(
      'canvas-navigation-region-$at',
      takes: 9999,
      bytes: 4 * 999990000,
    );
  }
  // The longest frames' rows at their longest: every entry a row shows,
  // each with wide figures, and every place a long one.
  final now = Timeline.now;
  FrameStats.debugRecord([
    for (var at = 0; at < ScreenTexture.longestKept; at += 1)
      FrameTiming(
        vsyncStart: now - 300000,
        buildStart: now - 299000,
        buildFinish: now - 299000 + 234567 + at,
        rasterStart: now,
        rasterFinish: now + 234567 + at,
        rasterFinishWallTime: now + 234567 + at,
      ),
  ]);
  for (var at = 0; at < ScreenTexture.longestKept; at += 1) {
    PointerClock.cameIn(pointerStampMicros() - 234567 - at);
  }
  String submit(int at, String ended) =>
      'submit #${1000 + at} at ${123456789 + at} '
      'packages/gpu_engine/rust/src/kernels/composite/a_place_$at.rs:'
      '${1000 + at} dispatches=123 groups=123 $ended';
  // Each finish told part by part, the parts adding up to it as a
  // finish's do, two of them as wide as three figures — the FINISH bar's
  // and the `went` row's at their widest.
  for (var at = 0; at < ScreenTexture.longestKept; at += 1) {
    ScreenTexture.debugWentUp(
      (
        draw: 12345,
        finish: 234567 + at,
        show: 3456,
        went: (
          queued: 123456 + at,
          polled: 100000,
          heard: 10000,
          together: 1111,
        ),
      ),
      submits: [
        for (var one = 0; one < 8; one += 1)
          submit(one, 'heard=+${234567 + one} done'),
      ].join('\n'),
    );
  }
  // The longest of them with its finish told part by part, each part as
  // wide as the finish, and as many submits not finished as the engine is
  // behind at the most below.
  const longest = 234567 + ScreenTexture.longestKept;
  ScreenTexture.longestUps.tell(
    longest,
    () => (
      up: (
        draw: 12345,
        finish: longest,
        show: 3456,
        went: (
          queued: longest,
          polled: longest,
          heard: longest,
          together: longest,
        ),
      ),
      atMicros: DateTime.now().microsecondsSinceEpoch,
      submits: [
        for (var one = 0; one < 8; one += 1)
          submit(one, 'heard=+${234567 + one} done'),
        for (var one = 0; one < 64; one += 1) submit(one, 'unfinished'),
      ].join('\n'),
    ),
  );
  // The longest UI frame told, each part as wide as three figures.
  UiFrameClock.longest.tell(
    longest,
    () => (
      atMicros: DateTime.now().microsecondsSinceEpoch,
      parts: (
        begin: longest,
        build: longest,
        layout: longest,
        paint: longest,
        scene: longest,
        after: longest,
      ),
      painting: (screens: longest, steps: longest),
    ),
  );
  EngineBehind.debugNow = () => 64;
  EngineBehind.debugSubmits = () => [
    for (var one = 0; one < 64; one += 1) submit(one % 5, 'unfinished'),
  ].join('\n');
  addTearDown(() {
    EngineBehind.debugNow = null;
    EngineBehind.debugSubmits = null;
    FrameStats.forgetTheLongest();
  });
  FrameStats.debugFeed([
    for (var at = 0; at < 120; at += 1)
      FrameTiming(
        vsyncStart: at * 16000,
        buildStart: at * 16000 + 1000,
        buildFinish: at * 16000 + 45000,
        rasterStart: at * 16000 + 46000,
        rasterFinish: at * 16000 + 123000,
        rasterFinishWallTime: at * 16000 + 123000,
        layerCacheCount: 12,
        layerCacheBytes: 123 << 20,
        pictureCacheCount: 34,
        pictureCacheBytes: 456 << 20,
      ),
  ]);
  FrameStats.publish();
  await tester.pump();
  expect(_window, findsOneWidget);
  expect(
    find.textContaining(RegExp(r'^FINISH  234\.\d ms = queue 123\.\d ')),
    findsOneWidget,
    reason: '⛔premise: the FINISH bar says the finish part by part',
  );
  expect(
    find.textContaining(RegExp(r'went  queue 123\.\d/123\.\d ')),
    findsOneWidget,
    reason: '⛔premise: the went row says the finish part by part',
  );
  const premise = '⛔premise: a row of the longest holds all it shows';
  final [
    waits,
    builds,
    rasters,
    screens,
    itsSubmits,
    itsFinish,
    behindMost,
    madeAt,
  ] = longestLines();
  expect('@'.allMatches(waits), hasLength(longestShown), reason: premise);
  expect(waits, contains(' 23'), reason: premise);
  expect('@'.allMatches(builds), hasLength(longestShown), reason: premise);
  expect(builds, contains(' 235@'), reason: premise);
  final uiFrame = uiLongestRow(UiFrameClock.longest.all.first);
  expect(' 235'.allMatches(uiFrame), hasLength(7), reason: premise);
  expect(
    find.textContaining(
      RegExp(
        r"^UI .* max +[\d.]+  longest's paint  screens 235 · step 235$",
      ),
    ),
    findsOneWidget,
    reason: premise,
  );
  expect(find.text(uiFrame), findsOneWidget, reason: premise);
  expect('@'.allMatches(rasters), hasLength(longestShown), reason: premise);
  expect('@'.allMatches(screens), hasLength(longestShown), reason: premise);
  expect(' +'.allMatches(itsSubmits), hasLength(placesShown), reason: premise);
  expect(' 235'.allMatches(itsFinish), hasLength(4), reason: premise);
  expect(itsFinish, endsWith(' unfinished 64'), reason: premise);
  expect('@'.allMatches(behindMost), hasLength(1), reason: premise);
  expect('×'.allMatches(madeAt), hasLength(placesShown), reason: premise);
  // Each place as long as a row shows one: cut to its tail.
  expect(
    RegExp('[^ ]{$placeShown} \\+').allMatches(itsSubmits),
    hasLength(placesShown),
    reason: premise,
  );
}

/// The window's lines laid to one row and wider than it — a line that
/// wraps is not cut.
List<String> _clipped(WidgetTester tester) => [
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.descendant(of: _window, matching: find.anyRichText()),
  ))
    if (!(paragraph.softWrap && paragraph.maxLines != 1) &&
        paragraph.getMaxIntrinsicWidth(double.infinity) >
            paragraph.size.width + 0.5)
      '${paragraph.text.toPlainText()} '
          '(${paragraph.getMaxIntrinsicWidth(double.infinity).round()} in '
          '${paragraph.size.width.round()})',
];
