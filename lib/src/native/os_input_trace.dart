import 'package:flutter/services.dart';

/// What the OS handed the app's window, as the OS said it — ahead of
/// Flutter's engine (H85).
///
/// 🗣️H85 (유저 2026-11-25, Galaxy Tab: 「S펜으로 호버만 하는데 가끔 클릭이
/// 들어가」 — the input inspector reads it as a `stylus down`): the engine
/// makes a down of an Android ACTION_DOWN alone and nothing in the app makes
/// one, so the question is what the OS sent. 관제 2026-11-25: the line's
/// place is every platform's — the runner that speaks fills it (Android's,
/// `OsInput.kt`; iOS's, `OsInputWire` in AppDelegate.swift, of a touch, its
/// moves and its lift), the others keep it saying `-` — and the keys go
/// beside it (a lift of F the app never heard).
///
/// The runner is told on [channel] whether to speak (`watch`, true or
/// false) — and says each event back on it (`heard`). ⛔Not an event
/// channel: where no runner speaks, its `listen` is reported as an error
/// each time the inspector opens; an unanswered `watch` is caught here.
///
/// Each `heard` message: `stream` (`pen` or `key`), the
/// event's `action` as the OS names it, its `t` in milliseconds on the
/// clock the engine stamps that platform's events by, and the rest as the
/// OS gives them — a pen's `tool`, `pressure` and the device's `least` and
/// `most` of it, `buttons`, `flags`, `source`, `x`, `y`; a key's `key`,
/// `repeat`, `scan`, `flags`, `meta`, `device`, `source`. A pen's may say
/// too when the OS `stamp`ed it and when the app was `handed` it, in
/// microseconds on that clock ([OsHanded]) — and of a frame it is in, whether
/// it came `within` it and is to be seen a beat `sooner`. And every place the
/// OS has for it ([OsPlaces]): its `own`, those `merged` into it and those
/// `guessed` to come, each `[stamp, x, y, finer x, finer y]`; where it is in
/// the `window`; its `radius`; and which `contact` it is.
abstract final class OsInputTrace {
  static const MethodChannel channel = MethodChannel('anicel/os_input');

  /// Tells the runner to speak while [on], handing [heard] each event the
  /// OS said. A platform whose runner does not speak leaves `watch`
  /// unanswered — its absence, not a fault.
  ///
  /// ⚠️What comes after the runner was told to stop is [heard]'s to drop:
  /// the inspector keeps nothing while hidden (`InputInspector`'s one gate).
  static Future<void> listen({
    required bool on,
    required void Function(OsInputEvent event) heard,
  }) async {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'heard') {
        if (osInputEventOf(call.arguments) case final event?) {
          heard(event);
        }
      }
    });
    try {
      await channel.invokeMethod<void>('watch', on);
    } on MissingPluginException {
      return;
    }
  }
}

/// One event the OS said: which stream, the slot it keeps — one for each
/// tool or key and action, the latest of it — its line, and how long the OS
/// kept it from the app, where the runner says — and whether it is a move,
/// of which there are as many as a stroke is long.
typedef OsInputEvent = ({
  String stream,
  String slot,
  String line,
  OsHanded? handed,
  OsPlaces? places,
  bool moved,
});

/// A touch, a move or a lift the OS stamped [stamp] — the stamp the engine
/// gives the app's own event of it — and handed the app [waited] after, both in
/// microseconds: [within] a frame begun already, and in one to be seen a beat
/// [sooner], where the OS tells either (`PenTrial.pencilWithinTheFrame`,
/// `PenTrial.pictureSooner`).
typedef OsHanded = ({int stamp, int waited, bool? within, bool? sooner});

/// Where a touch was [at] a moment of the OS's clock, in microseconds: as the
/// OS tells it, and as it tells it when asked for finer.
typedef OsPlace = ({int at, Offset where, Offset finer});

/// Every place the OS has for a touch as it hands it over — of [contact],
/// which has just [landed] or not.
typedef OsPlaces = ({
  int contact,
  bool landed,
  OsPlace own,
  Offset window,
  double radius,
  List<OsPlace> merged,
  List<OsPlace> guessed,
});

extension on Map<Object?, Object?> {
  String hex(String name) => switch (this[name]) {
    final int value => '0x${value.toRadixString(16)}',
    _ => '-',
  };

  String said(String name) => '${this[name] ?? '-'}';
}

/// [message] as an event — null for what is not one.
OsInputEvent? osInputEventOf(Object? message) {
  if (message is! Map) {
    return null;
  }
  final at = '@${message.said('t')}';
  switch (message['stream']) {
    case 'pen':
      final who = '${message.said('tool')} ${message.said('action')}';
      final pressure = message['pressure'];
      final p = pressure is num ? pressure.toStringAsFixed(2) : '-';
      return (
        stream: 'pen',
        slot: 'pen $who',
        line:
            'os pen $at $who p=$p'
            ' [${message.said('least')}–${message.said('most')}]'
            ' btn=${message.hex('buttons')}'
            ' flags=${message.hex('flags')}'
            ' src=${message.hex('source')}'
            ' (${_whole(message['x'])},${_whole(message['y'])})',
        handed: switch ((message['stamp'], message['handed'])) {
          (final int stamp, final int handed) => (
            stamp: stamp,
            waited: handed - stamp,
            within: message['within'] as bool?,
            sooner: message['sooner'] as bool?,
          ),
          _ => null,
        },
        places: _placesOf(message),
        moved: message['action'] == 'MOVE',
      );
    case 'key':
      final who = '${message.said('key')} ${message.said('action')}';
      return (
        stream: 'key',
        slot: 'key $who',
        line:
            'os key $at $who rep=${message.said('repeat')}'
            ' scan=${message.said('scan')}'
            ' flags=${message.hex('flags')}'
            ' meta=${message.hex('meta')}'
            ' dev=${message.said('device')}'
            ' src=${message.hex('source')}',
        handed: null,
        places: null,
        moved: false,
      );
  }
  return null;
}

/// The places [message] tells — null where its runner tells none.
OsPlaces? _placesOf(Map<Object?, Object?> message) => switch (message) {
  {
    'contact': final int contact,
    'own': final List<Object?> own,
    'window': [final num x, final num y],
    'radius': final num radius,
    'merged': final List<Object?> merged,
    'guessed': final List<Object?> guessed,
  } =>
    (
      contact: contact,
      landed: message['action'] == 'DOWN',
      own: _placeOf(own),
      window: Offset(x.toDouble(), y.toDouble()),
      radius: radius.toDouble(),
      merged: [for (final one in merged) _placeOf(one)],
      guessed: [for (final one in guessed) _placeOf(one)],
    ),
  _ => null,
};

OsPlace _placeOf(Object? told) {
  final [at, x, y, finerX, finerY] = [
    for (final one in told! as List<Object?>) (one! as num).toDouble(),
  ];
  return (at: at.round(), where: Offset(x, y), finer: Offset(finerX, finerY));
}

String _whole(Object? value) => value is num ? '${value.round()}' : '-';
