import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart'
    show kPrimaryButton, kPrimaryStylusButton, kSecondaryStylusButton;

import '../../native/qa_tablet_bridge.dart';

/// The Raw Input pen observer (pen program) — Windows only.
///
/// Reads the pen's button truth out of the HID digitizer report itself,
/// underneath Windows Ink and underneath Wintab, because both layers above
/// it lose information we need:
///
/// - Ink rewrites a barrel press into a phantom pen tap before Flutter
///   sees it (kind stylus, pressure 0, PRIMARY button), so the press is
///   indistinguishable from a drawing contact by the time it arrives.
/// - Ink drops the tail end entirely: Flutter's Windows embedder does map
///   PEN_FLAG_INVERTED to invertedStylus, but nothing calls
///   EnableMouseInPointer, so WM_POINTER never arrives and that code is
///   dead. The pen reports as a plain stylus whichever end is down.
/// - Wintab has no portable eraser test at all (CSR_TYPE is
///   manufacturer-defined, and the industry falls back to a cursor-index
///   convention).
///
/// HID states all of it outright on usage page 0x0D — Tip Switch, Barrel
/// Switch, Eraser, Invert — so this service reports DECLARED bits and
/// never infers a button from pressure or from a cursor index. And the
/// pen's lean the same way (X Tilt, Y Tilt), which the embedder drops
/// before Flutter sees it (desktop-pen-tilt).
///
/// Unlike the Wintab sidecar this is NOT user-switchable: it observes a
/// message-only window on its own thread and cannot alter how input
/// reaches the app, so there is no trade-off to expose. Absence of the
/// DLL, of hid.dll, or of a digitizer = permanently idle, silent.
class RawPenInputService {
  RawPenInputService._();

  static final RawPenInputService instance = RawPenInputService._();

  /// A report older than this stops speaking for the pen (it left
  /// proximity, or the stream hiccuped).
  static const Duration freshWindow = Duration(milliseconds: 150);

  /// The newest decoded report the app asked for — the input inspector
  /// renders this.
  final ValueNotifier<QaPenRawState?> latest = ValueNotifier<QaPenRawState?>(
    null,
  );

  /// Test hook: replaces the native poll.
  QaPenRawState? Function()? debugPollOverride;

  QaTabletBridge? _bridge;
  bool _running = false;
  bool _observing = false;

  bool get running => _running;

  /// One-time wiring from the sidecar facade. Windows-only and
  /// unconditional: this path only ever ADDS information the layers above
  /// it dropped, so there is nothing for a user to choose.
  void bind() {
    if (!Platform.isWindows) {
      return;
    }
    start();
  }

  void start() {
    if (_running) {
      return;
    }
    if (debugPollOverride == null) {
      _bridge ??= QaTabletBridge.instanceOrNull;
      final bridge = _bridge;
      if (bridge == null) {
        return; // Not Windows — stay idle.
      }
      _observing = bridge.startRawInput();
      if (!_observing) {
        return; // No digitizer answered the registration.
      }
    }
    _running = true;
  }

  void stop() {
    _running = false;
    if (_observing) {
      _bridge?.stopRawInput();
      _observing = false;
    }
    latest.value = null;
  }

  /// The newest report as of THIS call, or null when none is fresh.
  ///
  /// 🚨READ AT THE ASK, not at the last tick (H43, 2026-09-26). The native
  /// side holds the newest report the moment HID delivers it; a timer's
  /// copy could be a whole tick older. At a pen's down that older copy is
  /// the pen still hovering — tip up — and the canvas, reading the press's
  /// buttons off it, would not have drawn.
  ///
  /// 🚨★AND NO TICK AT ALL (the-pen-poll-ticks-while-the-app-idles,
  /// 관제 2026-12-09: 「구형 기기 · 배터리」): the report comes with how
  /// long ago HID delivered it, so a pen resting in proximity — its last
  /// report repeated forever — ages out on its own. ↩️An 8 ms
  /// `Timer.periodic` stamped when the app first saw each report: three
  /// quarters of an idle app's CPU on every Windows machine with a
  /// digitizer (🔬F-658, 30 s still: 3.1 · 4.1% with it, 0.7 · 1.3%
  /// without).
  QaPenRawState? _freshState() {
    if (!_running) {
      return null;
    }
    final state = debugPollOverride != null
        ? debugPollOverride!()
        : _bridge?.pollRawInput();
    if (state != null) {
      latest.value = state;
    }
    final heard = latest.value;
    final ago = heard?.heardAgo;
    if (ago == null || ago > freshWindow) {
      return null;
    }
    return heard;
  }

  /// The pen's buttons as FLUTTER button bits, or null when no fresh
  /// report speaks for this moment.
  ///
  /// Either end touching is a PRIMARY (drawing) contact — the tail draws
  /// too, it just draws as the eraser. Which end it was is [freshInverted].
  int? freshButtons() {
    final state = _freshState();
    if (state == null) {
      return null;
    }
    var bits = 0;
    if (state.tip || state.eraser) {
      bits |= kPrimaryButton;
    }
    if (state.barrel) {
      bits |= kPrimaryStylusButton;
    }
    if (state.secondaryBarrel) {
      bits |= kSecondaryStylusButton;
    }
    return bits;
  }

  /// The pen's plane tilts in degrees as the newest fresh report declares
  /// them — null when no report is fresh or the report carries none.
  ({double x, double y})? freshTilt() => _freshState()?.tilt;

  /// How far the pen is turned about its barrel as the newest fresh report
  /// declares it, in degrees clockwise — null when no report is fresh or
  /// the report carries none (F-176-Q9).
  double? freshTwist() => _freshState()?.twistDegrees;

  /// Whether the pen is turned TAIL-DOWN right now; null = no fresh
  /// report.
  ///
  /// HID Invert reports while merely HOVERING, which is what lets the tail
  /// mapping engage before the eraser ever touches the surface.
  bool? freshInverted() {
    final state = _freshState();
    if (state == null) {
      return null;
    }
    // Eraser (contact) implies inverted even on a device that omits the
    // Invert usage — the tail is what is touching.
    return state.inverted || state.eraser;
  }

  @visibleForTesting
  void debugInjectState(QaPenRawState state) {
    latest.value = state;
  }

  @visibleForTesting
  void debugReset() {
    stop();
    debugPollOverride = null;
    _bridge = null;
  }
}
