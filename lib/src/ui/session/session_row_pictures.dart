import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../models/cut.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../services/cut_frame_composite_plan.dart' show exposedCelIdAt;
import '../editor_session_manager.dart';
import '../storyboard_cut_thumbnail_store.dart';
import '../timeline/row_picture.dart';

/// The pictures [session]'s big rows show ([RowPictures]), held in
/// [store] beside the panels' ([StoryboardCutThumbnailStore.celPictureFor])
/// — one wiring for every rail that stands a row big: the timeline's, the
/// x-sheet's, the conte panel's heads and the folded rows.
///
/// A row shows the cel its layer shows at the frame it stands on
/// ([exposedCelIdAt] — what the canvas composites for that row): the
/// cut's own cursor where its cut is the one the session stands in, its
/// first frame where the row is a conte head speaking for another cut —
/// the frame a projection row's lane labels read there
/// (`_StoryboardRailRows._laneHandOf`). A cel with no pixels, or no cel
/// there, shows the checker alone (🗣️I-187-Q11 E1).
///
/// ⚠️Only a row whose cels hold artwork ([LayerKind.isDrawingCel] — the
/// drawing rows' own law) shows one: a camera, an SE, a transition, a
/// folder, an adjustment has no cel to show, and its room stays empty.
RowPictures sessionRowPictures(
  EditorSessionManager session,
  StoryboardCutThumbnailStore store,
) => (
  at: (layer, {required shownHeight}) {
    final cut = _cutHolding(session, layer);
    final row = cut?.layers.byId(layer);
    if (cut == null || row == null || !row.kind.isDrawingCel) {
      return null;
    }
    final canvas = ui.Size(
      cut.canvasSize.width.toDouble(),
      cut.canvasSize.height.toDouble(),
    );
    final frame = cut.id == session.activeCutId
        ? session.playheadCursors.cutFrame.value
        : 0;
    final celId = exposedCelIdAt(cut: cut, layerId: layer, frameIndex: frame);
    final cel = celId == null
        ? null
        : session.brushFrameKeyForCut(cut, layer, celId);
    if (cel == null ||
        !session.renderCaches.brushFrameStore.celHasRenderableContent(cel)) {
      return (canvas: canvas, image: null, drawn: false);
    }
    return (
      canvas: canvas,
      image: store.celPictureFor(cut, cel, frame, shownHeight: shownHeight),
      drawn: true,
    );
  },
  // The session tells an edit of the cut — another cel exposed there —
  // and a move to another cut; the cursor, a step within it.
  noticesFor: (layer) => Listenable.merge([
    session,
    session.playheadCursors.cutFrame,
    if (_cutHolding(session, layer) case final cut?)
      store.noticesFor([cut.id]),
  ]),
);

/// The cut [layer] is a row of — the one the session stands in first,
/// where a timeline's rows are.
Cut? _cutHolding(EditorSessionManager session, LayerId layer) {
  final project = session.repository.requireProject();
  final active = session.activeCutId;
  Cut? found;
  for (final track in project.tracks) {
    for (final cut in track.cuts) {
      if (cut.layers.byId(layer) == null) {
        continue;
      }
      if (cut.id == active) {
        return cut;
      }
      found ??= cut;
    }
  }
  return found;
}
