import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/debug/film_frames.dart';
import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/frame_stats_readout.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';

/// 🔬Card playback-frame-raster-is-the-whole-window (12-10, the 0011 A/B):
/// which of the frames that showed a playing run's next film frame ran
/// past the screen's refresh period, and how many presents a second were
/// no film frame — the debug window's FILM line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Frame [number], built and rastered in [buildMs] + [rasterMs], its
  /// vsync [atMs] in.
  FrameTiming frame(
    int number, {
    double buildMs = 1,
    double rasterMs = 0,
    int atMs = 0,
  }) {
    int us(double ms) => (ms * 1000).round();
    final vsync = us(atMs.toDouble());
    final built = vsync + us(buildMs);
    final rastered = built + us(rasterMs);
    return FrameTiming(
      vsyncStart: vsync,
      buildStart: vsync,
      buildFinish: built,
      rasterStart: built,
      rasterFinish: rastered,
      rasterFinishWallTime: rastered,
      frameNumber: number,
    );
  }

  setUp(FilmFrames.reset);
  tearDown(FilmFrames.reset);

  test('the frames marked are timed apart from the rest, beside the '
      'refresh period', () {
    final window = [
      for (var number = 1; number <= 10; number += 1)
        switch (number) {
          2 => frame(number, buildMs: 1, rasterMs: 2, atMs: 20),
          4 => frame(number, buildMs: 2, rasterMs: 8, atMs: 40),
          6 => frame(number, buildMs: 1, rasterMs: 4, atMs: 60),
          _ => frame(number, atMs: number * 10),
        },
    ];
    for (final number in [2, 4, 6]) {
      FilmFrames.mark(number);
    }
    final film = FilmFrames.over(window, hertz: 120)!;
    expect(film.filmPerSecond, closeTo(50, 1e-9), reason: 'two of 20 ms');
    expect(film.othersPerSecond, closeTo(50, 1e-9), reason: '3 and 5');
    expect(film.buildRasterP50, closeTo(5, 1e-9));
    expect(film.buildRasterP95, closeTo(10, 1e-9));
    expect(
      film.overPeriod,
      closeTo(1 / 3, 1e-9),
      reason: 'one of three past 8.33 ms',
    );
  });

  test('none marked, or marks let go of, is no FILM line', () {
    final window = [for (var n = 1; n <= 4; n += 1) frame(n, atMs: n * 10)];
    expect(FilmFrames.over(window, hertz: 120), isNull);
    FilmFrames.mark(2);
    expect(FilmFrames.over(window, hertz: 120), isNull, reason: 'one');
    FilmFrames.mark(3);
    expect(FilmFrames.over(window, hertz: 120), isNotNull);
    FilmFrames.reset();
    expect(FilmFrames.over(window, hertz: 120), isNull);
  });

  test('a run is paced over its own frames, not over the frames before it '
      'began or after it stopped', () {
    // 120 Hz, a film frame every fifth scan from the 20th to the 70th —
    // 24 a second — and the window's scans either side of it.
    const scan = 1000 / 120;
    final window = [
      for (var n = 0; n < 100; n += 1) frame(n, atMs: (n * scan).round()),
    ];
    for (var n = 20; n <= 70; n += 5) {
      FilmFrames.mark(n);
    }
    final film = FilmFrames.over(window, hertz: 120)!;
    expect(film.filmPerSecond, closeTo(24, 0.1));
    expect(film.othersPerSecond, closeTo(96, 0.4));
  });

  test('the debug window writes the FILM line from what the window held, '
      'and none where no film frame was shown', () {
    FrameStats.install();
    FrameStats.reset();
    addTearDown(FrameStats.reset);
    MeasurementMode.debugWindow.value = true;
    addTearDown(() => MeasurementMode.debugWindow.value = false);
    FrameStats.debugFeed([
      for (var n = 1; n <= 5; n += 1)
        frame(n, rasterMs: n == 3 ? 9 : 1, atMs: n * 10),
    ]);
    FrameStats.publish();
    bool filmLine() => FrameStatsLines.frame(
      FrameStats.latest.value!,
    ).any((line) => line.startsWith('FILM'));
    expect(filmLine(), isFalse);

    FilmFrames.mark(2);
    FilmFrames.mark(3);
    FrameStats.publish();
    expect(FrameStats.latest.value!.film, isNotNull);
    expect(filmLine(), isTrue);
  });
}
