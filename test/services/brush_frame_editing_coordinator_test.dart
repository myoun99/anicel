import 'package:anicel/src/models/layer_tile_cache_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/cache_invalidation_executor.dart';
import '../helpers/surface_rgba_in_place.dart';
import '../helpers/tiles_on_the_engine.dart';

/// R19 P3b coordinator contract: sessions hold the CURRENT surface only,
/// commits return their surface transition, and [restoreSurfaceSnapshot]
/// is THE undo/redo primitive — byte-exact, donation-backed, replay-free.
void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);
  BrushFrameKey key(String frameId) => BrushFrameKey(
    projectId: const ProjectId('project'),
    trackId: const TrackId('track'),
    cutId: const CutId('cut'),
    layerId: const LayerId('layer'),
    pictureId: PictureId.first(FrameId(frameId)),
  );

  BrushFrameEditingCoordinator coordinator({int retainedSessionLimit = 4}) {
    return BrushFrameEditingCoordinator(
      initialFrameKey: key('frame-a'),
      frameStore: BrushFrameStore(),
      sessionStore: BrushFrameEditSessionStore(
        canvasSize: canvasSize,
        tileSize: 128,
      ),
      historyPolicy: BrushHistoryPolicy(
        retainedSessionLimit: retainedSessionLimit,
      ),
    );
  }

  int alphaAt(BrushFrameEditingCoordinator c, int x, int y) {
    // Whole-pixel oracle: 0 = fully transparent, anything else = ink.
    return surfaceRgbaInPlace(c.currentSurfaceOf(c.activeFrameKey), x, y) ?? 0;
  }

  test('commit returns the surface transition: pre is the pre-stroke '
      'surface BY IDENTITY, post is the live surface, pixels landed', () {
    final c = coordinator();
    // ⚠️Seed the tile first. The FIRST stroke on an empty surface honestly
    // retains nothing — it CREATED the tile, so the pre-image never held
    // it and undo restores its absence. Measuring the bill needs a stroke
    // that REPLACED something.
    c.commitSourceStroke(sourceDabs: [_dab(0)]);
    final before = c.currentSurfaceOf(c.activeFrameKey);
    // Its copy come: a tile the engine alone holds weighs nothing here
    // (`BitmapTile.ownBytes`).
    theCopiesComeOf([before]);

    // A DIFFERENT colour on the same spot: repeating the identical dab
    // changes no pixel, and a stroke that changed nothing commits null.
    final outcome = c.commitSourceStroke(
      sourceDabs: [_dab(1).copyWith(color: 0xFF445566)],
    )!;

    expect(identical(outcome.preSurface, before), isTrue);
    expect(
      identical(outcome.postSurface, c.currentSurfaceOf(c.activeFrameKey)),
      isTrue,
    );
    expect(outcome.dirtyTiles.isNotEmpty, isTrue);
    expect(outcome.preSurface.bytesNotSharedWith(outcome.postSurface), greaterThan(0));
    expect(alphaAt(c, 2, 2), greaterThan(0));
  });

  test('a no-pixel stroke returns null, retains nothing and tells the sink '
      'nothing', () {
    final c = coordinator();
    final sink = _RecordingSink();
    final outcome = c.commitSourceStroke(
      sourceDabs: [_dab(0).copyWith(opacity: 0)],
      cacheInvalidationSink: sink,
    );
    expect(outcome, isNull);
    expect(sink.layerTiles, isEmpty);
    expect(sink.brushFrames, isEmpty);
  });

  test('commit donates: valid display cache at the new revision, baked '
      'truth updated, sink sees the dirty tiles', () {
    final c = coordinator();
    final sink = _RecordingSink();

    c.commitSourceStroke(sourceDabs: [_dab(0)], cacheInvalidationSink: sink);

    expect(
      sink.layerTiles,
      isNotEmpty,
      reason: 'the layer tiles its plan moves',
    );
    expect(sink.brushFrames, hasLength(1));
    expect(sink.brushFrames.single.frameKey, c.activeFrameKey);
    expect(sink.brushFrames.single.hasDirtyTiles, isTrue);
    expect(sink.brushFrames.single.wholeFrame, isFalse);
    final frame = c.frameStore.getOrCreateFrame(c.activeFrameKey);
    expect(frame.inactivePreviewDirty, isFalse);
    final cache = c.frameStore.displayCacheOrNull(c.activeFrameKey)!;
    expect(cache.isValid, isTrue);
    expect(cache.sourceRevision, frame.sourceRevision);
    expect(
      identical(
        cache.previewSurface,
        c.frameStore.bakedSurfaceOrNull(c.activeFrameKey),
      ),
      isTrue,
      reason: 'the donation IS the bake — one shared immutable surface',
    );
  });

  test('restoreSurfaceSnapshot round-trips undo/redo byte-exactly and '
      'donates each restore', () {
    final c = coordinator();
    final outcome = c.commitSourceStroke(sourceDabs: [_dab(0)])!;
    expect(alphaAt(c, 2, 2), greaterThan(0));

    c.restoreSurfaceSnapshot(c.activeFrameKey, outcome.preSurface);
    expect(alphaAt(c, 2, 2), 0, reason: 'undo = the pre surface, exactly');
    expect(
      c.frameStore.bakedSurfaceOrNull(c.activeFrameKey),
      isNull,
      reason: 'a blank restore removes the baked truth (empty tiles)',
    );

    c.restoreSurfaceSnapshot(c.activeFrameKey, outcome.postSurface);
    expect(
      identical(c.currentSurfaceOf(c.activeFrameKey), outcome.postSurface),
      isTrue,
      reason: 'redo = the post surface REFERENCE, no copies anywhere',
    );
    expect(
      identical(
        c.frameStore.bakedSurfaceOrNull(c.activeFrameKey),
        outcome.postSurface,
      ),
      isTrue,
    );
  });

  test('undo entries are EVICTION-PROOF: a snapshot restores after the '
      'session was dropped and reseeded from baked', () {
    final c = coordinator(retainedSessionLimit: 2);
    final frameA = c.activeFrameKey;
    final outcome = c.commitSourceStroke(sourceDabs: [_dab(0)])!;

    // Draw across enough cels to evict frame-a's session.
    for (final id in ['frame-b', 'frame-c', 'frame-d']) {
      c.selectFrame(key(id));
      c.commitSourceStroke(sourceDabs: [_dab(1)]);
    }
    expect(c.sessionStore.sessionOrNull(frameA), isNull);

    // Revisit: the session reseeds from baked BY IDENTITY (O(1), exact).
    c.selectFrame(frameA);
    expect(
      identical(
        c.currentSurfaceOf(frameA),
        c.frameStore.bakedSurfaceOrNull(frameA),
      ),
      isTrue,
    );

    // The app-level entry still restores exactly — no replay involved.
    c.restoreSurfaceSnapshot(frameA, outcome.preSurface);
    expect(alphaAt(c, 2, 2), 0);
    c.restoreSurfaceSnapshot(frameA, outcome.postSurface);
    expect(alphaAt(c, 2, 2), greaterThan(0));
  });

  // ↩️It was refused, the resize of the cut it was taken on being undone
  // before it. The canvas hears of that a frame later — as it hears of
  // another cut stood on.
  test('a cel is read and put back on its own cut\'s paper while the canvas '
      'stands at another\'s', () {
    final c = coordinator();
    final outcome = c.commitSourceStroke(sourceDabs: [_dab(0)])!;
    c.adoptCanvasSize(
      const CanvasSize(width: 4, height: 4),
    );
    expect(c.currentSurfaceOf(c.activeFrameKey), same(outcome.postSurface));

    c.restoreSurfaceSnapshot(c.activeFrameKey, outcome.preSurface);
    expect(c.currentSurfaceOf(c.activeFrameKey).holdsNothing, isTrue);
    c.restoreSurfaceSnapshot(c.activeFrameKey, outcome.postSurface);
    expect(
      c.frameStore.bakedSurfaceOrNull(c.activeFrameKey),
      same(outcome.postSurface),
    );
  });

  test('selectFrame keeps at most retainedSessionLimit sessions', () {
    final c = coordinator(retainedSessionLimit: 2);
    c.commitSourceStroke(sourceDabs: [_dab(0)]);
    for (final id in ['frame-b', 'frame-c', 'frame-d']) {
      c.selectFrame(key(id));
      c.commitSourceStroke(sourceDabs: [_dab(1)]);
    }
    expect(c.sessionStore.sessionCount, 2);
    expect(c.sessionStore.sessionOrNull(key('frame-d')), isNotNull);
  });

  test('a canvas gone along to its cut\'s new size reseeds from the resized '
      'truth (pixels preserved, PS crop semantics)', () {
    final c = coordinator();
    c.commitSourceStroke(sourceDabs: [_dab(0)]);
    expect(alphaAt(c, 2, 2), greaterThan(0));

    const larger = CanvasSize(width: 12, height: 12);
    c.frameStore.adoptCutCanvasSize(
      cutId: c.activeFrameKey.cutId,
      canvasSize: larger,
    );
    c.adoptCanvasSize(larger);

    expect(
      c.currentSurfaceOf(c.activeFrameKey).canvasSize,
      const CanvasSize(width: 12, height: 12),
    );
    expect(alphaAt(c, 2, 2), greaterThan(0), reason: 'content survives grow');
  });

  // 🚨A conte picture draws the cel the canvas may be standing on, through
  // a coordinator of its own over the SAME store. A session here left on
  // the old pixels is their stroke, painted over by the next commit here.
  group('two coordinators over one store', () {
    BrushFrameEditingCoordinator over(BrushFrameStore store) =>
        BrushFrameEditingCoordinator(
          initialFrameKey: key('frame-a'),
          frameStore: store,
          sessionStore: BrushFrameEditSessionStore(
            canvasSize: canvasSize,
            tileSize: 128,
          ),
          historyPolicy: const BrushHistoryPolicy(),
        );

    test('what the other one drew is what this one reads next — and '
        'draws on top of', () {
      final store = BrushFrameStore();
      final canvas = over(store);
      final picture = over(store);
      expect(alphaAt(canvas, 2, 2), 0, reason: '⛔전제: a session, blank');

      picture.commitSourceStroke(sourceDabs: [_dab(0)]);
      expect(alphaAt(canvas, 2, 2), greaterThan(0));

      canvas.commitSourceStroke(
        sourceDabs: [
          _dab(1).copyWith(center: CanvasPoint(x: 6, y: 6)),
        ],
      );
      expect(alphaAt(canvas, 2, 2), greaterThan(0), reason: 'kept, not '
          'painted over');
      expect(
        surfaceRgbaInPlace(store.bakedSurfaceOrNull(key('frame-a'))!, 2, 2),
        isNot(0),
      );
    });

    test('and on the cel\'s own paper, while this one\'s stands at '
        'another\'s', () {
      final store = BrushFrameStore();
      final canvas = over(store);
      final picture = over(store);
      canvas
        ..commitSourceStroke(sourceDabs: [_dab(0)])
        ..adoptCanvasSize(
          const CanvasSize(width: 4, height: 4),
        );
      expect(alphaAt(canvas, 2, 2), greaterThan(0), reason: '⛔전제: read');

      final theirs = picture.commitSourceStroke(
        sourceDabs: [
          _dab(1).copyWith(center: CanvasPoint(x: 6, y: 6)),
        ],
      )!;
      expect(
        canvas.currentSurfaceOf(canvas.activeFrameKey),
        same(theirs.postSurface),
      );
    });

    test('a cel the other one emptied reads empty here too', () {
      final store = BrushFrameStore();
      final canvas = over(store);
      final picture = over(store);
      canvas.commitSourceStroke(sourceDabs: [_dab(0)]);
      expect(alphaAt(canvas, 2, 2), greaterThan(0), reason: '⛔전제: drawn');

      picture.restoreSurfaceSnapshot(
        key('frame-a'),
        picture.currentSurfaceOf(key('frame-a')).copyWith(tiles: const {}),
      );
      expect(alphaAt(canvas, 2, 2), 0);
    });
  });
}

BrushDab _dab(int sequence) => BrushDab(
  center: CanvasPoint(x: 2, y: 2),
  color: 0xFF112233,
  size: 3,
  opacity: 1,
  flow: 1,
  hardness: 1,
  tipShape: BrushTipShape.round,
  pressure: 1,
  sequence: sequence,
);

class _RecordingSink implements CacheInvalidationSink {
  final List<BrushFrameCacheInvalidation> brushFrames = [];
  final List<LayerTileCacheKey> layerTiles = [];

  @override
  void invalidateBrushFrame(BrushFrameCacheInvalidation invalidation) {
    brushFrames.add(invalidation);
  }

  @override
  void invalidateLayerTile(LayerTileCacheKey key) => layerTiles.add(key);
}
