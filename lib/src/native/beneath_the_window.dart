import 'dart:async';
import 'dart:typed_data' show Uint8List;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:gpu_engine/gpu_engine.dart';

import '../models/app_gpu_settings.dart';
import 'kept_on_its_engine.dart';
import 'screen_turns.dart';

/// Where a frame is seen beneath the window: its corner's pixel of the
/// window's. The floor it lies on is in the picture (`StackedFloor`): the
/// one the app lays under it (`StageFloor`) goes with the hole over it.
typedef PlaceBeneath = ({int x, int y});

/// A screen beneath the app's window, as [BeneathTheWindow] asks it: a
/// picture seen at a place on it — [marked], the spot of it read last a
/// little off —, that spot of a picture read, whether the window shows the
/// mark, a small picture over it — null where there can be none —, and it let
/// go of ([GpuUnder]).
typedef ScreenBeneath = ({
  void Function(
    GpuSurface picture,
    PlaceBeneath place, {
    required bool marked,
  })
  show,
  Future<bool> Function(GpuSurface picture, (int, int) spot) reads,
  Future<bool> Function() look,
  OverTheOneBeneath? Function() over,
  void Function() free,
});

/// A small picture over the one seen beneath the window, as
/// [BeneathTheWindow] asks it: laid, put with its corner on a pixel of the
/// window's — nowhere where null — and whether it went there, and let go of
/// ([GpuOver]).
typedef OverTheOneBeneath = ({
  void Function(SmallPicture picture) lays,
  bool Function(PlaceBeneath? corner) stands,
  void Function() free,
});

/// A picture small enough to be handed over by its texels, four bytes each:
/// their colours times their alpha, and that.
final class SmallPicture {
  const SmallPicture(this.texels, {required this.width, required this.height});

  final Uint8List texels;
  final int width;
  final int height;
}

/// A frame that stands still, for the window to be looked through at a spot
/// of it ([BeneathTheWindow.looksThrough]): its picture, where it stands, the
/// spot's corner on it, whether it stands there yet, and how it is laid
/// again.
typedef FrameThatStands = ({
  GpuSurface picture,
  PlaceBeneath place,
  (int, int) spot,
  bool Function() stands,
  void Function() layAgain,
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
/// and as all do where it was turned off
/// ([AppGpuSettings.beneathTheWindow]): asked of each frame as it is drawn,
/// so that thrown, it holds from the next one on.
abstract final class BeneathTheWindow {
  /// The screen, opened at the first ask — null where there is none.
  static final _held = KeptOnItsEngine<GpuEngine?, ScreenBeneath?>((engine) {
    _opened += 1;
    _found = false;
    return debugOpen(engine);
  }, _letGoOf);

  static void _letGoOf(ScreenBeneath? screen) {
    _over?.free();
    _over = null;
    _overAsked = false;
    _laidOver = null;
    screen?.free();
  }

  /// The small picture over what is seen there, asked of a screen once —
  /// null where it has none —, and what was laid on it last.
  static OverTheOneBeneath? _over;
  static bool _overAsked = false;
  static SmallPicture? _laidOver;

  /// The screen whose frames are seen on it.
  static Object? _by;

  /// Which leave is under way ([left]) — none where null.
  static int? _leaving;

  /// How many times what was seen there was left.
  static int _leaves = 0;

  /// Who is told as the place is free next ([onceFree]).
  static void Function()? _onceFree;

  /// How many screens were opened: a look at one says nothing of the next.
  static int _opened = 0;

  /// Whether a frame put up there failed: none goes there again this run.
  static bool _refused = false;

  /// Whether a look has found there what was put there ([looksThrough]): no
  /// frame goes there before.
  static bool _found = false;

  /// Whether the window is looked through now, and how many looks more it is
  /// given this run: where the window shows none of what is beneath it, each
  /// lays its hole for some frames. My choice (2026-12-23) — a look that
  /// finds nothing says no more than that something of the app's may lie
  /// over the spot.
  static bool _looking = false;
  static int _looksLeft = _looksARun;
  static const int _looksARun = 24;

  /// How long a frame that stands still rests before it is looked through
  /// again, where a look found nothing ([ScreenTexture.looksThrough]): twice
  /// as long each time. My choice (2026-12-30) — a window that fades as it
  /// goes is gone by the first or second, and where the window never shows
  /// what is beneath it the holes laid for it are soon minutes apart.
  static Duration get untilTheNextLook =>
      const Duration(milliseconds: 125) * (1 << (_looksARun - _looksLeft));

  /// The spot a hole is to be laid over, on whose frame, and where that
  /// stands.
  static ({Object screen, PlaceBeneath place, (int, int) spot})?
  _lookedThrough;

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
        show: (picture, place, {required marked}) =>
            under.show(picture, place.x, place.y, marked: marked),
        reads: (picture, spot) => under.reads(picture, spot.$1, spot.$2),
        look: under.look,
        over: () => _openOver(under),
        free: under.free,
      );
    } on GpuRefused {
      return null;
    }
  }

  static OverTheOneBeneath? _openOver(GpuUnder under) {
    try {
      final over = under.over();
      return (
        lays: (picture) =>
            over.lays(picture.texels, picture.width, picture.height),
        stands: (corner) =>
            corner == null ? over.goes() : over.stands(corner.x, corner.y),
        free: over.free,
      );
    } on GpuRefused {
      return null;
    }
  }

  /// [picture] stands over the frame seen there, its corner on [corner],
  /// from the compositor's next frame on and in none of the app's: whether
  /// it does — asked where the app's last frame, or the one being put
  /// together, lays the hole both are seen through.
  ///
  /// 🗣️유저 2026-12-25 (card the-line-stands-within-ten-ms-of-the-pen): 「펜
  /// 따라오는거 1자리수도 가능한가? 진짜 극한으로하면」. 🔬Main PC, 2026-12-26,
  /// a heavy cut and the machine under load: moved in the app's frames the
  /// brush's outline had the line run 22.7 ms behind the pen, 17.9 where it
  /// stood still.
  static bool standsOver(SmallPicture picture, PlaceBeneath corner) {
    if (!_overAsked) {
      _overAsked = true;
      _over = _held.orNull?.over();
    }
    final over = _over;
    if (over == null) {
      return false;
    }
    if (!identical(_laidOver, picture)) {
      over.lays(picture);
      _laidOver = picture;
    }
    if (over.stands(corner)) {
      return true;
    }
    // Nor does it take the next: the app's own frames show it from here on.
    over.free();
    _over = null;
    return false;
  }

  /// [picture] stands there no more, where it is the one that does.
  static void goesFromOver(SmallPicture picture) {
    if (identical(_laidOver, picture)) {
      _over?.stands(null);
    }
  }

  /// Whether a frame of [screen], drawn by [engine], can go up there now.
  static void Function(String said)? probe;
  static bool takes(Object screen, GpuEngine? engine) =>
      (_by == null || identical(_by, screen)) && isSeen(engine);

  /// Whether what [engine] draws is seen there: whosever frames are now.
  static bool isSeen(GpuEngine? engine) =>
      AppGpu.settings.value.beneathTheWindow &&
      !_refused &&
      _held.of(engine) != null &&
      _found;

  /// [picture], a frame of [screen]'s, seen there at [place] once it is
  /// drawn.
  static void show(
    Object screen,
    GpuEngine? engine,
    GpuSurface picture,
    PlaceBeneath place,
  ) {
    assert(takes(screen, engine), 'a frame goes where one can');
    if (!identical(_by, screen)) probe?.call('takes t${identityHashCode(screen) % 9973}');
    _by = screen;
    _leaving = null;
    _held.of(engine)!.show(picture, place, marked: false);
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
  ///
  /// 🚨THOSE FRAMES ARE ASKED FOR BY WHO WAITS FOR THE PLACE ([onceFree]),
  /// not by who left it: the same screen's next goes there whenever it comes.
  /// ↩️Till 2026-12-27 each leave asked for four in a row, at every frame
  /// stepped to and every notch of a zoom, for nobody.
  static void left(Object screen) {
    if (!identical(_by, screen) || _leaving != null) {
      return;
    }
    probe?.call('left t${identityHashCode(screen) % 9973} ${StackTrace.current.toString().split('\n').skip(1).take(7).map((l) => l.replaceAll(RegExp(r'#\d+ +|package:anicel/src/|\(|\)'), '')).join(' < ')}');
    final leave = _leaving = ++_leaves;
    onceShown(() => _leaving == leave, () {
      _leaving = null;
      _by = null;
      // What stood over it is of the canvas that left; the next lays its own.
      _over?.stands(null);
      final told = _onceFree;
      _onceFree = null;
      told?.call();
    }, asks: () => _onceFree != null);
  }

  /// Calls [then] as no screen's frames are seen there next ([left]) — of
  /// those who asked before that, the last.
  static void onceFree(void Function() then) {
    _onceFree = then;
    if (_leaving != null) {
      SchedulerBinding.instance.ensureVisualUpdate();
    }
  }

  /// How many of the app's frames past one Flutter has shown it.
  static const int framesTillShown = ScreenTurns.framesTillSubmitted + 1;

  /// Calls [then] once Flutter has shown the frame being built, or the next,
  /// and those it was handed before — as long as [still] says so.
  ///
  /// 🚨THE FRAMES IT COUNTS ARE ASKED FOR: a stroke seen beneath the window
  /// asks the app for none, nor does a canvas at rest, and counted alone they
  /// came only where something else did — a brush's cursor. 🔬2026-12-23, a
  /// stroke that went on with nothing else asking: not looked at in 60 s.
  ///
  /// Where [asks] says no, they are the ones that come of themselves.
  static void onceShown(
    bool Function() still,
    void Function() then, {
    int frames = framesTillShown,
    bool Function() asks = _always,
  }) {
    final binding = SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        if (!still()) {
          return;
        }
        if (frames > 0) {
          onceShown(still, then, frames: frames - 1, asks: asks);
          return;
        }
        then();
      });
    if (asks()) {
      binding.ensureVisualUpdate();
    }
  }

  static bool _always() => true;

  /// Whether the window is to be looked through, for frames of [engine]'s to
  /// go there.
  static bool asksForALook(GpuEngine? engine) =>
      AppGpu.settings.value.beneathTheWindow &&
      !_refused &&
      !_looking &&
      _looksLeft > 0 &&
      _held.of(engine) != null &&
      !_found;

  /// Where on [screen]'s frame up a hole is to be laid ([looksThrough]), and
  /// where the picture beneath it stands.
  static ({PlaceBeneath place, (int, int) spot})? lookedThroughAt(
    Object screen,
  ) => switch (_lookedThrough) {
    (screen: final by, :final place, :final spot)
        when identical(by, screen) =>
      (place: place, spot: spot),
    _ => null,
  };

  /// Looks through the window at a spot of [screen]'s frame [up], which
  /// Flutter shows and stands still: whether what lies beneath it is seen
  /// there. The same picture is put there with that spot marked, as no eye
  /// tells, a hole is laid over the spot alone, and the window is read.
  ///
  /// 🚨BEFORE ANY FRAME GOES THERE, AND NOT BY WHAT IS DRAWN: where a window
  /// shows none of what lies beneath it — a driver, a session from afar —,
  /// the hole is all the user sees. 관제 2026-12-23, for the canvas beneath
  /// to be what an app starts with: 「창 밑의 그림이 안 보이는 기계에서는 앱을
  /// 켤 때마다 첫 획의 1초쯤이 안 보인다」. Till one was found a stroke goes
  /// up in the app's frames, and none of its ink is ever out of sight.
  /// ↩️That day's first way put the first stroke there, and read off the
  /// window whether the edges it made were seen.
  static Future<void> looksThrough(
    Object screen,
    GpuEngine? engine,
    FrameThatStands up,
  ) async {
    assert(asksForALook(engine), 'looked through where it says something');
    final beneath = _held.of(engine)!;
    final opened = _opened;
    bool isOpen() => _opened == opened && _held.isMade;
    bool stands() => isOpen() && up.stands();
    _looking = true;
    try {
      await _shown();
      final FrameThatStands(:picture, :place, :spot) = up;
      if (!stands()) {
        return;
      }
      _looksLeft -= 1;
      if (!await beneath.reads(picture, spot) || !stands()) {
        return;
      }
      beneath.show(picture, place, marked: true);
      _lookedThrough = (screen: screen, place: place, spot: spot);
      up.layAgain();
      await _shown();
      if (stands() && await beneath.look() && isOpen()) {
        _found = true;
      }
    } finally {
      _looking = false;
      // What lies marked beneath stays, as everything there does ([left]).
      _lookedThrough = null;
      // Whatever came of it: the hole goes, and a frame that came meanwhile
      // and stands still is looked through at that paint. ↩️Only where a hole
      // was laid: the canvas a stroke left at rest before that was looked
      // through no more, till something else painted it.
      up.layAgain();
    }
  }

  /// Ends once Flutter has shown the frame being built, or the next, and
  /// those it was handed before ([onceShown]).
  static Future<void> _shown() {
    final shown = Completer<void>();
    onceShown(() => true, shown.complete);
    return shown.future;
  }

  /// A frame put up there failed — its draw or the screen, which is not
  /// told apart.
  static void refused() => _refused = true;

  /// How it stands, in a word: the debug window's.
  static String get inAWord => switch (_held.orNull) {
    _ when !AppGpu.settings.value.beneathTheWindow => 'off',
    _ when _refused => 'refused',
    null => _held.isMade ? 'none here' : 'not yet',
    _ => _found ? 'seen' : 'not seen yet',
  };

  /// Test seam: the screen of [engine]'s, opened, was looked through and
  /// found.
  @visibleForTesting
  static void debugFind(GpuEngine? engine) {
    _held.of(engine);
    _found = true;
  }

  /// As a run begins: no screen, and none refused.
  @visibleForTesting
  static void debugForget() {
    _held.free();
    _by = null;
    _leaving = null;
    _onceFree = null;
    _refused = false;
    _found = false;
    _looking = false;
    _looksLeft = _looksARun;
    _lookedThrough = null;
    debugOpen = _open;
  }
}
