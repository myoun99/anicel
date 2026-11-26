import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

/// What the OS's keyboard settings say of a key held: whether it repeats,
/// how long it is held before its first repeat, and how long between its
/// repeats from then on.
typedef KeyRepeatPace = ({bool repeats, Duration delay, Duration interval});

/// 🗣️a-held-flip-key-steps-once-on-the-ipad-Q1 = app-os-pace (유저
/// 2026-11-27, 「반복은 2번으로. 그게 근본적인 좋은 구조로 보여서.」): the app
/// repeats a key held itself, on every device (`HeldKeyRepeats`), at the
/// pace each OS's keyboard settings set — read here.
///
/// One question on every platform ([read]), as the battery is
/// (`DeviceBattery`): Android and the Mac answer it in their runners, over
/// [channel]; Windows and Linux are asked straight. An iPad's keyboard
/// settings are no app's to read, and it says nothing.
abstract final class OsKeyRepeat {
  /// The runners' channel and its one method, spelled again in
  /// `MainActivity.kt` and `MainFlutterWindow.swift`;
  /// `the_key_repeat_is_asked_one_way_test.dart` reads both.
  static const channel = MethodChannel('anicel/key_repeat');
  static const readMethod = 'read';

  /// The pace now; null where the OS says nothing of it, or it cannot be
  /// asked.
  static Future<KeyRepeatPace?> read() async {
    try {
      if (Platform.isWindows) {
        return _windowsPace();
      }
      if (Platform.isLinux) {
        return _gnomePace();
      }
      if (Platform.isAndroid || Platform.isMacOS) {
        return paceOf(await channel.invokeMethod<Object?>(readMethod));
      }
      return null;
    } on Object {
      return null;
    }
  }

  /// A runner's answer as a pace: `{delay, interval}`, in milliseconds.
  static KeyRepeatPace? paceOf(Object? answer) => switch (answer) {
    {'delay': final num delay, 'interval': final num interval}
        when delay >= 0 && interval > 0 =>
      (repeats: true, delay: _ms(delay), interval: _ms(interval)),
    _ => null,
  };

  /// Windows' two settings as a pace (`SystemParametersInfo`): the delay
  /// from 0 (about 250 ms) to 3 (about a second), and the speed from 0
  /// (about 2.5 repeats a second) to 31 (about 30) — linear between, as
  /// its own documentation says it.
  static KeyRepeatPace? windowsPaceOf(int delay, int speed) {
    if (delay < 0 || delay > 3 || speed < 0 || speed > 31) {
      return null;
    }
    final perSecond = 2.5 + speed * (30 - 2.5) / 31;
    return (
      repeats: true,
      delay: Duration(milliseconds: (delay + 1) * 250),
      interval: Duration(microseconds: (1e6 / perSecond).round()),
    );
  }

  static Duration _ms(num milliseconds) =>
      Duration(microseconds: (milliseconds * 1000).round());

  static KeyRepeatPace? _windowsPace() {
    final value = calloc<Uint32>();
    try {
      int? asked(int action) =>
          _systemParametersInfo(action, 0, value.cast(), 0) == 0
          ? null
          : value.value;
      final delay = asked(_spiGetKeyboardDelay);
      final speed = asked(_spiGetKeyboardSpeed);
      return delay == null || speed == null
          ? null
          : windowsPaceOf(delay, speed);
    } finally {
      calloc.free(value);
    }
  }

  /// `SPI_GETKEYBOARDSPEED` · `SPI_GETKEYBOARDDELAY` (winuser.h).
  static const int _spiGetKeyboardSpeed = 0x000A;
  static const int _spiGetKeyboardDelay = 0x0016;

  static final _systemParametersInfo = DynamicLibrary.open('user32.dll')
      .lookupFunction<
        Int32 Function(Uint32, Uint32, Pointer<Void>, Uint32),
        int Function(int, int, Pointer<Void>, int)
      >('SystemParametersInfoW');

  /// GNOME's keyboard settings (`org.gnome.desktop.peripherals.keyboard`
  /// — `repeat`, `delay` and `repeat-interval`, in milliseconds), what its
  /// compositor hands every window; null where the schema is not there —
  /// asked first, for `g_settings_new` aborts the process on a schema it
  /// does not know.
  static KeyRepeatPace? _gnomePace() {
    final gio = DynamicLibrary.open('libgio-2.0.so.0');
    final gobject = DynamicLibrary.open('libgobject-2.0.so.0');
    final sourceOf = gio
        .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
          'g_settings_schema_source_get_default',
        );
    final lookUp = gio
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Int32),
          Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, int)
        >('g_settings_schema_source_lookup');
    final hasKey = gio
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8>),
          int Function(Pointer<Void>, Pointer<Utf8>)
        >('g_settings_schema_has_key');
    final unrefSchema = gio
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('g_settings_schema_unref');
    final settingsOf = gio
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>),
          Pointer<Void> Function(Pointer<Utf8>)
        >('g_settings_new');
    final uintOf = gio
        .lookupFunction<
          Uint32 Function(Pointer<Void>, Pointer<Utf8>),
          int Function(Pointer<Void>, Pointer<Utf8>)
        >('g_settings_get_uint');
    final boolOf = gio
        .lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8>),
          int Function(Pointer<Void>, Pointer<Utf8>)
        >('g_settings_get_boolean');
    final unref = gobject
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('g_object_unref');

    final names = <Pointer<Utf8>>[];
    Pointer<Utf8> named(String name) {
      final native = name.toNativeUtf8(allocator: calloc);
      names.add(native);
      return native;
    }

    try {
      final source = sourceOf();
      if (source == nullptr) {
        return null;
      }
      final id = named('org.gnome.desktop.peripherals.keyboard');
      final schema = lookUp(source, id, 1);
      if (schema == nullptr) {
        return null;
      }
      final keys = ['repeat', 'delay', 'repeat-interval'];
      final known = keys.every((key) => hasKey(schema, named(key)) != 0);
      unrefSchema(schema);
      if (!known) {
        return null;
      }
      final settings = settingsOf(id);
      try {
        final interval = uintOf(settings, named('repeat-interval'));
        return interval == 0
            ? null
            : (
                repeats: boolOf(settings, named('repeat')) != 0,
                delay: Duration(milliseconds: uintOf(settings, named('delay'))),
                interval: Duration(milliseconds: interval),
              );
      } finally {
        unref(settings);
      }
    } finally {
      names.forEach(calloc.free);
    }
  }
}
