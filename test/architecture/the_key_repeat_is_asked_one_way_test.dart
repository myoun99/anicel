import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/os_key_repeat.dart';

import '../helpers/source_body.dart';

/// 🗣️a-held-flip-key-steps-once-on-the-ipad-Q1 = app-os-pace (유저
/// 2026-11-27): a key held repeats at the pace the OS's keyboard settings
/// set.
///
/// A CHANNEL HAS NO COMPILER (`one_channel_dialect_test`), so this is the
/// pace's type check: every runner that answers [OsKeyRepeat.channel]
/// answers its one method with its pace, in the one shape
/// [OsKeyRepeat.paceOf] reads — `delay`, and `interval`.
///
/// ⚠️A SOURCE PIN, because no machine this suite runs on is a tablet or a
/// Mac: it can say each runner answers; what the pace is, is the device's
/// to show.
void main() {
  for (final (path, pace) in const [
    (
      'android/app/src/main/kotlin/com/myoun/anicel/MainActivity.kt',
      'private fun keyRepeatPace(',
    ),
    ('macos/Runner/MainFlutterWindow.swift', 'static func keyRepeatPace('),
  ]) {
    test('$path answers the pace, in its shape', () {
      final source = File(path).readAsStringSync();
      final channel = source.indexOf('"${OsKeyRepeat.channel.name}"');
      expect(channel, isNot(-1), reason: 'premise: the channel is there');
      final handler = sourceBodyOf(
        source.substring(channel),
        'setMethodCallHandler',
      );
      expect(handler, contains('"${OsKeyRepeat.readMethod}"'));
      expect(handler, contains('keyRepeatPace()'));
      final body = sourceBodyOf(source, pace);
      expect(body, contains('"delay"'));
      expect(body, contains('"interval"'));
    });
  }
}
