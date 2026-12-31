import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../models/cut.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../services/cut_frame_composite_plan.dart' show exposedCelIdAt;
import '../../services/project_lookup.dart' show rowInHandIn;
import '../editor_session_manager.dart';
import '../storyboard_cut_thumbnail_store.dart';
import '../timeline/row_picture.dart';
import 'session_roles.dart' show CelPictureKeys;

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
/// Of the layer numbered [inner] inside each cel instead, as drawn — its eye
/// and what it is laid with are its row's in the layer panel to say.
///
/// ⚠️Only a row whose cels hold artwork ([LayerKind.isDrawingCel] — the
/// drawing rows' own law) shows one: a camera, an SE, a transition, a
/// folder, an adjustment has no cel to show, and its room stays empty.
RowPictures sessionRowPictures(
  EditorSessionManager session,
  StoryboardCutThumbnailStore store, {
  int? inner,
}) => (
  standsAt: (layer) =>
      _inHand(session, layer)?.cut.id == session.activeCutId
      ? session.playheadCursors.cutFrame.value
      : 0,
  at: (layer, frame, {required shownHeight}) {
    final inHand = _inHand(session, layer);
    if (inHand == null || !inHand.row.kind.isDrawingCel) {
      return null;
    }
    final cut = inHand.cut;
    final canvas = ui.Size(
      cut.canvasSize.width.toDouble(),
      cut.canvasSize.height.toDouble(),
    );
    final celId = exposedCelIdAt(cut: cut, layerId: layer, frameIndex: frame);
    final key = celId == null
        ? null
        : session.brushFrameKeyForCut(
            cut,
            layer,
            inner == null
                ? PictureId.first(celId)
                : PictureId.at(celId, inner),
          );
    final pictures = session.renderCaches.brushFrameStore;
    if (key == null ||
        !(inner == null ? session.keysOfCel(cut, layer, celId!) : [key]).any(
          pictures.celHasRenderableContent,
        )) {
      return (canvas: canvas, image: null, drawn: false);
    }
    return (
      canvas: canvas,
      image: (inner == null ? store.celPictureFor : store.layerPictureFor)(
        cut,
        key,
        frame,
        shownHeight: shownHeight,
      ),
      drawn: true,
    );
  },
  // The session tells an edit of the cut — another cel exposed there —
  // and a move to another cut.
  noticesFor: (rows) => Listenable.merge([
    session,
    store.noticesFor([
      for (final row in rows)
        if (_inHand(session, row) case (:final cut, row: _)) cut.id,
    ]),
  ]),
  // A step of the cursor within its cut.
  cursor: session.playheadCursors.cutFrame,
);

/// The cut [layer] is a row of, with the row — the one the session stands
/// in first, where a timeline's rows are ([rowInHandIn]).
({Cut cut, Layer row})? _inHand(EditorSessionManager session, LayerId layer) =>
    rowInHandIn(
      session.repository.requireProject(),
      layer,
      standingIn: session.activeCutId,
    );
