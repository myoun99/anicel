import '../models/brush_bitmap_materialization_history_entry.dart';
import '../models/brush_surface_edit.dart';
import '../models/frame_id.dart';
import '../models/layer_id.dart';

BrushBitmapMaterializationHistoryEntry?
brushBitmapMaterializationHistoryEntryFromBrushSurfaceEdit({
  required BrushSurfaceEdit edit,
  required LayerId layerId,
  required PictureId pictureId,
}) {
  if (edit.isNoOp) return null;

  return BrushBitmapMaterializationHistoryEntry(
    layerId: layerId,
    pictureId: pictureId,
    commitResult: edit.commitResult,
  );
}
