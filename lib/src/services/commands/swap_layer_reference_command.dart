import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_cache_invalidation.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cut_id.dart';
import '../../models/layer_id.dart';
import '../../models/media_reference.dart';
import '../brush_frame_store.dart';
import '../cache_invalidation_executor.dart';
import '../cels_ahead.dart';
import '../command.dart';
import '../import/raster_cel_import.dart' show bakeCelSurface;
import '../project_repository.dart';
import '../undo_surface_snapshot.dart';
import 'link_mirrored_layer_field_command.dart';

/// I-47 (유저 2026-09-25 · Q1 2026-09-27 「창 없이 바로 바꾼다 (언두 하나)」):
/// a REFERENCE row shows another file. Its reference and the pictures that
/// came from the file change as ONE step, and nothing else about the row
/// does — its name, its transform, its frames.
///
/// 🗣️F-374-Q10 (유저 2026-10-17: 「같은 셀을 보는 쓰임을 전부 같이」 —
/// 「겸용컷이니까 다른컷이 바뀌는거는 인지하고있는게 사용자 기준」): the
/// cel is its 겸용 link group's, so the [file] it is made from is every
/// use's — written to each in the same step, the way a row's name is
/// ([LinkMirroredLayerFieldCommand]) — and where each use stands the
/// picture stays its own reference fx. ↩️The row pressed alone took it
/// until 2026-12-16 (card a-reference-row-s-swap-and-carry-seem-dead-on-
/// a-linked-cut): its 겸용 sibling showed the new picture still pointing
/// at the old file, and reading that file again drew the old picture back
/// into the cel both show.
///
/// A still's cel holds the picture its file was baked into, so the new
/// picture goes into THE SAME CEL (the door bakes [pictures] before this is
/// built) and this keeps the old one for the undo: an [UndoSurfacePair] per
/// cel, the shape a stroke and a confirmed move hold. ⛔Not a new cel:
/// linked cuts share ONE physical cel (`ResizeCutCanvasCommand`), and a new
/// id in the bank would sweep a sibling's exposures of the old one away
/// (`UpdateLayerTimelineCommand`). A movie's one cel holds no pixels — it is
/// decoded as it is shown — so it hands over no pictures, and the reference
/// is all that moves.
///
/// ⚠️Through the STORE, the way an import bakes a cel and a resize restores
/// one — not through the canvas's editing coordinator, which exists only
/// once the canvas has stood on a drawn cel, and a row of references can be
/// all a project has. An editing session follows the store
/// (`BrushFrameEditingCoordinator._storeMovedPast`), so the canvas shows
/// what is written here either way.
///
/// ↩️I-68 laid the row's OWN file again here at another pose when its
/// reference fx moved, until F-374-Q1 (유저 2026-10-17, 「트랜스폼처럼
/// 화면에서 옮긴다」): the canvas moves the picture now.
class SwapLayerReferenceCommand
    implements
        Command,
        ReadsCelsFirst,
        RetainedBytesCommand,
        ParkableCommand,
        PictureRestoringCommand {
  SwapLayerReferenceCommand({
    required this.repository,
    required this.cutId,
    required this.layerId,
    required this.file,
    required this.store,
    Map<BrushFrameKey, BitmapSurface> pictures = const {},
    this.cacheInvalidationSink,
    this.description = 'Swap layer reference',
  }) : _pictures = pictures;

  final ProjectRepository repository;
  final CutId cutId;
  final LayerId layerId;

  /// The file every use of the row's cels shows once the swap is done.
  final ReferenceFile file;

  /// Where the cels' pictures are.
  final BrushFrameStore store;

  /// Without it the canvas keeps drawing the old picture until the playhead
  /// leaves the frame (`PixelVerbs.pixelVerbStep` says so for its verbs).
  final CacheInvalidationSink? cacheInvalidationSink;

  /// The pictures the first execute puts in — let go of once [_surfaces]
  /// holds them.
  Map<BrushFrameKey, BitmapSurface>? _pictures;

  List<UndoSurfacePair> _surfaces = const [];

  /// [file] written to every use of the row's cels — and, undone, each
  /// use's own back.
  late final Command _shows = LinkMirroredLayerFieldCommand<ReferenceFile?>(
    repository: repository,
    cutId: cutId,
    layerId: layerId,
    value: file,
    fieldName: 'reference',
    read: (layer) => layer.mediaReference?.file,
    write: (layer, file) => switch ((layer.mediaReference, file)) {
      (final reference?, final file?) => layer.copyWith(
        mediaReference: reference.showing(file),
      ),
      _ => layer,
    },
    // The cel bank's, never the head's ([headMirrorTargets]).
    ofTheHead: false,
  );

  @override
  final String description;

  @override
  void execute() {
    final pictures = _pictures;
    if (pictures == null) {
      for (final pair in _surfaces) {
        _restore(pair.after);
      }
    } else {
      // 🚨A cel whose picture would not read stops the swap before a cel is
      // put (BrushFrameStore.bakedSurfaceOrNone): taken for none, its undo
      // put nothing back over the picture the swap replaced (card
      // an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read).
      _surfaces = [
        for (final MapEntry(key: key, value: picture) in pictures.entries)
          UndoSurfacePair(
            key: key,
            before:
                store.bakedSurfaceOrNone(key) ??
                BitmapSurface(
                  canvasSize: picture.canvasSize,
                  tileSize: picture.tileSize,
                ),
            after: picture,
          ),
      ];
      _pictures = null;
      pictures.forEach(_put);
    }
    _shows.execute();
  }

  @override
  void undo() {
    for (final pair in _surfaces) {
      _restore(pair.before);
    }
    _shows.undo();
  }

  /// Puts [snapshot]'s picture back — or leaves the cel as it is when a
  /// parked payload will not come back (`restoreCelSnapshot` says why a
  /// surface with holes must not be painted over a drawing).
  void _restore(UndoSurfaceSnapshot snapshot) {
    final surface = snapshot.surfaceOver(
      () => store.bakedSurfaceOrNull(snapshot.key),
    );
    if (surface != null) {
      _put(snapshot.key, surface);
    }
  }

  /// Every cel's picture the swap puts back, read as [readAhead] walks it,
  /// before any is put — and before the reference turns. Its first run
  /// reads the pictures it replaces, as [execute] reads them, asked of it
  /// by the door that lands many rows (-Q3 a, 공통 12-18) — read as a use:
  /// the run finds them in hand. ↩️The door landed a row at a time, and a
  /// row that would not read stopped the press with the rows before it
  /// swapped.
  @override
  void readCelsFirst(CelsReadFirst cels, {required bool undo}) {
    if (_pictures case final pictures?) {
      for (final key in pictures.keys) {
        store.bakedSurfaceOrNone(key);
      }
      return;
    }
    readAhead(cels, undo: undo);
  }

  /// Every cel the swap puts a picture on, each way — those its first run
  /// put one on (a swap the history holds has run).
  @override
  void visitCels(void Function(BrushFrameKey cel) visit) {
    for (final pair in _surfaces) {
      visit(pair.key);
    }
  }

  void _put(BrushFrameKey key, BitmapSurface surface) {
    bakeCelSurface(store, key, surface);
    cacheInvalidationSink?.invalidateBrushFrame(
      BrushFrameCacheInvalidation.wholeFrame(key),
    );
  }

  Iterable<UndoSurfaceSnapshot> get _snapshots => [
    for (final pair in _surfaces) ...[pair.before, pair.after],
  ];

  @override
  int estimatedRetainedBytes({required bool undone}) => _surfaces.fold(
    0,
    (sum, pair) => sum + pair.residentBytes(undone: undone),
  );

  @override
  Future<bool> parkPayload() => UndoSurfaceSnapshot.parkAll(_snapshots);

  @override
  void dropPayload() => UndoSurfaceSnapshot.dropAll(_snapshots);

  @override
  void readAhead(SnapshotsPutBack cels, {required bool undo}) {
    for (final pair in _surfaces) {
      final key = pair.before.key;
      cels.readSnapshot(
        key,
        undo ? pair.before : pair.after,
        () => store.bakedSurfaceOrNull(key),
      );
    }
  }

  @override
  void dropReadAhead() {
    for (final pair in _surfaces) {
      pair.dropReadAhead();
    }
  }

  @override
  void visitHeldTiles(HeldTileVisitor visit, {required bool undone}) {
    for (final pair in _surfaces) {
      pair.visitHeldTiles(visit, undone: undone);
    }
  }
}
