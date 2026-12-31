// The door a TVPaint project comes in through — a .tvpp holds several
// cuts, so it arrives as a PROJECT rather than as an import into the one
// on screen.
//
// Its own object since round 8 (G4-2, 2026-09-08). It is the file door
// that did not leave with the others in G1: the image/PSD/PDF doors
// ([ProjectImportDoors]), the delivery folder's (gone with H93) and the
// .anicel ([ProjectFileDoor]) all moved out then, and this one stayed
// behind as the longest member on the session.

import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/each_as_it_lands.dart';
import '../../core/on_a_worker.dart';
import '../../core/path_names.dart' show folderOfPath;
import '../../core/progress_share.dart';
import '../../core/turns.dart';
import '../../core/worker_count.dart';
import '../../models/app_frame_grid_settings.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../models/cel_pictures.dart';
import '../../models/cut.dart';
import '../../models/cut_camera.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/media_asset.dart' show normalizedMediaPath;
import '../../models/import/tvpp_convert.dart';
import '../../models/import/tvpp_parse.dart';
import '../../models/project.dart';
import '../../models/project_id.dart';
import '../../models/track.dart';
import '../../models/track_id.dart';
import '../../models/track_se_migration.dart';
import '../../services/diagnostics/memory_black_box.dart';
import '../../services/import/media_import_planner.dart';
import '../../services/import/picture_print.dart';
import '../../services/import/raster_cel_import.dart';
import '../../services/import/tvp_import_planner.dart';
import '../../services/import/tvp_typed_names.dart';
import '../../services/import/tile_cutter.dart';
import '../../services/import/tvpp_raster_decoder.dart';
import '../../services/layer_pose_matrix.dart' show LayerPlacement;
import '../../services/media/files_under.dart';
import '../../services/media/media_moves.dart' show projectWithMediaMoved;
import '../../services/media/media_relink_matcher.dart';
import '../../services/persistence/brush_drawing_binary_codec.dart'
    show AnicelLaidCel, freeLaidCel;
import '../../services/persistence/folder_grant.dart'
    show FolderPicker, MadeReport, MaterializeCancelled, WaitReport;
import '../../services/persistence/provider_documents.dart'
    show ProviderDocuments;
import '../text/place_lines.dart' show drawingNoticesSaid;
import 'media_pool.dart';
import 'project_file.dart';
import 'project_file_door.dart';
import 'render_caches.dart';
import 'session_roles.dart';
import '../../models/import/import_warning.dart';

/// A cel cut into its tiles on its worker, and the print of the pixels it
/// was cut from ([TvppImportDoor.decodeEach]'s `printed`).
typedef PrintedCel = ({AnicelLaidCel cel, PicturePrint print});

bool _printsNone(int index) => false;

/// The TVPaint project door.
class TvppImportDoor {
  TvppImportDoor({
    required ProjectAccess project,
    required ChangeSink changes,
    required RenderCaches renderCaches,
    required ProjectFile file,
    required ProjectFileDoor projectDoor,
    required MediaPool mediaPool,
  }) : _project = project,
       _changes = changes,
       _renderCaches = renderCaches,
       _file = file,
       _projectDoor = projectDoor,
       _mediaPool = mediaPool;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final RenderCaches _renderCaches;
  final ProjectFile _file;
  final ProjectFileDoor _projectDoor;
  final MediaPool _mediaPool;

  /// Every cel of [work] decoded on workers, [atOnce] at a time, and
  /// handed to [landed] as its worker answers: its record cut into the
  /// tiles its [CelLay] lays it on, or the exception that says why it
  /// would not decode. The import's whole cost (zlib + PackBits per cel;
  /// on 288 about 30s single-threaded), and it is pure, so it fans out.
  ///
  /// 🚨A CEL LANDS AS ITS WORKER ANSWERS (card F-608 ③). ↩️Till 2026-11-16
  /// the work went in WAVES the size of the pool, and a wave landed when
  /// its slowest cel was done: the open showed no percent till the first
  /// wave was. A worker free now takes the next cel ([Turns]).
  ///
  /// A cel's record comes from [windowOf] as its turn begins, so no more
  /// records are held than there are turns. [stopped] is asked as a cel
  /// lands — a stop is honoured after the cel in hand — and once it says
  /// so no more is read, and what a worker still hands back is given back
  /// unlaid.
  ///
  /// 🚨A PICTURE THAT SHOWS THE ONE BEFORE READS AFTER IT (card F-621 ②):
  /// a tile may be the picture before's ([TvppMakeup]). Every cel is tried
  /// on its own first, so a layer whose pictures stand alone — every layer
  /// measured before 2026-11-19 — fans out as it did; a cel that cannot is
  /// read again once they all were, its stream's pictures over one another
  /// from the last one that stood alone, streams side by side
  /// ([_Decoding.inOrder]). A worker is sent a record, or what a picture is
  /// made of, never a picture's pixels.
  ///
  /// A cel [printed] names lands with the print of its pixels, folded on
  /// its worker as they are cut ([PrintedCel]).
  @visibleForTesting
  static Future<void> decodeEach(
    List<(TvpImportPlan, Cut, PlannedCelBake, TvppSlot)> work, {
    required int atOnce,
    required Future<Uint8List> Function(TvppSlot slot) windowOf,
    required Future<void> Function(int index, CelLay lay, Object decoded)
    landed,
    required bool Function() stopped,
    bool Function(int index) printed = _printsNone,
  }) async {
    final decoding = _Decoding(
      Turns(atOnce),
      windowOf: windowOf,
      landed: landed,
      stopped: stopped,
      printed: printed,
    );
    await decoding.alone([
      for (final (index, (_, cut, _, slot)) in work.indexed)
        if (celLayOf(
              picture: cut.canvasSize,
              canvas: cut.canvasSize,
              placement: const LayerPlacement.identity(),
            )
            case final lay?)
          (index: index, slot: slot, lay: lay),
    ]);
    await Future.wait([
      for (final run in decoding.runsInOrder()) decoding.inOrder(run),
    ]);
  }

  /// One record decoded on a worker isolate of its own, and cut there into
  /// the tiles [lay] lays it on — the road every picture a file holds is
  /// cut by (`cutFileInWorker`).
  ///
  /// 🚨ITS OWN FUNCTION, so the worker is built where nothing but its
  /// inputs is in scope. `Isolate.run` copies the closure's whole context
  /// chain, not only the names the closure reads. Until 2026-09-16 the
  /// closure was built inside the wave's loop: it read four values, yet
  /// its chain held the wave and every window in it, so each cel's message
  /// carried the other workers' records and every plan and cut the wave
  /// held. Measured by putting an object no message may carry in a slot no
  /// worker read: the send refused, JIT and AOT alike. The arguments are
  /// the only way in, and `a_cel_worker_is_sent_only_its_own_record_test`
  /// fails the moment anything else rides along.
  static Future<Object> _decodeOnWorker(
    Uint8List window, {
    required TvppSlot slot,
    required CelLay lay,
    required bool printed,
  }) {
    final windowSlot = _inTheWindow(slot);
    final size = lay.picture;
    final layout = lay.layout;
    final cut = tileCutOf(lay.cut);
    final into = printed ? _printedInto : _cutInto;
    return onAWorker<Object>(
      () => into(
        layout,
        cut,
        size.width,
        (row) => readTvppPicture(
          recordBytes: window,
          slot: windowSlot,
          size: size,
          row: row,
        ),
      ),
    );
  }

  /// The picture [sources] make, cut on a worker into the tiles [lay] lays
  /// it on as [_decodeOnWorker] cuts a record's — no record read again
  /// ([TvppTileSources.read]). Its own function for the same reason.
  static Future<Object> _drawOnWorker(
    TvppTileSources sources, {
    required CelLay lay,
    required bool printed,
  }) {
    final size = lay.picture;
    final layout = lay.layout;
    final cut = tileCutOf(lay.cut);
    final into = printed ? _printedInto : _cutInto;
    return onAWorker<Object>(
      () => into(
        layout,
        cut,
        size.width,
        (row) => sources.read(size: size, row: row),
      ),
    );
  }

  /// What the record in [window] is made of on its own, no pixel of it made
  /// ([TvppMakeup.of]) — or why it will not read. Its own function for the
  /// same reason as [_decodeOnWorker].
  static Future<Object> _makeupOnWorker(
    Uint8List window, {
    required TvppSlot slot,
    required CanvasSize size,
  }) {
    final windowSlot = _inTheWindow(slot);
    return onAWorker<Object>(() {
      try {
        return TvppMakeup.of(recordBytes: window, slot: windowSlot, size: size);
      } on TvppRasterDecodeException catch (error) {
        return error;
      }
    });
  }

  /// [slot] as its window holds it: the record's offsets count from the
  /// record, so a window rebased to zero is the same input by a different
  /// name. ⛔No [TvppSlot.before] — that is every picture before it, and a
  /// worker is sent its own.
  static TvppSlot _inTheWindow(TvppSlot slot) => TvppSlot(
    kind: slot.kind,
    chunkOffset: 0,
    chunkLength: slot.chunkLength,
    compressed: slot.compressed,
    v10WholeCanvas: slot.v10WholeCanvas,
  );

  /// The rows [feed] hands on cut into [layout]'s tiles — or the exception
  /// that says why the record would not decode.
  static Object _cutInto(
    CelLayout layout,
    TileCut cut,
    int width,
    void Function(RowSink row) feed,
  ) {
    try {
      return laidCelOf(layout, TileCutter.cutting(cut, width, feed));
    } on TvppRasterDecodeException catch (error) {
      return error;
    }
  }

  /// [_cutInto], and the print of the rows as they went by ([PrintedCel]).
  static Object _printedInto(
    CelLayout layout,
    TileCut cut,
    int width,
    void Function(RowSink row) feed,
  ) {
    final printer = PicturePrinter();
    final decoded = _cutInto(
      layout,
      cut,
      width,
      (row) => feed((y, rgba) {
        printer.add(y, rgba);
        row(y, rgba);
      }),
    );
    return decoded is AnicelLaidCel
        ? (cel: decoded, print: printer.print)
        : decoded;
  }

  /// Lands one decoded cel — or answers why it could not be landed, to be
  /// said once the cel's name is settled ([_bakeEveryCel]).
  ///
  /// A blank instance (빈 셀) decodes to zero tiles: the cel stays, its
  /// pixels stay absent — the same shape the drawing store gives an empty
  /// cel.
  Future<String?> _landCel(
    Object decoded, {
    required CelLay lay,
    required Cut cut,
    required PlannedCelBake bake,
  }) async {
    if (decoded is TvppRasterDecodeException) {
      return '$decoded';
    }
    final laid = decoded as AnicelLaidCel;
    if (laid.tiles.isEmpty) {
      return null;
    }
    landImportedCel(
      _renderCaches.brushFrameStore,
      _project.brushFrameKeyForCut(
        cut,
        bake.layerId,
        PictureId.first(bake.frameId),
      ),
      await layCut(lay, laid),
    );
    return null;
  }

  /// Every cel this import has to bake, paired with the cut it landed in
  /// and the slot its bytes live in. A plan whose cut did not land, or a
  /// bake whose slot is missing, simply has no work.
  List<(TvpImportPlan, Cut, PlannedCelBake, TvppSlot)> _tvppBakeWork(
    List<(TvpImportPlan, Map<String, TvppSlot>)> plans,
  ) {
    final work = <(TvpImportPlan, Cut, PlannedCelBake, TvppSlot)>[];
    for (final (plan, slotsByFile) in plans) {
      final bakedCut = _project.cutById(plan.cut.id);
      if (bakedCut == null) {
        continue;
      }
      for (final bake in plan.bakes) {
        final slot = slotsByFile[bake.sourceFile];
        if (slot != null) {
          work.add((plan, bakedCut, bake, slot));
        }
      }
    }
    return work;
  }

  /// Bakes every cel of [read] into THIS session — the session born for it
  /// (`OpenProjects.prepare(read.project)`), and no other: a .tvpp opens AS
  /// A PROJECT of its own (I-7, and the user's rule — a .tvpp holds several
  /// cuts), so its cuts are this session's from birth, and what is left is
  /// their pictures, their sounds, and the word that nothing on disk holds
  /// any of it. See [ProjectFileRead] for the replace this used to be.
  ///
  /// The result is a NEW UNSAVED project (no [ProjectFile.path]); the first
  /// save asks where the .anicel goes. Answers the accumulated warnings.
  ///
  /// A stop [isCancelled] reports is honoured after the cel in hand
  /// ([MaterializeCancelled]): the session is in no tab yet, so the door
  /// drops it and the app is where it was.
  Future<List<ImportWarning>> bake(
    TvppProjectRead read, {
    void Function(double fraction)? onProgress,
    bool Function()? isCancelled,
  }) async {
    assert(
      _file.path == null && !_project.historyManager.canUndo,
      'a .tvpp bakes only into the session born for it — see '
      'TvppProjectRead',
    );
    // The other candidate for last-thing-the-app-ever-did: decoding a
    // whole TVPaint project holds every cel it builds.
    return MemoryBlackBox.during('tvpp-import', () async {
      final warnings = [...read._warnings];
      await _bakeEveryCel(
        read,
        warnings: warnings,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      _registerSounds(read._audioPaths, warnings: warnings);
      _projectDoor.warmAudioConforms();
      unawaited(_mediaPool.refreshMediaExistence());
      // A conversion is unsaved by definition — nothing on disk holds it.
      _file.markDirty();
      _changes.warmActiveCut();
      _changes.notifyChanged();
      return warnings;
    });
  }

  /// Every cel [read] planned, decoded out of its file and baked into the
  /// drawings' store; what would not decode joins [warnings].
  ///
  /// Decoding is the import's whole cost and it is pure, so it fans out
  /// over worker isolates ([decodeEach]); the bake stays here — it needs
  /// the UI thread and is cheap next to the decode.
  Future<void> _bakeEveryCel(
    TvppProjectRead read, {
    required List<ImportWarning> warnings,
    void Function(double fraction)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final work = _tvppBakeWork(read._plans);
    final pictures = {
      for (final (plan, _) in read._plans)
        plan.cut.id: TvpPicturesOfTypedNames(plan.typedNames),
    };
    var bakedSoFar = 0;
    // 🚨READ BY OFFSET, ONE SLOT AT A TIME.
    //
    // A slot knows where its record is, so the decode never needs the
    // file resident — the reader seeks, takes that record, and nothing
    // else is held. Two costs went with the old shape of handing the
    // whole `Uint8List` around:
    //
    // - `Isolate.run` COPIES what its closure captures, so capturing the
    //   file gave every worker its own copy: a pool of eight meant eight
    //   whole projects at once, on top of the original and everything the
    //   import had already built;
    // - and the file stayed reachable for the WHOLE import, which on a
    //   200MB project is 200MB held for minutes beside the cels being
    //   made.
    //
    // Both scale with the FILE rather than with the work, which on a
    // phone is the allocation that gets the app killed.
    final source = read._source;
    final reader = await File(source.path).open();
    // One read at a time: a seek and a read are two steps, and a turn that
    // came between them would read another cel's record.
    final reading = Turns(1);
    final notices = <DrawingNotice>[];
    try {
      await decodeEach(
        work,
        atOnce: workersFor(Platform.numberOfProcessors, ceiling: 8),
        windowOf: (slot) => reading.run(() async {
          await reader.setPosition(slot.chunkOffset);
          return reader.read(slot.chunkLength);
        }),
        landed: (index, lay, decoded) async {
          final (_, bakedCut, bake, _) = work[index];
          final own = _ownPictureOf(decoded, bake, pictures[bake.cutId]!);
          final why = own == null
              ? null
              : await _landCel(own, lay: lay, cut: bakedCut, bake: bake);
          if (why != null) {
            notices.add(
              DrawingNotice(
                layerId: bake.layerId,
                frameId: bake.frameId,
                warning: ImportWarning.celUnreadable(bake.sourceFile, why),
                namedBy: 'file',
              ),
            );
          }
          bakedSoFar += 1;
          onProgress?.call(bakedSoFar / work.length);
        },
        stopped: () => isCancelled?.call() ?? false,
        printed: (index) {
          final (_, _, bake, _) = work[index];
          return pictures[bake.cutId]!.prints(bake.frameId);
        },
      );
      MaterializeCancelled.throwIf(isCancelled);
      _settleTypedNames(pictures);
      // Each drawing that would not read, said by the place the timeline
      // shows it at ([drawingNoticesSaid]).
      // 🗣️Card a-tvpaint-picture-that-will-not-read-is-named-by-an-inner-key
      // (관제 2026-12-01: 「이름은 유저가 타임라인에서 보는 말(레이어 이름 ·
      // 셀 이름 또는 프레임)로」). ↩️A drawing that would not read was said
      // by the bake's key into the file, `tvpp:<layer>:<stream>:<slot>` —
      // no word the timeline shows.
      // ⚠️AFTER [_settleTypedNames]: a drawing with no picture has none to
      // be another drawing of its name by, so the settle gives it the next
      // number its row wears nowhere — named as it landed, the notice would
      // send the person to a cel of another picture.
      warnings.addAll(
        drawingNoticesSaid(
          _project.repository.requireProject(),
          notices,
          framePlace: _project.framePlaceLabel,
        ),
      );
    } finally {
      await reader.close();
      // The staged copy outlives the decode now, because the decode
      // reads FROM it. It was deleted the moment the bytes were in hand
      // back when the whole file was held in memory.
      unawaited(FolderPicker.letGoOfStagedCopy(source));
    }
  }

  /// What [bake]'s drawing lands of [decoded]: the cel it was cut into, or
  /// why it would not decode — or null where its print says another drawing
  /// of its name was read with its picture first. It IS that drawing
  /// ([TvpPicturesOfTypedNames.settled]), and its tiles are given back.
  static Object? _ownPictureOf(
    Object decoded,
    PlannedCelBake bake,
    TvpPicturesOfTypedNames pictures,
  ) {
    if (decoded is! PrintedCel) {
      return decoded;
    }
    if (pictures.landsFirst(bake.frameId, decoded.print)) {
      return decoded.cel;
    }
    freeLaidCel(decoded.cel);
    return null;
  }

  /// Each cut's rows that name drawings alike made cels of the pictures the
  /// bake read ([TvpPicturesOfTypedNames.settled]), each cel's picture
  /// under its own key — one write of the cut's rows, not an edit: the
  /// session is in no tab yet and holds nothing to undo.
  void _settleTypedNames(Map<CutId, TvpPicturesOfTypedNames> pictures) {
    final store = _renderCaches.brushFrameStore;
    for (final MapEntry(key: cutId, value: ofTheCut) in pictures.entries) {
      final cut = _project.cutById(cutId);
      if (cut == null || ofTheCut.namesNoneAlike) {
        continue;
      }
      final layers = <Layer>[];
      final moves = <(BrushFrameKey, BrushFrameKey)>[];
      for (final layer in cut.layers) {
        final settled = ofTheCut.settled(layer);
        layers.add(settled.layer);
        for (final (from, to) in settled.moves) {
          for (final picture in picturesOfCelOn(layer, from)) {
            moves.add((
              _project.brushFrameKeyForCut(cut, layer.id, picture),
              _project.brushFrameKeyForCut(cut, layer.id, picture.of(to)),
            ));
          }
        }
      }
      store.rekeyFrames(moves).forGood();
      _project.repository.setCutLayers(cutId: cutId, layers: layers);
    }
  }

  /// The sounds the file's clips play become pool assets, so relink and
  /// existence checks see them — registered as the file's, not as an edit
  /// to undo; a missing file surfaces as a warning, not a crash.
  void _registerSounds(
    Set<String> audioPaths, {
    required List<ImportWarning> warnings,
  }) {
    if (audioPaths.isEmpty) {
      return;
    }
    unawaited(_mediaPool.addMediaAssets(audioPaths.toList()));
    _project.historyManager.clear();
    for (final path in audioPaths) {
      if (!File(path).existsSync()) {
        warnings.add(
          ImportWarning(
            'soundMissing',
            'The sound file is not at this address: {path}',
            {'path': path},
          ),
        );
      }
    }
  }
}

/// One bake's decode under way ([TvppImportDoor.decodeEach]): the turns
/// its workers take, where its records come from and its cels land — and
/// the cels that read after the picture before, kept for their turn.
class _Decoding {
  _Decoding(
    this.turns, {
    required this.windowOf,
    required this.landed,
    required this.stopped,
    required this.printed,
  });

  final Turns turns;
  final Future<Uint8List> Function(TvppSlot slot) windowOf;
  final Future<void> Function(int index, CelLay lay, Object decoded) landed;
  final bool Function() stopped;

  /// Whether cel `index` lands with its print ([PrintedCel]).
  final bool Function(int index) printed;

  /// A stop was asked for: no more is read, and what a worker still hands
  /// back is given back unlaid.
  var _halted = false;

  /// The cels whose pictures show the picture before's tiles, by slot.
  final _afterTheOneBefore = <TvppSlot, ({int index, CelLay lay})>{};

  /// Each of [cels] — cel `index`, `slot`'s picture — read on its own and
  /// landed as its worker answers ([EachAsItLands]), or kept to read after
  /// the picture before ([inOrder]).
  Future<void> alone(
    List<({int index, TvppSlot slot, CelLay lay})> cels,
  ) async {
    _halted = await turns.eachAsItLands(
      cels,
      decoded: (cel) async => TvppImportDoor._decodeOnWorker(
        await windowOf(cel.slot),
        slot: cel.slot,
        lay: cel.lay,
        printed: printed(cel.index),
      ),
      landed: (cel, decoded) async {
        if (decoded is TvppNeedsThePictureBefore) {
          _afterTheOneBefore[cel.slot] = (index: cel.index, lay: cel.lay);
        } else {
          await landed(cel.index, cel.lay, decoded);
        }
        return stopped();
      },
      giveBack: _giveBack,
    );
  }

  /// The kept cels as the runs their streams hold them in, first to last:
  /// a run starts after a picture that stood alone — or at none, a
  /// stream's first — and goes on while each is the next one's
  /// [TvppSlot.before].
  List<List<TvppSlot>> runsInOrder() {
    final kept = _afterTheOneBefore.keys.toSet();
    final next = <TvppSlot, TvppSlot>{
      for (final slot in kept)
        if (slot.before case final before? when kept.contains(before))
          before: slot,
    };
    return [
      for (final slot in kept)
        if (!kept.contains(slot.before))
          [for (TvppSlot? at = slot; at != null; at = next[at]) at],
    ];
  }

  /// [run]'s pictures, each over the one before: what each is made of on
  /// its own — and the picture's before the run, which stood alone — worked
  /// out beside the others ([_makeAhead]), laid over the one before one
  /// after another here ([_over]), and each picture drawn from that beside
  /// the others, landed as its worker answers. Where there is no picture
  /// before, or a picture will not read, the run's cels from there on land
  /// the error that says so.
  ///
  /// ⚡ONLY THE PICTURE BEFORE IS LAID IN ORDER ([TvppMakeup]; bake card
  /// tvpp-bake-waits-on-the-isolate-that-hands-out-records). ↩️2026-11-19 a
  /// step of the run read the picture over the one before, pixels and all,
  /// on a worker — 63–69 ms a step, in order (2026-11-20, the user's file
  /// on the Surface, in a measurement window). ↩️Its first cut in two read
  /// the record again to draw the picture over the one before: the bake no
  /// shorter, its turns all busy, a draw 145–193 ms.
  ///
  /// 🚨NO FURTHER AHEAD THAN THERE ARE TURNS: a picture's makeup waiting to
  /// be laid, and a picture waiting for its worker with what it is made of,
  /// each hold a record's worth — no more of either than there are turns
  /// (card F-608 ③).
  Future<void> inOrder(List<TvppSlot> run) async {
    final first = run.first.before;
    final pictures = [?first, ...run];
    final size = _afterTheOneBefore[run.first]!.lay.picture;
    final made = <Future<Object?>>[];
    final drawn = <Future<void>>[];
    TvppTileSources? before;
    for (final (i, picture) in pictures.indexed) {
      _makeAhead(pictures, made, size, upTo: i + turns.atOnce);
      final shown = _over(await made[i], before);
      if (_halted) {
        break;
      }
      before = shown is TvppTileSources ? shown : null;
      final kept = _afterTheOneBefore[picture];
      if (kept == null) {
        // The picture before the run: it stood alone and has landed.
        continue;
      }
      final (:index, :lay) = kept;
      drawn.add(
        turns.run(() async {
          if (_halted) {
            return;
          }
          final decoded = shown is TvppTileSources
              ? await TvppImportDoor._drawOnWorker(
                  shown,
                  lay: lay,
                  printed: printed(index),
                )
              : shown ?? const TvppNeedsThePictureBefore();
          await _land(index, lay, decoded);
        }),
      );
      if (drawn.length > turns.atOnce) {
        await drawn[drawn.length - 1 - turns.atOnce];
      }
    }
    await Future.wait([...drawn, ...made]);
  }

  /// [made] grown to the makeups of [pictures]' first [upTo] + 1, each
  /// worked out in its turn.
  void _makeAhead(
    List<TvppSlot> pictures,
    List<Future<Object?>> made,
    CanvasSize size, {
    required int upTo,
  }) {
    while (made.length <= upTo && made.length < pictures.length) {
      final picture = pictures[made.length];
      made.add(turns.run(() => _makeup(picture, size)));
    }
  }

  /// What [slot]'s picture is made of on its own, or why it will not read
  /// — null once a stop was asked for, when no more is read.
  Future<Object?> _makeup(TvppSlot slot, CanvasSize size) async {
    if (_halted) {
      return null;
    }
    return TvppImportDoor._makeupOnWorker(
      await windowOf(slot),
      slot: slot,
      size: size,
    );
  }

  /// What [made]'s picture is made of over [before] — null for a hold over
  /// none — or why it will not read, nor show a picture before there is
  /// not.
  static Object? _over(Object? made, TvppTileSources? before) {
    if (made is! TvppMakeup) {
      return made;
    }
    try {
      return made.over(before);
    } on TvppNeedsThePictureBefore catch (error) {
      return error;
    }
  }

  Future<void> _land(int index, CelLay lay, Object decoded) async {
    if (_halted) {
      _giveBack(decoded);
      return;
    }
    await landed(index, lay, decoded);
    _halted = stopped();
  }

  /// The blocks of a cel decoded and never laid, given back.
  static void _giveBack(Object decoded) {
    if (decoded is AnicelLaidCel) {
      freeLaidCel(decoded);
    } else if (decoded is PrintedCel) {
      freeLaidCel(decoded.cel);
    }
  }
}

/// A .tvpp as READ and converted — the project it becomes and every cel
/// still to be baked out of it — before any session holds it.
///
/// A .tvpp opens the way a .anicel does ([ProjectFileRead]): read first,
/// then the session is born with [project], and [TvppImportDoor.bake] fills
/// in the pictures. Nothing is replaced, so nothing is reset.
class TvppProjectRead {
  TvppProjectRead._({
    required this.project,
    required List<(TvpImportPlan, Map<String, TvppSlot>)> plans,
    required ({String path, bool staged}) source,
    required List<ImportWarning> warnings,
    required Set<String> audioPaths,
  }) : _plans = plans,
       _source = source,
       _warnings = warnings,
       _audioPaths = audioPaths;

  /// The project the file becomes — every clip a cut, the timeline,
  /// folders, marks, camera and sound straight out of the file.
  final Project project;

  final List<(TvpImportPlan, Map<String, TvppSlot>)> _plans;

  /// The bytes the cels are baked from — a staged copy the bake deletes
  /// when it is done with it.
  final ({String path, bool staged}) _source;
  final List<ImportWarning> _warnings;
  final Set<String> _audioPaths;
}

/// Reads the TVPaint project at [tvppPath] and converts it into the project
/// it opens as — or null when it is not readable as one ([TvppProjectRead]).
///
/// [onRead] is told how far the read is, as its 0–1: how much of the file is
/// in for the first half ([FolderPicker.readOpenedFileInto]), and how many
/// of its clips are made for the second — 🗣️the percent follows the work
/// (F-615), and making a 1.5 GB project's twelve clips is as long as
/// reading it in (1.6 s against 1.5 s, 서피스 11-19).
///
/// The bytes come in under the wait for the file: a file still in the
/// cloud comes down INSIDE this read, so this read is what the wait's line
/// has to watch (F-608 ①). They come in on a worker, and the structure is
/// made of them there ([_structureOf]) — ⛔so the whole-file bytes never
/// stand on this isolate, and are gone with the worker the moment the
/// structure is out of them. Everything after reads the file by OFFSET: a
/// slot knows where its record is, so the long half of an import (decoding
/// every cel) never needs the file resident.
Future<TvppProjectRead?> readTvppProject({
  required String tvppPath,
  WaitReport? onWaiting,
  bool Function()? isCancelled,
  void Function(double fraction)? onRead,
}) async {
  // A read failure THROWS (FileSystemException, out of the
  // materializer) and only a parse failure answers null — the door
  // used to show 「읽을 수 없는 파일」 for both, which sent the user
  // chasing a format problem when the real one was access (실측
  // 08-26: Drive on iPhone). Same materializer as the .anicel open;
  // the staged copy is read-and-discard here.
  final read = await FolderPicker.readOpenedFileInto(
    tvppPath,
    then: _structureOf,
    onWaiting: onWaiting,
    isCancelled: isCancelled,
    onRead: (fraction) => onRead?.call(runShare(fraction, from: 0, to: 0.5)),
    onMade: (fraction) => onRead?.call(runShare(fraction, from: 0.5, to: 1)),
  );
  final source = (path: read.path, staged: read.staged);
  final structure = read.made;
  if (structure == null) {
    unawaited(FolderPicker.letGoOfStagedCopy(source));
    return null;
  }
  final parsed = structure.parsed;
  final warnings = _readWarnings(parsed, staged: source.staged);
  final plans = _planTvppClips(structure.clips, warnings: warnings);
  // ⛔EQUIVALENT to the parser's own refusal today: a structure with no
  // clip header does not parse at all, so `plans` is empty only when
  // `parsed.clips` is — and mutating this away leaves the suite green
  // (2026-09-05). Kept because it is the statement of the door's
  // contract: opening an EMPTY project is worse than not opening.
  if (plans.isEmpty) {
    return null;
  }
  final sounds = {
    for (final clip in parsed.clips)
      for (final track in clip.audioTracks) track.filePath,
  };
  final found = source.staged
      ? const <String, String>{}
      : await _soundsBesideTheFile(sounds, tvppPath);
  return TvppProjectRead._(
    project: projectWithMediaMoved(_projectOf(tvppPath, parsed, plans), found),
    plans: plans,
    source: source,
    warnings: warnings,
    audioPaths: {
      for (final path in sounds) found[normalizedMediaPath(path)] ?? path,
    },
  );
}

/// The sounds of [recorded] that are not where the file says, found under
/// the folder of the .tvpp at [tvppPath] by the relink's own rule
/// ([planMediaRelink]: by name, split by tail, taken only where that
/// forces one) — each one's path as recorded, in the pool's spelling, to
/// where it is.
///
/// 🗣️F-621 ① (유저 2026-11-19: 「사운드파일 해당 위치에 있었는데 인식안됨」 ·
/// 「tvp임포트에서 상대경로로 파일 찾는게 가능하려나? … 쉽게 가능하면하고」):
/// a .tvpp records a sound's absolute path and no other, and Google Drive
/// names its root 「My Drive」 on one machine and 「マイドライブ」 on another
/// — the user's sounds stood beside the file, under a root this machine
/// does not have. A .anicel looks beside itself by the relative path it
/// records (`AnicelFileService`); a .tvpp records none, so the folder
/// is walked for it. 🔬The user's folder on the Surface: 360 files, 0.4 s.
///
/// A staged copy's folder is not the file's ([FolderPicker]), so it is not
/// walked.
Future<Map<String, String>> _soundsBesideTheFile(
  Set<String> recorded,
  String tvppPath,
) async {
  final missing = [
    for (final path in recorded)
      if (!await File(path).exists()) path,
  ];
  if (missing.isEmpty) {
    return const {};
  }
  return planMediaRelink(
    missingPaths: missing,
    candidatePaths: await filesUnder(folderOfPath(tvppPath)),
  ).matched;
}

/// What the read of [parsed] has to say: the parser's warnings, and — when
/// the file was read out of a [staged] copy — that it was.
List<ImportWarning> _readWarnings(
  TvppParseResult parsed, {
  required bool staged,
}) => [
  ...parsed.warnings,
  // The last resort fired. Said out loud on purpose (유저 2026-08-27:
  // 「최후 수단이 발동됐다는 걸 표시해줬으면」): the wait is supposed to
  // make this road unreachable, so a build that still takes it should
  // be visible rather than quietly slower — and if it never appears
  // in the field, the road comes out.
  if (staged)
    const ImportWarning(
      'stagedCopy',
      'Opened through a temporary copy because the file could not be '
      'read in place — please report seeing this.',
    ),
];

/// The project the .tvpp at [tvppPath] becomes — every clip of [parsed] a
/// cut, as [plans] made them, under the file's own name.
Project _projectOf(
  String tvppPath,
  TvppParseResult parsed,
  List<(TvpImportPlan, Map<String, TvppSlot>)> plans,
) {
  // The .tvpp becomes the WHOLE project, so its shooting frame does
  // too — fitting a 960×430 layout camera into our 16:9 default framed
  // wider than TVPaint did (288, hands-on).
  final cameraSize =
      parsed.projectCameraWidth != null && parsed.projectCameraHeight != null
      ? CanvasSize(
          width: parsed.projectCameraWidth!,
          height: parsed.projectCameraHeight!,
        )
      : defaultProjectCameraSize;
  // By the provider's name for a document (PICK-7): its URI's last
  // segment is an id.
  final name = ProviderDocuments.nameOf(
    tvppPath,
  ).replaceAll(RegExp(r'\.tvpp$', caseSensitive: false), '');
  // The planner still emits each clip's sound as a per-cut SE row (the
  // shape TVPaint stores); SE rows LIVE on the track's global axis now, so
  // the lift promotes them — the one the .clip door's cuts go through too.
  final lifted = liftCutSeLayersToTrack(
    const TrackId('default-track'),
    [for (final (plan, _) in plans) plan.cut],
  );
  return Project(
    id: ProjectId('tvpp-${DateTime.now().toUtc().millisecondsSinceEpoch}'),
    name: name,
    createdAt: DateTime.now().toUtc(),
    cameraSize: cameraSize,
    tracks: [
      Track(
        id: const TrackId('default-track'),
        name: 'Track 1',
        cuts: lifted.cuts,
        seLayers: lifted.seLayers,
      ),
    ],
    // The sound tracks reference their files; the bake registers them so
    // the pool knows the paths and RELINK can say when one is missing.
    mediaAssets: const [],
  );
}

/// What the worker that read a .tvpp makes of its bytes ([_structureOf]).
typedef _TvppStructure = ({
  TvppParseResult parsed,
  List<(TvppClipConversion, CutCamera)> clips,
});

/// The structure of a .tvpp's [bytes] — null when they are not one — with
/// each clip converted and its camera fitted: everything of an open that
/// names no drawing. Runs on the worker that read them
/// ([FolderPicker.readOpenedFileInto]); the plans, which name drawings
/// from the run's one count, are made back on the run's isolate
/// ([planTvpImport]'s camera).
_TvppStructure? _structureOf(Uint8List bytes, MadeReport report) {
  final TvppParseResult parsed;
  try {
    parsed = parseTvppStructure(bytes);
  } on TvppParseException {
    return null;
  }
  final clips = <(TvppClipConversion, CutCamera)>[];
  for (var c = 0; c < parsed.clips.length; c++) {
    clips.add(_convertedWithItsCamera(parsed.clips[c], c));
    report(c + 1, parsed.clips.length);
  }
  return (parsed: parsed, clips: clips);
}

(TvppClipConversion, CutCamera) _convertedWithItsCamera(
  TvppClip clip,
  int clipIndex,
) {
  final conversion = convertTvppClip(clip, clipIndex: clipIndex);
  return (
    conversion,
    planTvpCamera(
      camera: conversion.result.camera,
      frameCount: conversion.result.frameCount,
    ),
  );
}

/// One import plan per clip, with the slots its bakes will read from.
/// Every plan's warnings join [warnings] as they are made.
List<(TvpImportPlan, Map<String, TvppSlot>)> _planTvppClips(
  List<(TvppClipConversion, CutCamera)> clips, {
  required List<ImportWarning> warnings,
}) {
  final mint = ImportIdMint.forANewProject();
  final plans = <(TvpImportPlan, Map<String, TvppSlot>)>[];
  for (final (conversion, camera) in clips) {
    final plan = planTvpImport(
      parsed: conversion.result,
      camera: camera,
      // Block files are synthetic slot keys, resolved against
      // [conversion.slotsByFile] at bake time — not paths.
      resolveFile: (key) => key,
      mint: mint,
      unnamedMark: AppFrameGridSettings.settings.value.unnamedMark,
    );
    warnings.addAll(plan.warnings);
    plans.add((plan, conversion.slotsByFile));
  }
  return plans;
}
