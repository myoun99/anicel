import 'dart:ui' show PlatformDispatcher, Size;

import 'package:flutter/foundation.dart';

/// A device's screen: [size] in its own logical pixels, [ratio] of the
/// display's to one of them.
typedef DeviceScreen = ({Size size, double ratio});

/// The app's UI scale: how large the CHROME draws, independent of the
/// monitor's own device-pixel ratio.
///
/// ## Two numbers, and each has its name
///
/// [stop] is what the person picks and what the file holds: 100%, 70%.
/// [drawn] is what the pixels are made by: [stop] times [base], the size
/// 100% stands for. What turns logical pixels into the display's reads
/// [drawn]; what shows, picks or keeps the setting reads [stop].
///
/// ## What it does and does not cover (유저 확정 2026-08-21)
///
/// It scales the chrome — toolbars, rails, panel strips, dialogs — and
/// **not the document views**: the canvas, the media viewer, the conte, the
/// cut envelope and the timesheet all keep their own zoom. The user drew
/// that line by KIND ("캔버스패널 베이스패널은 안 걸리는게 맞을거같아"),
/// not by "which surfaces happen to be rasters", so a new document panel
/// inherits the exclusion by being one rather than by being listed.
///
/// ## ⛔ It is a LADDER, not a slider
///
/// 유저 확정: "배율을 사다리로". A continuous control would multiply the
/// monitor ratio into an unbounded set of effective ratios, and every pin in
/// the quantization round would then assert about a grid nobody can
/// enumerate.
///
/// ## How it reaches the pixels
///
/// The scale multiplies into the ROOT DEVICE MATRIX (see
/// `AnicelBinding.createViewConfigurationFor`), so a logical pixel simply
/// becomes larger — nothing below has to know. That is also why
/// `EffectiveDevicePixelRatio` (ui) exists: once [drawn] is not 1.0,
/// `MediaQuery.devicePixelRatioOf` no longer answers "how many device pixels
/// is one logical pixel", and every site that quantizes has to read the
/// product instead.
class AppUiScale {
  const AppUiScale._();

  /// How large 100% draws the chrome, against the monitor's own ratio.
  ///
  /// 🗣️유저 2026-12-20 (the-ui-size-counts-from-todays-80-percent):
  /// 「솔직히 UI크기 100%으로 하는사람 아무도 없을정도로 너무큰데 이 기준을
  /// 지금의 80%를 100%기준으로 할수있나?」 — the 80% of before is what 100%
  /// is now. One number here, not every size in the app made smaller: 100%
  /// is then the picture 80% was, to the pixel.
  static const double base = 0.8;

  /// The stops, ascending: 50% to 150% in steps of ten.
  ///
  /// 🗣️유저 2026-10-29 (I-144-Q1): 「배율 더 넣어서 50부터 10단위로
  /// 150까지」 — eleven stops. ↩️Seven stops tight around 100 (90/110) and
  /// wider further out (75/125), on the reasoning that a hand lands near
  /// 100. 🗣️And the same stops once 100% was [base] (유저 2026-12-20):
  /// 「기존의 150%같은건 없어질텐데 문제없어. 새롭게 생긴 기준대로 50%나
  /// 150%까지 만듬」.
  ///
  /// 🆕50% (유저 2026-08-29, I-11): 「**50%같은 더 낮은수도 넣어도
  /// 괜찮을거같은데.** 데스크톱은 쓰기 힘들지만 dpr높은 디바이스는
  /// 쾌적하니까」 — a stop that is unusable on a monitor and comfortable on a
  /// phone is still a stop worth having, because the phone is where a hand
  /// reaches for it.
  static const List<double> ladder = <double>[
    0.5,
    0.6,
    0.7,
    0.8,
    0.9,
    1.0,
    1.1,
    1.2,
    1.3,
    1.4,
    1.5,
  ];

  static const double defaultStop = 1.0;

  /// Where a phone starts — one nearer to three of the display's pixels to
  /// each of its own than to two and a half, and any other
  /// ([firstRunStopFor]).
  static const double finePhoneStop = 0.6;
  static const double phoneStop = 0.7;

  /// The shortest side under which a screen is a phone's, in the monitor's
  /// own logical pixels: Android's own line between a phone and a tablet
  /// (`sw600dp`). The widest iPhone is 440 across and the smallest iPad 744.
  static const double phoneShortestSide = 600;

  /// The stop a device starts on when NOTHING HAS EVER BEEN CHOSEN, on
  /// [screen].
  ///
  /// 유저 2026-08-29 (I-11): 「폰에서 보니까 **75% ui로 봐도 문제없고
  /// 쾌적**해서 dpr값에 따라 ui초기값 배율 다르게하는게 좋을까싶어」, and
  /// on how often it may decide: 「**초기값은 첫 실행 때만** 정해짐」.
  ///
  /// ⛔THIS IS NOT A LIVE RULE. It is read once, on the launch that finds no
  /// settings file, and never again — not when the app moves to another
  /// screen, not when a device is replaced. A rule that re-derived would
  /// eventually overwrite a scale the user chose by hand, and there is no
  /// undo for a setting that changes itself.
  ///
  /// ⛔AND IT ONLY KNOWS WHAT THE USER TOLD IT. 🗣️유저 2026-12-28 (card
  /// a-phone-starts-at-sixty-percent-by-its-ratio), of a phone of three to
  /// one: 「지금보니 그정도면 60%로 충분해보여서 … 초기값 그렇게하고 그 사이도
  /// 알아서 맞추고」 — [finePhoneStop] there and at the ones near it, and the
  /// 70% every phone started at (유저 2026-12-20) at the rest: 관제, no phone
  /// starts larger than it did. Every other device starts at 100%.
  ///
  /// A phone is told by how narrow its screen is, not by its ratio: a
  /// tablet and a phone share 2.5 and up. A window on a desktop can be as
  /// narrow, and is no phone.
  static double firstRunStopFor(
    DeviceScreen screen, {
    required TargetPlatform platform,
  }) {
    final (:size, :ratio) = screen;
    final held =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    if (!held || size.isEmpty || size.shortestSide >= phoneShortestSide) {
      return defaultStop;
    }
    return ratio > 2.75 ? finePhoneStop : phoneStop;
  }

  /// [firstRunStopFor] the device this runs on — where the settings hold
  /// no scale: the launch that finds none (`main()`), and a settings file
  /// that put the scale back at its defaults (I-142), which the next launch
  /// would find so.
  static double firstRunStopHere() => firstRunStopFor(
    screenSaidBy(PlatformDispatcher.instance),
    platform: defaultTargetPlatform,
  );

  /// The device's screen as [dispatcher] says it — empty where nothing does.
  ///
  /// The DISPLAY's before the window's: an iPad's window beside another
  /// app's is as narrow as a phone. ⚠️And the window's size may not be told
  /// yet this early, which reads as empty.
  static DeviceScreen screenSaidBy(PlatformDispatcher dispatcher) {
    for (final display in dispatcher.displays) {
      final ratio = display.devicePixelRatio;
      if (!display.size.isEmpty && ratio > 0) {
        return (size: display.size / ratio, ratio: ratio);
      }
    }
    final view = dispatcher.implicitView;
    final ratio = view?.devicePixelRatio ?? 0;
    return view == null || ratio <= 0
        ? (size: Size.zero, ratio: 1)
        : (size: view.physicalSize / ratio, ratio: ratio);
  }

  /// The LIVE stop. App-wide rather than session-owned for the same reason
  /// the accents are: widgets holding no session read it, and it outlives
  /// any one project.
  ///
  /// Writing it is what changes the root matrix — `AnicelBinding` listens.
  static final ValueNotifier<double> stop = ValueNotifier<double>(
    defaultStop,
  );

  /// What the monitor's own ratio is multiplied by, now. The root matrix,
  /// the pointers that come in, the `MediaQuery` the app reads and the
  /// places it tells the platform all read THIS one: one of them left on
  /// [stop] puts the press beside what is drawn.
  static double get drawn => stop.value * base;

  /// The stop of before [base] as one of now: 「100%로 두던 사람은 새
  /// 100%로, 나머지는 보이는 크기 그대로」 (유저 2026-12-20, -Q1) — 100%
  /// stays 100%, and every other goes to the stop that draws nearest to it.
  /// 🗣️Of two as near, the larger — letters get no smaller (60% → 80%) —
  /// and what is past the ladder's end lands on its last, shown as a table
  /// and settled: 「좋아 그렇게하자」.
  ///
  /// In whole percents: 0.6 / 0.8 falls a hair under the half way between
  /// 0.7 and 0.8 it is.
  static double fromBeforeTheBase(double before) {
    if (before == defaultStop) {
      return defaultStop;
    }
    final percent = (before * 100).round() / base;
    double apart(double stop) => ((stop * 100).round() - percent).abs();
    return ladder.reduce(
      (best, stop) => apart(stop) <= apart(best) ? stop : best,
    );
  }

  /// The nearest ladder stop to [scale].
  ///
  /// ⚠️Anything that arrives from OUTSIDE the ladder comes through here: a
  /// settings file written by an older build, a hand-edited JSON, a future
  /// build with more stops. Returning it unchanged would let a value the UI
  /// cannot represent sit in the notifier, and the settings row would then
  /// show no stop as selected.
  static double snap(double scale) {
    if (!scale.isFinite || scale <= 0) {
      return defaultStop;
    }
    var best = ladder.first;
    var bestDistance = (scale - best).abs();
    for (final stop in ladder.skip(1)) {
      final distance = (scale - stop).abs();
      if (distance < bestDistance) {
        best = stop;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// "125%" — the label, with no trailing `.0`.
  static String label(double scale) {
    final percent = scale * 100;
    final rounded = percent.roundToDouble();
    return (percent - rounded).abs() < 1e-9
        ? '${rounded.toInt()}%'
        : '${percent.toStringAsFixed(1)}%';
  }
}
