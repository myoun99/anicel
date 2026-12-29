import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/playback/editor_cache_invalidation_hub.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';

/// R5 regression: brush strokes never notify the session, so the
/// thumbnail store itself must notify on hub invalidations - otherwise a
/// visible storyboard never re-pulls thumbnailFor and freshly drawn
/// artwork never reaches its cut block.
ui.Size _original() => const ui.Size(1920, 1080);

void main() {
  test('a brush-frame invalidation notifies listeners once per batch', () {
    fakeAsync((async) {
      final hub = EditorCacheInvalidationHub();
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        // Never asked here.
        render: (_, _, _, _) => Completer<ui.Image>().future,
        invalidationHub: hub,
      );
      addTearDown(store.dispose);
      var notified = 0;
      store.addListener(() => notified += 1);

      const invalidation = BrushFrameCacheInvalidation(
        frameKey: BrushFrameKey(
          projectId: ProjectId('p'),
          trackId: TrackId('t'),
          cutId: CutId('c'),
          layerId: LayerId('l'),
          pictureId: PictureId.first(FrameId('f')),
        ),
      );
      // One stroke commit fires several hub events - one notify covers all.
      hub.invalidateBrushFrame(invalidation);
      hub.invalidateBrushFrame(invalidation);
      hub.invalidateBrushFrame(invalidation);
      expect(notified, 0, reason: 'coalesced to a microtask');
      async.flushMicrotasks();
      expect(notified, 1);

      hub.invalidateBrushFrame(invalidation);
      async.flushMicrotasks();
      expect(notified, 2);
    });
  });
}

void fakeAsync(void Function(FakeAsyncDriver async) body) {
  FakeAsyncDriver.run(body);
}

/// Minimal microtask driver: runs [body] inside a zone that queues
/// microtasks so the test can flush them deterministically.
class FakeAsyncDriver {
  FakeAsyncDriver._();

  final List<void Function()> _microtasks = [];

  static void run(void Function(FakeAsyncDriver async) body) {
    final driver = FakeAsyncDriver._();
    runZoned(
      () => body(driver),
      zoneSpecification: ZoneSpecification(
        scheduleMicrotask: (self, parent, zone, task) {
          driver._microtasks.add(task);
        },
      ),
    );
  }

  void flushMicrotasks() {
    while (_microtasks.isNotEmpty) {
      final task = _microtasks.removeAt(0);
      task();
    }
  }
}
