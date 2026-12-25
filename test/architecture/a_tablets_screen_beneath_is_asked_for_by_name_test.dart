import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart' show codeOfLines;

/// 🚨THE SCREEN BENEATH THE WINDOW IS THE TABLETS' TO GIVE, AND THE MAC'S, IN
/// A LANGUAGE NO TEST HERE RUNS (card a-stroke-trails-three-times-tvpaints):
/// on iOS and macOS the engine looks the plugin's functions up by name, and
/// one it finds under no such name is an app with no such screen — said by
/// nobody, for a stroke is seen in the app's own frames then. On Android it
/// stands beneath the view the activity hands over. Read against each other
/// here.
void main() {
  String read(String path) => codeOfLines(File(path).readAsStringSync());

  test('🎯every name the engine looks up on Apple is one the plugin exports, '
      'and every one it exports for that is looked up', () {
    final asked = {
      for (final name in RegExp(
        r'c"(gpu_engine_beneath_\w+)"',
      ).allMatches(read('packages/gpu_engine/rust/native/display/src/apple.rs')))
        name.group(1)!,
    };
    final exported = {
      for (final name in RegExp(
        r'GPU_ENGINE_EXPORT [\w*]+ (gpu_engine_beneath_\w+)\(',
      ).allMatches(
        read('packages/gpu_engine/darwin/Classes/GpuEnginePlugin.m'),
      ))
        name.group(1)!,
    };
    expect(asked, isNotEmpty, reason: '⛔premise: some are looked up');
    expect(exported, asked);
  });

  test('🎯what the compositor reads of a surface is counted with what '
      'Flutter does, by who picks the next to draw on', () {
    expect(
      read('lib/src/native/screen_texture.dart').replaceAll(RegExp(r'\s'), ''),
      contains(
        'unread:(surface)=>_on.textures[surface].unread+'
        '_on.surfaces[surface].unreadBeneath+',
      ),
    );
  });

  test('🎯the activity hands the engine the view Flutter draws on, as it is '
      'made', () {
    final activities = [
      for (final file in filesUnder('android/app/src/main/kotlin'))
        if (file.path.endsWith('MainActivity.kt'))
          codeOfLines(file.readAsStringSync()),
    ];
    expect(activities, hasLength(1), reason: '⛔premise: the one activity');
    expect(
      activities.single,
      matches(
        RegExp(
          r'override fun onFlutterSurfaceViewCreated\('
          r'(\w+): FlutterSurfaceView\) \{[^}]*'
          r'GpuEnginePlugin\.seenThrough\(\1\)',
        ),
      ),
    );
  });
}
