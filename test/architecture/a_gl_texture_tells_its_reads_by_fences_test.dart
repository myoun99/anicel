import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨A GL TEXTURE TELLS ITS READS AS THE VULKAN ONE DOES, BY A FENCE
/// (patch 0008 — 유저 2026-11-24 every-platform-knows-the-screen-was-read-Q1
/// 「GL 펜스 패치 하나를 지금 로컬로 — Windows · 안드로이드 GLES 부터」). A GL
/// command buffer's completion is when Impeller's reactor issued it, not
/// when the GPU finished it (command_buffer_gles.cc), so 0007's empty submit
/// would tell a read too soon: a fence is placed behind the frame and asked,
/// each frame after, whether it has signalled.
///
/// This reads that patch does so: one helper (ReadFencesGLES) for both GL
/// textures — Android's and the embedder's the Windows and Linux embedders
/// show theirs by —, one count of paints (PaintsToTell) for every texture
/// that tells, the Vulkan one's of 0007 among them.
void main() {
  const patch =
      'tool/flutter_engine/3.47.4/'
      '0008-android-a-gl-texture-tells-its-producer-when-the-gpu-has-read-it.patch';
  const stack = 'tool/flutter_engine/android_patch';
  const fences = 'engine/src/flutter/impeller/renderer/backend/gles/'
      'read_fences_gles.cc';

  String added(String file) {
    final text = File(patch).readAsStringSync().replaceAll('\r\n', '\n');
    final at = text.indexOf('diff --git a/$file b/$file');
    expect(at, isNot(-1), reason: 'the patch changes $file');
    final end = text.indexOf('\ndiff --git ', at + 1);
    return text
        .substring(at, end == -1 ? text.length : end)
        .split('\n')
        .where((line) => line.startsWith('+') && !line.startsWith('+++'))
        .map((line) => line.substring(1).trim())
        .where((line) => !line.startsWith('//'))
        .join('\n');
  }

  test('🎯a read is told once the fence behind the frame has signalled, '
      'or its wait failed — never while it has not', () {
    final helper = added(fences);
    expect(
      helper,
      contains('gl.FenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);'),
    );
    expect(
      helper,
      matches(
        RegExp(
          r'gl\.ClientWaitSync\(fence, 0, 0\);\s*'
          r'if \(status == GL_TIMEOUT_EXPIRED\) \{\s*return;\s*\}\s*'
          r'gl\.DeleteSync\(fence\);\s*'
          r'placed->fences\.pop_front\(\);\s*'
          r'told\(kRead, count\);',
        ),
      ),
      reason: 'asked with no wait, oldest first; one not yet signalled '
          'stops the asking',
    );
  });

  test('🎯a context with no fences tells nothing — not even the submit '
      'whose read it could never tell', () {
    final helper = added(fences);
    expect(
      helper,
      matches(
        RegExp(
          r'if \(!reactor \|\| !CanTell\(\*reactor\) \|\| '
          r'placed_->forgotten\) \{\s*return;\s*\}\s*'
          r'told\(kSubmitted, count\);',
        ),
      ),
    );
    expect(helper, contains('gl.ClientWaitSync.IsAvailable()'));
  });

  test('a texture let go of is told nothing more, by an ask the reactor '
      'has yet to run neither', () {
    final helper = added(fences);
    expect(helper, contains('placed_->forgotten = true;'));
    expect(
      helper,
      contains('while (!placed->forgotten && !placed->fences.empty()) {'),
    );
  });

  test('🎯both GL textures ask the fences placed before, then place one '
      'behind a frame that drew them', () {
    for (final file in [
      'engine/src/flutter/shell/platform/android/'
          'image_external_texture_gl_impeller.cc',
      'engine/src/flutter/shell/platform/embedder/'
          'embedder_external_texture_gl.cc',
    ]) {
      expect(
        added(file),
        matches(
          RegExp(
            r'fences_\.Ask\((reactor_?), told\);\s*'
            r'if \(const std::optional<uint64_t> submitted = '
            r'paints_\.Submit\(\)\) \{\s*'
            r'fences_\.Submitted\(\1, submitted\.value\(\), told\);',
          ),
        ),
        reason: file,
      );
      expect(added(file), contains('fences_.Forget('), reason: file);
    }
  });

  test('the Vulkan texture counts its paints by the same count', () {
    expect(
      added(
        'engine/src/flutter/shell/platform/android/'
        'image_external_texture_vk_impeller.cc',
      ),
      contains('const std::optional<uint64_t> submitted = paints_.Submit();'),
    );
  });

  test('Windows passes on what a descriptor asks, and says by name that '
      'it does', () {
    final d3d = added(
      'engine/src/flutter/shell/platform/windows/external_texture_d3d.cc',
    );
    expect(
      d3d,
      contains(
        'opengl_texture->read_signal = SAFE_ACCESS(descriptor, read_signal, '
        'nullptr);',
      ),
    );
    expect(
      added('engine/src/flutter/shell/platform/windows/flutter_windows.cc'),
      contains('bool FlutterDesktopTextureRegistrarTellsReads(void) {'),
    );
  });

  test('the stack built carries the fences', () {
    expect(
      int.parse(File(stack).readAsStringSync().trim()),
      greaterThanOrEqualTo(8),
    );
  });
}
