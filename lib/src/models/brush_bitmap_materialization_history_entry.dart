import 'brush_commit_result.dart';
import 'cache_invalidation_plan.dart';
import 'dirty_tile_set.dart';
import 'frame_id.dart';
import 'layer_id.dart';

/// Internal bitmap materialization snapshot entry.
///
/// This entry wraps a BrushCommitResult only for temporary/session-local
/// BitmapSurface materialization and cache invalidation. It must not be
/// used as user-facing undo payload; production undo is the app
/// HistoryManager's surface-snapshot commands (R19 P3b-2).
class BrushBitmapMaterializationHistoryEntry {
  BrushBitmapMaterializationHistoryEntry({
    required this.layerId,
    required this.pictureId,
    required this.commitResult,
  }) {
    if (commitResult.isNoOp) {
      throw ArgumentError(
        'BrushBitmapMaterializationHistoryEntry requires a changed commitResult.',
      );
    }
  }

  final LayerId layerId;
  final PictureId pictureId;
  final BrushCommitResult commitResult;

  CacheInvalidationPlan get cacheInvalidationPlan =>
      commitResult.cacheInvalidationPlan;

  DirtyTileSet get dirtyTiles => commitResult.dirtyTiles;

  int get changedTileCount => commitResult.changedTileCount;

  BrushBitmapMaterializationHistoryEntry copyWith({
    LayerId? layerId,
    PictureId? pictureId,
    BrushCommitResult? commitResult,
  }) {
    return BrushBitmapMaterializationHistoryEntry(
      layerId: layerId ?? this.layerId,
      pictureId: pictureId ?? this.pictureId,
      commitResult: commitResult ?? this.commitResult,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BrushBitmapMaterializationHistoryEntry &&
          other.layerId == layerId &&
          other.pictureId == pictureId &&
          other.commitResult == commitResult;

  @override
  int get hashCode => Object.hash(layerId, pictureId, commitResult);

  @override
  String toString() =>
      'BrushBitmapMaterializationHistoryEntry(layerId: $layerId, '
      'pictureId: $pictureId, commitResult: $commitResult)';
}
