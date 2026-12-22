import 'dart:collection';

import '../editing/default_layer_helpers.dart'
    show defaultLayerIdForSequence;
import '../editing/run_id_mint.dart' show mintFrameId;
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/media_asset.dart';
import '../../models/media_reference.dart';
import '../../models/timeline_exposure.dart';
import 'media_identity_reader.dart' show readMediaModified;

export '../../models/import/import_destination.dart';

/// PURE construction of the models an import lands: the session mints ids
/// and does IO/decoding around it, the planner decides layer/cut/asset
/// SHAPE. Testable without a byte of pixel data.

/// Id minting seams (the session's counters, injected).
class ImportIdMint {
  const ImportIdMint({
    required this.nextLayerId,
    required this.nextFrameId,
    required this.nextCutId,
  });

  /// The ids of a project being MADE — before any session holds it, so
  /// there is nothing in it to step past: each id is the next of its kind,
  /// in the forms an import mints into a project that exists
  /// (`ImportLanding.idMint`). The drawings' come from the process's one
  /// mint ([mintFrameId]), which the session born for the project goes on
  /// counting from. A .tvpp and a .clip are both such projects.
  factory ImportIdMint.forANewProject() {
    var layers = 0;
    var cuts = 0;
    return ImportIdMint(
      nextLayerId: () => defaultLayerIdForSequence(layers += 1),
      nextFrameId: mintFrameId,
      nextCutId: () => CutId('import-cut-${cuts += 1}'),
    );
  }

  final LayerId Function() nextLayerId;
  final FrameId Function(LayerId layerId) nextFrameId;
  final CutId Function() nextCutId;
}

/// One cel whose PIXELS must be baked after the structural command runs:
/// decode [sourceFile], rasterize it on the cut's canvas, store under
/// (cutId, layerId, frameId).
///
/// ↩️It carried the FIT it stood at. Where a picture stands is one rule for
/// a whole placement — the fit of an import that bakes, or the pose of the
/// reference a row shows (I-68) — and the door that places it says which.
class PlannedCelBake {
  const PlannedCelBake({
    required this.cutId,
    required this.layerId,
    required this.frameId,
    required this.sourceFile,
    this.sourceFrameIndex = 0,
  });

  final CutId cutId;
  final LayerId layerId;
  final FrameId frameId;
  final String sourceFile;

  /// Which SOURCE frame of [sourceFile] this cel bakes (multi-frame
  /// sources): duplicate folding compresses the bake list, so the bake
  /// ordinal is NOT the source index — this field is.
  final int sourceFrameIndex;
}

/// A planned STILL-IMAGE layer (destination = layer or new cut).
class ImageLayerImportPlan {
  const ImageLayerImportPlan({
    required this.layer,
    required this.bakes,
    required this.assets,
  });

  final Layer layer;
  final List<PlannedCelBake> bakes;
  final List<MediaAsset> assets;
}

/// Whether a placement leaves its file in the media pool: NOT when it is
/// BAKED — the pixels are the layer's own then, and nothing draws from the
/// file — unless something placed beside the bake still reads it: a
/// movie's sound on the SE rows, which is no bake ([soundReadsIt]).
///
/// 🗣️F-282-Q6 (유저 2026-10-09, 가): 구우면 풀에 안 남긴다 — the file
/// column of a baked row says 「—」. ↩️「구워도 풀에 남음」 (09-11): baked or
/// not, the file registered, and a carried one's bytes went into the
/// project a second time beside the cels baked from them. That reversed
/// 「pixels absorbed = no entry」 (§3, 07-30), which this returns to.
///
/// ⚠️A reference rasterized LATER keeps its entry
/// (`RasterizeLayerReferenceCommand`): it was registered when it was
/// placed, and the pool is not the command's to empty.
bool placementRegisters({required bool baked, bool soundReadsIt = false}) =>
    !baked || soundReadsIt;

/// How long a still holds in [cut], the cut it joins: the cut's own length
/// — one frame in a cut that has none.
int stillHoldIn(Cut cut) => cut.duration < 1 ? 1 : cut.duration;

/// Whether a placement of [pictures] pictures lands as a STILL — one cel
/// held over the cut ([planStillImageLayer]) — rather than as cels
/// ([planSequenceLayer]): ONE picture, as a kind that holds one cel
/// ([LayerKind.holdsSingleCel]; a row's [LayerKind.bornOfOnePicture] until
/// someone picks another), placed as a layer — a row's frames take cels.
/// The kind decides the shape, whatever file the row came from (F-429).
bool placesAStill(
  int pictures,
  LayerKind kind, {
  required bool ontoFrames,
}) => pictures == 1 && kind.holdsSingleCel && !ontoFrames;

/// Builds one IMAGE layer for [sourceFile]: born covering [duration]
/// (the write normalization keeps it at the cut length afterwards).
/// With a [reference] the layer SHOWS the file — it is stamped as
/// [Layer.mediaReference] and the asset REGISTERS; without one the picture
/// is baked, and nothing is stamped or registered ([placementRegisters]).
ImageLayerImportPlan planStillImageLayer({
  required String sourceFile,
  required String displayName,
  required CutId cutId,
  required int duration,
  required MediaReference? reference,
  required ImportIdMint mint,
  String? sourcePath,
  MediaIdentity? identity,
  bool carried = false,
  MediaAssetKind assetKind = MediaAssetKind.image,
  int? pageCount,

  /// The cel's NAME, when the file names its picture (`pictureNamesOf`).
  String? frameName,

  /// Which picture of the file the still is — a PDF's page; what its cel
  /// records when the layer shows the file ([Frame.filePicture]).
  int picture = 0,
}) {
  final layerId = mint.nextLayerId();
  final frameId = mint.nextFrameId(layerId);
  final clampedDuration = duration < 1 ? 1 : duration;
  final layer = Layer(
    id: layerId,
    name: displayName,
    kind: LayerKind.image,
    frames: [
      Frame(
        id: frameId,
        duration: clampedDuration,
        name: frameName,
        filePicture: reference == null ? null : picture,
      ),
    ],
    timeline: {0: TimelineExposure.drawing(frameId, length: clampedDuration)},
    mediaReference: reference,
  );
  return ImageLayerImportPlan(
    layer: layer,
    bakes: [
      PlannedCelBake(
        cutId: cutId,
        layerId: layerId,
        frameId: frameId,
        sourceFile: sourceFile,
      ),
    ],
    assets: [
      if (placementRegisters(baked: reference == null))
        importedMediaAsset(
          path: sourceFile,
          kind: assetKind,
          sourcePath: sourcePath,
          identity: identity,
          carried: carried,
          pageCount: pageCount,
        ),
    ],
  );
}

/// The pool entry an import registers for [path].
///
/// ⛔ONE spelling of it. The still and the sequence planners each built this
/// record by hand, and the expanded PSD — which registered too until a
/// baked placement stopped registering (F-282-Q6) — would have been the
/// third.
///
/// A [carried] one is a NEW carry ([mintMediaCarry]): an import is the
/// moment a carry is made, even of a path the project carried before. Its
/// date is read here, as it is carried, off the file its bytes come from —
/// a piece's [sourcePath], the file the piece was cut from (🗣️F-589-Q1,
/// [MediaCarriedAs]): one place, so no door that imports forgets it.
///
/// ↩️It took the FIT the import placed its picture with and stamped it on
/// the entry, and the planners took one only to hand it here. Nothing read
/// it back (유저 2026-11-10, [MediaAsset]): where a picture stands is the
/// placement's — the reference's pose, or the bake's fit.
MediaAsset importedMediaAsset({
  required String path,
  required MediaAssetKind kind,
  String? sourcePath,
  MediaIdentity? identity,
  bool carried = false,
  double? sourceFps,
  int? frameCount,
  int? pageCount,
}) => MediaAsset(
  path: path,
  name: mediaAssetDefaultName(path),
  kind: kind,
  sourcePath: sourcePath,
  identity: identity,
  carriedAs: carried
      ? (
          token: mintMediaCarry(path),
          modified: readMediaModified(sourcePath ?? path),
        )
      : null,
  sourceFps: sourceFps,
  frameCount: frameCount,
  pageCount: pageCount,
);

/// A planned SEQUENCE layer: N source frames as cels + exposure, with
/// consecutive DUPLICATE frames folded into held exposure (굽기 노출
/// 기본값 = 중복 접기: a 24-file source drawn on twos becomes 12 cels ×
/// 2 commas — the sheet reads right and the project halves).
class SequenceLayerImportPlan {
  const SequenceLayerImportPlan({
    required this.layer,
    required this.bakes,
    required this.assets,
  });

  final Layer layer;
  final List<PlannedCelBake> bakes;
  final List<MediaAsset> assets;
}

SequenceLayerImportPlan planSequenceLayer({
  required List<String> sourceFiles,
  required List<Object?> frameFingerprints,
  required String displayName,
  required CutId cutId,
  required ImportIdMint mint,

  /// The file the layer SHOWS, when it shows one: stamped as
  /// [Layer.mediaReference], and its asset registers. Null bakes the
  /// pictures, and nothing is stamped or registered ([placementRegisters]).
  MediaReference? reference,
  String? sourcePath,
  MediaIdentity? identity,
  bool carried = false,
  double? sourceFps,

  /// The FILE's own count of frames, detected (§6-x) — a GIF's, whatever
  /// span of it this places: a span of it is what a preset places
  /// ([MediaPreset.spanOf]). ↩️It was the count of [sourceFiles], so a GIF
  /// first placed trimmed was registered as long as its trim. Null where the
  /// file counts in pages instead ([pageCount]).
  int? frameCount,
  MediaAssetKind assetKind = MediaAssetKind.image,
  int? pageCount,
  List<int>? sourceFrameIndices,

  /// Each position's cel NAME, when the source names its pictures — the
  /// numbers of a run's, or of a picture alone (`pictureNamesOf`). A folded
  /// run of duplicates takes its first position's name.
  List<String>? frameNames,

  /// The picture of the file the first position is — a span's IN — so the
  /// cels a layer that shows the file keeps each record which picture of
  /// the FILE they are ([Frame.filePicture]).
  int firstPicture = 0,
}) {
  assert(sourceFiles.length == frameFingerprints.length);
  assert(
    sourceFrameIndices == null ||
        sourceFrameIndices.length == sourceFiles.length,
  );
  assert(frameNames == null || frameNames.length == sourceFiles.length);
  final layerId = mint.nextLayerId();
  final frames = <Frame>[];
  final timeline = SplayTreeMap<int, TimelineExposure>();
  final bakes = <PlannedCelBake>[];
  var position = 0;
  FrameId? currentCel;
  Object? currentFingerprint;
  int? blockStart;
  var blockLength = 0;
  var celOrdinal = 0;

  void flush() {
    final cel = currentCel;
    final start = blockStart;
    if (cel == null || start == null) {
      return;
    }
    timeline[start] = TimelineExposure.drawing(cel, length: blockLength);
  }

  for (var i = 0; i < sourceFiles.length; i += 1) {
    final fingerprint = frameFingerprints[i];
    final duplicateOfCurrent =
        currentFingerprint != null && fingerprint == currentFingerprint;
    if (duplicateOfCurrent) {
      blockLength += 1;
      position += 1;
      continue;
    }
    flush();
    final frameId = mint.nextFrameId(layerId);
    celOrdinal += 1;
    final sourceIndex = sourceFrameIndices?[i] ?? i;
    frames.add(
      Frame(
        id: frameId,
        duration: 1,
        name: frameNames?[i],
        filePicture: reference == null ? null : firstPicture + sourceIndex,
      ),
    );
    bakes.add(
      PlannedCelBake(
        cutId: cutId,
        layerId: layerId,
        frameId: frameId,
        sourceFile: sourceFiles[i],
        // A movie shows its frames on the SOUND's clock, so position i is
        // not movie frame i (`MovieClock`); every other source counts one
        // for one.
        sourceFrameIndex: sourceIndex,
      ),
    );
    currentCel = frameId;
    currentFingerprint = fingerprint;
    blockStart = position;
    blockLength = 1;
    position += 1;
  }
  flush();
  assert(celOrdinal == frames.length);

  final layer = Layer(
    id: layerId,
    name: displayName,
    frames: frames,
    timeline: timeline,
    mediaReference: reference,
  );
  return SequenceLayerImportPlan(
    layer: layer,
    bakes: bakes,
    // A layer that draws from the file registers it; a baked one does not
    // ([placementRegisters]).
    assets: reference == null
        ? const []
        : [
            importedMediaAsset(
              path: reference.assetPath,
              kind: assetKind,
              sourcePath: sourcePath,
              identity: identity,
              carried: carried,
              sourceFps: sourceFps,
              frameCount: frameCount,
              pageCount: pageCount,
            ),
          ],
  );
}

/// A MOVIE kept as a reference (미디어 배치 라운드 6: 「배치 창의 굽기 열이
/// 끔이면 참조」): ONE cel exposed for [length] frames, pointing at the file
/// from the span's first frame — [reference]'s
/// [MediaReference.frameOffset].
///
/// ⚠️The cel has no pixels, and that is the design, not a gap: a movie is
/// decoded when it is shown (08-31 「굽지 않고 재생할 때 디코드」), so the
/// one block the timeline draws IS the model — moving it moves the
/// exposure, trimming its head moves [MediaReference.frameOffset] (the SE
/// block's sound shift, 「앞을 자르면 파일 안의 시작점이 움직인다」), and
/// timing a frame at a time waits for the rasterize that makes it cels.
/// The span counts PROJECT frames on the sound's clock, like a sound's.
Layer planMovieReferenceLayer({
  required MediaReference reference,
  required String displayName,
  required int length,
  required ImportIdMint mint,
}) {
  final layerId = mint.nextLayerId();
  final frameId = mint.nextFrameId(layerId);
  return Layer(
    id: layerId,
    name: displayName,
    frames: [Frame(id: frameId, duration: 1)],
    timeline: SplayTreeMap<int, TimelineExposure>()
      ..[0] = TimelineExposure.drawing(frameId, length: length),
    mediaReference: reference,
  );
}
