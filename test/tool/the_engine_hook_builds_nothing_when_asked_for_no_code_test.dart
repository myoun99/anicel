import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/temp_dir.dart';

/// A BUILD THAT ASKS FOR NO CODE ASSETS BUILDS NOTHING IN THE ENGINE'S HOOK
/// (card flutter-attach-dies-in-the-gpu-engine-hook, 2026-12-13).
///
/// A debug run's hot runner — `flutter attach`, and `flutter run` in debug —
/// asks every hook for its data assets alone (flutter_tools run_hot.dart
/// `_updateDevFS`), and the engine's hook read the code config it was not
/// given: 「HookConfig.code should only be accessed when building code
/// assets」, and the attach ended there (the Surface, 12-13). The hook runs
/// here as the hooks runner runs it — a process of its own, on the input
/// such a run writes: data assets asked for, no code.
void main() {
  test('🚨the hook ends at once: no asset, no error', () async {
    final root = Directory.systemTemp.createTempSync('hook-no-code');
    addTearDown(() => deleteTempQuietly(root));
    final at = Directory(root.resolveSymbolicLinksSync()).uri;
    final shared = Directory.fromUri(at.resolve('shared/'))..createSync();
    final out = File.fromUri(at.resolve('output.json'));
    final input = File.fromUri(at.resolve('input.json'))
      ..writeAsStringSync(
        jsonEncode({
          'assets': <String, Object?>{},
          'config': {
            'build_asset_types': ['data_assets/data'],
            'extensions': <String, Object?>{},
            'linking_enabled': false,
          },
          'out_dir_shared': shared.uri.toFilePath(),
          'out_file': out.path,
          'package_name': 'gpu_engine',
          'package_root': Directory('packages/gpu_engine').absolute.uri
              .toFilePath(),
          'user_defines': <String, Object?>{},
        }),
      );

    final ran = await Process.run(_sdkDart(), [
      '--packages=${File('.dart_tool/package_config.json').absolute.path}',
      'packages/gpu_engine/hook/build.dart',
      '--config=${input.path}',
    ]);

    expect(ran.exitCode, 0, reason: '${ran.stdout}\n${ran.stderr}');
    final said = jsonDecode(out.readAsStringSync()) as Map<String, Object?>;
    expect(said['status'], 'success');
    expect(said['assets'] ?? const <Object?>[], isEmpty);
  });
}

/// The SDK's own `dart`, beside the Flutter the run is on.
String _sdkDart() {
  final root = Platform.environment['FLUTTER_ROOT'];
  final dart = File(
    '$root/bin/cache/dart-sdk/bin/dart${Platform.isWindows ? '.exe' : ''}',
  );
  if (root == null || !dart.existsSync()) {
    throw StateError('no dart beside FLUTTER_ROOT ($root)');
  }
  return dart.path;
}
