import 'dart:convert' show latin1;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/app_kernels_ahead.dart';
import 'package:anicel/src/native/gpu_adapter_choice.dart';

/// THE BAKE — what DXC makes of all the app compiles ahead of its first
/// use ([compileAppKernelsAhead]), for the one shader model
/// `ANICEL_BAKE_MODEL` names (`60` for 6.0 to `69` for 6.9 — none, the
/// device's own), kept in the folder `ANICEL_BAKE_INTO` names. tool/release_build.sh runs it once a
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
///
/// With a bake laid beside a build named in `ANICEL_BAKE_LAID`, it asks
/// instead whether that bake answers the whole list, as the app's first
/// launch asks it: from the folder beside the engine, nothing kept.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final model = int.tryParse(Platform.environment['ANICEL_BAKE_MODEL'] ?? '');
  final into = Platform.environment['ANICEL_BAKE_INTO']!;
  final laid = Platform.environment['ANICEL_BAKE_LAID'] ?? '';

  if (laid.isNotEmpty) {
    test(
      'what was baked answers all the app compiles ahead: DXC makes nothing',
      () async {
        final beside = _laidBesideTheEngine(Directory(laid));
        addTearDown(() => beside.deleteSync(recursive: true));
        final made = await _whatDxcMakes(model, into);
        expect(
          made.map((file) => file.path),
          isEmpty,
          reason: '$laid lacks ${made.length} of what the app asks for '
              'shader model $model',
        );
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );
    return;
  }

  test(
    'what DXC makes of all the app compiles ahead, for one shader model',
    () async {
      final baked = await _whatDxcMakes(model, into);
      expect(baked, isNotEmpty, reason: 'DXC made what the app asks');
      // For the model said — or less, where the device goes less: what was
      // asked of DXC is in each file, its profile with it. The model is the
      // profile's last digit, whatever its stage: a kernel says cs_6_x, and
      // since the grid screen's one render pass (aafd1eeb2, F-658-Q3) its
      // draws say vs_6_x and ps_6_x — 1108's Windows build stopped here on
      // a ps_6_0 that read as no profile at all (관제 12-10).
      final asked = model == null ? 9 : model % 10;
      for (final file in baked) {
        final profile = RegExp(
          r'[a-z]s_6_(\d)',
        ).firstMatch(latin1.decode(file.readAsBytesSync()));
        expect(profile, isNotNull, reason: file.path);
        expect(
          int.parse(profile!.group(1)!),
          lessThanOrEqualTo(asked),
          reason: '${file.path}: ${profile.group(0)} for 6.$asked',
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

/// What DXC makes in [into] as the app's list is compiled for [model] — a
/// shader the folder beside the engine answers is no file here.
Future<List<File>> _whatDxcMakes(int? model, String into) async {
  debugGpuAdapterChoice = GpuAdapterChoice.first;
  // The folder the app keeps its shaders in, named as a test names it:
  // the bake is a run of `flutter test`, in tool/ for no suite to find.
  // ignore: invalid_use_of_visible_for_testing_member
  debugAppShaderFolder = into;
  GpuEngine.compileShadersAs(model);
  final compiling = Stopwatch()..start();
  await compileAppKernelsAhead();
  stdout.writeln('the list took ${compiling.elapsedMilliseconds} ms');
  return _shadersIn(Directory(into));
}

List<File> _shadersIn(Directory folder) => [
  for (final file in folder.listSync().whereType<File>())
    if (file.path.endsWith('.dxil')) file,
];

/// [baked]'s shaders laid where a test's engine reads what was baked: in
/// the folder `dxil` beside its library (rust/src/platform/windows.rs,
/// `baked_beside_engine`) — and nothing else in it: what a run cut short
/// left there would answer for what [baked] lacks.
Directory _laidBesideTheEngine(Directory baked) {
  final engine = Directory('build/native_assets/windows');
  expect(engine.existsSync(), isTrue, reason: 'where a test\'s engine lies');
  final beside = Directory('${engine.path}/dxil');
  if (beside.existsSync()) {
    beside.deleteSync(recursive: true);
  }
  beside.createSync();
  for (final file in _shadersIn(baked)) {
    file.copySync('${beside.path}/${file.uri.pathSegments.last}');
  }
  return beside;
}
