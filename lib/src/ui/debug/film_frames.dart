import 'dart:collection';
import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/foundation.dart' show visibleForTesting;

/// What the frames that showed a run's next film frame cost, beside the
/// screen's refresh period, and how often the app showed others while it
/// ran — the debug window's FILM line ([FilmFrames.over]).
typedef FilmFrameTimes = ({
  double filmPerSecond,
  double othersPerSecond,
  double buildRasterP50,
  double buildRasterP95,
  double overPeriod,
});

/// The frames on which a playing run went to its next film frame, marked
/// by the frame number they were built in ([changed]), and what they cost
/// ([over]).
///
/// 🔬Card playback-frame-raster-is-the-whole-window (검증/서피스 12-10 10:4x,
/// the 0011 A/B): with the frame grid on the screen's own vblank, a film
/// frame at 24 a second on 120 Hz still stood 4 or 6 scans as often as 5,
/// and a fifth of the app's presents never reached the screen — a film
/// frame that misses its vblank stands one scan longer, and the next one
/// shorter. Which of the frames that showed one ran past the refresh
/// period, and how many presents a second were not a film frame (the
/// playhead, the pace readout), is what PresentMon cannot tell.
abstract final class FilmFrames {
  /// The frame numbers marked, oldest first — as many as the debug
  /// window's frames and some.
  static final Queue<int> _marked = ListQueue<int>();
  static const int _kept = 512;

  /// The frame being built showed a run's next film frame.
  static void changed() =>
      mark(PlatformDispatcher.instance.frameData.frameNumber);

  /// Frame [number] showed a run's next film frame ([changed]).
  @visibleForTesting
  static void mark(int number) {
    if (_marked.isNotEmpty && _marked.last == number) {
      return;
    }
    _marked.add(number);
    while (_marked.length > _kept) {
      _marked.removeFirst();
    }
  }

  static void reset() => _marked.clear();

  /// How many frames are marked ([mark]).
  @visibleForTesting
  static int get debugMarked => _marked.length;

  /// The FILM figures over [window] — its frames, oldest first — spanning
  /// [seconds], on a screen at [hertz]: null where none of its frames
  /// showed a film frame.
  static FilmFrameTimes? over(
    List<FrameTiming> window, {
    required double seconds,
    required double hertz,
  }) {
    final marked = _marked.toSet();
    final film = [
      for (final timing in window)
        if (marked.contains(timing.frameNumber))
          timing.buildDuration.inMicroseconds +
              timing.rasterDuration.inMicroseconds,
    ]..sort();
    if (film.isEmpty || seconds <= 0) {
      return null;
    }
    final period = hertz > 0 ? Duration.microsecondsPerSecond / hertz : 0;
    double rank(double p) => film[((film.length - 1) * p).round()] / 1000;
    return (
      filmPerSecond: film.length / seconds,
      othersPerSecond: (window.length - film.length) / seconds,
      buildRasterP50: rank(0.50),
      buildRasterP95: rank(0.95),
      overPeriod: period <= 0
          ? 0
          : film.where((micros) => micros > period).length / film.length,
    );
  }
}
