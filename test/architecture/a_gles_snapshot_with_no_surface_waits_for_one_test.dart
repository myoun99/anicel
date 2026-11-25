import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨A GLES SNAPSHOT WITH NO WINDOW SURFACE WAITS FOR ONE TO DRAW IT (patch
/// 0009 — 관제 2026-11-26, board
/// a-picker-over-the-app-crashes-the-gles-raster-on-1103: 「창 면이 없으면
/// 스냅숏을 미루고, 면이 돌아오면 그린다」). On build 1103 a picker over the
/// app, or Home, killed the raster thread: a `toImageSync` snapshot drawn
/// with the window surface gone takes a pbuffer made for it and an
/// AiksContext of its own, whose constructor read a buffer that was not
/// there. Skipping the snapshot would leave its image blank for good — the
/// deferred image never asks again —, so it waits.
///
/// This reads that patch does so: it waits only where the pbuffer path
/// would be taken (no window surface, a snapshot surface producer, OpenGL
/// ES), before a layer tree is flattened, and what waited is posted once a
/// surface is set up.
void main() {
  const patch =
      'tool/flutter_engine/3.47.4/'
      '0009-android-a-gles-snapshot-with-no-surface-waits-for-one-to-draw-it'
      '.patch';
  const rasterizer = 'engine/src/flutter/shell/common/rasterizer.cc';
  const deferred = 'engine/src/flutter/lib/ui/painting/'
      'display_list_deferred_image_gpu_impeller.cc';
  const delegate = 'engine/src/flutter/lib/ui/snapshot_delegate.h';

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

  test('🎯a snapshot waits only where it would be drawn on a pbuffer: no '
      'window surface, a snapshot surface producer, OpenGL ES', () {
    expect(
      added(rasterizer),
      matches(
        RegExp(
          r'if \(surface_ \|\| !snapshot_surface_producer_ \|\| '
          r'!impeller_context_\) \{\s*return false;\s*\}\s*'
          r'auto context = impeller_context_->GetContext\(\);\s*'
          r'return context && context->GetBackendType\(\) ==\s*'
          r'impeller::Context::BackendType::kOpenGLES;',
        ),
      ),
      reason: 'Vulkan draws with no pbuffer; Windows has no producer',
    );
  });

  test('🎯a deferred image asked meanwhile is handed on whole, before its '
      'layer tree is flattened — not drawn, not failed', () {
    final body = added(deferred);
    expect(
      body,
      matches(
        RegExp(
          r'if \(snapshot_delegate->SnapshotsWaitForASurface\(\)\) \{\s*'
          r'snapshot_delegate->SnapshotOnceItHasASurface\('
          r'fml::MakeCopyable\(\s*'
          r'\[weak_this, content = std::move\(content\)\]\(\) mutable \{\s*'
          r'if \(auto wrapper = weak_this\.lock\(\)\) \{\s*'
          r'wrapper->SnapshotDisplayList\(std::move\(content\)\);\s*'
          r'\}\s*\}\)\);\s*return;\s*\}',
        ),
      ),
    );
    expect(
      body,
      isNot(contains('Failed to create snapshot')),
      reason: 'it is asked again, never marked failed',
    );
  });

  test('what waited is posted to the raster thread once a surface is set '
      'up, and a toImage asked meanwhile is asked again then', () {
    final body = added(rasterizer);
    expect(body, contains('RunSnapshotsThatWaited();\n}'));
    expect(
      body,
      matches(
        RegExp(
          r'auto waited = std::move\(snapshots_waiting_\);\s*'
          r'snapshots_waiting_\.clear\(\);\s*'
          r'auto runner = delegate_\.GetTaskRunners\(\)'
          r'\.GetRasterTaskRunner\(\);\s*'
          r'for \(auto& task : waited\) \{\s*'
          r'runner->PostTask\(std::move\(task\)\);',
        ),
      ),
    );
    expect(
      body,
      contains(
        'weak->MakeImpellerSnapshot(std::move(display_list), picture_size,',
      ),
    );
    expect(
      body,
      matches(
        RegExp(
          r'if \(SnapshotsWaitForASurface\(\)\) \{\s*return nullptr;\s*\}',
        ),
      ),
      reason: 'a sync snapshot asked meanwhile is none, not a pbuffer',
    );
  });

  test('a delegate that is not the rasterizer never waits, and runs what is '
      'handed it at once', () {
    final body = added(delegate);
    expect(
      body,
      contains(
        'virtual bool SnapshotsWaitForASurface() const { return false; }',
      ),
    );
    expect(
      body,
      contains(
        'virtual void SnapshotOnceItHasASurface(fml::closure task) { task(); }',
      ),
    );
  });

  test('the engine says it in words a release is read for', () {
    expect(
      added(rasterizer),
      contains('"anicel 0009: a snapshot waits for a surface to draw it"'),
    );
  });
}
