import 'dart:convert' show latin1;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/app_kernels_ahead.dart';
import 'package:anicel/src/native/gpu_adapter_choice.dart';

/// THE BAKE — what DXC makes of all the app compiles ahead of its first
/// use ([compileAppKernelsAhead]), for the one shader model
/// `ANICEL_BAKE_MODEL` names (`60` for 6.0 to `69` for 6.9), kept in the
/// folder `ANICEL_BAKE_INTO` names. tool/release_build.sh runs it once a
/// model as it makes a Windows build, and lays the DXIL beside the engine,
/// where a launch reads it (rust/src/platform/windows.rs,
/// `baked_beside_engine`).
///
/// 🗣️유저 2026-12-03 (the-wait-window-stands-seven-seconds-on-the-surface-Q3,
/// 「윈도 빌드에 DXIL 을 구워 넣는다」): a first launch compiled the list
/// behind the wait window — 🔬11.29 s on the Surface Pro 11 with nothing
/// kept, 0.58 s with only DXIL kept (검증/서피스 12-03).
///
/// ⛔THE APP'S OWN LIST, NOT ONE OF ITS OWN: what is baked is what the app
/// asks, by the code that asks it — a list here would be the app's again,
/// and miss what the app comes to ask.
///
/// A file of `flutter test` and not of the suite: it opens the app's engine
/// and compiles for a model the machine names, which no test asks — so it
/// stands in tool/, where no run of the suite finds it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'what DXC makes of all the app compiles ahead, for one shader model',
    () async {
      final model = int.parse(Platform.environment['ANICEL_BAKE_MODEL']!);
      final into = Platform.environment['ANICEL_BAKE_INTO']!;
      debugGpuAdapterChoice = GpuAdapterChoice.first;
      // The folder the app keeps its shaders in, named as a test names it:
      // the bake is a run of `flutter test`, in tool/ for no suite to find.
      // ignore: invalid_use_of_visible_for_testing_member
      debugAppShaderFolder = into;
      GpuEngine.compileShadersAs(model);
      await compileAppKernelsAhead();
      final baked = Directory(into)
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.dxil'))
          .toList();
      expect(baked, isNotEmpty, reason: 'DXC made what the app asks');
      // For the model said — or less, where the device goes less: what was
      // asked of DXC is in each file, its profile with it.
      final asked = 'cs_6_${model % 10}';
      for (final file in baked) {
        final profile = RegExp(
          r'cs_6_\d',
        ).firstMatch(latin1.decode(file.readAsBytesSync()))?.group(0);
        expect(profile, isNotNull, reason: file.path);
        expect(
          profile!.compareTo(asked),
          lessThanOrEqualTo(0),
          reason: '${file.path}: $profile for $asked',
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
