import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/vm_low_memory.dart';

/// 🗣️F-627-Q4 (유저 2026-12-03): the word goes to the runner where it has a
/// public call for it — Android — and nowhere else, the platforms not one
/// code by the user's pick ([VmLowMemory] has why).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final asked = <String>[];
  setUp(() {
    asked.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(VmLowMemory.channel, (call) async {
          asked.add(call.method);
          return null;
        });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(VmLowMemory.channel, null);
  });

  for (final platform in TargetPlatform.values) {
    final told = platform == TargetPlatform.android;
    test('${platform.name}: ${told ? 'the runner is told' : 'nothing is '
        'asked of a runner'}', () async {
      debugDefaultTargetPlatformOverride = platform;
      await VmLowMemory.tell();
      expect(asked, told ? [VmLowMemory.tellMethod] : isEmpty);
    });
  }
}
