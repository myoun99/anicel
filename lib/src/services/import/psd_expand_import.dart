import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import '../../core/each_as_it_lands.dart';
import '../../core/on_a_worker.dart';
import '../../core/turns.dart';
import '../../core/worker_count.dart';
import '../../models/bitmap_surface.dart';
import '../../models/canvas_size.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/media_asset.dart' show MediaFitMode;
import '../persistence/brush_drawing_binary_codec.dart' show AnicelLaidCel;
import '../photoshop/psd_layer_picture.dart';
import '../photoshop/psd_reader.dart';
import 'media_import_planner.dart' show ImportIdMint;
import 'psd_layer_plan.dart';
import 'raster_cel_import.dart';
import 'tile_cutter.dart' show TileCutter, laidCelOf, tileCutOf;
import '../../models/import/import_warning.dart';

/// The pixel half of EXPAND: read the document, plan the stack, and turn
/// each layer's own pixels into a cel surface at the place the plan says.
///
/// Kept out of the session for the usual reason — the session is the file
/// every round in this repo touches, and this is a hundred lines that only
/// one verb needs.

/// One expanded layer's cel, ready to donate.
class PsdExpandedCel {
  const PsdExpandedCel({
    required this.layerId,
    required this.frameId,
    required this.surface,
  });

  final LayerId layerId;
  final FrameId frameId;
  final BitmapSurface surface;
}

class PsdExpansion {
  const PsdExpansion({
    required this.layers,
    required this.cels,
    required this.warnings,
    required this.canvas,
  });

  /// Bottom-first, folder rows above their members.
  final List<Layer> layers;
  final List<PsdExpandedCel> cels;
  final List<ImportWarning> warnings;

  /// The canvas the stack was laid out on — the document's own size when
  /// the stack makes a NEW cut ([readPsdExpansion]'s `newCut`).
  final CanvasSize canvas;
}

/// Expands [bytes] into layers and cel surfaces, or null when the document
/// has no layer stack to expand (a flattened PSD — which the MERGE reading
/// handles perfectly well).
///
/// [newCut]: the stack makes a cut of its own, and stands in it unwrapped
/// ([planPsdExpansion]). It is laid out on [canvas] — null, at the
/// document's own size.
///
/// The document is read here, which walks past its layers and unpacks none
/// ([PsdLayerPicture]); each is cut on a worker of its own, side by side,
/// sent its own bytes alone — and the engine lays only the tiles of one a
/// fit resamples ([layCut]). ↩️Till 2026-12-26 one worker read the document
/// and cut its layers one after another (card
/// a-raster-import-goes-gpu-cpu-gpu-cpu, 2026-11-14: before it each was cut
/// here — 10 layers of 2400×1600 held it 185 ms laid 1:1, 411 ms fitted,
/// Surface, test engine).
Future<PsdExpansion?> readPsdExpansion({
  required Uint8List bytes,
  required String displayName,
  required CutId cutId,
  required int duration,
  required CanvasSize? canvas,
  required MediaFitMode fit,
  required ImportIdMint mint,
  required bool newCut,
}) async {
  // The merged picture is MERGE's to lay: nothing of a stack reads it.
  final document = readPsdDocument(bytes, withComposite: false);
  if (document.layers.isEmpty) {
    return null;
  }
  // The document's own size is only known once the header has been read —
  // here.
  final laidOn =
      canvas ?? CanvasSize(width: document.width, height: document.height);
  final plan = planPsdExpansion(
    document: document,
    displayName: displayName,
    cutId: cutId,
    duration: duration,
    canvas: laidOn,
    fit: fit,
    mint: mint,
    newCut: newCut,
  );
  final surfaces = <PsdLayerPlacement, BitmapSurface>{};
  await Turns(
    workersFor(Platform.numberOfProcessors, ceiling: 8),
  ).eachAsItLands(
    [
      for (final placement in plan.placements)
        if (_layOf(placement, laidOn) case final lay?)
          (placement: placement, lay: lay),
    ],
    decoded: (item) => _cutOnWorker(
      document.layers[item.placement.sourceIndex].picture!.apart(),
      item.placement.crop,
      item.lay,
    ),
    landed: (item, cel) async {
      surfaces[item.placement] = await layCut(item.lay, cel);
      return false;
    },
  );
  return PsdExpansion(
    layers: plan.layers,
    cels: [
      for (final placement in plan.placements)
        PsdExpandedCel(
          layerId: placement.layerId,
          frameId: placement.frameId,
          surface: surfaces[placement] ?? nothingLaid(laidOn),
        ),
    ],
    warnings: plan.warnings,
    canvas: laidOn,
  );
}

/// How [placement]'s part of its layer is laid on [canvas], or null where
/// none of it lands.
CelLay? _layOf(PsdLayerPlacement placement, CanvasSize canvas) {
  final PsdLayerPlacement(:crop, :rect) = placement;
  return celLayOf(
    picture: CanvasSize(width: crop.width, height: crop.height),
    canvas: canvas,
    // The rect already carries the document's fit — fitting each layer on
    // its own would scatter a stack that lines up in Photoshop.
    placement: rectPlacement(rect, width: crop.width, height: crop.height),
  );
}

/// [picture]'s [crop] cut on a worker into the tiles [lay] lays it on, its
/// rows unpacked one at a time straight into them, as a PNG's go in as they
/// are inflated (`cutFileInWorker`).
/// ↩️Each layer was packed whole as the document was read and cropped to a
/// copy of its own till 2026-11-16 (card psd-planes-pack-on-the-engine) —
/// 6 % of the worker's pack and cut, measured (`PsdPlanes`).
///
/// ⛔ITS OWN FUNCTION, so the worker is sent its arguments and nothing else:
/// `Isolate.run` copies the closure's whole context chain (the .tvpp door's
/// measured lesson).
Future<AnicelLaidCel> _cutOnWorker(
  PsdLayerPicture picture,
  PsdBox crop,
  CelLay lay,
) {
  final layout = lay.cut.layout;
  final cut = tileCutOf(lay.cut);
  return onAWorker(
    () => laidCelOf(
      layout,
      TileCutter.cutting(
        cut,
        crop.width,
        (row) => picture.rows(crop, row: row),
      ),
    ),
  );
}
