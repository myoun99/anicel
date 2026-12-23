import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:gpu_engine/gpu_engine.dart';

import '../models/app_gpu_settings.dart';
import 'kept_on_its_engine.dart';
import 'screen_turns.dart';

/// Where a frame is seen beneath the window: its corner's pixel of the
/// window's, and the floor it lies on there — what the app lays under the
/// picture (`StageFloor`), which the hole over it takes away with it
/// ([GpuUnder.show]).
typedef PlaceBeneath = ({int x, int y, GpuQuadPaint floor});

/// A screen beneath the app's window, as [BeneathTheWindow] asks it: a
/// picture seen at a place on it, whether the window shows what is seen on
/// it from then on, and it let go of ([GpuUnder]).
typedef ScreenBeneath = ({
  void Function(GpuSurface picture, PlaceBeneath place) show,
  Future<bool> Function() look,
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
/// meanwhile, as every frame does where the platform has no such screen —
/// and as all do while it is not asked for
/// ([AppGpuSettings.beneathTheWindow]): asked of each frame as it is drawn,
/// so that thrown, it holds from the next one on.
abstract final class BeneathTheWindow {
  /// The screen, opened at the first ask — null where there is none.
  static final _held = KeptOnItsEngine<GpuEngine?, ScreenBeneath?>((engine) {
    _leaves += 1;
    _found = false;
    return debugOpen(engine);
  }, (screen) => screen?.free());

  /// The screen whose frames are seen on it.
  static Object? _by;

  /// Which leave is under way ([left]) — none where null.
  static int? _leaving;

  /// How many times what was seen there was left, or the screen was
  /// another: what is seen there now is what was, as long as it is one.
  static int _leaves = 0;

  /// Whether a frame put up there failed, or the window shows none of what
  /// is there ([holeLaid]): none goes there again this run.
  static bool _refused = false;

  /// Whether a look has found there what was shown there ([holeLaid]).
  static bool _found = false;

  /// What of [_leaves] is being looked at.
  static int? _looking;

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
      return (
        show: (picture, place) =>
            under.show(picture, place.x, place.y, floor: place.floor),
        look: under.look,
        free: under.free,
      );
    } on GpuRefused {
      return null;
    }
  }

  /// Whether a frame of [screen], drawn by [engine], can go up there now.
  static bool takes(Object screen, GpuEngine? engine) =>
      AppGpu.settings.value.beneathTheWindow &&
      !_refused &&
      (_by == null || identical(_by, screen)) &&
      _held.of(engine) != null;

  /// [picture], a frame of [screen]'s, seen there at [place] once it is
  /// drawn.
  static void show(
    Object screen,
    GpuEngine? engine,
    GpuSurface picture,
    PlaceBeneath place,
  ) {
    assert(takes(screen, engine), 'a frame goes where one can');
    _by = screen;
    _leaving = null;
    _held.of(engine)!.show(picture, place);
  }

  /// [screen] shows a frame of the app's again, or none: another's may be
  /// seen there once Flutter has shown what takes the hole's place — the
  /// frames that lay a hole are two at the most
  /// ([ScreenTurns.framesTillSubmitted]) past the one that lays it no more.
  ///
  /// 🚨★★★NOTHING TAKES AWAY WHAT IS SEEN THERE. A frame of Flutter's with
  /// the hole still in it, shown later than any count of frames says — its
  /// GPU behind —, is a hole over the very picture it was laid over; and
  /// past the last of those Flutter draws over all of it. ↩️Till 2026-12-23
  /// it was taken away three frames later, and a hole shown after that was
  /// one over nothing.
  static void left(Object screen) {
    if (!identical(_by, screen) || _leaving != null) {
      return;
    }
    final leave = _leaving = ++_leaves;
    _onceShown(() => _leaving == leave, () {
      _leaving = null;
      _by = null;
    });
  }

  /// Calls [then] once Flutter has shown the frame being built, or the next,
  /// and those it was handed before — as long as [still] says so.
  ///
  /// 🚨THE FRAMES IT COUNTS ARE ASKED FOR: a stroke seen beneath the window
  /// asks the app for none, and counted alone they came only where something
  /// else did — a brush's cursor. 🔬2026-12-23, a stroke that went on with
  /// nothing else asking: not looked at in 60 s.
  static void _onceShown(
    bool Function() still,
    void Function() then, [
    int frames = ScreenTurns.framesTillSubmitted + 1,
  ]) => SchedulerBinding.instance
    ..addPostFrameCallback((_) {
      if (!still()) {
        return;
      }
      if (frames > 0) {
        _onceShown(still, then, frames - 1);
        return;
      }
      then();
    })
    ..ensureVisualUpdate();

  /// The hole over what is seen there is laid in the frame being painted.
  ///
  /// 🚨THE FIRST OF THEM IS LOOKED THROUGH: where the window shows none of
  /// what lies beneath it — a driver, a session from afar —, the hole is all
  /// the user sees of the canvas, and nothing else says so. Not seen, no
  /// frame goes there again this run, and the canvas is back in the app's
  /// frames (관제 2026-12-22, for the switch to land by: 「그림이 안 보이면
  /// 스스로 지금 길로 돌아온다」). What says so is what is drawn
  /// (rust/src/platform/under.rs), so it may be some strokes till it does.
  static void holeLaid() {
    if (_found || _looking == _leaves) {
      return;
    }
    final seen = _looking = _leaves;
    _onceShown(() => _leaves == seen, () => unawaited(_lookAt(seen)));
  }

  static Future<void> _lookAt(int seen) async {
    final found = await _held.orNull!.look();
    if (_leaves != seen) {
      return;
    }
    if (found) {
      _found = true;
      return;
    }
    refused();
    // Who shows it asks whether it may as each frame is put together.
    SchedulerBinding.instance.scheduleFrame();
  }

  /// A frame put up there failed — its draw or the screen, which is not
  /// told apart — or none of it is seen.
  static void refused() => _refused = true;

  /// How it stands, in a word: the debug window's.
  static String get inAWord => switch (_held.orNull) {
    _ when !AppGpu.settings.value.beneathTheWindow => 'off',
    _ when _refused => 'refused',
    null => _held.isMade ? 'none here' : 'not yet',
    _ => _found ? 'seen' : 'not looked at',
  };

  /// As a run begins: no screen, and none refused.
  @visibleForTesting
  static void debugForget() {
    _held.free();
    _by = null;
    _leaving = null;
    _leaves += 1;
    _refused = false;
    _found = false;
    debugOpen = _open;
  }
}
