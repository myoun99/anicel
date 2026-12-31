import '../core/in_flight.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/brush_frame_key.dart';
import '../models/canvas_size.dart';
import '../models/movie_cel.dart' show movieCelOf;
import 'brush_frame_store.dart';

/// The cels a render looks at ([CelRead.look]) — a film's frames, a
/// still, a panel's picture — each held for ONE frame after the last frame
/// that looked at it, under what was looked at: the cel, the revision it
/// stood at and the canvas size it was read at.
///
/// 🚨★★★A RENDER LOOKS AND LETS GO (card `render-reads-thaw-into-hot`;
/// `gpu-canonical-store-Q10`, 유저 2026-11-10 「추천대로 법 지키도록」): a
/// picture made for a file or a panel reads the cels nobody is drawing on
/// and leaves the store as it found them — no hot tier, no place in line,
/// no display cache. What a look decodes is held here, outside every
/// budget, so only what the frame being drawn and the one before it looked
/// at: a cel drawn by frames in a row is read once for the row.
///
/// ↩️On the engine (7′), until that answer, a render read its cels as
/// playback reads them — thawed hot ([BrushFrameStore.thawAhead]), the
/// display cache seeded — which is what took a 13-cut film's storyboard
/// from 149 to 529MB of the hot tier on 09-28.
///
/// ⚠️The second hold by two frames: the export's pictures are held so too
/// (`HeldPictures`). Apart while they are two — a picture is made in turns
/// and let go by hand, a cel's pixels are read at once and left to the
/// collector. A third is where they share a law.
/// ↩️「Left to the collector」 till 2026-12-03: a kept cel a look thaws
/// off the UI thread is stored on the engine as its shell, its blocks
/// given back by hand once the engine's copy has read them
/// (`BrushFrameStore.lookAhead`, `CelShells.shellsOfLaid` — 관제, card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file, D′);
/// only one the engine has no room for is still the collector's. 🔬The
/// Surface, a copy of the 1,500-cut file, its conte played: 1,095 cels
/// thawed in 13 s (h46), their blocks 345 to 469 MB/s of what the
/// collector promoted (h44), the process at 2.7 GB after ten seconds
/// and 6.3 with that weight told nowhere (h34). The pictures are let go
/// by hand still, and their law apart.
///
/// 🚨WHAT A FRAME READS AHEAD IS ITS OWN UNTIL IT IS DRAWN ([ahead]): a
/// kept cel is thawed off the UI thread ([BrushFrameStore.lookAhead]) before
/// the frame draws, and frames are made several at a time — a walk asks for
/// the next ones before it waits — so the looks have gone on a frame or two
/// by the time the last cel of one is in. ⛔Not held by the looks alone: a
/// cel read for the third frame of three is let go by the first two as
/// they are drawn, and its frame would read it again as it draws, on the UI
/// thread. So each frame holds what it read ([LooksAhead]), and the looks
/// hold it beside that for the frame after.
///
/// 🚨WHAT THE LOOKS HOLD KEEPS ITS SLOTS ON THE ENGINE ([_tilesHeld], stood
/// on through [BrushFrameStore.looksStandOn]): a kept cel a look thaws is
/// a shell where the engine stored it, and a tile of one whose slot a full
/// pool let go reads the cel's kept bytes again — the whole cel decoded on
/// the thread that draws (card cel-thaw-holds-the-ui-thread, 13 to 32 ms a
/// cel). So what this frame and the frame before hold, and what each frame
/// reading ahead holds ([LooksAhead]), is stood on as the frame an editor
/// stands on is (`TilesStoodOn`). 🗣️관제 (2026-12-03, card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file: D′,
/// 「보는 동안 슬롯을 지키는 것을 같은 레인에」).
class CelLooks {
  /// Looks at [store]'s cels, standing on what they hold
  /// ([BrushFrameStore.looksStandOn]) — but the cels of [given], which are
  /// looked at as they were handed, whatever the store holds of them since.
  CelLooks(
    this.store, {
    this.forAFile = false,
    Map<BrushFrameKey, BitmapSurface> given = const {},
  }) : _given = {
         for (final MapEntry(key: cel, value: surface) in given.entries)
           store.canonicalKeyOf(cel): surface,
       } {
    store.looksStandOn(this, _tilesHeld);
  }

  /// The surfaces handed with these looks, by their cels.
  final Map<BrushFrameKey, BitmapSurface> _given;

  BitmapSurface? _givenOf(BrushFrameKey cel) =>
      _given.isEmpty ? null : _given[store.canonicalKeyOf(cel)];

  /// Whether a file is made of these, which goes without no cel unasked: a
  /// cel noted unreadable (`UnreadableCels`) is looked at like any other,
  /// and stops the picture where it would not read. A screen's looks go by
  /// the note: such a cel is skipped till its content changes (유저
  /// 2026-10-16) or the app reads it again (유저 2026-12-18).
  ///
  /// 🚨WHO LOOKS SAYS IT, AND THE NOTE IS NOT TOUCHED. ↩️A file took the
  /// notes of its cels back as its frame began (`celsAsWritten`), and drew
  /// the frame a wait later: a canvas behind the window that read the cel
  /// meanwhile noted it again, and the frame went out without it, telling
  /// no one (card the-export-preview-shows-a-frame-without-saying-a-
  /// picture-is-missing, 검증/서피스 2026-12-26).
  final bool forAFile;

  /// The store looked at.
  final BrushFrameStore store;

  var _thisFrame = <_Looked, BitmapSurface?>{};
  var _frameBefore = <_Looked, BitmapSurface?>{};

  /// What [ahead] is reading now: a frame that looks at a cel another frame
  /// is reading waits for that reading.
  final InFlight<_Looked, BitmapSurface?> _reading = InFlight();

  /// The frames reading ahead through these looks, each while it lives
  /// ([ahead]): what each holds is stood on beside this frame's and the
  /// frame before's ([_tilesHeld]). Weak — a frame's hold goes with the
  /// frame, and nobody is told.
  final List<WeakReference<LooksAhead>> _aheads = [];

  /// The tiles of every surface held now: this frame's, the frame
  /// before's, and what each frame reading ahead holds ([_aheads]).
  Iterable<BitmapTile> _tilesHeld() sync* {
    for (final surface in _given.values) {
      yield* surface.tiles.values;
    }
    _aheads.removeWhere((ahead) => ahead.target == null);
    final held = [
      _thisFrame,
      _frameBefore,
      for (final ahead in _aheads)
        ahead.target?._read ?? const <_Looked, BitmapSurface?>{},
    ];
    for (final read in held) {
      for (final surface in read.values) {
        if (surface != null) {
          yield* surface.tiles.values;
        }
      }
    }
  }

  /// How many cels have been read from [store] (test hook) — a cel held
  /// from the frame before reads none.
  int get reads => _reads;
  int _reads = 0;

  /// How many cels are held right now (test hook): what this frame and the
  /// frame before it looked at, and found something in.
  int get held => [
    ..._thisFrame.values,
    ..._frameBefore.values,
  ].nonNulls.length;

  /// Every surface held now — this frame's and the frame before's — for
  /// whoever weighs what a look keeps outside the store's budgets
  /// (`collectMemoryCensus`); what a frame read ahead and still holds is
  /// that frame's to tell ([LooksAhead.surfaces]).
  Iterable<BitmapSurface> get surfaces => [
    ..._thisFrame.values.nonNulls,
    ..._frameBefore.values.nonNulls,
  ];

  /// The bytes this and [frames] — the frames reading ahead through it, by
  /// what each holds ([LooksAhead]) — hold BESIDE the store: a surface
  /// once, however many of them hold it, by what it keeps as the store
  /// weighs a hot one ([BitmapSurface.keptTileBytes]), and none the store
  /// holds hot, which is in the store's own count
  /// ([BrushFrameStore.hotBakedBytes]).
  int bytesBesideTheStore(Iterable<LooksAhead> frames) {
    final weighed = Set<BitmapSurface>.identity();
    var bytes = 0;
    for (final read in [
      _thisFrame,
      _frameBefore,
      for (final frame in frames) frame._read,
    ]) {
      for (final MapEntry(key: looked, value: surface) in read.entries) {
        if (surface != null &&
            !identical(store.hotBakedSurfaceOrNull(looked.cel), surface) &&
            weighed.add(surface)) {
          bytes += surface.keptTileBytes;
        }
      }
    }
    return bytes;
  }

  /// [cel]'s pixels at [canvasSize] as a look reads them
  /// ([BrushFrameStore.currentSurfaceWithoutReplay]) — this frame's, or the
  /// frame before's, or what its frame read [ahead], else read now — or
  /// null where the store keeps none at that size.
  ///
  /// A movie's picture is read and never held: the movie tier keeps it,
  /// and its budget says for how long.
  BitmapSurface? surfaceOf(
    BrushFrameKey cel, {
    required CanvasSize canvasSize,
    LooksAhead? ahead,
  }) {
    if (_givenOf(cel) case final given?) {
      return given;
    }
    if (_isAMovies(cel)) {
      return _read(cel, canvasSize);
    }
    final looked = _lookedAt(cel, canvasSize);
    if (_takes(looked)) {
      return _thisFrame[looked];
    }
    final read = ahead?._read;
    final surface = read != null && read.containsKey(looked)
        ? read[looked]
        : _read(cel, canvasSize);
    _hold(looked, surface);
    return surface;
  }

  /// Whether [cel] is one of a movie's: its picture the movie tier's, in
  /// hand or not — none of it held here, nor that it read as nothing while
  /// its picture is not decoded.
  ///
  /// 🐞↩️Until 12-19 this asked whether the picture was in hand
  /// ([BrushFrameStore.hasMovieCel]): one not decoded yet was held as a cel
  /// of nothing, the frame made of it weighed as drawing nothing, and the
  /// warmer walked past it — made under the playhead instead (card
  /// a-movie-row-plays-slower-after-twenty-seconds-on-the-galaxy-tab).
  bool _isAMovies(BrushFrameKey cel) =>
      movieCelOf(store.canonicalKeyOf(cel).pictureId.cel) != null;

  /// Holds what [looked] read, for this frame and the one after — save a
  /// read that answered nothing for a cel [store] holds at that size
  /// ([BrushFrameStore.holdsAt]): one that was not read THIS time, which
  /// the next frame's look reads again.
  ///
  /// 🚨↩️Held, such a nothing was carried from frame to frame for as long
  /// as frames in a row looked at the cel ([_takes]) — each picture made
  /// without it, read as one made of nothing (card
  /// stroke-tiles-show-another-frames-picture, 12-16).
  void _hold(_Looked looked, BitmapSurface? surface) {
    if (surface != null || !store.holdsAt(looked.cel, looked.canvasSize)) {
      _thisFrame[looked] = surface;
    }
  }

  /// Whether [cel] at [canvasSize] is in hand — held, or a movie's, which
  /// the movie tier holds: [surfaceOf] would read nothing.
  bool holds(BrushFrameKey cel, {required CanvasSize canvasSize}) {
    if (_givenOf(cel) != null) {
      return true;
    }
    if (_isAMovies(cel)) {
      return store.hasMovieCel(cel, canvasSize);
    }
    final looked = _lookedAt(cel, canvasSize);
    return _thisFrame.containsKey(looked) || _frameBefore.containsKey(looked);
  }

  /// Reads [cels] at [canvasSize] AHEAD of a frame's drawing, off the UI
  /// thread ([BrushFrameStore.lookAhead]): each held as [surfaceOf] holds
  /// it, one held already or being read for another frame read by no one
  /// again — and all of them in hand for that frame's drawing, whatever
  /// frames the looks go on to before it ([LooksAhead]).
  ///
  /// Never throws: a cel that will not read is left to the drawing, which
  /// reads it and says why ([surfaceOf]). A movie's is the movie tier's.
  ///
  /// Read [into] the hold the frame made before the read, where it made
  /// one: a frame weighed while it reads counts each cel from the moment it
  /// is read ([LooksAhead.new]).
  Future<LooksAhead> ahead(
    Iterable<BrushFrameKey> cels, {
    required CanvasSize canvasSize,
    LooksAhead? into,
  }) async {
    final hold = into ?? LooksAhead();
    if (!_aheads.any((ahead) => identical(ahead.target, hold))) {
      _aheads.add(WeakReference(hold));
    }
    await Future.wait([
      for (final cel in cels)
        if (_givenOf(cel) == null && !_isAMovies(cel))
          _readAheadInto(hold._read, cel, canvasSize),
    ]);
    return hold;
  }

  Future<void> _readAheadInto(
    Map<_Looked, BitmapSurface?> read,
    BrushFrameKey cel,
    CanvasSize canvasSize,
  ) async {
    final asked = _lookedAt(cel, canvasSize);
    if (!_takes(asked)) {
      final BitmapSurface? surface;
      try {
        surface = await _reading.join(asked, () {
          _reads += 1;
          return store.lookAhead(asked.cel, canvasSize: canvasSize);
        });
      } on Object {
        return;
      }
      // An edit that landed while it was read gave the cel another
      // revision, and what was read is not known to be of either: the
      // drawing reads it.
      if (_lookedAt(cel, canvasSize) != asked) {
        return;
      }
      _hold(asked, surface);
      read[asked] = surface;
      return;
    }
    read[asked] = _thisFrame[asked];
  }

  /// Whether [looked] is held — this frame's, or the frame before's, which
  /// this frame takes.
  bool _takes(_Looked looked) {
    if (_thisFrame.containsKey(looked)) {
      return true;
    }
    if (!_frameBefore.containsKey(looked)) {
      return false;
    }
    _thisFrame[looked] = _frameBefore.remove(looked);
    return true;
  }

  /// Keeps what [cels] were looked at as at [canvasSize] for one more
  /// frame — the cels of a picture handed again, which looks at none of
  /// them: without it, the frame after a held drawing that changes one row
  /// would read every row again.
  void carry(Iterable<BrushFrameKey> cels, {required CanvasSize canvasSize}) {
    for (final cel in cels) {
      _takes(_lookedAt(cel, canvasSize));
    }
  }

  /// Starts the next frame: what the frame before the last one looked at,
  /// and the last one did not, is let go ([_letGoOf]); what the last one
  /// looked at is kept for one more.
  void nextFrame() {
    _letGoOf(_frameBefore);
    _frameBefore = _thisFrame;
    _thisFrame = {};
  }

  /// Lets go of everything held ([_letGoOf]) — the run is over.
  void letGo() {
    _letGoOf(_frameBefore);
    _letGoOf(_thisFrame);
    _thisFrame = {};
    _frameBefore = {};
  }

  /// Lets go of what [held] read, its pixels here and nothing the engine
  /// holds of it: that is kept for the next look at the same kept bytes
  /// ([BrushFrameStore.keepShellOf]; card
  /// `let-go-cels-keep-their-gpu-tiles`, 유저 2026-11-16 03:10 — a ghost
  /// turned on read every cel again from the file and put every tile back
  /// on the engine once the walk let go of its cels).
  void _letGoOf(Map<_Looked, BitmapSurface?> held) {
    for (final MapEntry(key: looked, value: surface) in held.entries) {
      if (surface != null) {
        store.keepShellOf(
          looked.cel,
          surface,
          canvasSize: looked.canvasSize,
          revision: looked.revision,
        );
      }
    }
  }

  _Looked _lookedAt(BrushFrameKey cel, CanvasSize canvasSize) {
    final canonical = store.canonicalKeyOf(cel);
    return (
      cel: canonical,
      revision: store.sourceRevisionOf(canonical),
      canvasSize: canvasSize,
    );
  }

  BitmapSurface? _read(BrushFrameKey cel, CanvasSize canvasSize) {
    _reads += 1;
    return store.currentSurfaceWithoutReplay(
      cel,
      canvasSize: canvasSize,
      read: CelRead.look,
    );
  }
}

typedef _Looked = ({BrushFrameKey cel, int revision, CanvasSize canvasSize});

/// What one frame read ahead of its drawing ([CelLooks.ahead]): in hand for
/// that drawing ([CelLooks.surfaceOf]) whatever frames the looks went on to
/// meanwhile, and let go with the frame that holds it — nobody is told, so
/// nobody can forget to.
final class LooksAhead {
  /// A frame's hold with nothing read yet ([CelLooks.ahead] reads into
  /// it). ⛔Not made by the read and handed back when every cel is in: a
  /// cel read while the frame's others were still to come was held by a map
  /// nobody could weigh once the looks had gone on two frames.
  LooksAhead() : _read = {};

  final Map<_Looked, BitmapSurface?> _read;

  /// The surfaces read, for whoever weighs them while the frame holds this.
  Iterable<BitmapSurface> get surfaces => _read.values.nonNulls;
}
