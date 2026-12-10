// The engine's Rust library carries the pen (rust/src/lib.rs), and its
// names are found in that code asset — no library opened, no path named.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'gpu_engine_asset.dart';

/// One driver-side pen sample from the Wintab queue (PEN-2).
class QaTabletPacket {
  const QaTabletPacket({
    required this.pressure,
    this.orientation,
    this.twistDegrees,
    required this.timeMs,
    required this.buttons,
  });

  /// Normalized 0..1 against the DEVICE's pressure axis.
  final double pressure;

  /// How the pen leans, in Wintab's own words: its top's compass
  /// `bearing` in degrees (0 toward the top of the tablet, clockwise) and
  /// its `altitude` as a fraction of a right angle (1 upright; negative
  /// with the eraser end down) — or null when the device declares no
  /// orientation axes.
  ///
  /// ⛔ONE FIELD, NOT A PAIR AND A FLAG. The pair once said 「0° azimuth,
  /// lying flat」 for a pen with no tilt sensor at all, and a separate
  /// validity bit beside it would be a second way to be absent.
  /// ↩️Its doc used to call the azimuth 「along +x, driver convention」;
  /// Wintab's zero is the top of the tablet. `PenLean` converts it.
  final ({double bearing, double altitude})? orientation;

  /// How far the pen is turned about its own barrel, in degrees 0..360
  /// clockwise (Wintab's `orTwist`) — null when the device declares no
  /// twist axis (F-176-Q9).
  final double? twistDegrees;

  /// Driver timestamp in milliseconds (driver clock).
  final double timeMs;

  final int buttons;
}

/// One decoded HID digitizer report from the Raw Input observer.
///
/// These are the usages the pen hardware DECLARES (page 0x0D): nothing
/// here is inferred from pressure or from a vendor cursor index, which is
/// the whole reason this path exists beside Wintab.
class QaPenRawState {
  const QaPenRawState({
    required this.flags,
    required this.sequence,
    this.tilt,
    this.twistDegrees,
    this.heardAgo = Duration.zero,
  });

  final int flags;

  /// How long before it was asked for the observer heard it — null when it
  /// heard none since it started. The native side stamps it as HID delivers
  /// it, so whether it still speaks for the pen is read at the ask, with no
  /// tick of the app's (the-pen-poll-ticks-while-the-app-idles).
  final Duration? heardAgo;

  /// Monotonic report counter — tells "no new report" apart from "a new
  /// report that repeats the previous flags".
  final int sequence;

  /// HID X Tilt (0x3D) and Y Tilt (0x3E) in degrees, as the descriptor
  /// declares them — the Pointer Events plane tilts, +x to the right and +y
  /// toward the user — or null when the report carries no tilt: a pen
  /// without the sensor.
  final ({double x, double y})? tilt;

  /// HID Twist (0x41): how far the pen is turned about its own barrel, in
  /// degrees 0..360 clockwise — or null when the report carries none: a
  /// device that declares no twist.
  final double? twistDegrees;

  /// HID Tip Switch (0x42): the writing end is touching.
  bool get tip => flags & 0x01 != 0;

  /// HID Barrel Switch (0x44): the side button.
  bool get barrel => flags & 0x02 != 0;

  /// HID Eraser (0x45): the tail end is touching.
  bool get eraser => flags & 0x04 != 0;

  /// HID Invert (0x3C): the pen is turned tail-down, contact or not —
  /// this is the one that reports while merely HOVERING.
  bool get inverted => flags & 0x08 != 0;

  /// HID Secondary Barrel Switch (0x5A): the upper side button.
  bool get secondaryBarrel => flags & 0x10 != 0;
}

@Native<Int32 Function()>(symbol: 'qat_abi_version')
external int _abiVersion();

@Native<Int32 Function()>(symbol: 'qat_available')
external int _available();

@Native<Int32 Function(Pointer<Uint16>, Int32)>(symbol: 'qat_device_name')
external int _deviceName(Pointer<Uint16> out, int cap);

@Native<Int32 Function(Int32)>(symbol: 'qat_open')
external int _open(int withinMs);

@Native<Int32 Function(Pointer<Float>, Int32)>(symbol: 'qat_poll')
external int _poll(Pointer<Float> out, int cap);

@Native<Int32 Function()>(symbol: 'qat_overflowed')
external int _overflowed();

@Native<Int32 Function(Pointer<Int32>)>(symbol: 'qat_clock_gap')
external int _clockGap(Pointer<Int32> out);

@Native<Void Function()>(symbol: 'qat_close')
external void _close();

@Native<Int32 Function()>(symbol: 'qpr_abi_version')
external int _rawAbiVersion();

@Native<Int32 Function()>(symbol: 'qpr_start')
external int _rawStart();

@Native<Void Function()>(symbol: 'qpr_stop')
external void _rawStop();

@Native<Int32 Function(Pointer<Float>, Int32)>(symbol: 'qpr_poll')
external int _rawPoll(Pointer<Float> out, int cap);

/// What [QaTabletBridge.open] answered: the context opened, or why not
/// (native/pen wintab.rs `Refusal` — the number `qat_open` says).
enum QaTabletOpen {
  opened(1),

  /// wintab32 did not load, or no driver answered.
  noDriver(0),

  /// This process shows no app window yet.
  noWindow(-1),

  /// The driver gave no default system context.
  noSystemContext(-2),

  /// The driver gave no context for the one asked.
  notOpened(-3);

  const QaTabletOpen(this.said);

  /// The number `qat_open` says for it.
  final int said;

  /// The answer `qat_open` said — none it does not know is taken as
  /// opened.
  static QaTabletOpen of(int said) =>
      values.firstWhere((open) => open.said == said, orElse: () => notOpened);
}

/// The engine's pen on Windows (native/pen): what the tablet DRIVER says of
/// the pen (Wintab — `qat_*`) and what its HID report says (Raw Input —
/// `qpr_*`). Null on every other platform, and where the engine's pen
/// speaks another ABI than these read.
///
/// ↩️Until the connection round (connection-round-checklist H, 2026-11-08)
/// it was a DLL of its own beside the engine, qa_tablet.dll, and the Raw
/// Input half was looked up apart and allowed to be missing or older, for
/// an older DLL beside a newer app. One library ships with the app now, so
/// neither half can be.
class QaTabletBridge {
  QaTabletBridge._();

  /// v2 (F-176-Q9): a packet's record carries the twist; v3 the context
  /// opens with the window a packet gives a mouse move its pressure within,
  /// and the queue says how it went ([overflowed] · [clockGap]); v4 an open
  /// says why it did not ([QaTabletOpen]).
  static const int abiVersion = 4;

  /// The Raw Input observer's own ABI: v2 (desktop-pen-tilt) hands over the
  /// report's tilt as well, v3 (F-176-Q9) its twist, v4 its age
  /// (the-pen-poll-ticks-while-the-app-idles).
  static const int rawAbiVersion = 4;

  static bool _instantiated = false;
  static QaTabletBridge? _instance;

  static QaTabletBridge? get instanceOrNull {
    if (!_instantiated) {
      _instantiated = true;
      _instance =
          Platform.isWindows &&
              _abiVersion() == abiVersion &&
              _rawAbiVersion() == rawAbiVersion
          ? QaTabletBridge._()
          : null;
    }
    return _instance;
  }

  static const int _pollCapacity = 64;
  static const int _recordFloats = 8;
  final Pointer<Float> _pollBuffer = malloc<Float>(
    _pollCapacity * _recordFloats,
  );

  /// A report's floats: flags and counter, then the tilt and whether the
  /// report carried one, then the twist and whether, then how long ago it
  /// was heard.
  @visibleForTesting
  static const int rawFloats = 8;
  final Pointer<Float> _rawBuffer = malloc<Float>(rawFloats);

  final Pointer<Int32> _gapBuffer = malloc<Int32>();

  /// Whether wintab32 loads AND an installed driver answers.
  bool get available => _available() != 0;

  /// The driver's device name ('' when unavailable).
  String deviceName() {
    final buffer = malloc<Uint16>(64);
    try {
      final length = _deviceName(buffer, 64);
      return length <= 0
          ? ''
          : String.fromCharCodes(buffer.asTypedList(length));
    } finally {
      malloc.free(buffer);
    }
  }

  /// Opens the observe-only polling context (idempotent), a packet giving
  /// a mouse move the OS saw its pressure [within] of it (the Windows mouse
  /// reader pairs them — native/pen points_win.rs) — or says why it did
  /// not.
  QaTabletOpen open({required Duration within}) =>
      QaTabletOpen.of(_open(within.inMilliseconds));

  /// Hands over the newest packets heard and not handed yet, the oldest
  /// first — asking the driver nothing: the reader's own thread drains its
  /// queue (empty list when idle/closed).
  List<QaTabletPacket> poll() {
    final count = _poll(_pollBuffer, _pollCapacity);
    if (count <= 0) {
      return const [];
    }
    final floats = _pollBuffer.asTypedList(count * _recordFloats);
    return List<QaTabletPacket>.generate(
      count,
      (i) => packetFrom(floats, i * _recordFloats),
    );
  }

  /// The packet `qat_poll` wrote at [base] of [floats]: pressure, bearing,
  /// altitude, time, buttons, whether the device is oriented at all, and
  /// its twist and whether it declares one.
  @visibleForTesting
  static QaTabletPacket packetFrom(Float32List floats, int base) =>
      QaTabletPacket(
        pressure: floats[base],
        orientation: floats[base + 5] != 0
            ? (bearing: floats[base + 1], altitude: floats[base + 2])
            : null,
        twistDegrees: floats[base + 7] != 0 ? floats[base + 6] : null,
        timeMs: floats[base + 3],
        buttons: floats[base + 4].toInt(),
      );

  /// How many packets said the driver's queue overflowed before them since
  /// the context opened.
  int overflowed() => _overflowed();

  /// How far the driver's newest packet was behind the mouse message last
  /// handled, in milliseconds of the message clock — null before a mouse
  /// message met a packet.
  int? clockGap() => _clockGap(_gapBuffer) != 0 ? _gapBuffer.value : null;

  void close() => _close();

  /// Starts the HID observer thread (idempotent). False = no digitizer
  /// answered the registration.
  bool startRawInput() => _rawStart() != 0;

  void stopRawInput() => _rawStop();

  /// The newest decoded HID report; null when the observer is not live.
  QaPenRawState? pollRawInput() {
    if (_rawPoll(_rawBuffer, rawFloats) == 0) {
      return null;
    }
    return rawStateFrom(_rawBuffer.asTypedList(rawFloats));
  }

  /// The report `qpr_poll` wrote as [floats]: flags, counter and, where the
  /// report carried them, its tilt and its twist, and how long ago it was
  /// heard — none heard is infinitely long ago.
  @visibleForTesting
  static QaPenRawState rawStateFrom(Float32List floats) => QaPenRawState(
    flags: floats[0].toInt(),
    sequence: floats[1].toInt(),
    tilt: floats[4] != 0 ? (x: floats[2], y: floats[3]) : null,
    twistDegrees: floats[6] != 0 ? floats[5] : null,
    heardAgo: floats[7].isFinite
        ? Duration(microseconds: (floats[7] * 1000).round())
        : null,
  );
}
