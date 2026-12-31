// The door a CLIP STUDIO PAINT file comes in through. A .clip holds every
// timeline the file was cut into, so it arrives as a PROJECT rather than as
// an import into the one on screen — the .tvpp door's shape (I-7): read and
// planned first, then the session is born with the project, and this bakes
// the pictures into it.

import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/each_as_it_lands.dart';
import '../../core/on_a_worker.dart';
import '../../core/turns.dart';
import '../../core/worker_count.dart';
import '../../models/bitmap_surface.dart';
import '../../models/bitmap_tile.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../models/cel_text.dart';
import '../../models/clip_import_settings.dart' show ClipCelLayersAs;
import '../../models/cut.dart';
import '../../models/import/import_warning.dart';
import '../../models/media_asset.dart' show normalizedMediaPath;
import '../../models/pasteboard_bounds.dart';
import '../../models/project.dart';
import '../../models/project_background.dart';
import '../../models/project_frame_rate.dart';
import '../../models/project_id.dart';
import '../../models/tile_coord.dart';
import '../../models/track.dart';
import '../../models/track_id.dart';
import '../../models/track_se_migration.dart';
import '../../native/app_file.dart';
import '../../native/engine_tile_ledger.dart';
import '../../services/diagnostics/memory_black_box.dart';
import '../../services/import/clip_cel_raster.dart';
import '../../services/import/clip_container.dart';
import '../../services/import/clip_document.dart';
import '../../services/import/clip_import_planner.dart';
import '../../services/import/clip_vector_raster.dart' show clipVectorTiles;
import '../../services/import/media_import_planner.dart' show ImportIdMint;
import '../../services/import/raster_cel_import.dart'
    show bakeCelTiles, landImportedCel;
import '../../services/persistence/brush_drawing_binary_codec.dart'
    show AnicelLaidCel, freeLaidCel, laidCelSurface;
import '../../services/persistence/folder_grant.dart'
    show FolderPicker, MaterializeCancelled, ReadPasses, WaitReport;
import '../../services/persistence/provider_documents.dart'
    show ProviderDocuments;
import '../../services/persistence/session_scratch.dart';
import '../../services/persistence/worker_file_reads.dart' show ReadBlock;
import '../text/cel_text_bake.dart' show setCelTextPlate;
import '../text/place_lines.dart' show drawingNoticesSaid;
import 'media_pool.dart';
import 'project_file.dart';
import 'project_file_door.dart' show ProjectFileDoor;
import 'render_caches.dart';
import 'session_roles.dart';

/// The track every cut of a CLIP STUDIO file lands on.
const _track = TrackId('default-track');

/// A .clip as READ and planned — the project it becomes and every picture
/// still to be baked out of it — before any session holds it.
final class ClipProjectRead {
  ClipProjectRead._({
    required this.project,
    required ClipImportPlan plan,
    required ({String path, bool staged}) source,
    required String clipPath,
    required List<String> sounds,
  }) : _plan = plan,
       _source = source,
       _clipPath = clipPath,
       _sounds = sounds;

  /// The project the file becomes — every timeline a 겸용 cut, its layers
  /// and cels as the planner shaped them.
  final Project project;
  final ClipImportPlan _plan;

  /// The bytes the pictures are baked from — a staged copy the bake
  /// deletes when it is done with it.
  final ({String path, bool staged}) _source;

  /// The file as it was asked for, where [_source] may be a copy of it —
  /// what its sounds say they were taken out of (F-589).
  final String _clipPath;

  /// The sounds taken out of the file, where the project's SE rows play
  /// them from until the bake carries them into the project.
  final List<String> _sounds;
}

/// A CLIP STUDIO file asked for: where it is, and where the layers inside
/// its cels are to come in.
typedef ClipAsked = ({String path, ClipCelLayersAs celLayers});

/// Reads the CLIP STUDIO file [asked] for and plans the project it opens
/// as — or null when it is not one.
///
/// The embedded database is read on a worker (a large file's is tens of
/// megabytes); its copy waits in this run's room, not the system's temp,
/// and goes the moment it is read.
///
/// [onRead] is told how much of the database is in as it is read
/// ([readClipPlace]): the window's bar, while the file comes down.
Future<ClipProjectRead?> readClipProject(
  ClipAsked asked, {
  WaitReport? onWaiting,
  bool Function()? isCancelled,
  void Function(double fraction)? onRead,
}) async {
  final (path: clipPath, :celLayers) = asked;
  final passes = ReadPasses(onRead);
  final source = await FolderPicker.materializeOpenedFile(
    clipPath,
    within: isCancelled == null ? const Duration(minutes: 10) : null,
    onWaiting: onWaiting,
    isCancelled: isCancelled,
    onCopied: passes.copied,
  );
  final scratch = Directory(SessionScratch.volatileFolder())
    ..createSync(recursive: true);
  final document = await _readStructure(
    source.path,
    scratch.path,
    passes.read,
  );
  if (document == null) {
    unawaited(FolderPicker.letGoOfStagedCopy(source));
    return null;
  }
  final name = ProviderDocuments.nameOf(
    clipPath,
  ).replaceAll(RegExp(r'\.clip$', caseSensitive: false), '');
  final sounds = await _takeSoundsOut(
    source.path,
    [
      for (final layer in document.root.everyLayer)
        for (final sound in layer.sounds)
          (
            objectUuid: sound.objectUuid,
            binaryId: sound.binaryId,
            fileName: _soundFileName(sound, layer.name),
          ),
    ],
    '${scratch.path}/clip-sound-${DateTime.now().microsecondsSinceEpoch}',
  );
  final plan = planClipImport(
    document: document,
    celLayers: celLayers,
    name: name,
    trackId: _track,
    mint: ImportIdMint.forANewProject(),
    soundPaths: sounds,
  );
  return ClipProjectRead._(
    project: _projectOf(name, document, plan),
    plan: plan,
    source: source,
    clipPath: clipPath,
    sounds: [...sounds.values],
  );
}

/// What a sound taken out of the file is called: the name CLIP STUDIO took
/// it in by — its layer's when it kept none — with the extension it was
/// kept under, in characters every file system takes.
String _soundFileName(ClipSound sound, String layerName) {
  final own = sound.name.isNotEmpty
      ? sound.name
      : (layerName.isNotEmpty ? layerName : 'sound');
  final dotted = '.${sound.extension}'.toLowerCase();
  final named = sound.extension.isEmpty || own.toLowerCase().endsWith(dotted)
      ? own
      : '$own.${sound.extension}';
  return named.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
}

/// Each of [sounds] written out of the file at [path] into [folder], under
/// its own name — a second one of a name taken gets ` (2)` — by its
/// [ClipSound.objectUuid]. A sound whose bytes the file does not hold is
/// not there.
///
/// ⛔ITS OWN FUNCTION on a worker, for [_readStructure]'s reason: the
/// index walk and the bytes are the file's size and kind of work.
Future<Map<String, String>> _takeSoundsOut(
  String path,
  List<({String objectUuid, String binaryId, String fileName})> sounds,
  String folder,
) {
  if (sounds.isEmpty) {
    return Future.value(const {});
  }
  return onAnIsolateOfItsOwn(() {
    final file = AppFile.openSync(path);
    try {
      final container = ClipContainer.indexOf(file);
      final out = <String, String>{};
      final taken = <String>{};
      Directory(folder).createSync(recursive: true);
      for (final sound in sounds) {
        final place = container.externals[sound.binaryId];
        if (place == null) {
          continue;
        }
        var name = sound.fileName;
        for (var n = 2; !taken.add(name.toLowerCase()); n += 1) {
          final dot = sound.fileName.lastIndexOf('.');
          name = dot <= 0
              ? '${sound.fileName} ($n)'
              : '${sound.fileName.substring(0, dot)} ($n)'
                    '${sound.fileName.substring(dot)}';
        }
        final target = '$folder/$name';
        AppFile.writeAsBytesSync(
          target,
          readClipPlace(file, place),
          flush: true,
        );
        out[sound.objectUuid] = normalizedMediaPath(target);
      }
      return out;
    } finally {
      file.closeSync();
    }
  });
}

/// The structure of the file at [path], read on a worker of its own — or
/// null when it is not a CLIP STUDIO file — [onRead] told how much of its
/// database is in, on this isolate ([onAWorkerReporting]).
///
/// ⛔ITS OWN FUNCTION, so the worker carries the two paths and nothing
/// else: `Isolate.run` copies the closure's whole context chain (the .tvpp
/// door's measured lesson).
Future<ClipDocument?> _readStructure(
  String path,
  String scratch,
  void Function(double fraction)? onRead,
) => onAWorkerReporting(onRead, (report) {
  try {
    return readClipDocument(
      path,
      scratch: Directory(scratch),
      onRead: report,
    );
  } on ClipFormatException {
    return null;
  }
});

/// Where the file at [path] keeps its parts, walked on a worker: a read a
/// chunk, and a file in the cloud comes down inside them.
///
/// ⛔ITS OWN FUNCTION, for [_readStructure]'s reason.
Future<ClipContainer> _indexOf(String path) =>
    onAWorker(() => ClipContainer.at(path));

/// The project [plan] makes of [document]: its timelines' cuts on one
/// track — each with the camera the plan gave it — its rate, and its
/// shooting frame's size as the project's camera. A file with no frame is
/// shot whole.
Project _projectOf(String name, ClipDocument document, ClipImportPlan plan) {
  final frame = document.frame;
  final lifted = liftCutSeLayersToTrack(_track, plan.cuts);
  final fps = plan.fps;
  return Project(
    id: ProjectId('clip-${DateTime.now().toUtc().millisecondsSinceEpoch}'),
    name: name,
    createdAt: DateTime.now().toUtc(),
    cameraSize: frame == null
        ? CanvasSize(width: document.width, height: document.height)
        : CanvasSize(width: frame.width, height: frame.height),
    frameRate: fps == null
        ? ProjectFrameRate.fps24
        : ProjectFrameRate.integer(fps),
    // 🗣️F-370-Q2 (유저 2026-10-17: 「용지 「없음」으로 — 클립 스튜디오에서
    // 보이던 그대로」): a file with no paper of its own shows its sheet
    // open in CLIP STUDIO, and opens so — white was this app's default,
    // never what the file said. White stays the colour the paper keeps.
    background:
        plan.paper ??
        const ProjectBackground.color(
          ProjectBackground.defaultPaperArgb,
          none: true,
        ),
    tracks: [
      Track(
        id: _track,
        name: 'Track 1',
        cuts: lifted.cuts,
        seLayers: lifted.seLayers,
      ),
    ],
    linkRegistry: plan.links,
  );
}

/// One picture to bake, the cut it lands in and the wall of the store its
/// cel is laid in — what a worker cuts the picture at, and what the cel then
/// says it stands behind — what its pixels come out of, and where that is
/// in the file — and the mask it is baked through, with where that mask's
/// blocks are.
typedef _ClipWork = ({
  ClipCelBake bake,
  Cut cut,
  PasteboardWall wall,
  _ClipSource source,
  List<ClipPlace> places,
  _PlacedMask? mask,
});

/// What a bake's pixels come out of.
sealed class _ClipSource {
  const _ClipSource();
}

/// A stored picture — [_ClipWork.places] is its blocks.
final class _StoredPicture extends _ClipSource {
  const _StoredPicture(this.picture);

  final ClipPicture picture;
}

/// A vector layer's strokes — [_ClipWork.places] is their bodies.
final class _Strokes extends _ClipSource {
  const _Strokes();
}

/// A text layer's texts ([ClipCelBake.texts]) — [_ClipWork.places] is the
/// blocks of each of [pictures], the pictures CLIP STUDIO drew of them that
/// the file holds, each naming the text it is of.
final class _Letters extends _ClipSource {
  const _Letters(this.pictures);

  final List<({int text, ClipPictureSource picture})> pictures;
}

/// The CLIP STUDIO door.
final class ClipImportDoor {
  ClipImportDoor({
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

  /// Bakes every picture of [read] into THIS session — the one born for it
  /// (`OpenProjects.prepare(read.project)`) — and answers what the import
  /// could not carry over. The result is a NEW UNSAVED project; the first
  /// save asks where the .anicel goes.
  ///
  /// A stop [isCancelled] reports is honoured after the picture in hand
  /// ([MaterializeCancelled]): the session is in no tab yet, so the door
  /// drops it and the app is where it was.
  Future<List<ImportWarning>> bake(
    ClipProjectRead read, {
    void Function(double fraction)? onProgress,
    bool Function()? isCancelled,
  }) async {
    assert(
      _file.path == null && !_project.historyManager.canUndo,
      'a .clip bakes only into the session born for it — see '
      'ClipProjectRead',
    );
    return MemoryBlackBox.during('clip-import', () async {
      final warnings = [
        ...read._plan.warnings,
        ...drawingNoticesSaid(
          _project.repository.requireProject(),
          read._plan.notices,
          framePlace: _project.framePlaceLabel,
        ),
      ];
      await _bakeEveryCel(
        read,
        warnings: warnings,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      await _carrySounds(read._sounds, from: read._clipPath);
      _file.markDirty();
      _changes.warmActiveCut();
      _changes.notifyChanged();
      return warnings;
    });
  }

  /// The sounds taken out of the file become the project's own — CARRIED,
  /// as a recording is: their bytes held in the project, so the copies
  /// taken out go once held (the pool does not call a carried asset whose
  /// original left 「missing」). Registered as the file's, not as an edit
  /// to undo — the .tvpp door's way with its sounds. Each has the date of
  /// the file it was taken out of ([from], F-589).
  Future<void> _carrySounds(List<String> paths, {required String from}) async {
    if (paths.isEmpty) {
      return;
    }
    await _mediaPool.addMediaAssets(paths, carried: true, from: from);
    _project.historyManager.clear();
    _projectDoor.warmAudioConforms();
    for (final path in paths) {
      try {
        File(path).deleteSync();
      } on FileSystemException {
        // The run's room goes at its end; a copy still held open waits.
      }
    }
  }

  /// Every picture [read] planned, decoded out of its file and baked into
  /// the drawings' store — read by offset, so the file is never held whole
  /// (the .tvpp door's reasons: a worker copies what it is given, and a
  /// resident file scales with the FILE rather than with the work): a
  /// stored picture by the worker that decodes it ([_laidOf]), a vector
  /// layer's strokes here, where they are kept ([ClipLayerLandsAgain]).
  Future<void> _bakeEveryCel(
    ClipProjectRead read, {
    required List<ImportWarning> warnings,
    void Function(double fraction)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final source = read._source;
    final container = await _indexOf(source.path);
    final reader = await File(source.path).open();
    try {
      final work = _workOf(read._plan, container, warnings);
      // One read at a time: a seek and a read are two steps, and a turn
      // that came between them would read another picture's blocks.
      final reading = Turns(1);
      Future<Uint8List> bytesAt(ClipPlace place) async {
        await reader.setPosition(place.offset);
        return reader.read(place.length);
      }

      var baked = 0;
      await decodeEach(
        work,
        atOnce: workersFor(Platform.numberOfProcessors, ceiling: 8),
        decoded: (item) => _decodeOne(
          item,
          source.path,
          (place) => reading.run(() => bytesAt(place)),
        ),
        landed: (item, decoded) async {
          await _bakeDecoded(decoded, item, warnings);
          baked += 1;
          onProgress?.call(baked / work.length);
        },
        stopped: () => isCancelled?.call() ?? false,
      );
      MaterializeCancelled.throwIf(isCancelled);
    } finally {
      await reader.close();
      unawaited(FolderPicker.letGoOfStagedCopy(source));
    }
  }

  /// Every picture of [work] [decoded], [atOnce] at a time, and handed to
  /// [landed] as it is — the walk every door that fans out takes
  /// ([EachAsItLands]), [stopped] asked as each lands; a picture that comes
  /// back after a stop gives its blocks back.
  @visibleForTesting
  static Future<void> decodeEach<W>(
    List<W> work, {
    required int atOnce,
    required Future<Object?> Function(W item) decoded,
    required Future<void> Function(W item, Object? decoded) landed,
    required bool Function() stopped,
  }) => Turns(atOnce).eachAsItLands(
    work,
    decoded: decoded,
    landed: (item, picture) async {
      await landed(item, picture);
      return stopped();
    },
    giveBack: _giveBack,
  );

  /// The blocks of a picture decoded and never laid, given back — a stored
  /// picture's, or a text layer's pictures' —, and a vector layer's tiles
  /// let go of the engine's pool now ([EngineTileLedger.retire]): no cel
  /// reads them, and their collection would be seconds away.
  /// ↩️Till 2026-12-18 they waited for it (검증/메인PC 12-18, card
  /// clip-vector-import-draws-with-the-c-brush).
  static void _giveBack(Object? decoded) {
    switch (decoded) {
      case final AnicelLaidCel laid:
        freeLaidCel(laid);
      case (tiles: final Map<TileCoord, BitmapTile> tiles, unread: _):
        tiles.values.forEach(EngineTileLedger.instance.retire);
      case final List<Object?> pictures:
        pictures.forEach(_giveBack);
    }
  }

  /// Every bake of [plan] with the cut it landed in and where its blocks
  /// are. A picture the file does not hold the blocks of is said.
  List<_ClipWork> _workOf(
    ClipImportPlan plan,
    ClipContainer container,
    List<ImportWarning> warnings,
  ) {
    final work = <_ClipWork>[];
    final turned = <int>{};
    final reach = _renderCaches.brushFrameStore.pasteboardReach;
    for (final bake in plan.bakes) {
      final cut = _project.cutById(bake.cutId);
      if (cut == null) {
        continue;
      }
      final wall = cut.canvasSize.pasteboardAt(reach);
      // A vector layer is drawn from its strokes, however few: the render
      // it keeps beside them has no blocks in the file.
      if (bake.source.kind == ClipLayerKind.vector) {
        final places = [
          for (final id in bake.source.vectorData) container.externals[id],
        ];
        if (places.contains(null)) {
          warnings.addAll(
            _unreadable(bake, 'its strokes are not in the file'),
          );
          continue;
        }
        work.add((
          bake: bake,
          cut: cut,
          wall: wall,
          source: const _Strokes(),
          places: [...places.nonNulls],
          mask: _maskOf(bake, container, warnings),
        ));
        continue;
      }
      // A text layer is its texts: a text whose picture the file does not
      // hold is set here when it is baked ([_setLetters]).
      if (bake.source.kind == ClipLayerKind.lettering) {
        final drawn = [
          for (final (i, text) in bake.texts.indexed)
            if (text.picture case final picture?)
              if (container.externals[picture.blocksId] case final place?)
                (text: i, picture: picture, place: place),
        ];
        work.add((
          bake: bake,
          cut: cut,
          wall: wall,
          source: _Letters([
            for (final one in drawn) (text: one.text, picture: one.picture),
          ]),
          places: [for (final one in drawn) one.place],
          mask: null,
        ));
        continue;
      }
      final picture = clipPictureOf(bake.source);
      if (picture == null) {
        continue;
      }
      final blocks = container.externals[picture.source.blocksId];
      if (blocks == null) {
        warnings.addAll(_unreadable(bake, 'its picture is not in the file'));
        continue;
      }
      if (!picture.moveOnly && turned.add(bake.source.id)) {
        warnings.addAll(
          _of(
            bake,
            ImportWarning(
              'clipTransform',
              '{name}: the picture\'s scale or turn is not applied.',
              {'name': bake.label},
            ),
          ),
        );
      }
      work.add((
        bake: bake,
        cut: cut,
        wall: wall,
        source: _StoredPicture(picture),
        places: [blocks],
        mask: _maskOf(bake, container, warnings),
      ));
    }
    return work;
  }

  /// The mask [bake]'s picture is baked through ([clipBakedMaskOf]) and
  /// where its blocks are — said, and the picture baked without it, where
  /// the file does not hold them.
  _PlacedMask? _maskOf(
    ClipCelBake bake,
    ClipContainer container,
    List<ImportWarning> warnings,
  ) {
    final mask = clipBakedMaskOf(bake.source);
    if (mask == null) {
      return null;
    }
    final place = container.externals[mask.source.blocksId];
    if (place == null) {
      warnings.addAll(_of(bake, layerMaskNotApplied(bake.label)));
      return null;
    }
    return (mask: mask, place: place);
  }

  /// [item] decoded out of the file at [path] on a worker of its own — its
  /// blocks, or its texts' pictures —, its strokes, read by [bytesAt],
  /// planned there and laid here ([_drawn]): each through its mask.
  Future<Object?> _decodeOne(
    _ClipWork item,
    String path,
    Future<Uint8List> Function(ClipPlace place) bytesAt,
  ) async {
    ClipCelTarget at(int left, int top) => (
      left: left,
      top: top,
      wall: item.wall,
      alpha: item.bake.alpha,
      tileSize: defaultCelTileSize,
    );
    final ClipCelBake(:source, :texts) = item.bake;
    switch (item.source) {
      case _StoredPicture(:final picture):
        return _decodeOnWorker(path, [
          (
            attribute: picture.source.attribute,
            blocks: item.places.single,
            target: at(picture.left, picture.top),
            mask: item.mask,
          ),
        ]).then((read) => read.single);
      case _Strokes():
        return _drawn(
          [for (final place in item.places) await bytesAt(place)],
          (x: source.offsetX, y: source.offsetY),
          at(0, 0),
          switch (item.mask) {
            (:final mask, :final place) => _maskAs(mask, await bytesAt(place)),
            null => null,
          },
        );
      case _Letters(pictures: []):
        return const <Object?>[];
      case _Letters(:final pictures):
        return _decodeOnWorker(path, [
          for (final (i, (:text, :picture)) in pictures.indexed)
            (
              attribute: picture.attribute,
              blocks: item.places[i],
              target: at(texts[text].left, texts[text].top),
              mask: null,
            ),
        ]);
    }
  }

  /// Lands one decoded picture, or says why it could not be landed. No
  /// tiles is a picture with no ink: the cel stays, empty.
  Future<void> _bakeDecoded(
    Object? decoded,
    _ClipWork item,
    List<ImportWarning> warnings,
  ) async {
    if (item.source case final _Letters letters) {
      await _setLetters(letters, decoded, item, warnings);
      return;
    }
    if (decoded case (
      tiles: final Map<TileCoord, BitmapTile> tiles,
      unread: final int unread,
    )) {
      if (unread > 0) {
        warnings.addAll(
          _of(
            item.bake,
            ImportWarning(
              'clipVectorUnread',
              '{name}: {count} vector strokes of a kind this import does not '
                  'read — not drawn.',
              {'name': item.bake.label, 'count': '$unread'},
            ),
          ),
        );
      }
      _bakeTiles(tiles, item);
      return;
    }
    if (decoded == null) {
      warnings.addAll(
        _of(
          item.bake,
          ImportWarning(
            'clipNotColour',
            '{name}: a grey or monochrome layer — not drawn.',
            {'name': item.bake.label},
          ),
        ),
      );
      return;
    }
    if (decoded is! AnicelLaidCel) {
      warnings.addAll(_unreadable(item.bake, '$decoded'));
      return;
    }
    if (decoded.tiles.isEmpty) {
      return;
    }
    landImportedCel(
      _renderCaches.brushFrameStore,
      _keyOf(item),
      laidCelSurface(decoded, standsBehind: item.wall.reach),
    );
  }

  /// [tiles] — the cel's own, as a vector layer lies once landed (the
  /// engine's alone) — as [item]'s cel. None is a picture with no ink: the
  /// cel stays, empty.
  void _bakeTiles(Map<TileCoord, BitmapTile> tiles, _ClipWork item) {
    if (tiles.isEmpty) {
      return;
    }
    bakeCelTiles(
      _renderCaches.brushFrameStore,
      _keyOf(item),
      item.wall,
      tiles,
    );
  }

  /// Lands a text layer's texts as its cel's, each with its plate: the
  /// picture CLIP STUDIO drew of it, [decoded] in the order of [letters]'
  /// pictures — or, for a text the file holds no picture of that reads, the
  /// one this app sets, said.
  Future<void> _setLetters(
    _Letters letters,
    Object? decoded,
    _ClipWork item,
    List<ImportWarning> warnings,
  ) async {
    final drawn = <int, Map<TileCoord, BitmapTile>>{};
    if (decoded case final List<Object?> pictures) {
      for (var k = 0; k < letters.pictures.length; k += 1) {
        if (pictures[k] case final AnicelLaidCel laid) {
          drawn[letters.pictures[k].text] = laidCelSurface(laid).tiles;
        }
      }
    }
    final texts = <CelText>[];
    var setHere = false;
    for (final (i, text) in item.bake.texts.indexed) {
      var plate = drawn[i];
      if (plate == null) {
        setHere = true;
        try {
          plate = await setCelTextPlate(text.content, item.wall);
        } on Object catch (error) {
          warnings.addAll(_unreadable(item.bake, '$error'));
          continue;
        }
      }
      texts.add(CelText(id: i + 1, content: text.content, plate: plate));
    }
    if (setHere) {
      warnings.addAll(
        _of(
          item.bake,
          ImportWarning(
            'clipTextSetHere',
            '{name}: a text is set by this app — CLIP STUDIO\'s picture of it '
                'is not in the file, or could not be read.',
            {'name': item.bake.label},
          ),
        ),
      );
    }
    if (texts.isEmpty) {
      return;
    }
    landImportedCel(
      _renderCaches.brushFrameStore,
      _keyOf(item),
      BitmapSurface(
        canvasSize: item.wall.canvas,
        pasteboardReach: item.wall.reach,
        texts: texts,
      ),
    );
  }

  BrushFrameKey _keyOf(_ClipWork item) => _project.brushFrameKeyForCut(
    item.cut,
    item.bake.layerId,
    item.bake.picture,
  );

  List<ImportWarning> _unreadable(ClipCelBake bake, String detail) => _of(
    bake,
    ImportWarning.celUnreadable(bake.label, detail),
    namedBy: 'file',
  );

  /// [warning] about [bake]'s drawing, said by the place the timeline shows
  /// it at ([drawingNoticesSaid], [DrawingNotice]) — the project stands
  /// before a picture is baked into it, and a .clip's cels keep the names
  /// the plan gave them.
  List<ImportWarning> _of(
    ClipCelBake bake,
    ImportWarning warning, {
    String namedBy = 'name',
  }) => drawingNoticesSaid(
    _project.repository.requireProject(),
    [
      DrawingNotice(
        layerId: bake.layerId,
        frameId: bake.picture.cel,
        warning: warning,
        namedBy: namedBy,
      ),
    ],
    framePlace: _project.framePlaceLabel,
  );
}

/// A mask as a picture is baked through it, and where the file holds its
/// blocks.
typedef _PlacedMask = ({ClipBakedMask mask, ClipPlace place});

/// [mask], its [blocks] read.
ClipStoredMask _maskAs(ClipBakedMask mask, Uint8List blocks) => (
  attribute: mask.source.attribute,
  blocks: blocks,
  left: mask.left,
  top: mask.top,
);

/// One stored picture: what it is, where the file holds its blocks, where
/// it is baked and through what.
typedef _StoredWork = ({
  Uint8List attribute,
  ClipPlace blocks,
  ClipCelTarget target,
  _PlacedMask? mask,
});

/// [pictures] of the file at [path] decoded on a worker of its own, in
/// their order — each its cel, null for a picture that is not colour, or
/// the reason it would not decode.
///
/// ⛔ITS OWN FUNCTION, given plain values: the worker is built where
/// nothing but its inputs is in scope (`Isolate.run` copies the closure's
/// whole context chain — the .tvpp door's measured lesson).
Future<List<Object?>> _decodeOnWorker(
  String path,
  List<_StoredWork> pictures,
) => onAnIsolateOfItsOwn(
  () => [for (final picture in pictures) _laidOf(path, picture)],
);

/// The cel [picture] of the file at [path] lays — null for a picture that
/// is not colour, or the reason it would not decode.
///
/// 🚨ITS BLOCKS ARE READ HERE, INTO MEMORY THAT IS NONE OF THE COLLECTOR'S
/// ([ReadBlock] has what it costs where they are; card opening-a-clip-
/// stalls-the-ui-at-its-two-ends). ↩️Till 2026-12-20 they were read on the
/// app's isolate into a list, and crossed here as a second.
Object? _laidOf(String path, _StoredWork picture) {
  final read = <ReadBlock>[];
  Uint8List bytesAt(ClipPlace place) {
    final block = ReadBlock.readHere(path, place.offset, place.length);
    read.add(block);
    return block.bytes;
  }

  final (:attribute, :blocks, :target, :mask) = picture;
  try {
    return clipCelLaid(
      attribute,
      bytesAt(blocks),
      target,
      mask: mask == null ? null : _maskAs(mask.mask, bytesAt(mask.place)),
    );
  } on ClipFormatException catch (error) {
    return error;
  } on FormatException catch (error) {
    return error;
  } finally {
    for (final block in read) {
      block.giveBack();
    }
  }
}

/// One vector layer drawn ([clipVectorTiles]: its strokes planned on a
/// worker of its own and laid here, on the engine) — its tiles and its
/// unread strokes, or the reason its strokes would not read.
Future<Object?> _drawn(
  List<Uint8List> bodies,
  ({int x, int y}) offset,
  ClipCelTarget target,
  ClipStoredMask? mask,
) async {
  try {
    return await clipVectorTiles(bodies, offset, target, mask: mask);
  } on ClipFormatException catch (error) {
    return error;
  }
}
