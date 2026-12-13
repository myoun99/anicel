import 'package:flutter/foundation.dart' show visibleForTesting;

/// Work of the UI's thread the frame clock says apart within a frame's
/// paint (`UiFrameClock`, the debug window's `longest` row).
enum UiWork {
  /// A frame of an engine screen drawn where it was asked for
  /// (`ScreenTexture.present`) — the canvas's, the grid's.
  screens,

  /// A step of the live rows written into the picture a canvas shows
  /// (`FramePictureView`) — as its paint begins, or as its screen's frame
  /// is drawn, within [screens].
  steps,
}

/// 🔬The microseconds the UI's thread spent on each [UiWork], counted as
/// it goes: the frame clock reads them as a frame's paint begins and ends,
/// and what moved between is that paint's.
///
/// 🔬브러시/렌더링 2026-12-14 (card the-start-of-every-stroke-stalls-on-
/// the-galaxy-tab): build 1109's first stroke on a Galaxy Tab held the
/// UI's thread 53–58 ms, 47–52 of it painting — and only the app's first
/// stroke: a stroke made into a cel emptied again (undone) painted 1 ms
/// (검증/메인PC 02:54). In the test VM the first stroke's canvas frame drew
/// for 28–34 ms against under 0.3 after, most of it writing the stroke's
/// first step into the canvas's picture — but much of a VM's first time
/// through code is its compiling it, which a release build never does.
/// This says, on the device, what of such a paint was the screens' and
/// what the step's.
abstract final class UiWorkClock {
  static final Stopwatch _clock = Stopwatch()..start();
  static final List<int> _spent = List.filled(UiWork.values.length, 0);

  /// Test seam: the clock [timed] reads, in microseconds.
  @visibleForTesting
  static int Function()? debugMicros;

  static int _now() => debugMicros?.call() ?? _clock.elapsedMicroseconds;

  /// [body]'s answer, the time it took counted as [work]'s.
  static T timed<T>(UiWork work, T Function() body) {
    final from = _now();
    try {
      return body();
    } finally {
      _spent[work.index] += _now() - from;
    }
  }

  /// The microseconds spent on [work] so far.
  static int spent(UiWork work) => _spent[work.index];
}
