import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:gpu_engine/gpu_engine.dart';

import 'screen_turns.dart';

/// A screen beneath the app's window, as [BeneathTheWindow] asks it: a
/// picture seen on it with its corner at a pixel of the window's, nothing
/// seen on it, and it let go of ([GpuUnder]).
typedef ScreenBeneath = ({
  void Function(GpuSurface picture, int x, int y) show,
  void Function() hide,
  void Function() free,
});

/// 🚨THE ONE SCREEN BENEATH THE APP'S WINDOW, AND WHOSE FRAMES ARE SEEN ON
/// IT: a frame a screen puts up there (`ScreenTexture.present`'s
/// `beneath`) is seen from the compositor's next frame on, through a hole
/// in what Flutter draws (`EngineScreenTexture.layerOf`) — in no frame of
/// the app's.
///
/// 🗣️유저 2026-12-21 (card a-stroke-trails-three-times-tvpaints): 「일단
/// 최우선항목은 선이 펜을 늦게 따라오는점이야」. 🔬Main PC, 2026-12-22, five
/// programs drawn on by one pen, the machine under load: the line ran 29.6
/// ms behind the pen here and 49.7 ms in the app's own frames; quiet, 11.4
/// and 23.5.
///
/// One screen's at a time: a second canvas's frames go up in the app's
/// meanwhile, as every frame does where the platform has no such screen.
abstract final class BeneathTheWindow {
  static ({GpuEngine? on, ScreenBeneath? screen})? _held;

  /// The screen whose frames are seen on it.
  static Object? _by;

  /// Which leave is under way ([left]) — none where null.
  static int? _leaving;
  static int _leaves = 0;

  /// Whether a frame put up there failed: none goes there again this run.
  static bool _refused = false;

  /// How a screen beneath the window is come by on an engine: null where
  /// there is none.
  @visibleForTesting
  static ScreenBeneath? Function(GpuEngine? engine) debugOpen = _open;

  static ScreenBeneath? _open(GpuEngine? engine) {
    if (engine == null) {
      return null;
    }
    try {
      final under = GpuUnder(engine);
      return (show: under.show, hide: under.hide, free: under.free);
    } on GpuRefused {
      return null;
    }
  }

  /// Whether a frame of [screen], drawn by [engine], can go up there now.
  static bool takes(Object screen, GpuEngine? engine) =>
      !_refused &&
      (_by == null || identical(_by, screen)) &&
      _on(engine) != null;

  /// The screen on [engine], opened at the first ask — and again where the
  /// app's engine is another since.
  static ScreenBeneath? _on(GpuEngine? engine) {
    if (_held case (:final on, :final screen) when identical(on, engine)) {
      return screen;
    }
    _held?.screen?.free();
    final screen = debugOpen(engine);
    _held = (on: engine, screen: screen);
    return screen;
  }

  /// [picture], a frame of [screen]'s, seen there with its corner [at] a
  /// pixel of the window's, once it is drawn.
  static void show(
    Object screen,
    GpuEngine? engine,
    GpuSurface picture,
    (int, int) at,
  ) {
    assert(takes(screen, engine), 'a frame goes where one can');
    _by = screen;
    _leaving = null;
    final (x, y) = at;
    _on(engine)!.show(picture, x, y);
  }

  /// [screen] shows a frame of the app's again, or none: what is seen there
  /// goes once Flutter has shown what takes the hole's place — the frames
  /// that lay a hole are two at the most ([ScreenTurns.framesTillSubmitted])
  /// past the one that lays it no more.
  static void left(Object screen) {
    if (!identical(_by, screen) || _leaving != null) {
      return;
    }
    _goIn(ScreenTurns.framesTillSubmitted + 1, _leaving = ++_leaves);
  }

  static void _goIn(int frames, int leave) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_leaving != leave) {
        return;
      }
      if (frames > 0) {
        _goIn(frames - 1, leave);
        return;
      }
      _leaving = null;
      _by = null;
      _held?.screen?.hide();
    });
  }

  /// A frame put up there failed — its draw or the screen, which is not
  /// told apart.
  static void refused() => _refused = true;

  /// As a run begins: no screen, and none refused.
  @visibleForTesting
  static void debugForget() {
    _held?.screen?.free();
    _held = null;
    _by = null;
    _leaving = null;
    _refused = false;
    debugOpen = _open;
  }
}
