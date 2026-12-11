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
          2 => frame(number, buildMs: 1, rasterMs: 2),
          4 => frame(number, buildMs: 2, rasterMs: 8),
          6 => frame(number, buildMs: 1, rasterMs: 4),
          _ => frame(number),
        },
    ];
    for (final number in [2, 4, 6]) {
      FilmFrames.mark(number);
    }
    final film = FilmFrames.over(window, seconds: 1, hertz: 120)!;
    expect(film.filmPerSecond, 3);
    expect(film.othersPerSecond, 7);
    expect(film.buildRasterP50, closeTo(5, 1e-9));
    expect(film.buildRasterP95, closeTo(10, 1e-9));
    expect(
      film.overPeriod,
      closeTo(1 / 3, 1e-9),
      reason: 'one of three past 8.33 ms',
    );
  });

  test('none marked, or marks let go of, is no FILM line', () {
    final window = [for (var n = 1; n <= 4; n += 1) frame(n)];
    expect(FilmFrames.over(window, seconds: 1, hertz: 120), isNull);
    FilmFrames.mark(2);
    FilmFrames.reset();
    expect(FilmFrames.over(window, seconds: 1, hertz: 120), isNull);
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

    FilmFrames.mark(3);
    FrameStats.publish();
    expect(FrameStats.latest.value!.film, isNotNull);
    expect(filmLine(), isTrue);
  });
}
