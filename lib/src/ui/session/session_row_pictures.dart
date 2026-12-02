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
/// x-sheet's, the conte panel's heads and the folded rows — and for the
/// frame blocks of a big drawing row (I-187 걸음 3).
///
/// A row shows, at a frame, the cel its layer shows there ([exposedCelIdAt]
/// — what the canvas composites for that row): its rail at the frame it
/// stands on — the cut's own cursor where its cut is the one the session
/// stands in, its first frame where the row is a conte head speaking for
/// another cut, the frame a projection row's lane labels read there
/// (`_StoryboardRailRows._laneHandOf`) — and a frame block at the frame it
/// starts on. A cel with no pixels, or no cel there, shows the checker
/// alone (🗣️I-187-Q11 E1).
///
/// ⚠️Only a row whose cels hold artwork ([LayerKind.isDrawingCel] — the
/// drawing rows' own law) shows one: a camera, an SE, a transition, a
/// folder, an adjustment has no cel to show, and its room stays empty.
RowPictures sessionRowPictures(
  EditorSessionManager session,
  StoryboardCutThumbnailStore store,
) => (
  standsAt: (layer) => _cutHolding(session, layer)?.id == session.activeCutId
      ? session.playheadCursors.cutFrame.value
      : 0,
  at: (layer, frame, {required shownHeight}) {
    final cut = _cutHolding(session, layer);
    final row = cut?.layers.byId(layer);
    if (cut == null || row == null || !row.kind.isDrawingCel) {
      return null;
    }
    final canvas = ui.Size(
      cut.canvasSize.width.toDouble(),
      cut.canvasSize.height.toDouble(),
    );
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
  // and a move to another cut.
  noticesFor: (layer) => Listenable.merge([
    session,
    if (_cutHolding(session, layer) case final cut?)
      store.noticesFor([cut.id]),
  ]),
  // A step of the cursor within its cut.
  cursor: session.playheadCursors.cutFrame,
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
