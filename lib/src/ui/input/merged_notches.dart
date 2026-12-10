import 'dart:ui' as ui show PointerData;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/gestures.dart';

import '../../native/windows_system_parameters.dart';

/// 🚨A WHEEL MESSAGE WINDOWS MADE OF N NOTCHES COMES IN AS N EVENTS OF ONE
/// (card a-zoom-step-is-lost-when-a-frame-outlasts-the-step — 🤖AI 검증
/// 2026-12-08 16:35: four notches 30 ms apart over a sheet whose frames
/// took longer zoomed three steps in eight runs of twelve, before the step
/// was counted from the zoom as it stands and after).
///
/// The app's Dart runs on the window's own thread (the engine merges the
/// two), so a frame longer than the notches leaves their messages queued,
/// and Windows adds a notch to the wheel message still queued rather than
/// queuing another: 🔬Surface Pro 11 (12-08, the kit's wheelmerge.ps1 — a
/// window whose thread sleeps 45 ms at a time, four notches 30 ms apart),
/// one WM_MOUSEWHEEL of 240 in two runs of three; none with the thread at
/// rest, none 60 ms apart. The engine hands such a message on as ONE event
/// of the notches' summed delta, and every surface that counts notches
/// counts events — a sheet's zoom (I-155), the canvas's, a value label's
/// and a slider's steps. Undone at the door every pointer comes in by
/// (`UiScaleBinding`), for all of them at once: a wheel's scroll whose
/// delta is a whole number n ≥ 2 of the engine's notch comes in as n
/// events, each one notch of it. A delta of no whole number of notches — a
/// wheel finer than a notch — comes in as it is.
///
/// ⛔Windows only: there the engine says a message's notches in its delta
/// (`flutter_window.cc`: the wheel's delta over WHEEL_DELTA, times
/// [windowsNotchDelta]); no other platform's engine says one.
abstract final class MergedNotches {
  /// The events [event] comes in as — itself, or one per notch where it is
  /// a wheel's scroll on Windows whose [datum] carries two or more whole.
  static Iterable<PointerEvent> apart(
    PointerEvent event,
    ui.PointerData datum,
  ) {
    final perNotch = windowsNotchDelta;
    if (event is! PointerScrollEvent ||
        event.kind != PointerDeviceKind.mouse ||
        perNotch == null ||
        perNotch <= 0) {
      return [event];
    }
    final notches = notchesIn(
      datum.scrollDeltaX,
      datum.scrollDeltaY,
      perNotch: perNotch,
    );
    if (notches < 2) {
      return [event];
    }
    return [
      for (var notch = 0; notch < notches; notch++)
        PointerScrollEvent(
          viewId: event.viewId,
          timeStamp: event.timeStamp,
          kind: event.kind,
          device: event.device,
          position: event.position,
          scrollDelta: event.scrollDelta / notches.toDouble(),
          embedderId: event.embedderId,
          onRespond: event.respond,
        ),
    ];
  }

  /// How many whole notches of [perNotch] a scroll of [dx], [dy] engine
  /// pixels carries — along the one axis it moves, as a wheel's does; 0
  /// where it moves both, or no whole number of them.
  static int notchesIn(double dx, double dy, {required int perNotch}) {
    if (dx != 0 && dy != 0) {
      return 0;
    }
    final along = (dx + dy).abs() / perNotch;
    final whole = along.roundToDouble();
    return (along - whole).abs() < 1e-9 ? whole.toInt() : 0;
  }

  /// The delta the engine hands on for one notch on Windows, in physical
  /// pixels: the lines a notch scrolls as Windows said them when the window
  /// was made, a hundred for three, cut to a whole number as the engine cuts
  /// it (`FlutterWindow::UpdateScrollOffsetMultiplier`, asked once, at the
  /// window's making — flutter/flutter#107248). Asked here once, at the
  /// first scroll. Null where the platform is not Windows, or Windows says
  /// nothing — and where a notch scrolls a page, which the engine cannot
  /// hand on as a whole number.
  static int? get windowsNotchDelta {
    if (debugNotchDelta case final delta?) {
      return delta;
    }
    if (defaultTargetPlatform != TargetPlatform.windows) {
      return null;
    }
    return (_asked ??= (delta: _askedOfWindows())).delta;
  }

  /// What a test hands as [windowsNotchDelta], on any platform.
  @visibleForTesting
  static int? debugNotchDelta;

  static ({int? delta})? _asked;

  static int? _askedOfWindows() {
    final lines = windowsSystemParameter(_spiGetWheelScrollLines);
    if (lines == null) {
      return null;
    }
    final delta = (lines * 100 / 3).truncate();
    return delta > _engineMostDelta ? null : delta;
  }

  /// `SPI_GETWHEELSCROLLLINES` (winuser.h).
  static const int _spiGetWheelScrollLines = 0x0068;

  /// The most an `int` the engine hands a notch's delta in holds.
  static const int _engineMostDelta = 0x7FFFFFFF;
}
