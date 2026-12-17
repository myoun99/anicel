import '../../models/brush_frame_cache_invalidation.dart';
import '../../models/brush_frame_key.dart';
import '../../models/layer_tile_cache_key.dart';
import '../cache_invalidation_executor.dart';

/// The production [CacheInvalidationSink]: fans invalidation events out to
/// registered listeners (playback caches, prerender scheduler).
///
/// This is the first real consumer of the events the brush editing
/// coordinator has been emitting on commit/undo/redo. Listeners use them for
/// early eviction and prerender re-queuing; cache CORRECTNESS never depends
/// on them (a layer image validates itself by its cel's revision).
class EditorCacheInvalidationHub implements CacheInvalidationSink {
  /// [sharing] answers every key a changed cel is shown at — the key told
  /// first ([invalidateBrushFrame]); the key alone without it.
  EditorCacheInvalidationHub({
    List<BrushFrameKey> Function(BrushFrameKey key)? sharing,
  }) : _sharing = sharing ?? _alone;

  static List<BrushFrameKey> _alone(BrushFrameKey key) => [key];

  final List<BrushFrameKey> Function(BrushFrameKey key) _sharing;

  final List<void Function(BrushFrameCacheInvalidation)> _brushFrameListeners =
      [];

  void addBrushFrameListener(
    void Function(BrushFrameCacheInvalidation) listener,
  ) {
    _brushFrameListeners.add(listener);
  }

  void removeBrushFrameListener(
    void Function(BrushFrameCacheInvalidation) listener,
  ) {
    _brushFrameListeners.remove(listener);
  }

  /// 🗣️F-374-Q10 (유저 2026-10-17: 「같은 셀을 보는 쓰임을 전부 같이」): a
  /// change is told at every key its cel is shown at ([_sharing]) — a 겸용
  /// link group's cel is ONE, wherever it was changed. ↩️Told at the key it
  /// was changed at alone, the panel picture of every other cut that shows
  /// the cel kept the old one (card a-linked-cut-s-sibling-thumbnail-keeps-
  /// the-old-reference-picture, 2026-12-16): its store hears cuts by the
  /// key, and a stroke, a move, an undo or a swap in one cut named that cut.
  @override
  void invalidateBrushFrame(BrushFrameCacheInvalidation invalidation) {
    for (final key in _sharing(invalidation.frameKey)) {
      final told = key == invalidation.frameKey
          ? invalidation
          : BrushFrameCacheInvalidation(
              frameKey: key,
              dirtyTiles: invalidation.dirtyTiles,
              wholeFrame: invalidation.wholeFrame,
            );
      for (final listener in List.of(_brushFrameListeners)) {
        listener(told);
      }
    }
  }

  // A brush commit names its layer tiles, and no cache here is keyed by
  // tile: the layer images are invalidated by the brush frame above.
  @override
  void invalidateLayerTile(LayerTileCacheKey key) {}
}
