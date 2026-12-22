import 'dart:io' show FileSystemException;
import 'dart:typed_data';

import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/brush_frame_key.dart';
import '../models/canvas_size.dart';
import '../models/cel_photo.dart';
import '../models/cel_text.dart';
import '../models/dirty_region.dart';
import '../models/pasteboard_bounds.dart';
import '../models/tile_coord.dart';
import 'persistence/brush_drawing_binary_codec.dart';
import 'persistence/compress_in_worker.dart';
import 'persistence/scratch_file.dart';
import 'persistence/volatile_scratch_files.dart';

/// The two pictures one undo entry holds — before the edit and after it.
///
/// 🚨★★★**THE BILL NAMES THE BEFORE; THE PARK MOVES BOTH.** That reads
/// like an inconsistency and is the opposite: entry n's [after] IS entry
/// n+1's [before], the same object by structural sharing, so charging
/// both would count a neighbour's bytes twice — and by that very sharing
/// a [before] let go on its own frees nothing, because the tiles stay
/// alive through the previous entry's [after].
///
/// ⚠️Two commands hold exactly this shape (a stroke and a confirmed
/// move), and they held it as two identical bodies until the clone scan
/// said so. The asymmetry above is the reason it is a TYPE rather than a
/// helper: written twice, one of the two copies eventually starts
/// charging for [after].
class UndoSurfacePair {
  UndoSurfacePair({
    required this.key,
    required BitmapSurface before,
    required BitmapSurface after,
  }) {
    _measure(before, after);
  }

  /// The cel both pictures are of.
  final BrushFrameKey key;

  UndoSurfaceSnapshot get before => _before;
  UndoSurfaceSnapshot get after => _after;
  late UndoSurfaceSnapshot _before;
  late UndoSurfaceSnapshot _after;

  /// Each half measured against the other — the one measure of a pair, as
  /// it is made and as its after is taken again ([afterBecomes]).
  void _measure(BitmapSurface before, BitmapSurface after) {
    _before = UndoSurfaceSnapshot(
      key: key,
      snapshot: before,
      sharedWith: after,
    );
    _after = UndoSurfaceSnapshot(
      key: key,
      snapshot: after,
      sharedWith: before,
    );
  }

  /// [after]'s picture while both halves are here and nothing moves either
  /// out ([UndoSurfaceSnapshot.heldHere]) — what a told picture may take the
  /// place of ([afterBecomes]). Null otherwise.
  BitmapSurface? get afterHeldHere =>
      before.heldHere == null ? null : after.heldHere;

  /// When the tiles of [after] whose ink is still to be told are told
  /// ([BitmapTile.inkTold]) — null where none is, or [after] is not here.
  ///
  /// ⚠️The second walk for it, beside `BrushFrameStore._askAgainOnceTold`'s
  /// of the cel: a third is where the two become one.
  Future<void>? get afterTold {
    final told = [
      for (final tile
          in after.heldHere?.tiles.values ?? const <BitmapTile>[])
        ?tile.inkTold,
    ];
    return told.isEmpty ? null : Future.wait(told);
  }

  /// [after] taken again as [told] — [after]'s pixels held by other objects
  /// (`BrushFrameEditingCoordinator.takeToldTidied`) — and [before]
  /// measured against it, as the pair was measured when it was made: what
  /// [before] shares with [told] is somebody else's from here on, and the
  /// bill drops by it. Only of a pair [afterHeldHere] answers for.
  ///
  /// 🗣️관제 2026-11-24 (card the-start-of-every-stroke-stalls-on-the-galaxy-
  /// tab ③-1): the step whose after the cel is takes the cel's picture with
  /// the cel, or the tiles pen-up handed over stay in that after alone —
  /// held, and billed by no one. ⛔Never a parked pair: its file was written
  /// of the pictures it holds.
  void afterBecomes(BitmapSurface told) {
    final was = before.heldHere;
    assert(
      was != null && after.heldHere != null,
      'a pair takes a picture only while both halves are here',
    );
    if (was == null || after.heldHere == null) {
      return;
    }
    _measure(was, told);
  }

  /// Whether [after] is [before] held again ([_areOnePicture]) — false
  /// unless both halves are here: nothing says so then.
  bool get holdsOnePicture {
    final was = before.heldHere;
    final now = after.heldHere;
    return was != null && now != null && _areOnePicture(was, now);
  }

  /// The half the cel is NOT currently showing — see
  /// [RetainedBytesCommand.estimatedRetainedBytes] for why the question
  /// needs [undone] and for the 11.5-vs-18.5 MiB that says so.
  ///
  /// ⛔Never the sum. Entry n's [after] IS entry n+1's [before], so on
  /// either stack adding both halves would count a neighbour's tiles
  /// twice — and the two stacks are symmetric, not different: applied
  /// entries owe their befores, undone entries owe their afters, and
  /// neither run overlaps itself.
  int residentBytes({required bool undone}) =>
      undone ? after.residentBytes : before.residentBytes;

  /// Visits the tiles of the half the cel is NOT showing — the same half
  /// [residentBytes] bills, for the same reason: the other half is the
  /// neighbour's, or the screen's (undo-held-tile-pictures, stage 2).
  void visitHeldTiles(
    void Function(TileCoord coord, BitmapTile tile) visit, {
    required bool undone,
  }) => (undone ? after : before).visitResidentOwnedTiles(visit);

  Future<bool> park() => UndoSurfaceSnapshot.parkAll([before, after]);

  void drop() => UndoSurfaceSnapshot.dropAll([before, after]);

  void dropReadAhead() {
    before.dropReadAhead();
    after.dropReadAhead();
  }
}

/// Whether [one] and [other] keep the very same tiles, each in its place,
/// under the very same texts and photos, on a canvas of one size behind one
/// wall.
///
/// ⛔Not `==`: that compares the pixels of two tiles that are not one
/// object, and a tile the engine alone holds answers it by waiting for the
/// GPU. Two pictures alike in every pixel but made apart are two here.
bool _areOnePicture(BitmapSurface one, BitmapSurface other) =>
    one.canvasSize == other.canvasSize &&
    one.pasteboardReach == other.pasteboardReach &&
    one.tileSize == other.tileSize &&
    one.laidBounds == other.laidBounds &&
    identical(one.texts, other.texts) &&
    identical(one.photos, other.photos) &&
    one.tiles.length == other.tiles.length &&
    one.tiles.entries.every(
      (entry) => identical(other.tileAt(entry.key), entry.value),
    );

/// One text of a picture as a snapshot pins it: which text, and what it
/// says. Its plate is kept with the picture's other tiles.
typedef _SaidText = ({int id, CelTextContent content});

/// ONE surface an undo entry is holding, and its residence: in memory, or
/// parked in the run's 휘발성 room.
///
/// 🚨★★★**THE BUDGET STOPS THROWING WORK AWAY.** An over-budget undo
/// payload used to be DELETED — the entry left the deep end of the stack
/// and the user's older edits simply stopped being undoable. Of the tools
/// the audit read, not one answers a byte ceiling that way: Krita swaps
/// its undo tiles out first, OpenToonz parks them in the image cache's
/// disk tier, Photoshop pages them to the scratch file it already keeps
/// for the document. 유저 확정 2026-09-07 (`cold-tier`).
///
/// 🚨★★★**ONLY THE TILES THIS SNAPSHOT ALONE HOLDS ARE WRITTEN.** The
/// rest are the same OBJECTS the live surface holds
/// ([BitmapSurface.keptTilesNotSharedWith] is how that is decided, and it
/// is the same law the byte budget bills
/// by) — writing them would copy bytes that are not going anywhere and
/// would hand back new objects on the way in, breaking the structural
/// sharing that makes the next snapshot cheap. OpenToonz makes exactly
/// that mistake in its Refer Fill capture and throws away the tile-grid
/// saving it had already earned.
///
/// ⚠️**A PARKED SNAPSHOT REPORTS ZERO, AND THAT IS A CLAIM ABOUT RAM.**
/// It is only true if every other reference to those tiles went with it —
/// which is why [HistoryManager] parks a CONTIGUOUS DEEP PREFIX rather
/// than whichever entry looks heaviest: entry n's post-surface IS entry
/// n+1's pre-surface, so one entry letting go on its own frees nothing.
///
/// ⚠️No format of its own: the payload is an [AnicelCelBlob], the same
/// thing a cooled cel becomes, so the codec is picked in the one place
/// that picks codecs and a second encoder cannot drift from it.
///
/// ⚠️And that reuse is what pins the codec HERE too, with no second test:
/// `the_cooling_path_is_zstd_test` drives `AnicelCelBlob.encode` through
/// `Isolate.run`, which is exactly the call [park] makes. The hazard it
/// watches — statics do not cross an isolate boundary, so a worker that
/// cannot find the engine silently writes deflate and nothing goes red —
/// is one hazard, not two. ⛔A copy of that test aimed at this class
/// would measure the same thing twice.
class UndoSurfaceSnapshot {
  /// Parks every snapshot an entry holds, answering false if ANY refused
  /// — an entry stops holding RAM only when all of it has moved.
  ///
  /// ⚠️The same shape as `parkPayloadsOf`, over snapshots rather than
  /// commands, and deliberately NOT merged with it: this is the second of
  /// the two, and in this house a third has to turn up before two become
  /// one. Merging them now would mean a helper that takes a list of
  /// "things that might park", which names nothing.
  static Future<bool> parkAll(Iterable<UndoSurfaceSnapshot> snapshots) async {
    var parked = true;
    for (final snapshot in snapshots) {
      if (!await snapshot.park()) {
        parked = false;
      }
    }
    return parked;
  }

  /// Gives the room back every parked snapshot an entry held.
  static void dropAll(Iterable<UndoSurfaceSnapshot> snapshots) {
    for (final snapshot in snapshots) {
      snapshot.drop();
    }
  }

  UndoSurfaceSnapshot({
    required this.key,
    required BitmapSurface snapshot,
    required BitmapSurface? sharedWith,
    this.revision,
  }) : _canvasSize = snapshot.canvasSize,
       _pasteboardReach = snapshot.pasteboardReach,
       _tileSize = snapshot.tileSize,
       _laidBounds = snapshot.laidBounds,
       _surface = snapshot,
       _owned = snapshot.keptTilesNotSharedWith(sharedWith);

  /// Which cel these pixels are — the blob header wants it, and a crash
  /// dump of the room can then say which drawing it was looking at.
  final BrushFrameKey key;

  /// The cel's revision these pixels were, where the one that took them
  /// knows it (`BrushFrameStore.adoptPasteboardReach`) — kept with them
  /// through a park, so the cel given them back is at it again
  /// (`BrushFrameStore.markCelEdited`'s `backTo` has why). Null: a new
  /// revision, as any edit takes.
  final int? revision;

  final CanvasSize _canvasSize;

  /// The wall the picture stood behind (I-109), kept with its size.
  final PasteboardReach _pasteboardReach;
  final int _tileSize;

  /// Where a file's picture lies on it (F-374-Q8), kept with the two sizes
  /// and for theirs: four numbers, no tile. A picture put back without it
  /// would refuse its own tiles past the wall.
  final DirtyRegion? _laidBounds;

  /// What each text of the picture SAYS, bottom → top — kept HERE through
  /// a park, with the two sizes above: a picture put back together without
  /// its texts would undo a stroke by deleting every letter on the cel.
  ///
  /// A text's settings are a few numbers. Its PLATE is tiles, and those
  /// are kept — billed, parked, read back — as every other tile of the
  /// picture is ([_owned], [_sharedPlaces]).
  ///
  /// ↩️The texts were kept here WHOLE, plates and all, 「not billed. A plate
  /// is the size of the letters it holds」 — and the letters can be the size
  /// of the canvas. An entry that held a replaced plate weighed nothing:
  /// two hundred moves of a large title were a gigabyte the byte budget
  /// could not see (found reading it back, 2026-10-06, before the text
  /// tool could make one).
  ///
  /// ⚠️Filled in by [_releaseTiles], with [_sharedPlaces] and for its
  /// reason: only a snapshot that has let go of its picture needs them
  /// apart from it.
  List<_SaidText>? _texts;

  /// The picture's photos (I-97), kept here beside [_texts] and for its
  /// reason: they are no tiles, so nothing parked brings them back. Each is
  /// a few numbers — the pool file stays where it is.
  List<CelPhoto>? _photos;

  /// WHERE the tiles somebody else is holding are — places only: which
  /// tile of the picture, never the tile.
  ///
  /// 🚨★★★**IT HELD THE TILES THEMSELVES, AND THAT QUIETLY DEFEATED
  /// PARKING.** The comment here said they「cost this snapshot nothing」
  /// because somebody else holds them — true at the instant of measuring,
  /// and false the moment the picture moves past them. A tile that is
  /// [_owned] by entry n is [_shared] by every entry below n, and [park]
  /// dropped `_owned` while keeping `_shared`: the deep prefix reported
  /// zero and the bytes stayed. 🧪Measured on a 60-tap pass, parking the
  /// whole prefix: **billed 34.3 MiB, freed 22.3 MiB, 12.0 MiB still
  /// pinned** by this field alone (2026-09-09).
  ///
  /// ⛔So it cannot hold a tile at all now. The rebuild takes them from
  /// the surface handed to [surfaceOver], which by the stack's own LIFO
  /// order is the very surface this one was measured against.
  ///
  /// ⚠️**AND IT IS FILLED IN BY [_releaseTiles], NOT BY THE CONSTRUCTOR.**
  /// It can only be computed while [_surface] is still here, and it is
  /// only ever NEEDED once [_surface] is gone — so building it eagerly
  /// walked the whole cel for every snapshot ever made, parked or not.
  /// A pair holds two of these, and a stroke makes a pair: 🧪two full
  /// walks of the cel per commit, spent on an answer almost none of them
  /// would be asked for. Null until the tiles are let go.
  Set<KeptTilePlace>? _sharedPlaces;

  /// The tiles only this snapshot holds — the drawing's, and its texts'
  /// plates' — null once they are on disk.
  Map<KeptTilePlace, BitmapTile>? _owned;

  BitmapSurface? _surface;

  /// The file, when there was anything worth writing. ⛔NOT the answer to
  /// "has it parked" — a snapshot that owned no tile lets go of its
  /// surface without writing a byte, and asking this would call that one
  /// resident forever.
  String? _parkedPath;

  /// Whether the tiles have left RAM, by either route.
  bool _letGo = false;

  /// A parked payload read back EARLY — for the step after the one being
  /// taken, so the pictures it will show can be ready before it lands —
  /// and the surface it leaned on while it was put together.
  ///
  /// 🚨★★★**PROVISIONAL UNTIL A STEP ADOPTS IT.** Its shared half was taken
  /// from [against], and [surfaceOver] adopts it only when the cel it is
  /// handed is that SAME object. Anything else — the cel moved on in
  /// between, a lift erased part of it — falls through to the exact read
  /// from the file, which is why the file stays until an adoption. A
  /// read-ahead that leaned on the wrong surface therefore costs the
  /// pictures it warmed and nothing more: a wrong picture cannot be put
  /// together from it.
  ///
  /// ⚠️[against] is WEAK. Held strongly it would pin the whole surface it
  /// leaned on — the shape of the 12 MiB [_sharedPlaces] records — and a
  /// surface that is gone cannot be the one a step hands in anyway.
  ({
    WeakReference<BitmapSurface>? against,
    BitmapSurface surface,
    Map<KeptTilePlace, BitmapTile> owned,
  })?
  _ahead;

  /// Its parked bytes as a step that puts it back read them before it wrote
  /// a cel ([readParkedFirst]) — what that step's put-back ([surfaceOver])
  /// is put together of in the file's place, once: the step puts back what
  /// it read. RAM like a read-ahead till then, and given back as one is
  /// ([dropReadAhead]).
  Uint8List? _readFirst;

  bool get isParked => _letGo;

  /// Its picture while it is here and nothing moves it out — not dropped,
  /// no [park] under way: a park is writing what it holds. Null otherwise,
  /// and once parked: a park lets the picture go ([_releaseTiles]).
  BitmapSurface? get heldHere =>
      _dropped || _parking != null ? null : _surface;

  /// RAM this snapshot is holding on its own: zero once parked, because
  /// the bytes are then a file — unless a read-ahead brought them back
  /// early ([_ahead]), and then they are RAM like any other until a step
  /// adopts them or the budget takes them back.
  int get residentBytes =>
      ownBytesOf(_owned?.values ?? const []) +
      ownBytesOf(_ahead?.owned.values ?? const []) +
      (_readFirst?.length ?? 0);

  /// Every DRAWING tile this snapshot alone holds IN RAM, with its
  /// coordinate — of the tiles [residentBytes] counts: the owned half, and
  /// a read-ahead copy's owned half too. Nothing once parked, for a parked
  /// snapshot's tiles are a file, and a file holds no picture.
  ///
  /// ⚠️The drawing's, and not a plate's, though [residentBytes] counts
  /// both. Whoever visits asks the store whether a cel still holds the tile
  /// at that coordinate (`BrushFrameStore.holdsTile`), and the store
  /// answers for drawings: a plate handed over here would be asked about
  /// as a drawing tile, and called nobody's while its text is on screen.
  void visitResidentOwnedTiles(
    void Function(TileCoord coord, BitmapTile tile) visit,
  ) {
    for (final owned in [_owned, _ahead?.owned]) {
      for (final entry in (owned ?? const {}).entries) {
        if (entry.key.text == null) {
          visit(entry.key.coord, entry.value);
        }
      }
    }
  }

  /// The surface, read back from the room if it is parked — or NULL when
  /// the payload will not come back.
  ///
  /// ⛔**Nullable, and never the shared tiles alone.** A snapshot that
  /// answered with only the tiles it happens to still hold would be a
  /// surface with holes where the drawing was, and undo would silently
  /// paint that over the picture. A refusal is honest: the caller leaves
  /// the canvas exactly as it is.
  ///
  /// Reading is SYNCHRONOUS, and that is the shape undo has: the stack is
  /// stepped from a keystroke. It is affordable because the spill parks
  /// the DEEP end — the entry the user is about to press Ctrl+Z on is the
  /// last one that would ever be on disk.
  ///
  /// 🚨★★★**[live] IS THE SURFACE THIS ONE WAS MEASURED AGAINST**, which
  /// for a history entry is simply the cel as it stands right now: the
  /// stack steps LIFO, so when entry n is undone the cel IS entry n's
  /// post-surface, and when it is redone the cel IS its pre-surface. Both
  /// are the `sharedWith` this snapshot was built with. The shared tiles
  /// are read back out of it rather than held here — see [_sharedPlaces]
  /// for the 12 MiB that cost.
  ///
  /// ⛔It REFUSES rather than guessing when [live] cannot answer for a
  /// shared coordinate. A surface assembled from a stale base would be the
  /// wrong picture painted over the right one, which is worse than the
  /// undo not happening.
  ///
  /// ⚠️A read-ahead ([readAhead]) is ADOPTED here rather than read a second
  /// time — but only against the very surface it leaned on ([_ahead]).
  ///
  /// ★[live] is ASKED, and only by a parked snapshot: a resident one is
  /// its own answer. The cel as it stands can be a cel kept in a file, and
  /// asking would thaw it — 🧪F-432, S5_BA: undoing a pasteboard turned
  /// off thawed the 92 cels it had cut, 3.5 s on the UI thread, to read
  /// pictures the undo already held.
  BitmapSurface? surfaceOver(BitmapSurface? Function() live) {
    // ⛔THE DROP COMES FIRST, and [drop]'s own doc is why: it「stays a
    // valid snapshot afterwards — one that answers null」. Without this
    // the shared half would still assemble, and a snapshot whose owned
    // tiles were taken back would answer with a picture full of holes —
    // the one answer this getter exists to refuse.
    if (_dropped) {
      return null;
    }
    final resident = _surface;
    if (resident != null) {
      return resident;
    }
    if (!_letGo) {
      return null;
    }
    final ahead = _ahead;
    final liveNow = live();
    final read = ahead != null && _leanedOn(ahead, liveNow)
        ? (surface: ahead.surface, owned: ahead.owned)
        // A read-ahead that leaned elsewhere still holds the file's half:
        // only the shared half is the cel's.
        : _readBack(liveNow, owned: ahead?.owned);
    _ahead = null;
    if (read == null) {
      return null;
    }
    // Resident again, and the file is dead the moment its bytes are back:
    // a later park writes a fresh one, and leaving this behind would grow
    // the room by a copy per undo.
    _owned = read.owned;
    _surface = read.surface;
    final path = _parkedPath;
    _parkedPath = null;
    // Resident again by every measure — [isParked] has to say so, or a
    // later park would take its own early return and never write.
    _letGo = false;
    if (path != null) {
      ScratchFile.letGo(path);
    }
    return _surface;
  }

  /// [live] asked where [surfaceOver] would ask it — parked — and nothing
  /// put together (`CelsReadFirst`: a step reads every cel before it writes
  /// any). Whether [surfaceOver] would put a picture back: not once
  /// dropped, nor caught mid-park.
  bool readFirst(void Function() live) {
    if (_dropped) {
      return false;
    }
    if (_surface != null) {
      return true;
    }
    if (!_letGo) {
      return false;
    }
    live();
    return true;
  }

  /// Its parked bytes read for a step that will put it back, before the
  /// step writes any cel (`CelsReadFirst`), and kept for that step's
  /// put-back ([_readFirst]): the file they would not read from this moment
  /// — gone, or held by another — or null once they read, or where none
  /// are parked or a read-ahead holds them already ([_ahead]).
  ///
  /// 🚨Answered by the bytes, not by the cel: a put-back whose file would
  /// not read put nothing back and left its step taken — undone, nothing
  /// undone, the cel as it was; a resize undone, its cut put back at its
  /// old size and the cel left empty (🔬probe 4c4ac804d, 공통 12-18).
  String? readParkedFirst() {
    final path = _parkedPath;
    if (path == null || _dropped || _ahead != null || _readFirst != null) {
      return null;
    }
    try {
      _readFirst = ScratchFile.readOrRefused(path);
      return null;
    } on FileSystemException {
      return path;
    }
  }

  /// What [surfaceOver] would answer for [live], read EARLY — for the step
  /// after the one being taken, so its pictures can be made ready before
  /// it lands. Null when the payload will not come back.
  ///
  /// Resident: the surface itself. Parked: put together against [live] and
  /// HELD, file and all, until a step adopts it or the budget takes it
  /// back ([dropReadAhead]; [park] does it too) — see [_ahead] for why a
  /// copy that leaned on the wrong surface is never adopted.
  BitmapSurface? readAhead(BitmapSurface? live) {
    if (_dropped) {
      return null;
    }
    final resident = _surface;
    if (resident != null || !_letGo) {
      return resident;
    }
    final ahead = _ahead;
    if (ahead != null && _leanedOn(ahead, live)) {
      return ahead.surface;
    }
    final read = _readBack(live);
    _ahead = read == null
        ? null
        : (
            against: live == null ? null : WeakReference(live),
            surface: read.surface,
            owned: read.owned,
          );
    return read?.surface;
  }

  /// Gives a read-ahead copy back, and the bytes a step read first
  /// ([_readFirst]). The file they came from is still in the room, so
  /// nothing is lost but the head start.
  void dropReadAhead() {
    _ahead = null;
    _readFirst = null;
  }

  static bool _leanedOn(
    ({
      WeakReference<BitmapSurface>? against,
      BitmapSurface surface,
      Map<KeptTilePlace, BitmapTile> owned,
    })
    ahead,
    BitmapSurface? live,
  ) {
    final against = ahead.against;
    return against == null ? live == null : identical(against.target, live);
  }

  /// The payload put back together against [live] — the shared tiles from
  /// it, the owned ones from the file, or [owned] where they are in hand —
  /// or null when either will not answer.
  ({BitmapSurface surface, Map<KeptTilePlace, BitmapTile> owned})? _readBack(
    BitmapSurface? live, {
    Map<KeptTilePlace, BitmapTile>? owned,
  }) {
    final shared = _sharedTilesFrom(live);
    if (shared == null) {
      return null;
    }
    final path = _parkedPath;
    if (path == null) {
      // It let go without writing anything: it owned no tile, so the
      // shared ones ARE the whole picture and there are no holes in it.
      return (
        surface: _pictureOf(shared),
        owned: const <KeptTilePlace, BitmapTile>{},
      );
    }
    final own = owned ?? _ownedIn(path);
    if (own == null) {
      return null;
    }
    return (surface: _pictureOf({...shared, ...own}), owned: own);
  }

  /// The tiles it alone holds, of the bytes a step read first
  /// ([_readFirst]) or else of the file at [path] — null where they will
  /// not read.
  Map<KeptTilePlace, BitmapTile>? _ownedIn(String path) {
    final bytes = _readFirst ?? ScratchFile.read(path);
    _readFirst = null;
    if (bytes == null) {
      return null;
    }
    try {
      return AnicelCelBlob(bytes).toSurface().keptTiles;
    } on Object {
      return null;
    }
  }

  /// The shared tiles, taken from [live] — or null when it cannot answer
  /// for every place this snapshot expects of it.
  Map<KeptTilePlace, BitmapTile>? _sharedTilesFrom(BitmapSurface? live) {
    final shared = _sharedPlaces;
    if (shared == null) {
      // Never let go, so nothing pinned the places — and a snapshot that
      // still HOLDS its surface never reaches here.
      return null;
    }
    if (shared.isEmpty) {
      return const {};
    }
    if (live == null) {
      return null;
    }
    final tiles = <KeptTilePlace, BitmapTile>{};
    for (final place in shared) {
      final tile = live.keptTileAt(place);
      if (tile == null) {
        return null;
      }
      tiles[place] = tile;
    }
    return tiles;
  }

  /// The picture [kept] is the tiles of: the drawing's as its tiles, and
  /// each text — what it says pinned in [_texts] — with the plate tiles
  /// kept for it. A text none are kept for is a text with no plate. Its
  /// photos are the ones pinned in [_photos].
  BitmapSurface _pictureOf(Map<KeptTilePlace, BitmapTile> kept) {
    final drawing = <TileCoord, BitmapTile>{};
    final plates = <int, Map<TileCoord, BitmapTile>>{};
    for (final entry in kept.entries) {
      final text = entry.key.text;
      final tiles = text == null
          ? drawing
          : plates.putIfAbsent(text, () => <TileCoord, BitmapTile>{});
      tiles[entry.key.coord] = entry.value;
    }
    return BitmapSurface(
      canvasSize: _canvasSize,
      pasteboardReach: _pasteboardReach,
      tileSize: _tileSize,
      tiles: drawing,
      texts: [
        for (final text in _texts ?? const <_SaidText>[])
          CelText(
            id: text.id,
            content: text.content,
            plate: plates[text.id] ?? const {},
          ),
      ],
      photos: _photos ?? const [],
      laidBounds: _laidBounds,
    );
  }

  /// Moves the owned tiles into the run's 휘발성 room. Answers false when
  /// the room refused — the caller then still HOLDS the bytes and has to
  /// decide whether to keep them or drop the entry.
  ///
  /// 🚨★★★**PARK IT BEFORE LETTING GO OF IT**, the same order
  /// `BrushFrameStore._coolLoop` keeps: the write can fail, so the
  /// reference is dropped only once the room has answered yes.
  ///
  /// ⚠️Compression happens HERE, in a background isolate, and nowhere
  /// else. Not at record time — a stroke would pay for a spill that may
  /// never happen — and not inside [VolatileScratchFiles], which takes
  /// bytes and has no opinion about them. Every tool the audit read
  /// compresses on the way OUT, and two of them do it synchronously on
  /// the thread that noticed the pressure; this is that mistake avoided
  /// rather than reproduced.
  /// The park in flight, so a second ask joins it instead of starting a
  /// second one.
  ///
  /// 🚨A park spans an isolate hop, and the window between「encode」and
  /// 「the path is mine」is wide open. Two memory warnings in quick
  /// succession — the OS sends them in bursts — would each encode the same
  /// tiles and each write a file, and only the second path would be
  /// remembered: the first file becomes bytes on the user's disk that
  /// nothing will ever read or remove. The history stack serialises its
  /// own passes; a tool holding a lifted selection does not.
  Future<bool>? _parking;

  Future<bool> park() {
    final parking = _parking;
    if (parking != null) {
      return parking;
    }
    final started = _park();
    _parking = started;
    return started.whenComplete(() => _parking = null);
  }

  Future<bool> _park() async {
    if (isParked) {
      // Parked already — but a read-ahead copy is RAM, and the budget
      // asking again is the budget asking for that too.
      dropReadAhead();
      return true;
    }
    final owned = _owned;
    if (owned == null || owned.isEmpty) {
      // Nothing of its own to move — every tile is somebody else's, so no
      // file would free anything.
      //
      // 🚨★★★**BUT IT STILL HAD TO LET GO.** "Somebody else's" is a claim
      // about the instant it was measured; [_surface] is a reference to
      // the WHOLE picture, and once the drawing moves past those tiles it
      // is the last one holding them. This early return kept it, so the
      // one snapshot the budget was sure cost nothing was the one that
      // went on costing — the same mistake [_sharedPlaces] records, in the
      // branch that looked too trivial to have it.
      _releaseTiles();
      _letGo = true;
      return true;
    }
    // 🎯ONE copy of the payload, not four — see [pressedBlobOnAWorker] for
    // the measurement, and the road cooling takes. ↩️The surface
    // serialised here, straight into a flat buffer (no per-tile defensive
    // copy), and the buffer crossed to the worker; a worker serialises a
    // copy of its own now, handed it a batch of tiles at a time.
    //
    // ⚠️The picture as it would be with these tiles alone: a cel's own
    // stream, so an owned plate tile goes out under its text and comes
    // back under it.
    _pinTextsAndPhotos();
    final picture = _pictureOf(owned);
    final blob = await blobPressedOnAWorker(key, picture);
    final path = await VolatileScratchFiles.write(blob.bytes);
    if (path == null) {
      return false;
    }
    if (_dropped) {
      // 🚨THE ENTRY LEFT THE STACK WHILE THE ENCODE WAS IN THE ISOLATE.
      // [drop] could not give this file back — it did not exist yet, and
      // `_parkedPath` was still null — so the only place that can is here,
      // on the way out. Without it the spill leaves one unreadable,
      // unremovable file per shed entry, which is the exact shape
      // [ParkableCommand.dropPayload] exists to prevent. The window is
      // wide open in practice: the stack sheds and trims from `_push`,
      // synchronously, while this await is parked on the event loop.
      ScratchFile.letGo(path);
      _releaseTiles();
      return true;
    }
    _parkedPath = path;
    _releaseTiles();
    _letGo = true;
    return true;
  }

  /// Lets go of the tiles — and pins [_sharedPlaces] on the way out.
  ///
  /// 🚨★★★**THE TWO ARE ONE STEP, AND THAT IS THE WHOLE REASON THIS IS A
  /// METHOD.** Which coordinates somebody else holds can only be worked
  /// out while [_surface] is still here, and it is only ever ASKED for
  /// after [_surface] is gone. Written as two statements the answer was
  /// built in the CONSTRUCTOR — for every snapshot ever made, parked or
  /// not — which is a walk of the whole cel, twice per commit, for an
  /// answer almost none of them are asked. Written as one step, exactly
  /// the snapshots that let go pay for it, and the order cannot be got
  /// wrong: there is no way to drop the surface without pinning the
  /// coordinates first.
  ///
  /// ⚠️Idempotent on purpose — the dropped-mid-encode branch of [_park]
  /// releases without setting [_letGo], so a later [park] can arrive
  /// here a second time and must not throw or widen the answer.
  void _releaseTiles() {
    final surface = _surface;
    if (surface != null) {
      final owned = _owned;
      _pinTextsAndPhotos();
      _sharedPlaces = {
        for (final place in surface.keptTiles.keys)
          if (owned == null || !owned.containsKey(place)) place,
      };
    }
    _owned = null;
    _surface = null;
  }

  /// Pins what each text SAYS ([_texts]) and the photos ([_photos]) while
  /// the picture is still here to be read — once, by whichever needs them
  /// first: the park, which writes the picture's own stream, or the letting
  /// go.
  void _pinTextsAndPhotos() {
    final surface = _surface;
    if (surface != null) {
      _texts ??= [
        for (final text in surface.texts)
          (id: text.id, content: text.content),
      ];
      _photos ??= surface.photos;
    }
  }

  /// The entry holding this is leaving the stack: nobody can ask for
  /// these bytes again, so the room takes the file back.
  ///
  /// ⚠️It stays a valid snapshot afterwards — one that answers null. The
  /// alternative, leaving it able to read a file that is gone, is the
  /// same answer by a slower route.
  void drop() {
    // ⚠️SET FIRST, and it is the whole point of the flag: a park may be in
    // the isolate right now, in which case there is no path to remove yet
    // and [_park] has to do it when it lands. Reading `_parkedPath` alone
    // made this a silent no-op exactly when the room was busiest.
    _dropped = true;
    dropReadAhead();
    final path = _parkedPath;
    if (path == null) {
      return;
    }
    _parkedPath = null;
    ScratchFile.letGo(path);
  }

  /// Whether the entry holding this has left the stack. Never unset: an
  /// entry does not come back, and a park that lands afterwards must give
  /// its file straight back rather than record it.
  bool _dropped = false;
}
