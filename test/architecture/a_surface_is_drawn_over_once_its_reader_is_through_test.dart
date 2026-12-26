import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/engine_patch.dart';
import '../helpers/source_body.dart';

/// 🚨A SURFACE IS DRAWN OVER ONCE FLUTTER'S GPU IS THROUGH WITH THE LAST
/// FRAME THAT READS IT (patch 0015 — card
/// a-fast-scrub-shows-pictures-of-frames-ahead). On Windows a surface was
/// handed out again once the frame was submitted, and under load the frame
/// was drawn after what was drawn over it: pictures some frames ahead went
/// by.
///
/// Three machines' worth of code say it — Flutter's engine, the plugin and
/// the screen — and no test runs the three: this reads each does its part.
/// What the fence says is run (rust/src/platform/flutters_frames.rs), and so
/// is what a screen does by it (`a_step_is_seen_beneath_the_window_test`,
/// `a_screen_draws_on_no_surface_flutter_may_still_read_test`).
void main() {
  const patch =
      'tool/flutter_engine/3.47.4/'
      '0015-windows-a-fence-passes-each-frame-once-the-gpu-has-drawn-it.patch';
  const windows = 'engine/src/flutter/shell/platform/windows';

  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('🎯the engine passes a frame drawn whole on its backing store, put up '
      'or not', () {
    final text = read(patch);
    final at = text.indexOf('diff --git a/$windows/compositor_opengl.cc');
    final compositor = text.substring(at, text.indexOf('\ndiff --git ', at));
    final passed = compositor.indexOf('+    fence->FrameDrawn();');
    expect(passed, isNot(-1));
    // The size it asks the window by, and so before it is told that the
    // frame is not to be put up and returns.
    expect(
      compositor.indexOf('   auto width = layers[0]->size.width;'),
      greaterThan(passed),
      reason: 'a frame that is not put up was drawn, and read its textures',
    );
  });

  test('🎯a frame is counted once its signal is with the GPU, and none the '
      'device refused is', () {
    expect(
      patchedLines(patch, '$windows/egl/frames_fence.cc'),
      matches(
        RegExp(
          r'if \(FAILED\(context_->Signal\(fence_\.Get\(\), frame\)\)\) \{\s*'
          r'return;\s*\}\s*'
          r'context_->Flush\(\);\s*'
          r'drawn_\.store\(frame\);',
        ),
      ),
    );
  });

  test("the context two of the engine's threads draw by takes the runtime's "
      'lock', () {
    expect(
      patchedLines(patch, '$windows/egl/frames_fence.cc'),
      contains('threads->SetMultithreadProtected(TRUE);'),
    );
  });

  test('🎯the plugin asks its Flutter by the names the engine exports, and a '
      'stock one answers none', () {
    final exported = patchedLines(patch, '$windows/public/flutter_windows.h');
    final plugin = read(
      'packages/gpu_engine/windows/gpu_engine_plugin_c_api.cpp',
    );
    for (final name in [
      'FlutterDesktopPluginRegistrarGetFramesFence',
      'FlutterDesktopPluginRegistrarGetFramesDrawn',
    ]) {
      expect(exported, contains('$name('));
      expect(plugin, contains('"$name"'));
    }
    expect(
      sourceBodyOf(plugin, 'void* gpu_engine_flutters_frames_fence(void)'),
      contains('fence != nullptr && g_registrar != nullptr'),
    );
    expect(
      sourceBodyOf(plugin, 'uint64_t gpu_engine_flutters_frames_drawn(void)'),
      contains('drawn != nullptr && g_registrar != nullptr'),
    );
  });

  test('🎯what Flutter drew is read as each of the app\'s frames begins, not '
      'as it is asked by', () {
    expect(
      sourceBodyOf(
        read('lib/src/native/screen_texture.dart'),
        'static void _ticked(',
      ),
      matches(
        RegExp(
          r'_framesBegun \+= 1;\s*_drawnAsFramesBegan\.began\('
          r'_framesBegun, FluttersFrames\.drawn\);',
        ),
      ),
    );
  });
}
