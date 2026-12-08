import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/vm_low_memory.dart';

import '../helpers/source_body.dart';

/// 🗣️F-627-Q4 (유저 2026-12-03): a project tab closed tells the Dart VM
/// memory is low, so it collects what the tab's cels held — on Android,
/// the one platform with a public call for it ([VmLowMemory]).
///
/// A CHANNEL HAS NO COMPILER (`one_channel_dialect_test`), so this is the
/// call's type check: the runner answers [VmLowMemory.channel]'s one method
/// with the engine's own call.
///
/// ⚠️A SOURCE PIN, because no machine this suite runs on is a tablet: it
/// can say the runner asks; what the collector gives back, and what the
/// close stands for it, is the device's to show.
void main() {
  test('the Android runner answers the low-memory word with the engine\'s '
      'call', () {
    final source = File(
      'android/app/src/main/kotlin/com/myoun/anicel/MainActivity.kt',
    ).readAsStringSync();
    final channel = source.indexOf('"${VmLowMemory.channel.name}"');
    expect(channel, isNot(-1), reason: 'premise: the channel is there');
    final handler = sourceBodyOf(
      source.substring(channel),
      'setMethodCallHandler',
    );
    expect(handler, contains('"${VmLowMemory.tellMethod}"'));
    expect(handler, contains('dartExecutor.notifyLowMemoryWarning()'));
  });
}
