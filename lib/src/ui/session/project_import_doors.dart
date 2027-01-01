// The doors a MEDIA FILE comes in through: one still or animated image, a
// Photoshop stack expanded into rows, a PDF's pages as cels — and the file a
// reference row is swapped to (I-47).
//
// Their own object since round 8 (G1, 2026-09-06). All three do the same
// four things in the same order — pass the destination gate, plan the
// layer, land it, then bake its pixels — and the first of those is now
// [ImportLanding] rather than a copy each.

import 'dart:collection';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/each_as_it_lands.dart';
import '../../core/turns.dart';
import '../../core/worker_count.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_pictures.dart';
import '../../models/guide_transform.dart';
import '../../models/kept_span.dart';
import '../../models/canvas_size.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../../models/media_asset.dart';
import '../../models/media_reference.dart';
import '../../models/movie_cel.dart';
import '../../models/movie_clock.dart';
import '../../models/project_frame_rate.dart';
import '../../models/reference_swap.dart';
import '../../models/revise_letters.dart';
import '../../models/timeline_coverage.dart';
import '../../models/track_transitions.dart' show cutDrawnFrameCount;
import '../../models/transform_pose.dart';
import '../../native/qa_video_decoder.dart' show QaVideoInfo;
import '../../services/brush_frame_editing_coordinator.dart';
import '../../services/brush_frame_store.dart' show CelRead;
import '../../services/cels_ahead.dart' show CelsReadFirst;
import '../../services/commands/cel_picture_replace_command.dart';
import '../../services/commands/link_mirror.dart' show linkMirrorRows;
import '../../services/commands/rasterize_layer_reference_command.dart';
import '../../services/commands/swap_layer_reference_command.dart';
import '../../services/cut_frame_composite_plan.dart'
    show referenceMoveAt, rowAsItWearsItsFile;
import '../../services/layer_pose_matrix.dart'
    show LayerPlacement, picturePlacement;
import '../../services/commands/update_layer_timeline_command.dart';
import '../../services/editing/layer_merge_plan.dart'
    show kindShowingCelsAt, tailedName;
import '../../services/editing/timeline_showing.dart';
import '../../services/import/blank_cels.dart' show celsDrawnBy;
import '../../services/import/import_layer_spot.dart';
import '../../services/import/cel_picture.dart';
import '../../services/import/media_identity_reader.dart';
import '../../services/import/media_import_planner.dart';
import '../../services/import/picture_print.dart';
import '../../services/import/placed_names.dart';
import '../../services/import/psd_expand_import.dart';
import '../../services/import/image_frames.dart';
import '../../services/import/raster_cel_import.dart';
import '../../services/reference_move_carried.dart'
    show ReferenceMoveCarried, ReferenceUse, ReferenceUseLetGo;
import '../../services/media/media_asset_uses.dart' show RowMediaUse;
import '../../services/project_lookup.dart'
    show cutPositionOf, layerAnywhereOrNull;
import '../../services/media/held_viewer_document.dart';
import '../../services/media/media_byte_source.dart';
import '../../services/media/viewer_document.dart'
    show ViewerDocument, pagePixelSize, pagePixels;
import '../../services/media/movie_bytes.dart';
import '../../services/media/video_decode_worker.dart';
import '../../services/pdf/pdf_render_service.dart';
import '../../services/persistence/asked_of_the_disk.dart' show filesThere;
import '../../services/persistence/media_staging_store.dart';
import '../audio/audio_conform_store.dart';
import '../import/import_file_settings.dart';
import 'import_landing.dart';
import 'independent_clip_mint.dart' show givePanelsTheirPictures;
import 'media_fingerprint_ledger.dart';
import 'media_pool.dart';
import 'render_caches.dart';
import 'session_roles.dart';
import '../../models/import/import_warning.dart';

/// WHAT LANDS when a movie is placed, before any of it has landed: where it
/// arrives, the span it covers on the sound's clock, and the row itself.
///
/// One value because three steps read it — the plan makes it, the landing
/// puts it in the project, the bake fills its pixels — and a step deriving
/// its own copy of 「where does this go, how long is it」 is how the bake
/// lands on different frames than the reference showed.
typedef _MoviePlacement = ({
  ImportArrival arrival,
  KeptSpan kept,
  Layer layer,
  List<PlannedCelBake> bakes,
});

/// One picture a bake lays: its pixels, whether the bake lets go of them,
/// and the size the picture IS — what a pose stands on (I-68). A PDF page
/// is rendered at the size it will stand at, so its pixels are not its
/// size.
typedef _BakePicture = ({CelPicture picture, bool owned, CanvasSize size});

/// Pictures read once ([ProjectImportDoors._readEach]): what the fold reads
/// of each, and the cels made of them, by their places.
typedef _EachRead = ({List<Object?> prints, Map<int, BitmapSurface> cels});

/// Where pictures read once are laid ([ProjectImportDoors._readEach]): the
/// canvas of the cut they arrive in, and where a picture of a size stands
/// there.
typedef _LaidOn = ({
  CanvasSize canvas,
  TransformPose Function(CanvasSize picture) standing,
});

/// Why a bake's picture was not made — said where it lands
/// ([ProjectImportDoors._celOf]).
final class _Unmade {
  const _Unmade(this.error, this.stack);

  final Object error;
  final StackTrace stack;
}

/// What making a reference row's pictures from its file again came to
/// ([ProjectImportDoors]): the pictures, or why there are none.
sealed class _Remade {
  const _Remade();
}

/// A reference row's pictures made from its file again, by cel, and the
/// reference that says the size of what it shows.
final class _Drawn extends _Remade {
  const _Drawn(this.pictures, this.reference);

  final Map<FrameId, BitmapSurface> pictures;
  final MediaReference reference;
}

/// No pictures, and [why]: the file did not read, or lacks one a cel shows.
final class _NotDrawn extends _Remade {
  const _NotDrawn(this.why);

  final ReferenceRedraw why;
}

/// A reference row of [cut] and its pictures made again — or why not —
/// for the doors to land with the rest of a press
/// ([ProjectImportDoors._landAll]).
typedef _Redraw = ({Cut cut, Layer layer, _Remade remade});

/// A file's pictures, open: how many it holds, each made from its place in
/// the file, and the letting go of what was opened for them.
typedef _OpenPictures = ({
  int count,
  Future<_BakePicture> Function(int index) at,
  Future<void> Function() close,
});

/// The pictures of a file a row asked for, by their place in the file, laid
/// and measured.
typedef _MadePictures = ({
  Map<int, BitmapSurface> surfaces,
  Map<int, CanvasSize> sizes,
});

/// [picture] as the picture it is: its size is its own.
_BakePicture _pictureOf(CelPicture picture, {required bool owned}) =>
    (picture: picture, owned: owned, size: picture.size);

/// Where a placement stands each of its pictures — one rule for the whole
/// placement, given the bake, the picture's own size and the canvas it
/// lands on. A reference rasterized as it is shown stands each picture
/// where its reference fx stood it there
/// ([ProjectImportDoors.rasterizeReferenceFrames]).
typedef _Standing =
    TransformPose Function(
      PlannedCelBake bake,
      CanvasSize picture,
      CanvasSize canvas,
    );

/// Each picture at its own [fit] — a placement that bakes.
_Standing _atTheFit(MediaFitMode fit) => _standingFor(null, fit);

/// Every picture of a placement where [_standsAt] stands it, whichever cel
/// it is.
_Standing _standingFor(MediaReference? reference, MediaFitMode fit) =>
    (_, picture, canvas) => _standsAt(reference, fit, picture, canvas);

/// Where a [picture]-sized picture stands on [canvas]: where [reference]
/// lays its file ([MediaReference.laid]) when the row SHOWS a file (I-68),
/// over each picture's own pixels; at its own [fit] when it bakes.
TransformPose _standsAt(
  MediaReference? reference,
  MediaFitMode fit,
  CanvasSize picture,
  CanvasSize canvas,
) =>
    reference?.laid ?? fitPose(picture: picture, canvas: canvas, fit: fit);

/// The [canvas] pictures of one placement are laid on, each where
/// [_standsAt] stands it.
_LaidOn _laidOn(
  CanvasSize canvas,
  MediaReference? reference,
  MediaFitMode fit,
) => (
  canvas: canvas,
  standing: (picture) => _standsAt(reference, fit, picture, canvas),
);

/// The cels every use of a reference is rasterized into a position apiece
/// ([ProjectImportDoors.rasterizeReferenceFrames]): the bank the uses
/// share, the bakes that fill it, where each cel's picture stands, and the
/// cel each use shows at each frame, in the uses' order.
typedef _FramedCels = ({
  List<Frame> frames,
  List<PlannedCelBake> bakes,
  Map<FrameId, TransformPose> standing,
  List<Map<int, FrameId>> celAt,
});

/// What one block of a reference's use shows at each position, and the
/// cels that makes ([ProjectImportDoors._plannedBlock]).
typedef _PlannedBlock = ({
  List<_ShownPicture> shown,
  SequenceLayerImportPlan plan,
});

/// What a reference shows at one position: its file, the picture of the
/// file there — the movie frame the sound's clock reads, the picture a
/// still's cel is ([Frame.filePicture]) — and where that picture stands.
typedef _ShownPicture = ({String file, int picture, TransformPose pose});

/// A file a reference shows, open for its rasterize: a movie's reading
/// ([QaVideoInfo] — none for a still's), each picture a bake asks of it,
/// and the letting go of what was opened.
typedef _OpenFile = ({
  QaVideoInfo? info,
  Future<_BakePicture> Function(PlannedCelBake bake) pictureOf,
  Future<void> Function() close,
});

/// The image / PSD / PDF / sound import doors.
class ProjectImportDoors {
  ProjectImportDoors({
    required ProjectAccess project,
    required ChangeSink changes,
    required RenderCaches renderCaches,
    required ImportLanding landing,
    required MediaFingerprintLedger fingerprints,
    required MediaPool pool,
    required AudioConformStore conforms,
    required ProjectFrameRate Function() frameRate,
    required HoldMediaBytes holdBytes,
    required BrushFrameEditingCoordinator? Function() editing,
    MediaPool? keptIn,
  }) : _project = project,
       _changes = changes,
       _renderCaches = renderCaches,
       _landing = landing,
       _fingerprints = fingerprints,
       _pool = pool,
       _conforms = conforms,
       _frameRate = frameRate,
       _holdBytes = keptIn?.holdBytes ?? holdBytes,
       _keptIn = keptIn,
       _editing = editing;

  /// These doors bringing into their project what [pool], another open
  /// project's, keeps — read where it keeps it, and called what it is
  /// called there: a file of its pool brought in as a new project (🗣️
  /// I-156-Q5, 유저 2026-11-04: 「품은거는 항상 뭘하든 품은 데이터를
  /// 읽는것임」).
  ///
  /// ⚠️They put nothing of [pool]'s in this project's own: a placement that
  /// leaves its file there has it brought first ([MediaPool.takeFrom]).
  ProjectImportDoors readingFrom(MediaPool pool) => ProjectImportDoors(
    project: _project,
    changes: _changes,
    renderCaches: _renderCaches,
    landing: _landing,
    fingerprints: _fingerprints,
    pool: _pool,
    conforms: _conforms,
    frameRate: _frameRate,
    holdBytes: _holdBytes,
    editing: _editing,
    keptIn: pool,
  );

  final ProjectAccess _project;
  final ChangeSink _changes;
  final RenderCaches _renderCaches;
  final ImportLanding _landing;
  final MediaFingerprintLedger _fingerprints;

  /// 🚨★★★**A PLACEMENT THAT CARRIES HOLDS THE BYTES FIRST.** Every door
  /// here decides an asset carried from the window's Keep, and the landing
  /// is what records it in the pool — so each door asks the pool's one
  /// question for it ([MediaPool.holdCarriedBytes]) BEFORE the landing (유저
  /// 2026-08-30: 「품은 순간 데이터를 가지고있고 불변이었으면좋겠어서」; the
  /// order is [MediaStagingStore.stageCarriedBytes]'s law). 🪦None of the
  /// five doors did from the day staging landed until 2026-09-23: they
  /// decide carrying from a VARIABLE (`carried: copyIntoProject`), and the
  /// scan that keeps the law looked for the literal `carried: true`.
  /// 🪦A one-line forwarder, `_holdCarried`, stood between them and the pool
  /// with this paragraph on it (audit 09-25).
  final MediaPool _pool;
  final AudioConformStore _conforms;
  final ProjectFrameRate Function() _frameRate;

  /// The canvas's editing of cels, which an undo of a picture goes through
  /// (`PixelEditing.coordinator`).
  final BrushFrameEditingCoordinator? Function() _editing;

  /// Where a medium's bytes are — the project's own copy first
  /// (`ProjectFile.holdMediaBytes`). 🪦Every door here read the file at the
  /// path it was handed, so placing a carried medium from the pool read its
  /// ORIGINAL: gone, the placement failed; edited, the edit landed (card
  /// `carried-bytes-every-reader`).
  final HoldMediaBytes _holdBytes;

  /// The pool of the project the files are kept in, where it is not this
  /// one's ([readingFrom]).
  final MediaPool? _keptIn;

  /// The file at [path], called what the pool it is kept in calls it — a
  /// piece cut from [sourcePath], what it calls the whole.
  FileToLand _toLand(String path, [String? sourcePath]) => (
    path: path,
    named: _keptIn?.mediaAssets
        .where((asset) => asset.path == normalizedMediaPath(sourcePath ?? path))
        .firstOrNull
        ?.name,
  );

  /// Imports one still or animated image file (PNG/JPEG/GIF…) — the
  /// import window's core verb. Reference mode (default) stamps
  /// [Layer.mediaReference] and REGISTERS the asset; rasterize bakes,
  /// stamps nothing and registers nothing ([placementRegisters]). A NEW cut is
  /// made at the file's own size. One undo step; the baked cels display
  /// through the ordinary store paths. Returns false when nothing imported
  /// — including when the row a drop aimed at ([spot]) takes no frames. A
  /// file that could not be READ throws what kept it, as the PSD expand
  /// does ([importPsdExpanded]): ↩️it answered false too, and the window
  /// said only that it could not import it (H72-R3, 2026-11-25).
  Future<bool> importImageFile({
    required String path,
    required ImportDestination destination,
    required bool copyIntoProject,
    bool rasterize = false,
    MediaFitMode fit = MediaFitMode.born,

    /// What ONE picture comes in as — an image layer holding over the cut,
    /// or an animation layer's one cel ([placesAStill]).
    LayerKind pictureKind = LayerKind.bornOfOnePicture,

    /// The colour label the row comes in wearing ([ImportArrival.mark]).
    LayerMark mark = LayerMark.none,

    /// The letters its name is read by, where what is beside the file says
    /// more of them than the work does (`lettersAmong`).
    ReviseLetters? letters,
    int? lengthFrames,
    int inFrame = 0,
    int? outFrame,
    ImportLayerSpot? spot,

    /// Where [path] was cut from — a trimmed file's piece carries its
    /// original here, as provenance only ([TrimmedPieces]).
    String? sourcePath,

    /// Hears the carried bytes held, as 0–1 ([MediaPool.holdCarriedBytes])
    /// — a big file's copy is the long wait of a carried placement
    /// (F-494).
    void Function(double fraction)? onCarrying,

    /// Hears the file read in, as 0–1 ([readHeldMediaBytes]) — a picture
    /// from the cloud comes down inside this read (F-608-Q2).
    void Function(double fraction)? onReading,
  }) async {
    // The destination gate runs BEFORE any decode: a refused import must
    // not have images to leak.
    final gate = _landing.arriveAt(
      destination,
      file: _toLand(path, sourcePath),
      spot: spot,
      mark: mark,
    );
    if (gate == null) {
      return false;
    }
    final bytes = await readHeldMediaBytes(
      _holdBytes,
      path,
      onRead: onReading,
    );
    final frames = await openImageFrames(bytes);
    // The first kept picture, read for its size, till it is asked for.
    CelPicture? first;
    try {
      if (frames.count == 0) {
        return false;
      }
      // IN/OUT on a multi-frame source: only the chosen span becomes cels.
      final kept = KeptSpan(
        length: frames.count,
        inFrame: inFrame,
        outFrame: outFrame,
      );
      final size = (first = (await frames.at(kept.first)).picture).size;
      Future<CelPicture> pictureAt(int index) async {
        if (first case final picture? when index == 0) {
          first = null;
          return picture;
        }
        return (await frames.at(kept.first + index)).picture;
      }

      final arrival = gate.withAFileOf(size);
      final source = arrival.source;
      // The file where the user keeps it — what the pool points at, kept
      // inside or not. A carried one's bytes are held as well, before it
      // lands ([MediaPool.holdCarriedBytes]); carrying stopped being the
      // save's business on 2026-08-30.
      final identity = readMediaIdentity(source);

      final cutId = arrival.cutId;
      final stillDuration = arrival.stillDuration(lengthFrames: lengthFrames);
      // Frames on a row are that row's own pixels (「셀에 떨어뜨리면 항상
      // 굽기」) — baked, whatever was asked.
      final reference = rasterize || spot is RowFramesSpot
          ? null
          : placedReference(source, size, arrival.canvasSize, fit);

      final names = placedNamesOf(
        source,
        name: arrival.displayName,
        pictures: frames.count,
        mark: mark,
        letters:
            letters ?? _project.repository.requireProject().labelWords.letters,
      );
      final Layer layer;
      final List<PlannedCelBake> bakes;
      final List<MediaAsset> assets;
      _EachRead? read;
      // A drop on a row's frames takes every picture as frames: a still is
      // ONE cell there (「한 장이면 한 칸」), not a hold over the cut.
      if (placesAStill(
        kept.count,
        pictureKind,
        ontoFrames: spot is RowFramesSpot,
      )) {
        final plan = planStillImageLayer(
          sourceFile: source,
          displayName: names.row,
          frameName: names.frame,
          cutId: cutId,
          duration: stillDuration,
          reference: reference,
          mint: arrival.mint,
          identity: identity,
          carried: copyIntoProject,
          sourcePath: sourcePath,
          picture: kept.first,
        );
        layer = plan.layer;
        bakes = plan.bakes;
        assets = plan.assets;
      } else {
        // Animated (GIF): frames become cels with duplicate folding; the
        // fingerprint is each frame's print.
        read = await _readEach(
          kept.count,
          pictureAt,
          laidOn: _laidOn(arrival.canvasSize, reference, fit),
        );
        final plan = planSequenceLayer(
          sourceFiles: List<String>.filled(kept.count, source),
          frameFingerprints: read.prints,
          displayName: names.row,
          frameNames: switch (names.frame) {
            final frame? => [frame],
            null => null,
          },
          cutId: cutId,
          mint: arrival.mint,
          reference: reference,
          identity: identity,
          carried: copyIntoProject,
          sourcePath: sourcePath,
          firstPicture: kept.first,
          frameCount: frames.count,
        );
        layer = plan.layer;
        bakes = plan.bakes;
        assets = plan.assets;
      }

      await _pool.holdCarriedBytes(assets, onProgress: onCarrying);
      final landed = _landing.land(
        [layer],
        arrival: arrival,
        duration: kept.count > 1 ? _sequenceLength(layer) : stillDuration,
        assets: assets,
      );
      if (landed == null) {
        return false;
      }
      // 🔑 AFTER the registration. The bytes were read to decode them, so
      // the hash costs no I/O. A registered file is one that can go missing
      // and have to be found again — `A1.png` repeats in every cut folder on
      // a real drive — and a baked one is not registered (F-282-Q6).
      if (assets.isNotEmpty) {
        _fingerprints.rememberMediaFingerprint(source, bytes);
      }

      // Bake pixels AFTER the structure exists (keys resolve the owner
      // track through the inserted cut). Duplicate folding compresses the
      // bake list, so every bake names its SOURCE frame index.
      await _bakeLandedCels(
        cutId,
        layer,
        bakes,
        rowId: _rowOf(spot),
        picturedPanels: landed.picturedPanels,
        standing: _standingFor(reference, fit),
        made: (bake) => read?.cels.remove(bake.sourceFrameIndex),
        pictureOf: (bake, _) async =>
            _pictureOf(await pictureAt(bake.sourceFrameIndex), owned: true),
      );
      return true;
    } finally {
      first?.dispose();
      frames.dispose();
    }
  }

  /// A NUMBERED RUN of pictures — `1` · `2` · `3`, `A1` · `A2` … of one
  /// folder (`PictureRunsAmong`) — as ONE layer's frames, the way an animated
  /// picture comes in ([planSequenceLayer]): a picture the one before it
  /// already showed folds into that one's exposure. [files] are in the
  /// run's order, each with its number, which names its frame; the layer is
  /// [name] — both as a picture alone is named (`pictureNamesOf`).
  ///
  /// 🗣️I-76 (유저 2026-10-06 · I-76-Q1 10-08): 「A1-A3 이렇게 한 레이어의 세
  /// 프레임으로 인식하는 느낌」.
  ///
  /// Always baked: a layer's reference names ONE file, and these are many
  /// — the cut folder's law, which always bakes. So nothing registers
  /// ([placementRegisters], F-282-Q6). ↩️Each file registered on its own
  /// (유저 2026-09-11: 「구워도 풀에 남음」). And the row shows no file, so
  /// no 겸용 copy of it is born showing one: nothing is left to give a panel
  /// ([ImportLanded]).
  ///
  /// Its files are read [picturesAtOnce] at a time, told to [onReadProgress]
  /// — each once, for the fold and for the cel it becomes ([_readEach]) — and
  /// the cels laid once the row has landed, told to [onRenderProgress]. What
  /// a run of full-page scans has made waits in memory only as far as the
  /// drawings have room; a picture past it is read again as it is laid.
  /// ↩️One file at a time (F-679); then every one read twice, to fold and to
  /// bake (2026-12-23).
  ///
  /// A picture the one before it shows too is held on, not a cel of its own —
  /// unless [eachItsOwn], for a run whose numbers a timesheet names: folded,
  /// the second of two alike is a cel the sheet finds none of.
  Future<bool> importPictureRun({
    required List<({String path, String label})> files,
    required String name,
    required ImportFileSettings settings,
    bool eachItsOwn = false,
    ImportLayerSpot? spot,
    void Function(int done, int total)? onReadProgress,
    void Function(int done, int total)? onRenderProgress,
    void Function(int position)? onCelFailed,
  }) async {
    if (files.isEmpty) {
      return false;
    }
    final gate = _landing.arriveAt(
      settings.into,
      file: _toLand(files.first.path),
      spot: spot,
      mark: settings.mark,
    );
    if (gate == null) {
      return false;
    }
    final sources = [for (final file in files) normalizedMediaPath(file.path)];
    final read = await _readRun(
      sources,
      gate: gate,
      fit: settings.fit,
      onRead: onReadProgress,
    );
    if (read == null) {
      return false;
    }
    final (:arrival, :each) = read;
    final plan = planSequenceLayer(
      sourceFiles: sources,
      frameFingerprints: eachItsOwn
          ? List.filled(files.length, null)
          : each.prints,
      displayName: name,
      cutId: arrival.cutId,
      mint: arrival.mint,
      frameNames: [for (final file in files) file.label],
    );
    final landed = _landing.land(
      [plan.layer],
      arrival: arrival,
      duration: _sequenceLength(plan.layer),
      assets: const [],
    );
    if (landed == null) {
      return false;
    }
    await _bakeLandedCels(
      arrival.cutId,
      plan.layer,
      plan.bakes,
      rowId: _rowOf(spot),
      standing: _atTheFit(settings.fit),
      made: (bake) => each.cels.remove(bake.sourceFrameIndex),
      pictureOf: (bake, _) => _ownedStillOf(bake.sourceFile),
      atOnce: picturesAtOnce,
      onProgress: onRenderProgress,
      onFailed: onCelFailed == null
          ? null
          : (bake) => onCelFailed(bake.sourceFrameIndex),
    );
    return true;
  }

  /// [files]' pictures drawn on the blank cels of [spot]'s row, each on the
  /// one it is called as ([celsDrawnBy]) — the cel's name and its blocks as
  /// they are, and its picture an undo step's, unlike one a new row is born
  /// with. One the row has no cel for is a cel of its own, on no frame.
  ///
  /// Answers the numbers of those, and which of [files] did not bake, by
  /// their places — or null where the row takes none of the pictures.
  Future<({List<String> onNoFrame, List<int> failed})?> fillBlankCels({
    required List<({String path, String label})> files,
    required BlankCelsSpot spot,
    required MediaFitMode fit,
    void Function(int done, int total)? onRenderProgress,
  }) async {
    final coordinator = _editing();
    final cut = files.isEmpty
        ? null
        : _landing.arriveAt(
            ImportDestination.activeCutLayer,
            file: _toLand(files.first.path),
            spot: spot,
          )?.targetCut;
    if (coordinator == null || cut == null) {
      return null;
    }
    final layer = _rowWearing(spot.said, spot.layerId, of: cut.id);
    final labels = [for (final file in files) file.label];
    final cels = _celsOfTheRowFor(labels, layer);
    final failed = <int>[];
    await _bakeLandedCels(
      cut.id,
      layer,
      [
        for (final (at, file) in files.indexed)
          PlannedCelBake(
            cutId: cut.id,
            layerId: layer.id,
            frameId: cels[at].id,
            sourceFile: normalizedMediaPath(file.path),
            sourceFrameIndex: at,
          ),
      ],
      rowId: layer.id,
      standing: _atTheFit(fit),
      pictureOf: (bake, _) => _ownedStillOf(bake.sourceFile),
      atOnce: picturesAtOnce,
      onProgress: onRenderProgress,
      onFailed: (bake) => failed.add(bake.sourceFrameIndex),
      lay: (cel, picture) => _project.historyManager.execute(
        CelPictureReplaceCommand(
          coordinator: coordinator,
          frameKey: cel,
          picture: (surface: picture, notAsSaved: false),
          cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
          description: 'Import',
        ),
      ),
    );
    return (
      onNoFrame: [
        for (final (at, cel) in cels.indexed)
          if (cel.made) labels[at],
      ],
      failed: failed,
    );
  }

  /// The [row] of the cut [of], wearing what the names of its pictures [said]
  /// — its own label where they say none.
  Layer _rowWearing(LayerMark said, LayerId row, {required CutId of}) {
    if (said != LayerMark.none) {
      _project.cutCommandCoordinator.setLayerMark(
        cutId: of,
        layerId: row,
        mark: said,
      );
    }
    return _project.cutById(of)!.layers.byId(row)!;
  }

  /// The cel of [row] each picture of [labels] is the drawing of — the ones it
  /// has none for made, in its bank.
  List<({FrameId id, bool made})> _celsOfTheRowFor(
    List<String> labels,
    Layer row,
  ) {
    const mint = ImportIdMint.ofTheRun();
    final cels = [
      for (final cel in celsDrawnBy(labels, row: row))
        (id: cel ?? mint.nextFrameId(row.id), made: cel == null),
    ];
    if (cels.any((cel) => cel.made)) {
      _project.historyManager.execute(
        UpdateLayerTimelineCommand(
          repository: _project.repository,
          before: row,
          after: row.copyWith(
            frames: [
              ...row.frames,
              for (final (at, cel) in cels.indexed)
                if (cel.made) Frame(id: cel.id, duration: 1, name: labels[at]),
            ],
          ),
        ),
      );
    }
    return cels;
  }

  /// Each of [sources]' pictures read ([_readEach]) at [fit] in the cut they
  /// arrive in, and that arrival — [gate]'s, a NEW cut made at the first
  /// picture's size, as a still's is; null when one does not read.
  ///
  /// ↩️One file was decoded at a time (🗣️F-679: the import's 「임포트하는
  /// 중」 stood at 0% through it). ↩️And each was let go of once it was
  /// folded, and read again for its cel: 🔬41–56 % of a run's import was that
  /// first read (2026-12-23, 39–76 PNGs of 2340×1652, Surface Pro 11).
  ///
  /// ↩️Each one's bytes were fingerprinted on the way, for the pool entry
  /// each file was — the run registers nothing now (F-282-Q6), and a
  /// fingerprint is how a REGISTERED file is found again.
  Future<({ImportArrival arrival, _EachRead each})?> _readRun(
    List<String> sources, {
    required ImportArrival gate,
    required MediaFitMode fit,
    void Function(int done, int total)? onRead,
  }) async {
    final first = await _stillOf(sources.first);
    if (first == null) {
      return null;
    }
    final arrival = gate.withAFileOf(first.size);
    try {
      final each = await _readEach(
        sources.length,
        (index) async => index == 0
            ? first
            : await _stillOf(sources[index]) ??
                  (throw StateError('${sources[index]} does not read')),
        laidOn: _laidOn(arrival.canvasSize, null, fit),
        onRead: onRead,
      );
      return (arrival: arrival, each: each);
    } on Object {
      return null;
    }
  }

  /// What the fold reads of each of [count] pictures ([printOf]), and the
  /// cels they make [laidOn] a cut, by their places — off one read of each,
  /// [picturesAtOnce] at a time, told to [onRead] as `done` of `total` once
  /// it is. The first that does not read is thrown, once none is being read
  /// any more.
  ///
  /// 🚨ONE READ FOR EVERY DOOR THAT FOLDS — a numbered run's files, asked for
  /// by their paths, and an animation's frames, by their places in the file
  /// ([ImageFrames]). ↩️The animation's was a loop of its own till
  /// 2026-12-30: every frame decoded and held, printed one after another,
  /// and read back once more for its cel.
  ///
  /// 🚨NO MORE CELS THAN THE STORE WOULD HOLD: they wait here for the row they
  /// are cels of, in the room the drawings have left ([BrushFrameStore
  /// .hotCelByteBudget]) — as they would there once landed. One past it is
  /// read for the fold alone, and again as it is baked ([_bakeLandedCels]).
  /// ⛔Not put in the store before the row is there: a cel's key is read
  /// through its cut's links, and a run that does not read lands nothing.
  Future<_EachRead> _readEach(
    int count,
    Future<CelPicture> Function(int index) pictureAt, {
    required _LaidOn laidOn,
    void Function(int done, int total)? onRead,
  }) async {
    final store = _renderCaches.brushFrameStore;
    final prints = List<Object?>.filled(count, null);
    final cels = <int, BitmapSurface>{};
    var held = 0;
    var read = 0;
    await Turns(picturesAtOnce)
        .eachAsItLands<int, ({PicturePrint print, BitmapSurface? cel})>(
          [for (var index = 0; index < count; index += 1) index],
          decoded: (index) async => _readOnce(
            await pictureAt(index),
            store.hotBakedBytes + held < store.hotCelByteBudget ? laidOn : null,
          ),
          landed: (index, picture) async {
            prints[index] = picture.print;
            if (picture.cel case final cel?) {
              cels[index] = cel;
              held += cel.keptTileBytes;
            }
            read += 1;
            onRead?.call(read, count);
            return false;
          },
        );
    return (prints: prints, cels: cels);
  }

  /// What the fold reads of [picture], and the cel it makes [laidOn] a cut
  /// where it is laid. [picture] is let go of.
  static Future<({PicturePrint print, BitmapSurface? cel})> _readOnce(
    CelPicture picture,
    _LaidOn? laidOn,
  ) async {
    try {
      // A picture held off the engine is read here, not at its decode.
      return laidOn == null
          ? (print: await printOf(picture), cel: null)
          : await layAndPrintCelPicture(
              picture: picture,
              canvas: laidOn.canvas,
              placement: picturePlacement(
                laidOn.standing(picture.size),
                picture.size,
              ),
            );
    } finally {
      picture.dispose();
    }
  }

  /// A cel's picture to bake, read from its file — a run's again, where its
  /// one read made no cel of it ([_readEach]).
  Future<_BakePicture> _ownedStillOf(String path) async {
    final still = await _stillOf(path);
    if (still == null) {
      throw StateError('$path no longer reads');
    }
    return _pictureOf(still, owned: true);
  }

  /// [path]'s picture ([decodeStillPicture]); null when it does not read or
  /// decode.
  Future<CelPicture?> _stillOf(String path) async {
    try {
      return await decodeStillPicture(
        await readHeldMediaBytes(_holdBytes, path),
      );
    } on Object {
      return null;
    }
  }

  /// EXPAND: a Photoshop stack becomes ours — its layers with their groups,
  /// names, opacity, blend and eye intact, held in ONE folder named after
  /// the file where they join a cut, and standing bare in a NEW cut, which
  /// is the file's own ([planPsdExpansion], F-422).
  ///
  /// Always baked. "One of them baked means all of them are" is the rule
  /// the user set: a half-linked stack would take original updates on some
  /// rows and not others, and a reorder in Photoshop would break the match
  /// for the rest. So nothing keeps a reference — the merged reading
  /// ([importImageFile]) is the one that stays live. Baked, so the FILE
  /// registers nothing ([placementRegisters], F-282-Q6). ↩️It registered,
  /// carried or linked as the window said (유저 2026-09-11: 「구워도 풀에
  /// 남음」). A NEW cut is made at the document's size.
  ///
  /// Returns the warnings (colour conversions, blends we have no
  /// equivalent for, adjustment layers left behind), or null when the
  /// import did not happen — the destination refused it, or a FLATTENED
  /// document, which has no stack to expand and which merge reads
  /// perfectly. A document that could not be READ throws what kept it:
  /// ↩️it answered null too, and the window said 「no layers to expand」
  /// of a file it never read (H72, 2026-11-25).
  Future<List<ImportWarning>?> importPsdExpanded({
    required String path,
    required ImportDestination destination,
    MediaFitMode fit = MediaFitMode.born,

    /// The colour label every row of the stack comes in wearing
    /// ([ImportArrival.mark]).
    LayerMark mark = LayerMark.none,
    int? lengthFrames,
    ImportLayerSpot? spot,

    /// Hears the document read in, as 0–1 ([readHeldMediaBytes]) — a big
    /// stack from the cloud comes down inside this read (F-608-Q2).
    void Function(double fraction)? onReading,
  }) async {
    // Same order as the image path: the destination gate runs before any
    // read, so a refused import never has pixels to leak.
    final gate = _landing.arriveAt(
      destination,
      file: _toLand(path),
      spot: spot,
      mark: mark,
    );
    if (gate == null) {
      return null;
    }
    final bytes = await readHeldMediaBytes(
      _holdBytes,
      path,
      onRead: onReading,
    );
    final cutId = gate.cutId;
    final duration = gate.stillDuration(lengthFrames: lengthFrames);
    final store = _renderCaches.brushFrameStore;
    final expansion = await readPsdExpansion(
      bytes: bytes,
      displayName: gate.displayName,
      cutId: cutId,
      duration: duration,
      canvas: gate.canvasKnown,
      newCut: gate.targetCut == null,
      fit: fit,
      mint: gate.mint,
      onShown: (shown) => store.layAhead(shown.surface, cel: shown.cel),
    );
    if (expansion == null || expansion.layers.isEmpty) {
      return null;
    }
    final arrival = gate.withAFileOf(expansion.canvas);

    // A document's rows show no file, so no copy of them is born showing
    // one: nothing is left to give a panel ([ImportLanded]).
    _landing.land(
      expansion.layers,
      arrival: arrival,
      duration: duration,
      assets: const [],
    );

    // Pixels after the structure, like every other import: the cel keys
    // resolve their owner through the cut that now exists.
    final bakedCut = _project.cutById(cutId);
    if (bakedCut != null) {
      landImportedCels(store, [
        for (final cel in expansion.cels)
          (
            _project.brushFrameKeyForCut(
              bakedCut,
              cel.layerId,
              PictureId.first(cel.frameId),
            ),
            cel.surface,
          ),
      ]);
    }

    // The last row may be a folder — the file's, where it joined a cut, or
    // a group of its own — and a folder takes no brush, so the topmost
    // PICTURE is what the hand should land on.
    final picture = expansion.layers.lastWhere(
      (layer) => layer.kind != LayerKind.folder,
      orElse: () => expansion.layers.last,
    );
    _changes.refreshAfterCutCommand(preferredActiveLayerId: picture.id);
    _changes.notifyChanged();
    return expansion.warnings;
  }

  /// Imports a PDF: pages become cels at canvas resolution — §6-m's full
  /// pre-conversion, with the CEL STORE as the persistent home (it saves
  /// inside the .anicel, so placement rides every display/export path
  /// untouched; no separate disk cache). 1 page = 1 frame (§6-k).
  /// Returns false when the renderer is absent
  /// ([PdfRenderService.availability] says which), the destination
  /// refuses, or the document has no pages; a corrupt/locked file throws
  /// at open. A single page failing to RENDER leaves its cel empty and
  /// reports through [onPageRenderFailed] — the import still completes.
  Future<bool> importPdfFile({
    required String path,
    required ImportDestination destination,
    required bool copyIntoProject,
    bool rasterize = false,
    MediaFitMode fit = MediaFitMode.born,

    /// What a span of ONE page comes in as ([placesAStill]).
    LayerKind pictureKind = LayerKind.bornOfOnePicture,

    /// See [importImageFile]'s.
    LayerMark mark = LayerMark.none,
    int inFrame = 0,
    int? outFrame,
    void Function(int done, int total)? onRenderProgress,
    void Function(int pageIndex)? onPageRenderFailed,
    ImportLayerSpot? spot,

    /// Where [path] was cut from — see [importImageFile]'s.
    String? sourcePath,

    /// See [importImageFile]'s.
    void Function(double fraction)? onCarrying,

    /// How far PDFium has read the file while it opens it
    /// ([PdfOpeningReads]) — see [importImageFile]'s.
    void Function(double fraction)? onReading,
  }) async {
    // The destination gate runs BEFORE any native work — a refused
    // import must not have opened a document to leak.
    final gate = _landing.arriveAt(
      destination,
      file: _toLand(path, sourcePath),
      spot: spot,
      mark: mark,
    );
    if (gate == null) {
      return false;
    }
    final document = await openHeldViewerDocument(
      _holdBytes,
      path,
      (source) => PdfRenderService.open(source, onRead: onReading),
    );
    if (document == null) {
      return false; // Renderer absent — the honest-absence state.
    }
    try {
      final pageCount = document.pageCount;
      if (pageCount <= 0) {
        return false;
      }
      // IN/OUT over PAGES: a hundred-page conte is imported for the cuts
      // someone is drawing this week, not for all of it. The span decides
      // how many cels there are; [pageCount] keeps describing the FILE,
      // because that is what the asset records about it.
      final kept = KeptSpan(
        length: pageCount,
        inFrame: inFrame,
        outFrame: outFrame,
      );
      final firstPage = kept.first;
      final spanCount = kept.count;
      // A file's size is its span's first page's, at the size the renderer
      // calls 1:1 — the size the window's locked 1:1 fit draws.
      final arrival = gate.withAFileOf(pagePixelSize(document, firstPage));
      final source = arrival.source;
      final identity = readMediaIdentity(source);
      final cutId = arrival.cutId;
      // Frames on a row are that row's own pixels (「셀에 떨어뜨리면 항상
      // 굽기」) — baked, whatever was asked.
      final reference = rasterize || spot is RowFramesSpot
          ? null
          : placedReference(
              source,
              pagePixelSize(document, firstPage),
              arrival.canvasSize,
              fit,
            );

      final Layer layer;
      final List<PlannedCelBake> bakes;
      final List<MediaAsset> assets;
      // A row's frames take one cell per page, a single page too.
      if (placesAStill(
        spanCount,
        pictureKind,
        ontoFrames: spot is RowFramesSpot,
      )) {
        // A one-page span placed as an image is a still: an image-kind
        // layer holding over the cut, exactly like a placed PNG.
        final plan = planStillImageLayer(
          sourceFile: source,
          displayName: arrival.displayName,
          cutId: cutId,
          duration: arrival.stillDuration(),
          reference: reference,
          mint: arrival.mint,
          identity: identity,
          carried: copyIntoProject,
          sourcePath: sourcePath,
          assetKind: MediaAssetKind.pdf,
          pageCount: pageCount,
          picture: firstPage,
        );
        layer = plan.layer;
        bakes = plan.bakes;
        assets = plan.assets;
      } else {
        // Pages never fold (the fingerprint is the page index): a conte's
        // pages can repeat a layout, but page 12 is still page 12.
        final plan = planSequenceLayer(
          sourceFiles: List<String>.filled(spanCount, source),
          frameFingerprints: [
            for (var i = 0; i < spanCount; i += 1) firstPage + i,
          ],
          displayName: arrival.displayName,
          cutId: cutId,
          mint: arrival.mint,
          reference: reference,
          identity: identity,
          carried: copyIntoProject,
          sourcePath: sourcePath,
          assetKind: MediaAssetKind.pdf,
          pageCount: pageCount,
          firstPicture: firstPage,
        );
        layer = plan.layer;
        bakes = plan.bakes;
        assets = plan.assets;
      }

      await _pool.holdCarriedBytes(assets, onProgress: onCarrying);
      final landed = _landing.land(
        [layer],
        arrival: arrival,
        duration: spanCount > 1 ? _sequenceLength(layer) : arrival.projectFps,
        assets: assets,
      );
      if (landed == null) {
        return false;
      }
      // ⛔ No fingerprint here. A PDF is opened BY PATH and rendered page by
      // page precisely so a hundred-page conte never lands in memory at
      // once; reading it whole to hash it would undo the one thing this
      // path is written to avoid. A PDF that goes missing stays findable by
      // name and length like it was before.

      // Bake AFTER the structure exists, one page at a time: render the
      // page at exactly the size it will stand at (the vector source
      // rasters once — no second resample), then donate through the
      // ordinary cel path. Each page guards itself (the importCutFolder
      // contract): the command is already committed, so one damaged page
      // must leave its cel empty and be REPORTED — never abort into a
      // half-baked import the dialog would retry as a duplicate.
      final standing = _standingFor(reference, fit);
      await _bakeLandedCels(
        cutId,
        layer,
        bakes,
        rowId: _rowOf(spot),
        picturedPanels: landed.picturedPanels,
        standing: standing,
        onProgress: onRenderProgress,
        // The bake counts within the SPAN; the document counts from its
        // first page.
        onFailed: (bake) =>
            onPageRenderFailed?.call(firstPage + bake.sourceFrameIndex),
        pictureOf: (bake, canvas) {
          final pageIndex = firstPage + bake.sourceFrameIndex;
          final page = pagePixelSize(document, pageIndex);
          return _renderedPage(
            document,
            pageIndex,
            page,
            standing(bake, page, canvas),
          );
        },
      );
      return true;
    } finally {
      await document.dispose();
    }
  }

  /// A MOVIE (미디어 배치 라운드 6). The picture lands the way a sequence
  /// does — kept as a REFERENCE when the window's bake is off (one cel over
  /// the span, decoded when it is shown), baked into cels when it is on or
  /// when the drop was a picture row's frames (「프레임 영역은 늘
  /// 굽는다」) — and its SOUND, when the 「소리」 answer
  /// ([ImportFileSettings.movieParts]) brings it and the movie has one,
  /// lands on the SE rows by the sound's own law, starting where the
  /// picture starts (「같은 시작 · 같은 구간」). One undo step for the pair;
  /// after that they are two blocks (「짝 = 따로따로」).
  ///
  /// [settings] are the window row's answers, taken whole — where it goes,
  /// carry or link, bake, 「소리」, the fit, IN/OUT. IN/OUT count PROJECT
  /// frames on the sound's clock ([MovieClock]), the frames a sound's IN/OUT
  /// count, so the pair share one span and the sound's in point is exact.
  Future<bool> importVideoFile({
    required String path,
    required ImportFileSettings settings,
    void Function(int rendered, int total)? onRenderProgress,
    void Function(int movieFrame)? onFrameRenderFailed,
    ImportLayerSpot? spot,

    /// Where [path] was cut from — see [importImageFile]'s.
    String? sourcePath,

    /// See [importImageFile]'s.
    void Function(double fraction)? onCarrying,

    /// How much of the movie its sound's conform has read of what it reads
    /// ([AudioConformStore.ensurePeaksFor]) — the movie's bytes come down
    /// from the cloud inside it (decoder-reads-skip-the-percent-Q2).
    void Function(double fraction)? onReading,
  }) async {
    if (settings.movieParts == MovieParts.sound) {
      return _movieSoundAlone(
        path,
        settings,
        spot,
        sourcePath,
        onCarrying: onCarrying,
        onReading: onReading,
      );
    }
    // The destination gate runs BEFORE the movie opens — a refused import
    // must not have a document to leak.
    final gate = _landing.arriveAt(
      settings.into,
      file: _toLand(path, sourcePath),
      spot: spot,
      mark: settings.mark,
    );
    if (gate == null) {
      return false;
    }
    final opened = await openHeldMovie(
      videoDecodeBackend,
      _holdBytes,
      gate.source,
    );
    if (opened == null) {
      return false;
    }
    try {
      final info = opened.info;
      final baked = settings.bake || spot is RowFramesSpot;
      final planned = _planMovieLayer(gate, info, settings, rasterize: baked);
      final arrival = planned.arrival;
      final source = arrival.source;
      // The conform answers whether there is a sound at all — the one the
      // sound's playback will read.
      final withMovieSound =
          settings.movieParts == MovieParts.pictureAndSound &&
          await _conforms.ensurePeaksFor(
            _pool.importSoundOf(source),
            onReading: onReading,
          ) !=
          null;
      // A baked picture leaves the file nothing to be for — unless its
      // sound lands beside it, which reads the file ([placementRegisters]).
      final assets = [
        if (placementRegisters(baked: baked, soundReadsIt: withMovieSound))
          _movieAsset(source, info, settings, sourcePath),
      ];
      await _pool.holdCarriedBytes(assets, onProgress: onCarrying);
      if (!_landMovieWithSound(planned, assets, withSound: withMovieSound)) {
        return false;
      }
      await _bakeLandedCels(
        arrival.cutId,
        planned.layer,
        planned.bakes,
        rowId: _rowOf(spot),
        standing: _atTheFit(settings.fit),
        onProgress: onRenderProgress,
        // One frame the reader refuses leaves its cel empty and is
        // reported — never an abort into a half-baked import.
        onFailed: (bake) => onFrameRenderFailed?.call(bake.sourceFrameIndex),
        pictureOf: (bake, _) => _moviePicture(opened.token, info, bake),
      );
      return true;
    } finally {
      await opened.close();
    }
  }

  /// A movie that brings its sound ALONE (🗣️유저 2026-09-27: 「소리만 임포트
  /// … 고를수있게」) lands the way a sound does, through the sound's own
  /// door: its SE rows, its trim, and the ONE pool entry the pair shares
  /// (the door keeps a movie's kind for it). Asked in [importVideoFile], so
  /// every caller of the movie's door gets the same answer — the one told
  /// how far its bytes are held too (F-494).
  Future<bool> _movieSoundAlone(
    String path,
    ImportFileSettings settings,
    ImportLayerSpot? spot,
    String? sourcePath, {
    void Function(double fraction)? onCarrying,
    void Function(double fraction)? onReading,
  }) => importSoundFile(
    path: path,
    copyIntoProject: settings.mode == ImportFileMode.keepInside,
    inFrame: settings.inFrame,
    outFrame: settings.outFrame,
    spot: spot,
    sourcePath: sourcePath,
    onCarrying: onCarrying,
    onReading: onReading,
  );

  /// What a placed movie LANDS AS: the span it covers on the sound's clock,
  /// the cut it arrives in — a NEW one is made at the movie's own size,
  /// which its locked 1:1 fit fills exactly — and the row itself.
  ///
  /// [rasterize] asks for cels (the window's 「굽는다」, or a drop onto a
  /// row's frames); without it the row draws from the file and there is
  /// nothing to bake.
  _MoviePlacement _planMovieLayer(
    ImportArrival gate,
    QaVideoInfo info,
    ImportFileSettings settings, {
    required bool rasterize,
  }) {
    final clock = _movieClock(info);
    final kept = KeptSpan(
      length: clock.projectFramesCovering(info.frameCount),
      inFrame: settings.inFrame,
      outFrame: settings.outFrame,
    );
    final arrival = gate.withAFileOf(
      CanvasSize(width: info.width, height: info.height),
    );
    final source = arrival.source;
    if (!rasterize) {
      return (
        arrival: arrival,
        kept: kept,
        layer: planMovieReferenceLayer(
          reference: placedReference(
            source,
            CanvasSize(width: info.width, height: info.height),
            arrival.canvasSize,
            settings.fit,
          ).copyWith(frameOffset: kept.first),
          displayName: arrival.displayName,
          length: kept.count,
          mint: arrival.mint,
        ),
        bakes: const [],
      );
    }
    final movieFrames = [
      for (var n = kept.first; n <= kept.last; n += 1) clock.movieFrameAt(n),
    ];
    final plan = planSequenceLayer(
      sourceFiles: List<String>.filled(movieFrames.length, source),
      // A movie frame the clock shows twice is ONE picture held
      // (「중복 접기」): the fingerprint IS the movie frame.
      frameFingerprints: movieFrames,
      sourceFrameIndices: movieFrames,
      displayName: arrival.displayName,
      cutId: arrival.cutId,
      mint: arrival.mint,
    );
    return (
      arrival: arrival,
      kept: kept,
      layer: plan.layer,
      bakes: plan.bakes,
    );
  }

  /// The pool entry a placed movie registers when it does
  /// ([placementRegisters]: unbaked, or with its sound beside it) — ONE
  /// entry, which the sound points at too. ↩️Baked or not (유저 2026-09-11:
  /// 「구워도 풀에 남음」), until F-282-Q6.
  MediaAsset _movieAsset(
    String source,
    QaVideoInfo info,
    ImportFileSettings settings,
    String? sourcePath,
  ) => importedMediaAsset(
    path: source,
    kind: MediaAssetKind.video,
    sourcePath: sourcePath,
    identity: readMediaIdentity(source),
    carried: settings.mode == ImportFileMode.keepInside,
    sourceFps: info.fps,
    frameCount: info.frameCount,
  );

  /// The picture and its sound land as ONE undo step; after that they are
  /// two blocks (「짝 = 따로따로」). The sound starts where the picture
  /// starts and runs as long (「같은 시작 · 같은 구간」), and it is landed
  /// only when [withSound] says the movie brought one.
  ///
  /// It answers only whether the picture landed: a movie's row shows no file
  /// in a cel — read from the file unbaked, its cels its own baked — so no
  /// 겸용 copy of it is born showing one, and nothing is left to give a panel
  /// ([ImportLanded]).
  bool _landMovieWithSound(
    _MoviePlacement planned,
    List<MediaAsset> assets, {
    required bool withSound,
  }) {
    final arrival = planned.arrival;
    final kept = planned.kept;
    var landed = false;
    _project.historyManager.runAsOneStep(arrival.undoDescription, () {
      landed =
          _landing.land(
            [planned.layer],
            arrival: arrival,
            duration: kept.count,
            assets: assets,
          ) !=
          null;
      if (!landed || !withSound) {
        return;
      }
      // A NEW cut is the active one by now, so the sound asks the gate
      // again, there.
      final soundArrival = arrival.targetCut != null
          ? arrival
          : _landing.arriveAt(
              ImportDestination.activeCutLayer,
              file: (path: arrival.source, named: arrival.displayName),
            );
      if (soundArrival != null) {
        _landing.landSound(
          arrival: soundArrival,
          offsetFrames: kept.first,
          lengthFrames: kept.count,
        );
      }
    });
    return landed;
  }

  /// RASTERIZE a reference a position apiece (§6-f; the video spec the user
  /// approved on 2026-09-11): a movie kept as a reference — and a still
  /// whose fx moves its picture where the row's transform cannot carry the
  /// move ([ReferenceMoveCarried.framed]; 🗣️I-120-Q5, 유저 2026-11-04
  /// 「바꾼다 — 애니메이션 레이어로, 움직이는 프레임마다 한 장」, the movie's
  /// way). Every position of its blocks becomes a cel — one per picture of
  /// the file shown there, the movie frame the sound's clock shows or the
  /// still cel's own, consecutive duplicates folded into held exposure
  /// (「중복 접기」, the fold the placement window's bake uses) — the
  /// reference is let go of, and the pool entry stays: it was made when the
  /// reference was placed, and a later bake does not empty the pool (「구워도
  /// 풀에 남음」 — what a PLACEMENT registers is [placementRegisters]'s,
  /// F-282-Q6). A row one of whose uses shows more than one picture becomes
  /// a drawing row ([kindShowingCelsAt]).
  ///
  /// Where it shows each picture is [referenceLetGo]'s (F-374-Q7): its
  /// reference fx's move carried into the row's own transform and the
  /// pictures laid where the file is laid — or, where that transform cannot
  /// carry it or the file stands still away from its lay (🗣️H86 「키 없이」),
  /// each laid where the fx stands it at its position, a cel
  /// apiece wherever the picture or the move changes (「움직이는 참조는
  /// 움직이는 프레임마다 한 장」), the file laid whole past the wall
  /// (F-374-Q8) — each place the uses show a still at a picture of its own
  /// (🗣️I-120-Q22 「링크를 둔 채 셀을 나눠 굽는다」).
  ///
  /// 🗣️F-374-Q10 (유저 2026-10-17, 「같은 셀을 보는 쓰임을 전부 같이」): the
  /// cel the row shows its file through is its 겸용 link group's, so every
  /// use of it is rasterized with it — each its own way, through ONE bank
  /// of cels ([_framedCelsOf]).
  ///
  /// ⚠️HERE rather than beside [RasterizeLayerReferenceCommand], because
  /// this is where a file's pixels come in: the reader, the sound's clock,
  /// the duplicate fold and the bake tail are all this file's already, and
  /// a second set of them is what this file exists to prevent. A still its
  /// uses show standing still at one place takes its picture in its own
  /// cels ([bakeReferenceAsSeen]).
  Future<bool> rasterizeReferenceFrames({
    required CutId cutId,
    required LayerId layerId,
    void Function(int rendered, int total)? onRenderProgress,
    void Function(int picture)? onFrameRenderFailed,
  }) async {
    final way = _project.cutCommandCoordinator.referenceCarriedOf(
      cutId: cutId,
      layerId: layerId,
    );
    if (way == null || !way.framed || way.uses.any(_showsAMovieTwice)) {
      return false;
    }
    final opened = <String, _OpenFile>{};
    try {
      // Each file a use shows, opened once.
      for (final use in way.uses) {
        final path = use.use.layer.mediaReference?.assetPath;
        if (path == null || opened.containsKey(path)) {
          continue;
        }
        final file = await _openFile(use.use.layer);
        if (file == null) {
          return false;
        }
        opened[path] = file;
      }
      // Or nothing, when a use changed while its file was opened: [way] is
      // the uses' as they were.
      if (_changedSince(way)) {
        return false;
      }
      final cels = _framedCelsOf(way, opened);
      await _bakeLandedCels(
        cutId,
        _letFramedReferencesGo(way, cels, layerId),
        cels.bakes,
        // The cels are THIS row's, under its own id — the bank its link
        // group shares.
        rowId: layerId,
        // Where the reference shows each picture, so the cels land exactly
        // there (I-68). ↩️It read the pool's fit for the file — the fit the
        // row was placed with — and fitted each frame to the canvas again.
        standing: (bake, _, _) => cels.standing[bake.frameId]!,
        onProgress: onRenderProgress,
        // One picture the reader refuses leaves its cel empty and is
        // reported — never an abort into a half-rasterized row.
        onFailed: (bake) => onFrameRenderFailed?.call(bake.sourceFrameIndex),
        pictureOf: (bake, _) => opened[bake.sourceFile]!.pictureOf(bake),
      );
      return true;
    } finally {
      for (final file in opened.values) {
        await file.close();
      }
    }
  }

  /// Whether [use] shows its movie in more than one block. A movie reference
  /// is ONE by construction — every reshaping verb stands its row down until
  /// it is rasterized — or none yet, in a cut made 겸용 of its. ↩️One block
  /// was asked of every use: with such a cut there the row let go of its
  /// file in neither (2027-01-01).
  static bool _showsAMovieTwice(ReferenceUseLetGo use) =>
      isMovieReference(use.use.layer) &&
      drawingBlocks(use.use.layer.timeline).length > 1;

  /// [layer]'s file open for its rasterize ([_OpenFile]): a movie's
  /// reader, a still's pictures ([_openPictures]) — or null when it does
  /// not open.
  Future<_OpenFile?> _openFile(Layer layer) async {
    final reference = layer.mediaReference!;
    if (isMovieReference(layer)) {
      final movie = await openHeldMovie(
        videoDecodeBackend,
        _holdBytes,
        reference.assetPath,
      );
      return movie == null
          ? null
          : (
              info: movie.info,
              pictureOf: (PlannedCelBake bake) =>
                  _moviePicture(movie.token, movie.info, bake),
              close: movie.close,
            );
    }
    final pictures = await _openPictures(reference);
    return pictures == null
        ? null
        : (
            info: null,
            pictureOf: (PlannedCelBake bake) =>
                pictures.at(bake.sourceFrameIndex),
            close: pictures.close,
          );
  }

  /// Whether a use [way] was asked of has changed since — what a door that
  /// reads before it lets go owes the uses it found ([referenceLetGo]) —
  /// each looked up in ITS cut. ↩️Each was looked up in the active cut: a
  /// 겸용 cut's use, which shows the row apart from the cut pressed in
  /// (🗣️I-120-Q22), was never the active cut's row, so it read as changed
  /// and the door did nothing (card a-linked-still-reference-bake-does-
  /// nothing-when-its-cuts-show-it-apart, 2026-11-25).
  bool _changedSince(ReferenceMoveCarried way) => way.uses.any(
    (use) =>
        _project.cutById(use.use.cut.id)?.layers.byId(use.use.layer.id) !=
        use.use.layer,
  );

  /// RASTERIZE a STILL reference whose move a transform cannot carry
  /// (F-374-Q7 ②③), or which stands still away from where it was laid
  /// (🗣️H86, 유저 2026-11-26 「그림자체를 그곳에 … 키 없이 되잖아」): every
  /// cel takes its picture where the row shows it —
  /// the one place its fx stands the file ([referenceMoveAt]) — IN PLACE,
  /// and the reference goes, as ONE undo step that gives the pictures back
  /// ([SwapLayerReferenceCommand]: a new cel would sweep a 겸용 sibling's
  /// exposures away). The transforms and their switch stay as they are.
  /// False when the row bakes no such way, or a use changed while its cels
  /// were drawn.
  ///
  /// 🗣️F-374-Q10 (유저 2026-10-17, 「같은 셀을 보는 쓰임을 전부 같이」): the
  /// cel is its 겸용 link group's, and every use of it shows the picture
  /// there ([referenceLetGo]), so every use lets go of its reference with
  /// the row.
  ///
  /// 🔧From the CEL, not the file: what the row shows IS its cel moved, so
  /// the bake is that to the pixel — a part of the file the cel's wall cut
  /// off stays off (F-374-Q6 「셀 밖은 버린다」) — and nothing is read.
  Future<bool> bakeReferenceAsSeen({
    required CutId cutId,
    required LayerId layerId,
  }) async {
    final cut = _project.cutById(cutId);
    final layer = cut?.layers.byId(layerId);
    final way = _project.cutCommandCoordinator.referenceCarriedOf(
      cutId: cutId,
      layerId: layerId,
    );
    // A movie, and a still the fx moves, take a cel a position
    // ([rasterizeReferenceFrames]).
    if (cut == null ||
        layer == null ||
        way == null ||
        !way.bakes ||
        way.framed) {
      return false;
    }
    final pictures = await _celsMoved(cut, layer);
    if (_changedSince(way)) {
      return false;
    }
    final history = _project.historyManager;
    history.runAsOneStep('Rasterize layer', () {
      history.execute(
        SwapLayerReferenceCommand(
          repository: _project.repository,
          cutId: cutId,
          layerId: layerId,
          file: layer.mediaReference!.file,
          store: _renderCaches.brushFrameStore,
          pictures: pictures,
          cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
          description: 'Rasterize layer',
        ),
      );
      _project.cutCommandCoordinator.letReferencesGo(way);
    });
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
    return true;
  }

  /// [layer]'s cels where its reference fx moves them, by key — ONE move,
  /// a still's fx standing the file at one place wherever the row stands
  /// ([ReferenceMoveCarried.bakes]). An empty cel has no picture to move.
  ///
  /// 🚨A cel whose picture would not read this moment throws its
  /// `CelUnreadableNow` (a strict read): nothing lets go. ↩️It was read as
  /// none (`bakedSurfaceOrNull`) — that cel left unmoved and the reference
  /// let go all the same, a picture standing where the row never showed it,
  /// told to no one (공통's reading, card an-edit-can-start-from-an-empty-
  /// cel-when-its-room-file-misses-a-read ⑤, 12-17).
  Future<Map<BrushFrameKey, BitmapSurface>> _celsMoved(
    Cut cut,
    Layer layer,
  ) async {
    final move = referenceMoveAt(rowAsItWearsItsFile(cut, layer), 0);
    final moved = <BrushFrameKey, BitmapSurface>{};
    if (move == null) {
      return moved;
    }
    for (final picture in layer.frames.expand(picturesOf)) {
      final key = _project.brushFrameKeyForCut(cut, layer.id, picture);
      final cel = _renderCaches.brushFrameStore.bakedSurfaceOrNone(
        key,
        read: CelRead.look,
      );
      if (cel != null && cel.tiles.isNotEmpty) {
        moved[key] = await celLaidAnew(cel, move);
      }
    }
    return moved;
  }

  /// I-47: [layerId] — a reference row of the active cut — shows [path]
  /// instead of the file it points at, as ONE undo step
  /// ([SwapLayerReferenceCommand]); how it takes the file is
  /// [referenceSwapFor]'s answer. The new file stands at the row's reference
  /// fx — the same pose over its OWN pixels (I-68: 「같은값만큼 다른용지도 …
  /// 해상도가 달라도 같은크기로 겹치지않게」), so a paper of another
  /// resolution stands at another size where the old one stood.
  /// ↩️A still's new picture was fitted to the canvas as it is NOW, with the
  /// fit the row was placed with — on a canvas grown since, in its middle.
  ///
  /// Each cel takes the same picture of the new file as it showed of the old
  /// ([Frame.filePicture]) — the law every row that shows a file is laid by
  /// (I-68 「가」: one law, one cel or many) — so a file that has no such
  /// picture is not taken, and the answer names the one it lacks
  /// ([ReferenceLacksPicture] — 유저 2026-10-10 「추천대로가자」).
  ///
  /// Each of [layerIds] swapped so — a row its own step — answering for
  /// every row: [ReferenceLeftAlone] for one that does not take [path], or
  /// that changed while the file was read. Every row's pictures are made
  /// before any row lands ([_landAll]).
  Future<List<ReferenceRedraw>> swapReference({
    required List<LayerId> layerIds,
    required String path,
  }) async {
    final cut = _project.activeCutOrNull;
    final redraws = <_Redraw>[];
    for (final layerId in layerIds) {
      final layer = _project.layerById(layerId);
      final reference = layer?.mediaReference;
      if (cut != null &&
          layer != null &&
          reference != null &&
          referenceSwapFor(layer, path) != null) {
        final next = reference.copyWith(assetPath: path);
        redraws.add((
          cut: cut,
          layer: layer,
          remade: await _remade(cut, layer, next),
        ));
      }
    }
    return [
      for (var left = redraws.length; left < layerIds.length; left += 1)
        const ReferenceLeftAlone(),
      ..._landAll(redraws, description: 'Swap layer reference'),
    ];
  }

  /// Every reference row that shows one of [paths] — in any cut of any
  /// timeline — drawn from its file again ([referenceRedrawFor]), each as
  /// ONE undo step: the files were just carried anew ([MediaPool.carryAnew])
  /// or read again ([readAgainFrom]), and a row shows what its file is now.
  /// Answers, by path, why a row of
  /// it was not drawn — the first one, in the project's order — and nothing
  /// for a path whose every row was.
  ///
  /// 🗣️F-550-Q3 (유저 2026-11-04: 「새로 받는다」 — 「타임라인에 놓인 것도
  /// 새 데이터를 쓴다」). A sound and a movie's pictures read the carry the
  /// pool names as they play, and follow on their own; a still's, a GIF's
  /// and a PDF's cels are pictures made from the file, and a movie's
  /// reference says the size of its frames. ⚠️A row whose cels do not say
  /// which picture of the file each is (a run of files) is not drawn
  /// again, as it takes no other file ([referenceSwapFor]).
  ///
  /// 🗣️F-374-Q10 (유저 2026-10-17, 「같은 셀을 보는 쓰임을 전부 같이」): the
  /// rows of a 겸용 link group show ONE cel, drawn once for all of them.
  /// ↩️Each row drew it again as a step of its own, and one undo took back
  /// only the last drawing of the same picture (2026-12-16).
  Future<Map<String, ReferenceRedraw>> drawAgainFrom(Set<String> paths) async {
    final redraws = <_Redraw>[];
    final pathOf = <String>[];
    for (final path in paths) {
      final rows = _pool.mediaAssetUses(path).whereType<RowMediaUse>();
      final drawn = <LayerId>{};
      for (final row in rows.toList()) {
        final project = _project.repository.requireProject();
        final cut = cutPositionOf(project, row.cutId)?.cut;
        final layer = layerAnywhereOrNull(project, row.layerId);
        final reference = layer?.mediaReference;
        if (cut == null ||
            layer == null ||
            reference == null ||
            !drawn.add(layer.id)) {
          continue;
        }
        drawn.addAll(
          linkMirrorRows(project, cutId: cut.id, layerId: layer.id),
        );
        redraws.add((
          cut: cut,
          layer: layer,
          remade: await _remade(cut, layer, reference),
        ));
        pathOf.add(path);
      }
    }
    final undrawn = <String, ReferenceRedraw>{};
    final answers = _landAll(redraws, description: 'Import media');
    for (final (index, answer) in answers.indexed) {
      if (answer is! ReferenceLaid) {
        undrawn.putIfAbsent(pathOf[index], () => answer);
      }
    }
    return undrawn;
  }

  /// [paths] read from their files as they are now, and every reference row
  /// that shows one drawn from it again ([drawAgainFrom]): a file the pool
  /// carries carried anew first ([MediaPool.carryAnew]), then every reader
  /// that kept what it read of them told to let it go
  /// ([MediaPool.readAgain]). A path whose file is not there is left as it
  /// is. Answers, by path, why a row of it was not drawn.
  ///
  /// 🗣️I-205 (유저 2026-12-09 「레이어의 참조버튼에 … 추가로 갱신버튼」, the
  /// pool's file menu the same code) and its Q1 (「품기에선 「원본에서 다시
  /// 품기」」): the import window's taking anew (F-550-Q3) on a press of its
  /// own, and a file pointed at read as the import window reads it.
  Future<Map<String, ReferenceRedraw>> readAgainFrom(Set<String> paths) async {
    final there = {...(await filesThere([...paths])).keys};
    await _pool.carryAnew(there);
    _pool.readAgain(there);
    return drawAgainFrom(there);
  }

  /// [layer] — a reference row of [cut] — its pictures made from [next]'s
  /// file again ([referenceRedrawFor]), for [_landAll] to land. The
  /// picture's own size is the file's as it reads now.
  ///
  /// ↩️A moved reference fx laid its OWN file again here too — I-68's one
  /// value, then F-374's keys where they stood the picture still — until
  /// F-374-Q1 (유저 2026-10-17, 「트랜스폼처럼 화면에서 옮긴다」): the
  /// canvas moves the picture. Another file is drawn again, and the same
  /// path carried anew ([drawAgainFrom]) — another movie too, so a movie is
  /// always asked its size. ↩️One at the same path was not.
  Future<_Remade> _remade(Cut cut, Layer layer, MediaReference next) async {
    final redraw = referenceRedrawFor(layer);
    if (redraw == null) {
      return const _NotDrawn(ReferenceLeftAlone());
    }
    return switch (redraw) {
      ReferenceSwap.pictures => await _filePictures(
        layer,
        next,
        cut.canvasSize,
      ),
      ReferenceSwap.movie => await _movieSized(next),
    };
  }

  /// [redraws] landed, each row pointed at its file and holding its
  /// pictures as ONE undo step — or why not, a row that changed while its
  /// file was read left alone — answered in [redraws]' order.
  ///
  /// 🚨Every row's cels read before any row lands
  /// ([SwapLayerReferenceCommand.readCelsFirst]): one that would not read
  /// this moment throws its `CelUnreadableNow` with the project as it
  /// stood, so the door's 취소 changes nothing (-Q3 a, 공통 12-18). ↩️A row
  /// landed as soon as its file was drawn, and a row after it that would
  /// not read stopped the press with the rows before it swapped.
  List<ReferenceRedraw> _landAll(
    List<_Redraw> redraws, {
    required String description,
  }) {
    final project = _project.repository.requireProject();
    final swaps = [
      for (final (:cut, :layer, :remade) in redraws)
        if (remade case final _Drawn drawn
            when layerAnywhereOrNull(project, layer.id) == layer)
          _swapOf(cut, layer, drawn, description: description)
        else
          null,
    ];
    final cels = CelsReadFirst();
    for (final swap in swaps.nonNulls) {
      swap.readCelsFirst(cels, undo: false);
    }
    swaps.nonNulls.forEach(_project.historyManager.execute);
    if (swaps.nonNulls.isNotEmpty) {
      // The tidy-up every edit that moves the document owes, as its undo
      // gets it (`_stepHistory`). Where the user stands is the door's to
      // say — a drop stands on the row it landed on before it swaps.
      _changes.refreshAfterCutCommand();
      _changes.notifyChanged();
    }
    return [
      for (final (index, (cut: _, layer: _, :remade)) in redraws.indexed)
        switch (remade) {
          _NotDrawn(:final why) => why,
          _Drawn() when swaps[index] == null => const ReferenceLeftAlone(),
          _Drawn() => const ReferenceLaid(),
        },
    ];
  }

  /// [drawn] on [layer] — of [cut] — as one step.
  SwapLayerReferenceCommand _swapOf(
    Cut cut,
    Layer layer,
    _Drawn drawn, {
    required String description,
  }) => SwapLayerReferenceCommand(
    repository: _project.repository,
    cutId: cut.id,
    layerId: layer.id,
    file: drawn.reference.file,
    store: _renderCaches.brushFrameStore,
    pictures: {
      for (final MapEntry(key: frameId, value: picture)
          in drawn.pictures.entries)
        _project.brushFrameKeyForCut(cut, layer.id, PictureId.first(frameId)):
            picture,
    },
    cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
    description: description,
  );

  /// [reference]'s file as the pictures [layer]'s cels show — each cel the
  /// picture of the file it says it is ([Frame.filePicture]: a still's one,
  /// a GIF frame's kept), laid where the reference lays them
  /// ([MediaReference.laid]) on a [canvas]-sized cel — and the reference
  /// saying the size of its first cel's picture as the file reads now. Or
  /// why not: the file does not read, or lacks a picture a cel shows — the
  /// first, in the cels' order.
  ///
  /// 🗣️I-68 (유저 2026-10-10 「가」): every row that shows a file is laid
  /// again by one law — the cel's own picture, where its reference lays it.
  /// ↩️Only a still's one cel could be: a GIF's or a PDF's cels said nowhere
  /// which picture of the file each was. ↩️A moved fx laid a GIF's frames
  /// and a PDF's pages again by it too, until F-374-Q1 — and only a still
  /// row takes another file ([referenceSwapFor]).
  Future<_Remade> _filePictures(
    Layer layer,
    MediaReference reference,
    CanvasSize canvas,
  ) async {
    final file = await _openPictures(reference);
    if (file == null) {
      return const _NotDrawn(ReferenceUnreadable());
    }
    final wanted = {for (final frame in layer.frames) frame.filePicture!};
    final _MadePictures made;
    try {
      final lacking = wanted.where((index) => index >= file.count).firstOrNull;
      if (lacking != null) {
        return _NotDrawn(ReferenceLacksPicture(lacking));
      }
      made = await _picturesMade(
        wanted,
        file.at,
        pose: reference.laid,
        canvas: canvas,
      );
    } on Object {
      // A picture the file holds and would not give — a page the renderer
      // gave up on — is one it does not read.
      return const _NotDrawn(ReferenceUnreadable());
    } finally {
      await file.close();
    }
    return _Drawn(
      {
        for (final frame in layer.frames)
          frame.id: made.surfaces[frame.filePicture]!,
      },
      reference.copyWith(
        pictureSize: made.sizes[layer.frames.first.filePicture],
      ),
    );
  }

  /// [reference]'s file open for its pictures: a PDF's pages, each rendered
  /// once at the size its pose stands it at ([_renderedPage]) — or an
  /// image's, a still's one and a GIF's frames, read through the project's
  /// copy first ([readHeldMediaBytes]) as every door here reads. Null when
  /// it does not open.
  ///
  /// ↩️The PDF's pages went with F-374-Q1 — no PDF row takes another file
  /// ([referenceSwapFor]) — and came back with F-550-Q3: a PDF carried anew
  /// draws its rows again ([drawAgainFrom]).
  Future<_OpenPictures?> _openPictures(MediaReference reference) async {
    if (mediaAssetKindForPath(reference.assetPath) == MediaAssetKind.pdf) {
      final document = await openHeldViewerDocument(
        _holdBytes,
        reference.assetPath,
        PdfRenderService.open,
      );
      return document == null
          ? null
          : (
              count: document.pageCount,
              at: (index) => _renderedPage(
                document,
                index,
                pagePixelSize(document, index),
                reference.laid,
              ),
              close: document.dispose,
            );
    }
    final ImageFrames frames;
    try {
      frames = await openImageFrames(
        await readHeldMediaBytes(_holdBytes, reference.assetPath),
      );
    } on Object {
      return null;
    }
    return (
      count: frames.count,
      at: (index) async =>
          _pictureOf((await frames.at(index)).picture, owned: true),
      close: () async => frames.dispose(),
    );
  }

  /// The [wanted] pictures of a file, each made by [pictureAt] from its
  /// place in the file and laid on a [canvas]-sized cel where [pose] stands
  /// it ([_celLaid]), with its own size.
  ///
  /// ⛔ONE LOOP for a GIF's frames and a PDF's pages: each wrote it out —
  /// and a PDF's are laid again no more (F-374-Q1, [_openPictures]).
  static Future<_MadePictures> _picturesMade(
    Set<int> wanted,
    Future<_BakePicture> Function(int index) pictureAt, {
    required TransformPose pose,
    required CanvasSize canvas,
  }) async {
    final made = (surfaces: <int, BitmapSurface>{}, sizes: <int, CanvasSize>{});
    for (final index in wanted) {
      final picture = await pictureAt(index);
      made.sizes[index] = picture.size;
      made.surfaces[index] = await _celLaid(picture, pose, canvas);
    }
    return made;
  }

  /// [reference] with its movie's frame size as the decoder reads the file
  /// now — a movie's cel holds no pictures, so there is nothing to make —
  /// or, when the movie does not open, why not.
  Future<_Remade> _movieSized(MediaReference reference) async {
    final info = await readHeldMovieInfo(
      videoDecodeBackend,
      _holdBytes,
      reference.assetPath,
    );
    return info == null
        ? const _NotDrawn(ReferenceUnreadable())
        : _Drawn(
            const <FrameId, BitmapSurface>{},
            reference.copyWith(
              pictureSize: CanvasSize(width: info.width, height: info.height),
            ),
          );
  }

  /// The sound's clock for a movie the decoder has answered about: the
  /// project's rate, the audio speed's accumulated pull and the file's own
  /// rate — ONE answer for the door that places a movie and the verb that
  /// rasterizes one, which have to agree or a bake would land on different
  /// frames than the reference showed.
  MovieClock _movieClock(QaVideoInfo info) => movieClockFor(
    projectRate: _frameRate(),
    audioSpeed: _project.repository.requireProject().audioSpeed,
    movie: info,
  );

  /// The cels [rasterizeReferenceFrames] makes of [way]'s uses, each block
  /// of each planned from the file [opened] holds for it ([_plannedBlock]) —
  /// and a picture of a cel a block before it made is that cel, the bank
  /// being one, as the cels the uses shared were: each cel's pictures its
  /// own, a picture two uses show of it one, as an fx RASTERIZE keeps them
  /// (I-120-Q20).
  ///
  /// The bank keeps its cels' order: each in its place as the pictures it
  /// was shown as — the first with its name, each after it a tail of it
  /// ([tailedName], I-78-Q10 「갈라진 곳은 꼬리 번호」, as an fx RASTERIZE
  /// names its parted pictures) — or as it is, where no use shows it, as an
  /// fx RASTERIZE leaves a cel no use shows. A movie's one cel has no name,
  /// and neither have its pictures. A use that shows no file shows its cels
  /// as they are, a picture of their own: each stays itself, and the
  /// pictures the others take of it are all its tails (🗣️I-120-Q22).
  _FramedCels _framedCelsOf(
    ReferenceMoveCarried way,
    Map<String, _OpenFile> opened,
  ) {
    final made = <(FrameId, _ShownPicture), FrameId>{};
    final madeOf = <FrameId, List<Frame>>{};
    final kept = <FrameId>{};
    final bakes = <PlannedCelBake>[];
    final standing = <FrameId, TransformPose>{};
    final celAt = <Map<int, FrameId>>[];
    for (final (:use, track: _, :asShown) in way.uses) {
      final shows = <int, FrameId>{};
      final file = use.layer.mediaReference?.assetPath;
      for (final block in drawingBlocks(use.layer.timeline)) {
        if (file == null) {
          kept.add(block.frameId);
          continue;
        }
        final (:shown, :plan) = _plannedBlock(
          use,
          block,
          info: opened[file]!.info,
          asShown: asShown,
        );
        for (final MapEntry(key: position, value: exposure)
            in plan.layer.timeline.entries) {
          final picture = shown[position];
          final cel = made[(block.frameId, picture)] ??= exposure.frameId!;
          if (cel == exposure.frameId) {
            standing[cel] = picture.pose;
            (madeOf[block.frameId] ??= []).add(plan.layer.frameById(cel)!);
            bakes.add(plan.bakes.firstWhere((bake) => bake.frameId == cel));
          }
          for (var at = 0; at < exposure.length!; at += 1) {
            shows[block.startIndex + position + at] = cel;
          }
        }
      }
      celAt.add(shows);
    }
    final bank = {
      for (final letGo in way.uses)
        for (final cel in letGo.use.layer.frames) cel.id: cel,
    };
    final held = {for (final cel in bank.values) ?celNumberOf(cel.name)};
    return (
      frames: [
        for (final cel in bank.values) ...[
          if (kept.contains(cel.id) || !madeOf.containsKey(cel.id)) cel,
          for (final (index, picture) in (madeOf[cel.id] ?? []).indexed)
            picture.copyWith(
              name: index == 0 && !kept.contains(cel.id)
                  ? cel.name
                  : tailedName(held, cel.name),
            ),
        ],
      ],
      bakes: bakes,
      standing: standing,
      celAt: celAt,
    );
  }

  /// What [use] shows at each position of its [block] — the picture of its
  /// file there, the movie frame the sound's clock of [info] reads or a
  /// still cel's own, standing where the reference fx it wears stands it
  /// ([rowAsItWearsItsFile]) at that position where its cels take the
  /// picture as it shows it ([asShown]), else where its file is laid, the
  /// move its own transform's now — and the cels that makes: one wherever
  /// the picture or the move changes (「중복 접기」, the fold the placement
  /// window's bake uses).
  _PlannedBlock _plannedBlock(
    ReferenceUse use,
    TimelineDrawingBlock block, {
    required QaVideoInfo? info,
    required bool asShown,
  }) {
    final reference = rowAsItWearsItsFile(use.cut, use.layer).mediaReference!;
    final clock = info == null ? null : _movieClock(info);
    final still = use.layer.frameById(block.frameId)?.filePicture;
    final shown = [
      for (var position = 0; position < block.length; position += 1)
        (
          file: reference.assetPath,
          picture: switch (clock) {
            final clock? => clock.movieFrameAt(
              movieElapsedAt(reference, position),
            ),
            null => still!,
          },
          pose: asShown
              ? reference.poseAt(block.startIndex + position)
              : reference.laid,
        ),
    ];
    return (
      shown: shown,
      plan: planSequenceLayer(
        sourceFiles: List<String>.filled(shown.length, reference.assetPath),
        // A position is a cel of its own where the picture or the move
        // changes.
        frameFingerprints: shown,
        sourceFrameIndices: [for (final position in shown) position.picture],
        displayName: use.layer.name,
        cutId: use.cut.id,
        mint: const ImportIdMint.ofTheRun(),
        assetKind: info == null ? MediaAssetKind.image : MediaAssetKind.video,
        sourceFps: info?.fps,
      ),
    );
  }

  /// The structure a rasterize a position apiece lands as ONE undo step —
  /// every use's reference fx's move carried into its own transform where
  /// that carries it, as a still's is (F-374-Q3 · Q7 · Q10), the bank
  /// [cels] holds, each use's blocks parted where its pictures are
  /// ([timelineShowing] — the head keeps the memo and the marks), its kind
  /// the one its uses' lanes leave it ([kindShowingCelsAt]), and
  /// every reference let go of — through the edit funnels every transform
  /// and timeline change uses. The pixels follow it, as a landed import's
  /// do. Answers [layerId]'s row as it lands.
  Layer _letFramedReferencesGo(
    ReferenceMoveCarried way,
    _FramedCels cels,
    LayerId layerId,
  ) {
    final landed = <LayerId, Layer>{};
    _project.historyManager.runAsOneStep('Rasterize layer', () {
      _project.cutCommandCoordinator.carryReferenceMoves(way);
      final project = _project.repository.requireProject();
      Layer now(ReferenceUse use) =>
          _project.cutById(use.cut.id)!.layers.byId(use.layer.id)!;
      // Every use's exposure read before any lands: the first use's bank is
      // every use's — the timeline funnel mirrors it.
      final timelines = [
        for (final (index, letGo) in way.uses.indexed)
          timelineShowing(
            now(letGo.use),
            cels.celAt[index],
            cutDrawnFrameCount(project, letGo.use.cut.id) ??
                _project.cutById(letGo.use.cut.id)!.duration,
          ),
      ];
      for (final (index, letGo) in way.uses.indexed) {
        final use = letGo.use;
        final carried = now(use);
        // ⛔`plan.assets` is dropped: the pool entry is already there, and
        // it stays there — baking does not unregister a file.
        final rasterized = carried.copyWith(
          // 🗣️F-572-Q2 (유저 11-11): each use's lane, as a merge counts.
          kind: kindShowingCelsAt(carried.kind, cels.celAt),
          frames: cels.frames,
          timeline: timelines[index],
          mediaReference: null,
        );
        _project.historyManager.execute(
          UpdateLayerTimelineCommand(
            repository: _project.repository,
            before: carried,
            after: rasterized,
          ),
        );
        landed[use.layer.id] = rasterized;
      }
    });
    return landed[layerId]!;
  }

  /// One movie frame as a picture — the same read for the door that PLACES
  /// a movie baked and the verb that RASTERIZES one placed as a reference.
  /// A frame the decoder does not give throws as it is laid
  /// ([MovieFrameUnread]).
  Future<_BakePicture> _moviePicture(
    int token,
    QaVideoInfo info,
    PlannedCelBake bake,
  ) async => _pictureOf(
    MovieFramePicture(videoDecodeBackend, token, bake.sourceFrameIndex, info),
    owned: true,
  );

  /// The row a [spot] names, when it names one — frames let go of on a
  /// row are that row's cels.
  LayerId? _rowOf(ImportLayerSpot? spot) => spot?.celsOf;

  /// Bakes a landed import's cels and hands the session the row to stand
  /// on — the TAIL every picture door shares (a still or a GIF, a PDF's
  /// pages, a movie's frames). Cels that belong to a row ALREADY on the
  /// sheet ([rowId] — frames dropped on it, or a movie rasterized where it
  /// stands) are keyed under that row rather than under the [layer] that
  /// was only planned. A picture for each bake comes from
  /// [pictureOf], given the cut's canvas; it is rasterized there and
  /// donated through the ordinary cel path. [onProgress] counts every bake,
  /// made or not.
  ///
  /// Where each picture stands is [standing]'s — the placement's one rule,
  /// asked with the picture's own size ([_standingFor]).
  ///
  /// Each picture is a cel's that was made with the landing, which an undo
  /// takes with it — so it is put in the store, no step of its own — or,
  /// where the cel was there before, [lay]'s to put on it.
  ///
  /// The ones [made] already — a run's or an animation's, off the read it
  /// was folded by ([_readEach]) — land as they are, together
  /// ([landImportedCels]).
  ///
  /// With [onFailed], a bake that throws leaves its cel empty and is
  /// reported, and the rest go on: the structure is already committed, and
  /// a half-baked import is one the window would retry as a duplicate.
  /// Without it the throw is the caller's.
  ///
  /// Then [picturedPanels] — the panels the landed rows' 겸용 copies were
  /// born showing those pictures in — take them ([ImportLanded]): a still's
  /// and a PDF's. None where no copy is born showing a file — a run's row
  /// and a movie's show none in a cel — nor where the bake lands no row, as
  /// a rasterize does.
  ///
  /// ⛔ONE TAIL, FOUR DOORS. The still/GIF door and the PDF door each wrote
  /// it out — the cut, the loop, the row to stand on — the movie door was
  /// the third, and rasterizing a movie in place is the fourth.
  ///
  /// The pictures are made [atOnce] at a time and each laid as it is made
  /// — the walk every door that fans out takes ([eachAsItLands]): a run's
  /// files, each read on its own, [picturesAtOnce]; one where the pictures
  /// come off one reader (a movie's frames, a PDF's pages), not measured
  /// made together. 🗣️F-679 (유저 2026-12-09): 「셀로 래스터라이즈하는게
  /// 너무 오래걸리는데 빠르게 가능한가?」 — 🔬a run of 84 TGAs (1920×1080,
  /// test VM, Surface Pro 11) spent 7.7 s of its 9.2 s bake reading and
  /// decoding its pictures one after another. ↩️One picture at a time for
  /// every door. Without [onFailed] the first throw stops it, as the
  /// loop's did, after the pictures in hand.
  Future<void> _bakeLandedCels(
    CutId cutId,
    Layer layer,
    List<PlannedCelBake> bakes, {
    required LayerId? rowId,
    Map<LayerId, Map<FrameId, FrameId>> picturedPanels = const {},
    required _Standing standing,
    required Future<_BakePicture> Function(
      PlannedCelBake bake,
      CanvasSize canvas,
    )
    pictureOf,
    BitmapSurface? Function(PlannedCelBake bake)? made,
    void Function(int done, int total)? onProgress,
    void Function(PlannedCelBake bake)? onFailed,
    void Function(BrushFrameKey cel, BitmapSurface picture)? lay,
    int atOnce = 1,
  }) async {
    // 🚨THE SEAT FIRST, in the run that landed the step. An edit that seats
    // the user is looked at from the seat it gave, and its place settles a
    // microtask after it lands (`HistoryPlaces.stamp`): seated after the
    // bake's first wait, the step was made on the row before, and the first
    // undo walked there and took nothing back (12-10: a movie placed with
    // its sound, baked or not — the walk waits even with no cel to bake).
    _changes.refreshAfterCutCommand(preferredActiveLayerId: rowId ?? layer.id);
    // Pixels bake AFTER the structure exists: the keys resolve the owner
    // track through the inserted cut.
    final cut = _project.cutById(cutId);
    if (cut != null) {
      BrushFrameKey celOf(PlannedCelBake bake) => _project.brushFrameKeyForCut(
        cut,
        rowId ?? bake.layerId,
        PictureId.first(bake.frameId),
      );
      final toMake = _landTheMade(bakes, made, celOf);
      var done = bakes.length - toMake.length;
      if (done > 0) {
        onProgress?.call(done, bakes.length);
      }
      ({Object error, StackTrace stack})? thrown;
      await Turns(atOnce).eachAsItLands<PlannedCelBake, Object>(
        toMake,
        decoded: (bake) =>
            _bakePictureOrWhy(pictureOf(bake, cut.canvasSize)),
        landed: (bake, got) async {
          try {
            final surface = await _celOf(
              got,
              (size) => standing(bake, size, cut.canvasSize),
              cut.canvasSize,
            );
            (lay ?? _landInTheStore)(celOf(bake), surface);
          } on Object catch (error, stack) {
            if (onFailed == null) {
              thrown ??= (error: error, stack: stack);
              return true;
            }
            onFailed(bake);
          }
          done += 1;
          onProgress?.call(done, bakes.length);
          return false;
        },
        giveBack: _letGoOfUnlaid,
      );
      if (thrown case (:final error, :final stack)) {
        Error.throwWithStackTrace(error, stack);
      }
      _givePanelsTheirPictures(cut, picturedPanels);
    }
    _changes.notifyChanged();
  }

  /// How many pictures of a run are read at once ([_readEach]), and of the
  /// ones read again baked ([_bakeLandedCels]) — the machine's workers, at most
  /// [_picturesCeiling]. Settable for a measurement.
  ///
  /// 🔬F-679 (84 TGAs of 1920×1080, test VM on real workers, Surface Pro
  /// 11): the import took 7.1 s one at a time, 4.9 s two, 4.0 s four and
  /// 3.5 s eight. Each turn holds a decoded picture, so the ceiling is four:
  /// eight bought a tenth more for twice the pictures held.
  @visibleForTesting
  static int picturesAtOnce = workersFor(
    Platform.numberOfProcessors,
    ceiling: _picturesCeiling,
  );

  static const _picturesCeiling = 4;

  /// [making]'s picture, or why it was not made — answered rather than
  /// thrown, so it is said where the picture lands, in its turn.
  static Future<Object> _bakePictureOrWhy(Future<_BakePicture> making) async {
    try {
      return await making;
    } on Object catch (error, stack) {
      return _Unmade(error, stack);
    }
  }

  void _landInTheStore(BrushFrameKey cel, BitmapSurface surface) =>
      landImportedCel(_renderCaches.brushFrameStore, cel, surface);

  /// Lands those of [bakes] that are [made] already, together, and answers
  /// the ones still to make.
  List<PlannedCelBake> _landTheMade(
    List<PlannedCelBake> bakes,
    BitmapSurface? Function(PlannedCelBake bake)? made,
    BrushFrameKey Function(PlannedCelBake bake) celOf,
  ) {
    if (made == null) {
      return bakes;
    }
    final cels = <(BrushFrameKey, BitmapSurface)>[];
    final toMake = <PlannedCelBake>[];
    for (final bake in bakes) {
      if (made(bake) case final cel?) {
        cels.add((celOf(bake), cel));
      } else {
        toMake.add(bake);
      }
    }
    landImportedCels(_renderCaches.brushFrameStore, cels);
    return toMake;
  }

  /// The cel a bake [got], on a [canvas]: its picture laid where one of its
  /// size is [standing] — or what kept it from being made, thrown.
  static Future<BitmapSurface> _celOf(
    Object got,
    TransformPose Function(CanvasSize size) standing,
    CanvasSize canvas,
  ) async {
    if (got is _Unmade) {
      Error.throwWithStackTrace(got.error, got.stack);
    }
    final picture = got as _BakePicture;
    return _celLaid(picture, standing(picture.size), canvas);
  }

  /// A picture made after a bake stopped, let go of unlaid.
  static void _letGoOfUnlaid(Object made) {
    if (made case (picture: final CelPicture picture, owned: true, size: _)) {
      picture.dispose();
    }
  }

  /// The panels the landed rows' 겸용 copies were born showing their
  /// pictures in, by row ([ImportLanded.picturedPanels]), given them now
  /// [cut] holds them — the last of a landing's bake (🗣️I-120-Q29).
  void _givePanelsTheirPictures(
    Cut cut,
    Map<LayerId, Map<FrameId, FrameId>> picturedPanels,
  ) {
    for (final MapEntry(key: row, value: panels) in picturedPanels.entries) {
      givePanelsTheirPictures(
        project: _project,
        store: _renderCaches.brushFrameStore,
        row: (cut: cut, row: row),
        panels: panels,
      );
    }
  }

  /// [picture] laid on a [canvas]-sized cel where it stands at [pose]
  /// ([_laid]) — and let go of once laid when it was made for the laying
  /// ([_BakePicture.owned]). How an import bakes each picture, and how a
  /// reference row's pictures are laid again ([_picturesMade]).
  ///
  /// Whole, past the wall (F-374-Q8: 「참조 그림은 벽 밖까지 통째로」) — and
  /// a file baked as it lands is laid so too: placed and then rasterized it
  /// would be the very same picture.
  static Future<BitmapSurface> _celLaid(
    _BakePicture picture,
    TransformPose pose,
    CanvasSize canvas,
  ) async {
    try {
      return await layCelPicture(
        picture: picture.picture,
        canvas: canvas,
        placement: _laid(picture, pose),
        whole: true,
      );
    } finally {
      if (picture.owned) {
        picture.picture.dispose();
      }
    }
  }

  /// Where [picture]'s pixels lay when the picture stands at [pose]: the
  /// pose stands on the picture's own size, and its pixels may be drawn at
  /// another — a PDF page is rendered at the size it will stand at.
  static LayerPlacement _laid(_BakePicture picture, TransformPose pose) {
    final image = picture.picture;
    final size = picture.size;
    final onTheCanvas = picturePlacement(pose, size);
    if (image.width == size.width && image.height == size.height) {
      return onTheCanvas;
    }
    return onTheCanvas.compose(
      GuideTransform(
        size.width / image.width,
        0,
        0,
        size.height / image.height,
        0,
        0,
      ),
    );
  }

  /// A SOUND onto the track's SE rows ([ImportLanding.landSound]). The
  /// conform answers how long it is, and [inFrame]/[outFrame] trim it: the
  /// in point is how far into the file the block's sound starts, the span
  /// is the block's length. Returns false when the sound cannot be read or
  /// there is no cut to measure from.
  Future<bool> importSoundFile({
    required String path,
    required bool copyIntoProject,
    int inFrame = 0,
    int? outFrame,
    ImportLayerSpot? spot,

    /// Where [path] was cut from — see [importImageFile]'s.
    String? sourcePath,

    /// See [importImageFile]'s.
    void Function(double fraction)? onCarrying,

    /// See [importVideoFile]'s: the sound's conform reads the file.
    void Function(double fraction)? onReading,
  }) async {
    final gate = _landing.arriveOnSeRows(
      file: _toLand(path, sourcePath),
      spot: spot,
    );
    if (gate == null) {
      return false;
    }
    final source = _pool.importSoundOf(path);
    final peaks = await _conforms.ensurePeaksFor(
      source,
      onReading: onReading,
    );
    if (peaks == null) {
      return false;
    }
    final kept = KeptSpan(
      length: peaks.durationFrames(_frameRate()),
      inFrame: inFrame,
      outFrame: outFrame,
    );
    final assets = [
      importedMediaAsset(
        path: source,
        // A movie's sound comes from the MOVIE: one pool entry for the
        // pair, so a relink finds both (「리링크는 풀 항목이 하나라 둘 다
        // 한 번에 따라간다」).
        kind: mediaAssetKindForPath(source) ?? MediaAssetKind.audio,
        sourcePath: sourcePath,
        identity: readMediaIdentity(source),
        carried: copyIntoProject,
      ),
    ];
    await _pool.holdCarriedBytes(assets, onProgress: onCarrying);
    final landed = _landing.landSound(
      arrival: gate,
      offsetFrames: kept.first,
      lengthFrames: kept.count,
      assets: assets,
    );
    if (landed) {
      _changes.notifyChanged();
    }
    return landed;
  }

  /// [pageIndex] — a [page]-sized picture — rendered at the size [pose]
  /// stands it at: the vector source rasters ONCE, at the size it will live
  /// at, and no second resample makes it soft.
  static Future<_BakePicture> _renderedPage(
    ViewerDocument document,
    int pageIndex,
    CanvasSize page,
    TransformPose pose,
  ) async => (
    picture: EnginePicture(
      await document.renderPage(
        pageIndex,
        width: pagePixels(page.width * pose.scaleX.abs()),
        height: pagePixels(page.height * pose.scaleY.abs()),
      ),
    ),
    owned: true,
    size: page,
  );

  int _sequenceLength(Layer layer) {
    var end = 1;
    for (final entry in layer.timeline.entries) {
      final length = entry.value.length ?? 1;
      if (entry.key + length > end) {
        end = entry.key + length;
      }
    }
    return end;
  }
}
