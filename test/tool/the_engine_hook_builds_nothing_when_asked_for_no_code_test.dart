import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks/hooks.dart';

import '../../packages/gpu_engine/hook/build.dart' show buildTheEngine;
import '../helpers/project_scratch_folder.dart';

/// A BUILD THAT ASKS FOR NO CODE ASSETS BUILDS NOTHING IN THE ENGINE'S HOOK
/// (card flutter-attach-dies-in-the-gpu-engine-hook, 2026-12-13).
///
/// A debug run's hot runner — `flutter attach`, and `flutter run` in debug —
/// asks every hook for its data assets alone (flutter_tools run_hot.dart
/// `_updateDevFS`), and the engine's hook read the code config it was not
/// given: 「HookConfig.code should only be accessed when building code
/// assets」, and the attach ended there (the Surface, 12-13). The hook's
/// body runs here on the input such a run writes — data assets asked for,
/// no code.
void main() {
  test('🚨the hook ends at once: no asset, no error', () async {
    final root = Directory.systemTemp.createTempSync('hook-no-code');
    addTearDown(() => deleteAfterSessionEnds(root));
    final at = Directory(root.resolveSymbolicLinksSync()).uri;
    final input = BuildInput({
      'assets': <String, Object?>{},
      'config': {
        'build_asset_types': ['data_assets/data'],
        'extensions': <String, Object?>{},
        'linking_enabled': false,
      },
      'out_dir_shared': at.resolve('shared/').toFilePath(),
      'out_file': at.resolve('output.json').toFilePath(),
      'package_name': 'gpu_engine',
      'package_root': Directory(
        'packages/gpu_engine',
      ).absolute.uri.toFilePath(),
      'user_defines': <String, Object?>{},
    });
    final output = BuildOutputBuilder();

    await buildTheEngine(input, output);

    expect(output.build().assets.encodedAssets, isEmpty);
  });
}
