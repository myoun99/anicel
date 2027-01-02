import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show Listenable, ValueNotifier, visibleForTesting;

import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../../core/lru.dart';
import '../../core/once_a_microtask.dart';
import '../../core/tree_nodes.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/composite_tree.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/cut_position.dart';
import '../../models/fx_plugin_run.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/project.dart';
import '../../native/app_gpu_engine.dart' show FrameKernelsToCome;
import '../../native/engine_chain_holds.dart';
import '../../native/engine_frame_tools.dart' show appEngineFrameToolsOpen;
import '../../services/brush_frame_store.dart' show CelUnreadableNow;
import '../../services/cel_content_notes.dart';
import '../../services/cel_looks.dart';
import '../../services/playback/cut_frame_composite_signature.dart';
import '../../services/playback/frame_demand.dart';
import '../../services/step_aside.dart' show TurnOfWork;
import '../canvas/canvas_layer_stack_view.dart';
import '../quiet_turns.dart';
import 'engine_frame_picture_store.dart';
import 'layer_frame_image_cache.dart';
import 'picture_failure_report.dart';
import 'playback_cache_budget.dart' show playbackCacheBudgetBytes;
import 'playback_pictures.dart';
import 'stacked_frame_picture.dart';

/// A frame as its cels stand now ([StackedFrame]), and the first throw a
/// cel's reading gave — the cel drawn without, and noted unless it was the
/// first [missed]: one the picture's key names still — whose kept bytes
/// would not read this moment ([CelUnreadableNow]), noted nowhere, or any a
/// file is made of ([CelLooks.forAFile]).
typedef FrameDrawingNow = ({
  StackedFrame frame,
  (Object, StackTrace)? thrown,
  (Object, StackTrace)? missed,
});

/// A cel as a frame's key reads it at one moment
/// ([FramePictures.celNow]): whether the picture is made of it, and at
/// which revision.
typedef CelAsOf = ({BrushFrameKey cel, bool drawn, int revision});

/// How a frame's key reads a cel where it is not read now: the cel as it
/// was, or null for as it is now ([FramePictures.keyOfStack]).
typedef _CelReading = CelAsOf? Function(BrushFrameKey cel);

/// A frame's key as [FramePictures._standing] read it: of [cut] as it was,
/// on [page], with each cel its tree stacked as it stood then and each
/// plug-in's run it signs ([pluginRunsOf]) — [stoodIn] where its cut was
/// the one stood in ([FramePictures.cutStoodIn]).
///
/// 🚨NOT THE TREE IT WAS READ FROM: a frame in the making holds that for
/// its making alone ([FramePictures._treeInTheMaking]). ↩️It was kept here
/// with the key, and a reading is kept for every frame the walk signs —
/// on a storyboard of 1,500 cuts that is the film's every frame, ~9,600
/// of them signed as conte play begins. 🔬Their trees were ~4 of a
/// reading's ~7 KB, and the readings 80 of the 109 MB the UI isolate's
/// heap grew by over ten seconds of that play, which its old collection
/// marked again and again (Surface Pro 11, 12-03, a full collection's
/// census before and after, card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
typedef _Stood = ({
  Cut cut,
  bool stoodIn,
  FramePage page,
  FramePictureKey key,
  _CelsAsRead cels,
  List<FxPluginRun> runs,
  _CelsStamp celsRead,
});

/// The cels a frame's key read ([FramePictures._stoodNow]), bottom to top,
/// each at the revision and the drawn-ness it was read at: its cels in one
/// list, and those two of each in another, at the same place.
///
/// 🚨NOT A RECORD A CEL: a reading is kept for every frame a walk signs
/// (above). 🔬A record each was 17.4 of the 61.9 MB the UI isolate's live
/// heap grew by over ten seconds of conte play on the Surface's 1500-cut
/// test file — 365,900 of them beside the lists that held them (12-03,
/// card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
final class _CelsAsRead {
  _CelsAsRead(List<CelAsOf> read)
    : _cels = List.generate(read.length, (at) => read[at].cel, growable: false),
      _asRead = List.generate(read.length, (at) {
        final (:revision, :drawn, cel: _) = read[at];
        return revision * 2 + (drawn ? 1 : 0);
      }, growable: false);

  final List<BrushFrameKey> _cels;

  /// Each cel's revision twice over, and one more where it was drawn.
  final List<int> _asRead;

  /// The cels the frame's tree stacks, bottom to top — one it was not
  /// drawn of among them ([drawn]).
  Iterable<BrushFrameKey> get stacked => _cels;

  /// The cels the frame's picture is drawn of, bottom to top: those its
  /// tree stacks that were drawn as it was read
  /// ([FramePictures._drawn]).
  List<BrushFrameKey> get drawn => [
    for (var at = 0; at < _cels.length; at++)
      if (_asRead[at].isOdd) _cels[at],
  ];

  /// Whether each stands as [stands] answers of it as it was read.
  bool every(
    bool Function(
      BrushFrameKey cel, {
      required int revision,
      required bool drawn,
    })
    stands,
  ) {
    for (var at = 0; at < _cels.length; at++) {
      final read = _asRead[at];
      final drawn = read.isOdd;
      final revision = (read - (drawn ? 1 : 0)) ~/ 2;
      if (!stands(_cels[at], revision: revision, drawn: drawn)) {
        return false;
      }
    }
    return true;
  }

  /// Whether any of them is one [test] answers of.
  bool any(bool Function(BrushFrameKey cel) test) => _cels.any(test);
}

/// What is kept for each frame's picture ([DemandedPicture]): by its cut's
/// id, and its frame, paper and ghosts as one number ([_numberOf]).
///
/// ⛔Not under a record of the four: each asking built one and looked it
/// up by a record's hash and its generic == — 🔬6% of the UI isolate's
/// samples while the conte played the Surface's 1500-cut test file, the
/// budget's walks asking every step's frames (2026-12-04, card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
final class _ByPicture<V> {
  final Map<CutId, Map<int, V>> _byCut = {};

  V? operator [](DemandedPicture picture) =>
      _byCut[picture.cut.id]?[_numberOf(picture)];

  void operator []=(DemandedPicture picture, V value) =>
      (_byCut[picture.cut.id] ??= {})[_numberOf(picture)] = value;

  void remove(DemandedPicture picture) =>
      _byCut[picture.cut.id]?.remove(_numberOf(picture));

  int get length {
    var count = 0;
    for (final frames in _byCut.values) {
      count += frames.length;
    }
    return count;
  }

  void clear() => _byCut.clear();

  /// [picture]'s frame, its paper and its ghosts as one number — one for
  /// each three, whatever the frame.
  static int _numberOf(DemandedPicture picture) =>
      (picture.frameIndex * 2 + (picture.paintPaper ? 1 : 0)) *
          FrameGhosts.values.length +
      picture.ghosts.index;
}

/// The frames read under one tree stamp ([FramePictures._standing]), read
/// as a map and written by [keep] and [clear] alone.
///
/// 🚨EQUAL KEYS READ ARE ONE OBJECT: a frame held over another is kept
/// under that frame's key itself, so a walk, a window or the store that
/// asks after the two tells them equal at a glance ([FramePictureKey.==]).
/// ↩️Each reading kept the key it signed, and a held frame was told equal
/// to the one it holds by walking both signatures through, at every step
/// of every walk — 🔬12% of the UI isolate's samples while the conte played
/// the Surface's 1500-cut test file, its frames held a cut long, the
/// budget's two walks some 6,000 steps a lay (2026-12-04, card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
///
/// ⛔No key outlives the readings kept under it: each is counted by the
/// readings that hold it, and let go of with the last of them.
final class _Readings {
  final _ByPicture<_Stood> _byPicture = _ByPicture();

  /// Each key a reading holds, as the one object of it.
  final Map<FramePictureKey, _KeyRead> _keys = {};

  _Stood? operator [](DemandedPicture picture) => _byPicture[picture];

  /// How many keys the readings hold.
  int get keyCount => _keys.length;

  /// [stood] kept for [picture] — under the key read already where one
  /// equals its own.
  _Stood keep(DemandedPicture picture, _Stood stood) {
    final key = _hold(stood.key);
    final kept = identical(key, stood.key)
        ? stood
        : (
            cut: stood.cut,
            stoodIn: stood.stoodIn,
            page: stood.page,
            key: key,
            cels: stood.cels,
            runs: stood.runs,
            celsRead: stood.celsRead,
          );
    if (_byPicture[picture] case final before?) {
      _letGo(before.key);
    }
    _byPicture[picture] = kept;
    return kept;
  }

  void clear() {
    _byPicture.clear();
    _keys.clear();
  }

  FramePictureKey _hold(FramePictureKey key) {
    final read = _keys[key] ??= _KeyRead(key);
    read.holders += 1;
    return read.key;
  }

  void _letGo(FramePictureKey key) {
    final read = _keys[key]!;
    read.holders -= 1;
    if (read.holders == 0) {
      _keys.remove(key);
    }
  }
}

/// A key the frames read hold ([_Readings]), and how many of them hold it.
final class _KeyRead {
  _KeyRead(this.key);

  final FramePictureKey key;
  int holders = 0;
}

/// What a frame's key read of its cels moves with ([FramePictures._celsNow]):
/// any cel's revision, any crossing empty ↔ drawn, any cel noted as one
/// that will not read or holds pixels of another size, or let go as one.
///
/// ⚠️A device gone moves it as the cels' crossings it made are recorded
/// (`BrushFrameStore.recordWhatWentWithTheDevice`). ⛔Not by the engine
/// itself: a cel's drawn-ness flips as a tile it lost is read, which may be
/// after the engine moved (11-16, tried).
///
/// ⛔Not a record: each frame a walk asks tells its reading's from the one
/// the walk read under ([FramePictures._readUnder]), by a record's generic
/// == — four ints told apart by hand.
final class _CelsStamp {
  const _CelsStamp(
    this._revisions,
    this._content,
    this._unreadable,
    this._drawnNothing,
  );

  final int _revisions;
  final int _content;
  final int _unreadable;
  final int _drawnNothing;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _CelsStamp &&
          other._revisions == _revisions &&
          other._content == _content &&
          other._unreadable == _unreadable &&
          other._drawnNothing == _drawnNothing;

  @override
  int get hashCode =>
      Object.hash(_revisions, _content, _unreadable, _drawnNothing);
}

/// Whether every frame's key kept is checked against its tree stacked anew
/// as it is handed out ([FramePictures.treeStamp]) — the test suite's
/// (`flutter_test_config.dart`): an input of the tree that moves past the
/// stamp throws there, in whichever test moves it. And whether each frame a
/// run names by an earlier one is checked to show what that one does
/// ([FramePictures.isOnePicture]).
bool debugCheckFrameStanding = false;

/// The line the nodes of a frame a canvas stands on are held on
/// ([FramePictures.heldNodes]) — the playback line (`PlaybackCacheBudget`),
/// declared here as `PictureRoom` is: the line knows the pictures, they do
/// not know it.
abstract interface class HeldNodesLine {
  /// How much of the line the nodes held one by one may hold now.
  int get bytesForNodes;

  /// How much of the line nothing holds now.
  int get bytesLeftFree;

  /// The frames' pictures give way to what the nodes hold now.
  void giveWayToNodes();
}

/// 🚨★★★A FRAME IS MADE ONCE, AS ONE PICTURE (one-picture-per-frame ②-2,
/// D7-2-Q3=a — 「쓸데없는 소재를 만들고 싶지 않은 것」): what the warmer makes
/// ahead of a screen is the frame the screen shows — the tree it stacks for
/// it ([stackOf]), drawn by the canvas's own body from each row's stored
/// pixels and kept in the frame picture store under the key that tree is
/// signed by ([FramePictureKey]). A screen shows that picture and makes
/// nothing; a frame two screens show the same way is one picture.
///
/// ↩️The warmer made each ROW's image (`CanvasPictures`), and every screen
/// composited a frame's rows again as it showed it.
class FramePictures implements PlaybackPictures {
  FramePictures({
    required this.store,
    required this.layerImages,
    required this.stackOf,
    required this.pageOf,
    this.treeStamp,
    this.cutStoodIn,
    this.framesInFlight,
    this.line,
    QuietTurns? quietTurns,
  }) : quietTurns = quietTurns ?? QuietTurns.instance {
    layerImages.frameStore.refusedThisMomentMoved.addListener(_refusalsMoved);
  }

  final EngineFramePictureStore<FramePictureKey> store;

  /// Where a row's cel is read from: thawed ahead off the UI thread
  /// ([LayerFrameImageCache.readIn]), its stored pixels
  /// ([LayerFrameImageCache.storedSurfaceOrNull]), and the record of the
  /// cels that could not be read.
  final LayerFrameImageCache layerImages;

  /// The tree a screen stacks for [Cut]'s frame — the canvas's own, no row
  /// live (`EditingCanvas.playedStackAt`), with its ghosts in place or
  /// without — or its ghosts' alone (`EditingCanvas.ghostsOverAt`).
  final List<CompositeNode<CanvasStackRow>> Function(
    DemandedPicture picture,
  )
  stackOf;

  /// The page [DemandedPicture]'s frame is drawn on — the cut's size, the
  /// project's pasteboard and paper, and whether its screen paints that
  /// paper ([DemandedPicture.paintPaper]).
  final FramePage Function(DemandedPicture picture) pageOf;

  /// What every tree [stackOf] stacks reads past its cut, its page, its
  /// cels and whether its cut is the one stood in ([cutStoodIn]) — the
  /// project, the plugins the device has, what moves under the hand — as
  /// one value, the same (`==`) while none of it moved: a frame's key is
  /// read once for as long as it stays ([_standing]). Null where the host
  /// cannot say so — then every reading stacks the frame anew.
  final Object Function()? treeStamp;

  /// Whether a hand moves a frame now — a value dragged, a slider — as each
  /// of its steps is asked for ([giveUpWhatNobodyWaitsFor]).
  final bool Function()? framesInFlight;

  /// The cut the session stands in — the one cut whose frames' trees read
  /// more than their cut: the track's SE rows join its frames alone, and
  /// its camera follows a drag in flight (`EditingCanvas.playedStackAt`).
  /// A frame is read anew as the session comes to its cut or leaves it,
  /// and no other frame is ([_Stood.stoodIn]). Null where the host stands
  /// in none, or says it through [treeStamp].
  ///
  /// 🔬Out of [treeStamp] (2026-12-03, card conte-view-playback-costs-
  /// three-times-the-cpu-on-a-1500-cut-file): in it, every cut a run
  /// crossed let go of every frame read, though a frame of any other cut
  /// stacks the same tree whichever cut is stood in — the conte playback of
  /// the Surface's 1500-cut test file signed ~10k keys a crossing, 52,129
  /// in 10 s of play.
  final CutId? Function()? cutStoodIn;

  /// Whether [picture]'s cut is the one stood in ([cutStoodIn]).
  bool _standsIn(DemandedPicture picture) =>
      cutStoodIn?.call() == picture.cut.id;

  /// Where a frame takes its turn to be rastered ([make]).
  final QuietTurns quietTurns;

  /// How long a frame has taken from its turn to its landing, at the most of
  /// late.
  final QuietSpan _frameSpan = QuietSpan();

  /// Cels with pixels recorded at ANOTHER canvas size: the picture is made
  /// without them. Noted as well at the store's whole-content generation,
  /// as a resize heals such a cel with no revision of its own — a picture
  /// made of the blank stand-in, or kept under a key a heal does not move,
  /// would show it blank for ever after.
  late final CelContentNotes _drawnNothing = CelContentNotes.orTheStoresContent(
    layerImages.frameStore,
  );

  /// 🚨★★★A FRAME MADE AHEAD LOOKS AT ITS CELS AND LETS GO (card
  /// `one-cut-of-fnk02-holds-nine-gigabytes`, Q1, 유저 2026-11-15: 「굽고
  /// 나면 놓는다 (같은 법을 재생 그림에도)」 — the render's law ([CelLooks],
  /// `gpu-canonical-store-Q10`) reaching the walk): what the walk reads to
  /// make a frame's picture ahead of a screen leaves the cel store as it
  /// stood, and is held here outside its budgets. The cels of the frame a
  /// canvas stands on are that canvas's, read as a use
  /// (`FramePictureView`).
  ///
  /// ↩️Read as a use ([LayerFrameImageCache.readIn]), every frame's cels
  /// stood hot once its picture was made, until the hot budget's ceiling —
  /// that tier's one way out. 🔬11-15, main PC, windowless, a 78-frame cut
  /// of 20 rows at the automatic allowance: 63 MB a frame, 4.80 GB at 72
  /// frames under a ceiling of 6.83 GB — its pictures 0.67 GB.
  ///
  /// 🔬After, the same harness (11-16): that cut's walk ran to its end at
  /// 2.4 GB, where it was cut off past 8.2; another cut, its band full,
  /// held 1303 MB where it held 1647 — its hot cels 211 MB, 813 before.
  /// ⚠️The price (the card's Q3): a ghost turned on is thawed from the file
  /// again and put on the engine again — that cut's band refilled in 5.0 s
  /// once every row's onion came on, 1.0 before; in 1.1 s for one row's,
  /// 0.15 before. ⏳The engine's tiles of a cel let go are kept for the
  /// next look by `let-go-cels-keep-their-gpu-tiles` (유저 2026-11-16
  /// 03:10: 「지금 착지하고, GPU 타일을 남기는 일을 바로 다음으로」).
  ///
  /// ⚖️As many frames' cels as the walk makes at a time — its own and the
  /// ones it asks for ahead (`PlaybackPrerenderScheduler`), those only
  /// while there is room ([roomToAskAhead]) — and the frame before them, so
  /// a drawing held over the next frame is read once; none once the walk
  /// rests ([rest]). Weighed with the drawings ([celsLookedAtAhead],
  /// `collectMemoryCensus`).
  late final CelLooks _aheadLooks = CelLooks(layerImages.frameStore);

  /// What the frames in the making read ahead of their drawing ([_make],
  /// [readIn]) — theirs until they are laid, whatever frames the looks have
  /// gone on to — each here from before its first cel is read.
  final Set<LooksAhead> _inTheMaking = Set.identity();

  /// The cels' pixels the frames made ahead hold now — the looks'
  /// ([_aheadLooks]) and what each frame in the making read
  /// ([_inTheMaking]) — for whoever weighs them; one may come more than
  /// once.
  Iterable<BitmapSurface> get celsLookedAtAhead => [
    ..._aheadLooks.surfaces,
    for (final ahead in _inTheMaking) ...ahead.surfaces,
  ];

  /// Frames whose making threw past their cels at the content they hold now
  /// — noted by the key of that content, so a walk does not make them
  /// again and a run is not held for a frame that will not come. A new
  /// content is a new key.
  ///
  /// 🚨EACH WITH THE CELS OF IT THE STORE WAS REFUSED THIS MOMENT
  /// ([BrushFrameStore.isRefusedThisMoment]), and the word holds till they
  /// read ([_isGivenUpOn]): a cel that reads again is the cel it was, so its
  /// frame's key is the one given up on. ↩️It held for good: 🔬검증/서피스
  /// 12-19 06:48, a release — the file let go, the cel read two seconds on,
  /// and the frame stood on white paper still at 33 s, till another was
  /// stepped to (2/2).
  ///
  /// And with the graphics device's refusal, where that is what threw
  /// ([refusalAt]).
  final Lru<FramePictureKey, ({List<BrushFrameKey> cels, GpuRefused? refused})>
  _gaveNothing = Lru(entryCap: () => 256);

  /// 🚨★WHAT THE CHAINS OF A FRAME A CANVAS STANDS ON PUT
  /// ([EngineChainHolds]; card paint-walk-redoes-the-same-work-each-step,
  /// 실측 5): kept as the frame is laid for that canvas ([makeShown]) and as
  /// a stroke's steps are composed into it, so each folder a step or a value
  /// of a drag does not touch runs none of its chain again. What is recorded
  /// into these keeps its plug-ins' steps as well, and into no others
  /// ([EngineChainHolds.ofThePensFrame]).
  ///
  /// ⚖️As many as the playback [line] has room for — the frames' pictures
  /// made ahead give way to them (🗣️유저 2026-10-27, Q3 = c: 「위 폴더는
  /// 하나씩, 재생 메모리 몫 안에서 전부」). The screen is fed by the frame's
  /// picture, and these only make what comes before it cheaper. Past it they
  /// are let go of, and those run their chains as before.
  late final EngineChainHolds heldNodes = EngineChainHolds(
    room: () => line?.bytesForNodes ?? playbackCacheBudgetBytes,
    ofThePensFrame: true,
    besides: aheadNodes,
  );

  /// 🚨★WHAT THE CHAINS OF THE FRAMES MADE AHEAD PUT (🗣️유저 2026-11-01,
  /// F-529-Q1: 「거기서 굽는시간 최대한 단축하고싶음」): what the next frame
  /// made ahead finds, so a folder that draws the same on both does not run
  /// its chain again — [heldNodes] are what a canvas stands on, these what a
  /// walk goes through. And what the canvas finds that comes to stand on one
  /// of them ([EngineChainHolds.besides]).
  ///
  /// ⚖️In what the [line] has free ([HeldNodesLine.bytesLeftFree]) — the
  /// frames' pictures feed the screen and these only make them cheaper, so
  /// no picture gives way to them, nor does a walk end a picture short.
  ///
  /// 🔬Surface Pro 11, profile, S5_BA cut 353 (38 rows, one folder under a
  /// camera lens blur at 2720 x 1696 whose rows change at 2 of 47 frames),
  /// the bar's 114 frames from nothing, in turn, on the walk: 29.9–30.8 s →
  /// 8.0–8.5 s with the folder's picture held.
  late final EngineChainHolds aheadNodes = EngineChainHolds(
    room: () => line?.bytesLeftFree ?? playbackCacheBudgetBytes,
    ofThePensFrame: false,
  );

  /// The line [heldNodes] stand on — null where none is told: the line's
  /// own size, which nothing else holds then.
  final HeldNodesLine? line;

  /// What the chains held weigh, on the [line] beside the frames' pictures
  /// ([heldNodes], [aheadNodes]).
  int get heldBytes => heldNodes.heldBytes + aheadNodes.heldBytes;

  /// The chains held past what the [line] has room for are let go of.
  void fitNodes() {
    heldNodes.fit();
    aheadNodes.fit();
  }

  /// Lets go of every chain held.
  void letGoOfNodes() {
    heldNodes.clear();
    aheadNodes.clear();
  }

  /// [canvas] stands on no frame any more — a view that drew live, gone
  /// ([EngineChainHolds.standDown]).
  void standDown(Object canvas) =>
      heldNodes.standDown((stander) => identical(stander, canvas));

  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
  /// 않고 새 장치를 열어 사본으로 되살린다」 — what the frames stand on went
  /// with the engine that made it: the chains held, every frame's picture
  /// ([EngineFramePictureStore.letGoWithItsTools]), and the word that a
  /// frame's making threw ([gaveUpAt]) — a device going refuses what the
  /// next one makes, and a frame is asked of the next as if for the first
  /// time.
  ///
  /// ⚠️The pictures last: who shows one asks for its frame again as it
  /// hears ([EngineFramePictureStore.wentWithItsTools]), and finds none of
  /// the rest.
  void letGoWithTheirEngine() {
    letGoOfNodes();
    if (_gaveNothing.isNotEmpty) {
      _gaveNothing.clear();
      _gaveUpTold.ask();
    }
    store.letGoWithItsTools();
  }

  /// Lets go of every frame's picture made of a revision the cels' store
  /// last left for good ([BrushFrameStore.revisionsLastLeft]) — asked for
  /// by no key again — but the ones a screen holds ([FramePictureStore
  /// .letGoUnpinnedWhere]). Told at every pixel edit
  /// ([BrushFrameStore.celPixelRevision]).
  ///
  /// 🔬F-569 (2026-11-06, S5_BA cut 352, Windows, profile): 30 fills on a
  /// cel two frames show left 30 pictures of the other frame, 21 MB each —
  /// the store grew 2757 → 3390 MB and let none go at rest, under a budget
  /// of 6 GB.
  void letGoOfLeftRevisions() {
    final left = layerImages.frameStore.revisionsLastLeft;
    if (left.isEmpty) {
      return;
    }
    store.letGoUnpinnedWhere(
      (key) => preorderNodes(key.signature.nodes).any(
        (node) => switch (node) {
          CompositeLeafSignature(
            row: CompositeLayerSignature(:final sourceRevision),
          ) =>
            left.contains(sourceRevision),
          _ => false,
        },
      ),
    );
  }

  /// Lets go of what a cut [project] holds in none of its timelines —
  /// deleted, or a copy undone — was shown by: its pictures, but the ones a
  /// screen holds, which go at the next change of the project, and what the
  /// chains of its frames made ahead put ([aheadNodes]). Told at every
  /// announcement; a project it was told of already asks nothing.
  ///
  /// ⚠️A cut an undo may still bring back too: its pictures are made again,
  /// as an undone stroke's are.
  ///
  /// 🔬Three cuts (312 frames) duplicated, deleted and undone left some 150
  /// MB of their pictures a round, till the playback line was full (Surface,
  /// 2026-12-24, card the-pictures-of-an-undone-cut-stay-in-memory) — and,
  /// every fourth frame of theirs made, 160 MB of pictures a round and 290
  /// of their folders' chains (the same file in a test, 12-25).
  void letGoOfGoneCuts(Project project) {
    if (identical(project, _projectStoodIn)) {
      return;
    }
    _projectStoodIn = project;
    bool isGone(CutId cut) => cutPositionOf(project, cut) == null;
    store.letGoUnpinnedWhere((key) => isGone(key.cutId));
    aheadNodes.standDown((stander) => stander is CutId && isGone(stander));
  }

  /// The project [letGoOfGoneCuts] was last told of.
  Project? _projectStoodIn;

  void dispose() {
    layerImages.frameStore.refusedThisMomentMoved.removeListener(
      _refusalsMoved,
    );
    heldNodes.free();
    aheadNodes.free();
  }

  /// Whether the frame's picture is made of [cel]: one with something to
  /// draw — a cel with nothing in it draws nothing, and N frames of blank
  /// cels on one paper are one picture — that it can be made of. Not one
  /// that could not be read at the content it holds now
  /// ([LayerFrameImageCache.unreadable]) — unless a file is made of
  /// [looks] ([CelLooks.forAFile]) — nor one holding pixels recorded at
  /// another canvas size ([_drawnNothing]).
  bool _drawn(BrushFrameKey cel, [CelLooks? looks]) =>
      layerImages.frameStore.celHasRenderableContent(cel) &&
      ((looks?.forAFile ?? false) || !layerImages.unreadable.has(cel)) &&
      !_drawnNothing.has(cel);

  /// [nodes] as the picture draws them: the rows of cels it is [_drawn] of
  /// — each [readAs] answers for as it answers.
  List<CompositeNode<CanvasStackRow>> _drawnOf(
    List<CompositeNode<CanvasStackRow>> nodes, {
    _CelReading? readAs,
  }) => stackOfDrawnCels(
    nodes,
    drawn: (cel) => readAs?.call(cel)?.drawn ?? _drawn(cel),
  );

  /// The key of the picture a screen shows where it stacks [nodes] for
  /// [picture] — the warmer's own key for it ([keyOf]) wherever it stacks
  /// the tree [stackOf] answers. Signed by the rows the picture draws: a
  /// cel it is made without is no part of it ([_drawn]), and one that
  /// comes in is a new picture.
  ///
  /// [asOf] asks the key the stack had with one cel as it was then
  /// ([celNow]): a frame whose key that is changed in that cel alone — what
  /// a stroke's landing moves (`FramePictureView`).
  ///
  /// [page] is the page the picture is drawn on where it is not the one
  /// [picture] is ([pageOf]) — a file's rows on the ground it is made on
  /// (`frameOnTheEngine`).
  ///
  /// ⛔Never the key kept for the frame ([keyOf]): a tree a screen holds is
  /// its own stacking, and no reading keeps a tree to be said the same of
  /// ([_Stood]) — the frame's own making keys the tree it holds by the key
  /// kept ([_keyOfTheMaking]).
  FramePictureKey keyOfStack(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture, {
    CelAsOf? asOf,
    FramePage? page,
  }) => _keyOfStackRead(
    nodes,
    picture,
    page: page,
    readAs: asOf == null ? null : (cel) => cel == asOf.cel ? asOf : null,
  );

  /// [keyOfStack] of the picture made of [looks] ([drawingNow]) — a
  /// file's names every cel it is made of, noted unreadable or not
  /// ([CelLooks.forAFile]).
  FramePictureKey keyOfLooks(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture,
    CelLooks? looks, {
    FramePage? page,
  }) => _keyOfStackRead(
    nodes,
    picture,
    page: page,
    readAs: (cel) => (
      cel: cel,
      drawn: _drawn(cel, looks),
      revision: _revisionOf(cel),
    ),
  );

  /// The key the tree a frame's making holds ([_treeInTheMaking]) is laid
  /// under once drawn: the one kept for the frame where its reading
  /// stands, and else that tree signed as it is now — a cel its drawing
  /// was made without no part of it.
  FramePictureKey _keyOfTheMaking(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture,
  ) {
    final cels = _readUnder();
    final kept = cels == null ? null : _keptStanding(picture, cels);
    return kept?.key ?? _keyOfStackRead(nodes, picture);
  }

  /// [keyOfStack] with each cel [readAs] answers for read as it answers —
  /// as it was then, or as it was read already — and every other as it is
  /// now.
  FramePictureKey _keyOfStackRead(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture, {
    FramePage? page,
    _CelReading? readAs,
  }) {
    _keysSigned += 1;
    return framePictureKeyOf(
      _drawnOf(nodes, readAs: readAs),
      cutId: picture.cut.id,
      page: page ?? pageOf(picture),
      revisionOf: (cel) => readAs?.call(cel)?.revision ?? _revisionOf(cel),
    );
  }

  /// How many frames' keys were signed from their trees ([keyOfStack]) — a
  /// test's word that a key read already was handed over, not signed again.
  @visibleForTesting
  int get keysSigned => _keysSigned;
  int _keysSigned = 0;

  /// The key of the frame [nodes] stack for [picture] AS IT STANDS — signed
  /// by every row of it, a cel drawn or not ([framePictureKeyOf]): a tree
  /// that stands under the key a frame was stood by is that frame handed
  /// again (`FramePictureView`).
  ///
  /// ⛔Not [keyOfStack]: a cel with nothing in it is no part of the
  /// picture, but the row a pen is on draws its stroke as it stands by that
  /// row's opacity, blend and pose.
  FramePictureKey keyAsItStands(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture,
  ) {
    _standsSigned += 1;
    return framePictureKeyOf(
      nodes,
      cutId: picture.cut.id,
      page: pageOf(picture),
      revisionOf: _revisionOf,
    );
  }

  /// How many trees were signed as they stand ([keyAsItStands]) — a test's
  /// word that a frame handed anew is signed once.
  @visibleForTesting
  int get standsSigned => _standsSigned;
  int _standsSigned = 0;

  /// The key [picture]'s picture is kept under.
  FramePictureKey keyOf(DemandedPicture picture) => _standing(picture).key;

  /// The frames read under [_stoodUnder] ([_standing]).
  final _Readings _stood = _Readings();

  /// How many keys the frames read hold ([_Readings]) — a test's word that
  /// equal keys are one, and that none outlives the readings under it.
  @visibleForTesting
  int get keysRead => _stood.keyCount;

  /// The [treeStamp] [_stood] was read under.
  Object? _stoodUnder;

  /// [picture]'s key and the cels its tree stacks, read once while what the
  /// tree reads stays ([treeStamp]): kept where [picture]'s cut is the one
  /// it was read of, on the same page, each cel at the revision and the
  /// drawn-ness it stood at, and each plug-in's run still the one its
  /// binding would make ([FxPluginRun.standsAsBound]); stacked and signed
  /// anew where any moved.
  ///
  /// 🚨A PLUG-IN'S FRAME IS KEPT AS EVERY OTHER IS (H57): its key signs each
  /// run — its runner, the moment as the runner reads it, the rows it
  /// reads — which no stamp follows, so the run itself says whether it
  /// stands. ↩️Such a frame was not kept: stacked anew at every asking,
  /// it was what the bar and the walk spent their time on while a band
  /// with a plug-in filled — 🔬main PC, S5_BA cut 352 with an invert on a
  /// row, 176 frames made anew: the ruler's bar read its window again at
  /// each landing, 1.1–1.3 s of the UI thread a band, nearly all of it
  /// these frames stacked and signed (11-17,
  /// a-plugin-step-is-keyed-by-a-moment-it-may-not-read).
  ///
  /// 🔬The walk, the ruler's bar and the weighing ask it of every frame
  /// (11-14, S5_BA cut 352 · 68 rows, its frames refilled after a stroke,
  /// windowless): the tree stacked and signed anew at every asking was 42%
  /// of the UI thread's samples, the engine's verbs 6%.
  ///
  /// 🚨THE FRAME THE WALK MAKES IS THE TREE ITS KEY WAS READ FROM ([nodes]
  /// of it): weighed ([bytesToMake]), read in ([readIn]), drawn and keyed
  /// ([make]) from that one stacking. ↩️Each stacked the frame again, and
  /// the making signed it again once drawn — five stackings and two
  /// signings a frame. 🔬Main PC, S5_BA cut 352 copy · 37 rows, a band
  /// filled (profile, 11-19, baking-ahead-allocates-the-ui-isolate-into-gc):
  /// the trees stacked 34–36 ms and the keys signed and compared 40–55 ms
  /// of the UI thread's 505–567, and the GC they fed 221–227 ms of it.
  /// ↩️That one stacking is held for the making alone now
  /// ([_treeInTheMaking]) — from the first step of it that draws the frame
  /// to its end, and laid under the key kept ([_keyOfTheMaking]) — and the
  /// reading keeps no tree ([_Stood]): kept with every frame's reading, the
  /// trees of every frame the walk signs stood in the heap (12-03, 관제
  /// 14:0x 「만들기 동안만 쥔다」, card
  /// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
  _Stood _standing(DemandedPicture picture) =>
      _standingUnder(picture, _readUnder());

  /// [_standing] with the cels read under [cels] ([_readUnder]) — none
  /// where [treeStamp] says nothing, and nothing is kept.
  _Stood _standingUnder(DemandedPicture picture, _CelsStamp? cels) {
    if (cels == null) {
      return _stoodNow(picture, _celsNow());
    }
    // A run that cannot say whether it stands ([FxPluginRun.standsAsBound])
    // is kept too, and stacked anew at the next asking all the same.
    return _keptStanding(picture, cels) ??
        _stood.keep(picture, _stoodNow(picture, cels));
  }

  /// What the frames are read under now: the readings kept, let go of
  /// where what the trees read moved ([treeStamp]), and what their cels
  /// are read under ([_celsNow]) — null where no stamp is said.
  ///
  /// 🚨ONCE A WALK ([_walk]): nothing a reading reads moves while one runs
  /// — a cel is found drawing nothing, or not to read, as it is made or
  /// read in — so each of its steps reads its frames under what this
  /// answered as it began; and the walks of one stretch read them once
  /// ([walkingOnce]).
  _CelsStamp? _readUnder() {
    final stamp = treeStamp?.call();
    if (stamp == null) {
      return null;
    }
    if (_stoodUnder != stamp) {
      _stood.clear();
      _treesInTheMaking.clear();
      _stoodUnder = stamp;
    }
    return _celsNow();
  }

  /// The tree each frame in the making is made of, with the reading it was
  /// stacked under — told by the cels it read, read once a reading
  /// ([_CelsAsRead]).
  ///
  /// ⛔Not by its key: equal keys read are one object ([_Readings]), so a
  /// frame read anew under a key equal to the one before holds that very
  /// key.
  final _ByPicture<
    ({_CelsAsRead read, List<CompositeNode<CanvasStackRow>> nodes})
  >
  _treesInTheMaking = _ByPicture();

  /// [picture]'s tree for its making — weighed ([bytesToMake]), drawn and
  /// keyed ([make]) — stacked once under the reading its key stands on
  /// ([_standing]), and held till its making ends or the walk rests
  /// ([rest]): a reading read anew since is stacked anew.
  List<CompositeNode<CanvasStackRow>> _treeInTheMaking(
    DemandedPicture picture,
  ) {
    final read = _standing(picture).cels;
    if (_treesInTheMaking[picture] case (read: final held, :final nodes)
        when identical(held, read)) {
      return nodes;
    }
    final nodes = stackOf(picture);
    _treesInTheMaking[picture] = (read: read, nodes: nodes);
    return nodes;
  }

  /// How many frames' trees are held for their making
  /// ([_treeInTheMaking]) — a test's word that a making let its go.
  @visibleForTesting
  int get treesInTheMaking => _treesInTheMaking.length;

  /// [picture]'s reading kept where it stands with its cels read under
  /// [cels] ([_readUnder]) — null where none is kept, or what it read
  /// moved.
  _Stood? _keptStanding(DemandedPicture picture, _CelsStamp cels) {
    final kept = _stood[picture];
    if (kept == null ||
        !identical(kept.cut, picture.cut) ||
        kept.stoodIn != _standsIn(picture) ||
        kept.page != pageOf(picture) ||
        !kept.runs.every((run) => run.standsAsBound)) {
      return null;
    }
    if (kept.celsRead != cels && !_celsStand(kept)) {
      return null;
    }
    assert(!debugCheckFrameStanding || _standsAsRead(kept, picture));
    if (kept.celsRead != cels) {
      _stood.keep(picture, (
        cut: kept.cut,
        stoodIn: kept.stoodIn,
        page: kept.page,
        key: kept.key,
        cels: kept.cels,
        runs: kept.runs,
        celsRead: cels,
      ));
    }
    return kept;
  }

  /// Whether each cel [kept]'s tree stacks stands at the revision and the
  /// drawn-ness it was read at — asked where something a cel's reading
  /// moves with moved since ([_CelsStamp]), and only there: 🔬asked at every
  /// asking, it was 8,179 readings of every row of the frame, 77 µs each,
  /// while S5_BA cut 352's band filled (11-15, main PC, debug).
  bool _celsStand(_Stood kept) {
    _celsReadAgain += 1;
    return kept.cels.every(
      (cel, {required revision, required drawn}) =>
          revision == _revisionOf(cel) && drawn == _drawn(cel),
    );
  }

  /// How many times a kept key's cels were read again ([_celsStand]) — a
  /// test's word that nothing they move with moved.
  @visibleForTesting
  int get celsReadAgain => _celsReadAgain;
  int _celsReadAgain = 0;

  /// What a key's cels are read under now ([_CelsStamp]): what [_revisionOf]
  /// and [_drawn] read moves one of these.
  _CelsStamp _celsNow() {
    final cels = layerImages.frameStore;
    return _CelsStamp(
      cels.revisionsMoved,
      cels.celContentRevision.value,
      layerImages.unreadable.revision.value,
      _drawnNothing.revision.value,
    );
  }

  /// [picture]'s key as its tree stacks now ([_standing]): each cel it
  /// stacks read once, for the key and for what is kept of it.
  ///
  /// 🔬Read twice, each cel's drawn-ness and revision were asked of the
  /// store again for every frame a ruler's bar keys after an edit — the
  /// two askings 168 and 55 of the bar's 966 sampled ms (card
  /// an-eye-toggle-holds-the-ui-thread, 11-18, S5_BA cut 352 · 68 rows, 40
  /// eye toggles).
  _Stood _stoodNow(DemandedPicture picture, _CelsStamp celsRead) {
    final nodes = stackOf(picture);
    final page = pageOf(picture);
    final cels = [for (final cel in stackedCelsOf(nodes)) celNow(cel)];
    // By the cel's own object: the key reads the same rows' cels.
    final read = Map<BrushFrameKey, CelAsOf>.identity();
    for (final at in cels) {
      read[at.cel] = at;
    }
    return (
      cut: picture.cut,
      stoodIn: _standsIn(picture),
      page: page,
      key: _keyOfStackRead(
        nodes,
        picture,
        page: page,
        readAs: (cel) => read[cel],
      ),
      cels: _CelsAsRead(cels),
      runs: pluginRunsOf(nodes),
      celsRead: celsRead,
    );
  }

  /// Whether [kept] is what [picture]'s tree stacks now — a test's word
  /// that no input of the tree moved past [treeStamp]
  /// ([debugCheckFrameStanding]).
  bool _standsAsRead(_Stood kept, DemandedPicture picture) {
    final now = _stoodNow(picture, _celsNow());
    if (now.key != kept.key) {
      throw StateError(
        'frame ${picture.frameIndex} of ${picture.cut.id} was kept under '
        '${kept.key}, and stacks ${now.key} now — an input of its tree '
        'moved past the stamp',
      );
    }
    return true;
  }

  /// Whether [a] and [b] are one picture, each stacked as it is now — a
  /// test's word on a frame named by another that is said to show the same
  /// ([debugCheckFrameStanding]).
  bool isOnePicture(DemandedPicture a, DemandedPicture b) =>
      _stoodNow(a, _celsNow()).key == _stoodNow(b, _celsNow()).key;

  /// [cel] as a frame's key reads it now ([keyOfStack]).
  CelAsOf celNow(BrushFrameKey cel) =>
      (cel: cel, drawn: _drawn(cel), revision: _revisionOf(cel));

  int _revisionOf(BrushFrameKey cel) =>
      layerImages.frameStore.sourceRevisionOf(cel);

  /// Whether the frame [key] is of draws no row — its page alone, the paper
  /// or nothing — which the store keeps no picture of: there by definition,
  /// drawn as it stands ([drawingNow]), as the ruler's bar has always
  /// counted a frame that composes to nothing (유저 2026-08-16: 「왜
  /// 콘텐츠끝너머가 초록이되면 안되는거지? 재생가능한거잖아」).
  ///
  /// ⛔Not a picture of the paper: one for every hole and runway of a cut
  /// was work and room spent on a fill a screen draws for nothing, and a
  /// run and its bar waited for it where nothing was still to come.
  bool drawsOnlyItsPage(FramePictureKey key) => key.signature.nodes.isEmpty;

  /// Whether the making of [key]'s frame threw, and nothing more of it is
  /// to come.
  bool gaveUpAt(FramePictureKey key) => _stateAt(key) == PictureState.gaveUp;

  /// Why the graphics device, standing, would not make [key]'s frame, which
  /// was given up on for it ([gaveUpAt]) — null where it was given up on
  /// for anything else, or not at all.
  ///
  /// What a canvas standing on such a frame says (`RefusedFramePill`): the
  /// app has nothing of it to draw, and asks for no more of it by itself.
  GpuRefused? refusalAt(FramePictureKey key) =>
      gaveUpAt(key) ? _gaveNothing.peek(key)?.refused : null;

  /// Forgets that the making of [key]'s frame threw, so that what stands on
  /// it asks for it again ([givenUpMoved]).
  void letBe(FramePictureKey key) {
    if (_gaveNothing.take(key) != null) {
      _gaveUpTold.ask();
    }
  }

  /// Whether [key]'s frame's picture is still to come — not there, nor
  /// given up on: what a move waits for (`StandsWithItsPicture`), and a
  /// canvas stands bare for in another cut (`FramePictureView`).
  bool toComeAt(FramePictureKey key) => _stateAt(key) == PictureState.toCome;

  /// Whether a view of these pictures has put a frame on its screen yet.
  /// Till one has, nothing of the project was there to stand on — a file
  /// just opened (🗣️the-standing-canvas-composes-a-frame-twice-before-its-
  /// picture-Q7 = blank, 유저 2026-11-18 「빈 종이로 기다린다」) — and a view
  /// stands bare till its first frame's picture comes (`FramePictureView`).
  /// ⛔Not each view's own: a view made again over a screen that showed —
  /// another engine's, a switch of what it draws — stands as it stood.
  bool get anyOnScreen => _anyOnScreen;
  bool _anyOnScreen = false;

  /// A view put a frame on its screen ([anyOnScreen]).
  void putOnScreen() => _anyOnScreen = true;

  PictureState _stateAt(FramePictureKey key) => _isThere(key)
      ? PictureState.there
      : _isGivenUpOn(key)
      ? PictureState.gaveUp
      : PictureState.toCome;

  /// Whether a making of [key]'s frame threw ([_gaveNothing]), and no cel it
  /// threw without came to read since.
  bool _isGivenUpOn(FramePictureKey key) {
    final cels = _gaveNothing.peek(key)?.cels;
    return cels != null &&
        (cels.isEmpty || cels.any(layerImages.frameStore.isRefusedThisMoment));
  }

  /// A cel came to be refused, or reads again: a frame given up on may be
  /// one to come again ([_isGivenUpOn]).
  void _refusalsMoved() {
    if (_gaveNothing.isNotEmpty) {
      _gaveUpTold.ask();
    }
  }

  /// 🚨A FRAME WHOSE PICTURE A CANVAS HOLDS AS ITS OWN IS THERE — lent while
  /// the canvas shows what no cel stores over it ([FramePictureKey
  /// .standingOn]), and given back under the frame's key once it does not.
  /// ⛔Not missing meanwhile: a walk would lay the frame on screen again,
  /// and the picture given back would take a key another holds (F-473).
  bool _isThere(FramePictureKey key) =>
      store.holds(key) ||
      store.holdsOneStandingOn(key) ||
      drawsOnlyItsPage(key);

  @override
  bool has(DemandedPicture picture) => _isThere(keyOf(picture));

  /// The frame itself: one picture, made once however many frames show it.
  @override
  Set<Object> partsToMake(DemandedPicture picture) {
    final key = keyOf(picture);
    return _stateAt(key) == PictureState.toCome ? {key} : {};
  }

  /// Its red: a cel it shows that [LayerFrameImageCache.unreadable] holds.
  @override
  PictureStanding standingOf(DemandedPicture picture) {
    final stood = _standing(picture);
    return (
      state: _stateAt(stood.key),
      cannotRead: stood.cels.any(layerImages.unreadable.has),
    );
  }

  /// ⚠️Not where the frame is there: a cel's throw is handed on once the
  /// frame is laid without it ([make]), and the picture laid is no failure.
  @override
  void noteFailure(DemandedPicture picture, {Object? error}) {
    final stood = _standing(picture);
    noteFailureAt(stood.key, cels: stood.cels.drawn, error: error);
  }

  /// [noteFailure] of the frame under [key], which draws [cels]: as a screen
  /// stacks it ([makeShown]), which is not always as the warmer does.
  void noteFailureAt(
    FramePictureKey key, {
    required Iterable<BrushFrameKey> cels,
    Object? error,
  }) {
    if (!_isThere(key)) {
      _gaveNothing.keep(key, (
        cels: [...cels.where(layerImages.frameStore.isRefusedThisMoment)],
        refused: error is GpuRefused && error.ofTheJobItself ? error : null,
      ));
      _gaveUpTold.ask();
    }
  }

  /// Tells that what [standingOf] answers of a frame may have moved: a
  /// picture laid or let go of ([EngineFramePictureStore.laidOrLetGo]), a
  /// making given up on ([noteFailureAt]) or let be again ([givenUpMoved]),
  /// a cel found unreadable, a cel's pixels edited — what a bar that counts
  /// the frames ready hears (the green band).
  ///
  /// 🗣️the-screen-shows-a-frame-the-green-band-leaves-empty (유저
  /// 2026-11-15): a frame a canvas made was on the screen, and the band
  /// filled there only once the walk moved on. ↩️The band heard the walk's
  /// progress — the pictures the walk laid and no other: a canvas's and a
  /// move's ([makeShown]) went into the store unheard.
  late final Listenable standingMoved = Listenable.merge([
    store.laidOrLetGo,
    _gaveUp,
    layerImages.unreadable.revision,
    layerImages.frameStore.celPixelRevision,
  ]);

  /// Bumped once a making given up on is noted, or is let be again: all of
  /// them with their engine ([letGoWithTheirEngine]), or one as a cel of it
  /// reads ([_isGivenUpOn]) or the person asks for it ([letBe]) — what a
  /// screen standing on such a frame asks for it again at
  /// (`FramePictureView`).
  Listenable get givenUpMoved => _gaveUp;
  final ValueNotifier<int> _gaveUp = ValueNotifier<int>(0);
  late final _gaveUpTold = OnceAMicrotask(() => _gaveUp.value += 1);

  /// What the picture will weigh: the tiles the engine makes of it laid
  /// afresh ([EngineStackScreen.bytesToMake]) — none for a tile its
  /// pictures keep one of the same input for —, where every cel it draws
  /// is in hand ([readIn]) — and else of the page's ([EngineStackScreen.
  /// bytesOver]). ⛔Reads nothing: a walk weighs the frames it asks for
  /// ahead before it reads them.
  ///
  /// ⚠️Where the engine cannot plan it yet — its tools still opening, its
  /// chains' kernels still to compile ([FrameKernelsToCome]) — every tile
  /// its world meets: more than it will weigh, never less. ⏳And a tile an
  /// effect chain's picture is laid on is weighed as made, whoever keeps
  /// one: weighed ahead, a frame's chains are held under no number
  /// ([EngineChainHolds]) — holding one is running it.
  @override
  Future<int> bytesToMake(DemandedPicture picture) async {
    final canvasSize = pageOf(picture).canvasSize;
    final inHand = _standing(
      picture,
    ).cels.drawn.every((cel) => _aheadLooks.holds(cel, canvasSize: canvasSize));
    if (!inHand) {
      return EngineStackScreen.bytesOver(canvasSize.canvasRect);
    }
    final frame = drawingNow(
      _treeInTheMaking(picture),
      picture,
      looks: _aheadLooks,
    ).frame;
    final tools = appEngineFrameToolsOpen;
    if (tools != null) {
      try {
        return await EngineStackScreen.bytesToMake(
          frame,
          tools.composite,
          tools.letters,
        );
      } on FrameKernelsToCome {
        // Weighed as the world it holds, below.
      }
    }
    return EngineStackScreen.bytesOver(frame.extent);
  }

  /// Whether every cel [nodes] draw for [picture] is in hand — its stored
  /// pixels read and laid out already ([readInStack] reads the rest).
  bool allInHand(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture,
  ) => stackedCelsOf(_drawnOf(nodes)).every((cel) => inHand(cel, picture));

  /// Whether [cel]'s stored pixels on [picture]'s page — or [page] — are
  /// read and laid out already — drawn without a reading
  /// ([frameAsItStands]).
  bool inHand(BrushFrameKey cel, DemandedPicture picture, {FramePage? page}) =>
      layerImages.storedSurfaceIsInHand(
        cel,
        canvasSize: (page ?? pageOf(picture)).canvasSize,
      );

  /// The cels [picture]'s tree stacks, bottom to top, as its key read them
  /// ([_standing]): what a step patched into the picture may be made of
  /// (`EditingCanvas.celsAtThePlayhead`).
  ///
  /// ⛔Not those it is drawn of alone ([readIn]'s): a cel with no ink yet
  /// — cleared, still holding its tiles — is the one the pen may be on.
  Iterable<BrushFrameKey> celsStackedIn(DemandedPicture picture) =>
      _standing(picture).cels.stacked;

  /// Whether [cel] on [picture]'s page is held by its kept bytes alone —
  /// what a read ahead that would not read leaves it as
  /// ([BrushFrameStore.keepsOnlyItsBytesAt]).
  bool keptUnread(BrushFrameKey cel, DemandedPicture picture) =>
      layerImages.frameStore.keepsOnlyItsBytesAt(
        cel,
        pageOf(picture).canvasSize,
      );

  /// Reads every cel [picture] draws ahead of its making, at once, off the
  /// UI thread — as the looks of a frame made ahead ([_aheadLooks]): none
  /// another frame holds is read again.
  @override
  Future<void> readIn(DemandedPicture picture) async {
    final ahead = LooksAhead();
    _inTheMaking.add(ahead);
    try {
      await _aheadLooks.ahead(
        _standing(picture).cels.drawn,
        canvasSize: pageOf(picture).canvasSize,
        into: ahead,
      );
    } finally {
      _inTheMaking.remove(ahead);
    }
  }

  /// The walk rests: what it read for a picture it then did not make, the
  /// last frames' cels, and the trees of frames it weighed and did not make
  /// ([_treeInTheMaking]), are let go.
  @override
  void rest() {
    _aheadLooks.letGo();
    _treesInTheMaking.clear();
  }

  /// 🚨WHAT THE FRAMES MADE AHEAD HOLD STANDS IN THE HOT CELS' ROOM (저장
  /// 2026-11-15 20:12, reading this law's first cut: 「묶음이 프레임 수이고
  /// 바이트가 아니다」). The looks hold their cels outside the store's
  /// budgets, a frame's worth for each frame in the making and for the two
  /// the looks keep: where every row draws a canvas-wide cel anew each
  /// frame, five frames' cels stood beside a store whose hot budget had
  /// stood over every one of them. So a frame past the walk's own is asked
  /// for only while the hot cels and what the looks hold beside them weigh
  /// under that budget — the one allowance for thawed cels, no number of
  /// its own. The walk's own frame is made whatever they weigh: a frame is
  /// drawn of all its cels at once.
  @override
  bool get roomToAskAhead {
    final store = layerImages.frameStore;
    final held =
        store.hotBakedBytes + _aheadLooks.bytesBesideTheStore(_inTheMaking);
    return held < store.hotCelByteBudget;
  }

  /// Reads the cels [nodes] — a screen's own stack, or a frame's as it is
  /// made — draw, at once, off the UI thread, on [picture]'s page or [page]
  /// ([keyOfStack]): thawed hot where a screen stands on them, each not in
  /// hand already ([LayerFrameImageCache.readIn]) — or through [looks],
  /// where a render or the walk makes the picture ([CelLooks.ahead]), and
  /// what was read handed back for the drawing ([drawingNow]) — read
  /// [into] the hold its frame counts already, where it has one
  /// ([_inTheMaking]).
  Future<LooksAhead?> readInStack(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture, {
    FramePage? page,
    CelLooks? looks,
    LooksAhead? into,
  }) async {
    final canvasSize = (page ?? pageOf(picture)).canvasSize;
    final cels = stackedCelsOf(
      stackOfDrawnCels(nodes, drawn: (cel) => _drawn(cel, looks)),
    );
    if (looks != null) {
      return looks.ahead(cels, canvasSize: canvasSize, into: into);
    }
    await Future.wait([
      for (final cel in cels)
        if (!inHand(cel, picture, page: page))
          layerImages.readIn(cel, canvasSize: canvasSize),
    ]);
    return null;
  }

  /// A frame's picture is one part however many frames show it.
  @override
  int weighNew(DemandedPicture picture, Set<Object> seen) {
    final key = keyOf(picture);
    final bytes = store.bytesOf(key);
    return bytes != null && seen.add(key) ? bytes : 0;
  }

  /// 🚨THE FRAME TAKES ITS TURN IN THE QUIET BETWEEN A RUN'S HELD FRAMES
  /// ([QuietTurns]) once its cels are read and its drawing is — the CPU's
  /// — before it is rastered: one frame at a time, as one row at a time
  /// was. A frame found then to draw its page alone takes none: it is there
  /// by definition ([drawsOnlyItsPage]), as a row with nothing stored to
  /// show took no turn.
  ///
  /// 🚨ONE CEL'S FAILURE IS ONE CEL'S: a cel that cannot be read is noted
  /// and the frame laid without it, and the throw handed on once it is —
  /// the frame's other rows are no reason for the cel to be read again, nor
  /// its failure a reason for them to be missing.
  @override
  Future<bool> make(
    DemandedPicture picture, {
    required bool Function() shouldAbort,
    bool Function() due = notDue,
  }) =>
      _make(
        () => _treeInTheMaking(picture),
        picture,
        keyedBy: (nodes) => _keyOfTheMaking(nodes, picture),
        shouldAbort: shouldAbort,
        due: due,
        shownNow: false,
        looks: _aheadLooks,
      ).whenComplete(() {
        _treesInTheMaking.remove(picture);
        _aheadLooks.nextFrame();
      });

  /// Makes the frame a screen stands on — stacked as that screen stacks it
  /// ([nodes]: a drag in flight, the row a pen is on) — at once, at the
  /// front of the store's line: the frame on screen before any made ahead
  /// of it ([make] has the rest). For the [canvas] that stands on it to
  /// draw, if one does, the pictures its nodes are drawn into are what is
  /// held ([heldNodes]) — what that canvas stood on before let go of
  /// ([EngineChainHolds.settleOnce]) — and a frame of its page alone is
  /// laid too ([drawsOnlyItsPage]): the pen's steps patch into it.
  ///
  /// ⛔Not every screen's: a screen that draws nothing live patches no step
  /// in, and a frame it laid let go of the nodes of the frame a pen is on
  /// (🗣️Q3 = c: 「편집 중인 프레임의 위 폴더만」).
  Future<bool> makeShown(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture, {
    required bool Function() shouldAbort,
    Object? canvas,
  }) {
    giveUpWhatNobodyWaitsFor();
    return _make(
      () => nodes,
      picture,
      shouldAbort: shouldAbort,
      due: () => true,
      shownNow: true,
      canvas: canvas,
    );
  }

  /// Has the frame on its way given up where nobody waits for it any more
  /// ([EngineFramePictureStore.giveUpTheUnwanted]) — asked as a screen asks
  /// for another, and as a hand lets a value go ([framesInFlight]).
  ///
  /// ⛔Not while the hand moves it: the value it stands on is another by the
  /// time any picture of it is made, and given up at each none would ever be
  /// seen. What was begun is shown as it comes.
  void giveUpWhatNobodyWaitsFor() {
    if (!(framesInFlight?.call() ?? false)) {
      store.giveUpTheUnwanted();
    }
  }

  /// 🚨THE PICTURE A PANEL IS CUT FROM (F-533-Q8, 유저 2026-11-05: 「프레임
  /// 그림에서 잘라 쓴다」 · 「최대한 하나로 통합」): the frame [nodes] stack for
  /// [picture], under its key ([keyOfStack]) — the canvas's and the warmer's
  /// own wherever they stack the frame alike — and made in the store's line
  /// as one made ahead is ([make]) where none is there, or at its front
  /// where [shownNow] says it is on screen now ([makeShown]: a big row's
  /// picture of its cel, `PanelPictures.cel`). Null where there is
  /// none to cut from: the frame draws its page alone ([drawsOnlyItsPage]),
  /// a canvas holds it as its own over what no cel stores ([_isThere] — a
  /// panel is of what the cels store), or the making was given up.
  ///
  /// ↩️A panel composed the frame again for itself, every row at the
  /// canvas's size (`ExportFrameRenderer.renderPicture`) — 🔬S5_BA cut 352,
  /// 68 rows: about 180 Mpx a picture, seconds of a Surface Pro 11's GPU
  /// each time the pen came up.
  ///
  /// On [picture]'s page, or [page] ([keyOfStack]); its cels read as
  /// [looks] says where a render makes it ([drawingNow]).
  ///
  /// 🚨HELD FOR THE ONE IT IS HANDED TO, WHO RELEASES IT
  /// ([EngineFramePicture.hold] — the store's law 「HELD BY WHOEVER SHOWS
  /// IT」; 관제 11-10 08:48): the store may let it go while the asker is
  /// still on its way to showing it. ↩️It was handed unheld, and a shot
  /// (`frameOnTheEngine`) waits for the engine's tools between this and its
  /// show — a picture the budget let go in that wait was freed, and its
  /// show threw.
  Future<EngineFramePicture?> pictureOf(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture, {
    required bool Function() shouldAbort,
    FramePage? page,
    CelLooks? looks,
    bool shownNow = false,
  }) async {
    var key = keyOfLooks(nodes, picture, looks, page: page);
    if (!store.holds(key)) {
      if (_isThere(key)) {
        return null;
      }
      try {
        if (!await _make(
          () => nodes,
          picture,
          shouldAbort: shouldAbort,
          due: notDue,
          shownNow: shownNow,
          page: page,
          looks: looks,
        )) {
          return null;
        }
        // Asked once it is made: a cel it was made without is noted then.
        key = keyOfLooks(nodes, picture, looks, page: page);
      } on Object catch (error, stack) {
        // 🚨A PANEL SHOWS WHAT A SCREEN DOES: the frame laid without the cel
        // that would not read, the failure told as the screen tells it.
        // ↩️The throw came out of here, and the panel stood empty over a
        // picture that was there.
        key = keyOfLooks(nodes, picture, looks, page: page);
        if (!_isThere(key)) {
          rethrow;
        }
        reportPictureFailure(
          (error, stack),
          library: 'frame pictures',
          doing: 'making the frame a panel is cut from',
          of: (cut: picture.cut, frameIndex: picture.frameIndex),
        );
      }
    }
    return store.peek(key)?.hold()?..tellAs(pluginStepsOf(nodes));
  }

  /// What [heldNodes] weighed when the frames' pictures last gave way to
  /// them on the [line].
  int _gaveWayTo = 0;

  /// The frames' pictures give way on the [line] to what a stroke's steps
  /// kept of their chains ([heldNodes]) — where they hold more than when
  /// they last did, once what the steps kept is weighed
  /// ([EngineChainHolds.onceWeighed]).
  void giveWayToSteps() => heldNodes.onceWeighed(_giveWayToSteps);

  void _giveWayToSteps() {
    if (heldNodes.heldBytes > _gaveWayTo) {
      line?.giveWayToNodes();
      _gaveWayTo = heldNodes.heldBytes;
    }
  }

  /// 🚨A FRAME WITH ITS GHOSTS IN PLACE IS LAID OVER ITS FILM
  /// (onion-ghosts-in-place ②, 유저 2026-10-26 「보통 합성이 아닌 경우라도
  /// 최대한 극한으로 개선해보자」): the same tree without its ghosts, on the
  /// same page, held when its turn comes — composited where the ghosts show
  /// ([StackedFrame.whereTheGhostsShow]) alone, the film's elsewhere as it is
  /// ([EngineFramePictureStore.lay]), so any blend, adjustment, folder or
  /// clip over the ghosts alike. Laid whole where the film is gone by then,
  /// or the ghosts cannot be told.
  ///
  /// 🔬Laid whole, S5_BA cut 352 (67 rows, 2436×1524, 10-28, Windows,
  /// profile): the standing order warmed in 444–523 ms against 132–166 ms
  /// with the ghosts on top — on the Surface Pro 11 3,635–3,759 ms against
  /// 691–816 ms.
  ///
  /// On [picture]'s page, or [page] ([keyOfStack]); its cels read as
  /// [looks] says ([drawingNow]) — ahead of the drawing ([readInStack]),
  /// and weighed while the frame is in the making ([celsLookedAtAhead]).
  /// Laid under the key [keyedBy] gives the tree once drawn — where none,
  /// that tree signed as a screen's is ([keyOfStack]).
  Future<bool> _make(
    List<CompositeNode<CanvasStackRow>> Function() nodesOf,
    DemandedPicture picture, {
    required bool Function() shouldAbort,
    required bool Function() due,
    required bool shownNow,
    FramePictureKey Function(List<CompositeNode<CanvasStackRow>> nodes)?
    keyedBy,
    Object? canvas,
    FramePage? page,
    CelLooks? looks,
  }) async {
    if (shouldAbort()) {
      return false;
    }
    // In the count before its first cel is read ([LooksAhead.new]).
    final ahead = looks == null ? null : LooksAhead();
    if (ahead != null) {
      _inTheMaking.add(ahead);
    }
    try {
      await readInStack(
        nodesOf(),
        picture,
        page: page,
        looks: looks,
        into: ahead,
      );
      (Object, StackTrace)? unread;
      bool? laid;
      while (laid == null) {
        try {
          laid = await _drawAndLay(
            nodesOf,
            picture,
            shouldAbort: shouldAbort,
            due: due,
            shownNow: shownNow,
            keyedBy: keyedBy,
            canvas: canvas,
            page: page,
            looks: looks,
            ahead: ahead,
          );
        } on CelUnreadableNow catch (error, stack) {
          if (!_notesTheRefusedOf(nodesOf(), looks)) {
            rethrow;
          }
          unread ??= (error, stack);
        }
      }
      // ⛔Not where its turn went: noted as a failure ([noteFailure]), the
      // frame without the cel was given up on for good, never laid.
      if (laid && unread != null) {
        Error.throwWithStackTrace(unread.$1, unread.$2);
      }
      return laid;
    } finally {
      _inTheMaking.remove(ahead);
    }
  }

  /// Notes each cel a screen's picture of [nodes] is made of whose kept
  /// bytes would not read ([BrushFrameStore.isRefusedThisMoment]) — whether
  /// there was one: the picture is then another, made without it
  /// ([_drawn]), and to be laid.
  ///
  /// 🚨ONE CEL'S FAILURE IS ONE CEL'S ([make]), WHEREVER ITS BYTES ARE KEPT.
  /// ↩️Till 2026-12-27 it was so of a stretch of the project file alone,
  /// whose read throws where it is noted ([UnreadableCels.notingNow]). A
  /// park of the run's room reads as nothing there, and what an edit left
  /// held on is read as the engine lays the frame: neither was noted, and
  /// the whole frame was given up on — its bar blank, not red, and no
  /// panel's picture of it made (card one-unread-cel-of-the-runs-room-keeps-
  /// its-whole-frame-from-being-made). It had to be, while no one took a
  /// note back before the cel's content moved; the app reads each noted cel
  /// again since 12-18 (`UnreadCelsReadAgain`).
  ///
  /// ⛔Not for a file ([CelLooks.forAFile]): it goes without no cel unasked,
  /// and stops here as it always has.
  bool _notesTheRefusedOf(
    List<CompositeNode<CanvasStackRow>> nodes,
    CelLooks? looks,
  ) {
    if (looks?.forAFile ?? false) {
      return false;
    }
    final refused = [
      ...stackedCelsOf(
        _drawnOf(nodes),
      ).where(layerImages.frameStore.isRefusedThisMoment),
    ];
    refused.forEach(layerImages.unreadable.note);
    return refused.isNotEmpty;
  }

  /// [_make] once the frame's cels are read: drawn as they stand now and
  /// laid in its turn.
  Future<bool> _drawAndLay(
    List<CompositeNode<CanvasStackRow>> Function() nodesOf,
    DemandedPicture picture, {
    required bool Function() shouldAbort,
    required bool Function() due,
    required bool shownNow,
    required FramePictureKey Function(
      List<CompositeNode<CanvasStackRow>> nodes,
    )?
    keyedBy,
    required FramePage? page,
    required CelLooks? looks,
    required LooksAhead? ahead,
    Object? canvas,
  }) async {
    if (shouldAbort()) {
      return false;
    }
    final nodes = nodesOf();
    final film = picture.ghosts == FrameGhosts.inPlace
        ? keyOfLooks(stackWithoutGhosts(nodes), picture, looks, page: page)
        : null;
    final made = drawingNow(
      nodes,
      picture,
      page: page,
      looks: looks,
      ahead: ahead,
    );
    // 🚨A CEL MISSED IS NAMED BY THE KEY: laid, the picture would be kept
    // as one made of a cel it is not made of, and shown so till the cel
    // changes. A screen's is drawn again once the cel is noted, and named
    // without it ([_notesTheRefusedOf]).
    if (made.missed case (final missed, final stack)) {
      Error.throwWithStackTrace(missed, stack);
    }
    // Asked once the drawing is: a cel it was made without is noted now.
    final key =
        keyedBy?.call(nodes) ??
        keyOfLooks(nodes, picture, looks, page: page);
    final ghosts = film != null && store.holds(film)
        ? made.frame.whereTheGhostsShow
        : null;
    if ((canvas != null || !drawsOnlyItsPage(key)) &&
        !await _lay(
          key,
          made.frame,
          shouldAbort,
          due,
          over: ghosts == null ? null : (film: film!, fresh: ghosts),
          holds: canvas == null ? aheadNodes : heldNodes,
          standing: canvas ?? key.cutId,
          shownNow: shownNow,
        )) {
      return false;
    }
    // What the picture laid took of the line.
    aheadNodes.fit();
    if (made.thrown case (final error, final stack)) {
      Error.throwWithStackTrace(error, stack);
    }
    return true;
  }

  /// Lays [key]'s picture of [frame] in its turn ([make]), over the film
  /// [over] says, its chains held in [holds] for [standing]: the canvas
  /// that stands on the frame, or the cut a frame made ahead is of; false
  /// where the turn did not come, or [shouldAbort] left the store's line
  /// before its lay was made.
  Future<bool> _lay(
    FramePictureKey key,
    StackedFrame frame,
    bool Function() shouldAbort,
    bool Function() due, {
    required ({FramePictureKey film, ui.Rect fresh})? over,
    required EngineChainHolds holds,
    required Object standing,
    required bool shownNow,
  }) async {
    final turn = await quietTurns.inAQuiet(
      _frameSpan,
      gone: shouldAbort,
      due: due,
    );
    if (turn == null) {
      return false;
    }
    final EngineFramePicture? laid;
    try {
      // ⛔Not `shownNow: due()`: [due] says the run's next frame is missing,
      // not that this is it — every picture a walk asks for ahead while it
      // waits is due, and laid at the front each went before the one the
      // run waits for (the asks came back last first). The walk asks in the
      // order it wants them; the store lays them so — and a screen standing
      // on a frame that is not there asks for it to go first ([makeShown]).
      laid = await store.lay(
        key,
        frame,
        shownNow: shownNow,
        gone: shouldAbort,
        over: over,
        holds: holds,
        standing: standing,
      );
    } on Object {
      unawaited(turn.gaveUp());
      rethrow;
    }
    if (laid == null) {
      unawaited(turn.gaveUp());
      return !shouldAbort();
    }
    await turn.landed();
    return true;
  }

  /// The picture [nodes] — a stack of [picture]'s frame — draw as their
  /// cels stand now: each cel the picture is made of ([_drawn]) from its
  /// stored pixels, and none of any other — a row a cel number is written
  /// on stands bare ([stackedFrameOf]). A cel found here unreadable, or
  /// held at another canvas size, is noted and drawn without — so the key
  /// asked after this ([keyOfStack]) is of the picture it gave.
  ///
  /// ⚠️Reads a cel not in hand on this thread ([readIn] first).
  ///
  /// 🚨★★★A RENDER'S CELS ARE LOOKS (`gpu-canonical-store-Q10`, 유저
  /// 2026-11-10 「추천대로 법 지키도록」): a picture made for a file or a panel
  /// — and one the walk makes ahead of a screen ([_aheadLooks]) — reads
  /// each cel through its [looks] ([CelLooks]), what its frame read [ahead]
  /// in hand — the store left as it stood — and a screen that stands on the
  /// frame reads them as a use, in hand from then on
  /// ([LayerFrameImageCache.storedSurfaceOrNull]).
  ///
  /// On [picture]'s page, or [page] ([keyOfStack]).
  FrameDrawingNow drawingNow(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture, {
    FramePage? page,
    CelLooks? looks,
    LooksAhead? ahead,
  }) {
    final on = page ?? pageOf(picture);
    (Object, StackTrace)? thrown;
    (Object, StackTrace)? missed;
    void threw(BrushFrameKey cel, Object error, StackTrace stack) {
      thrown ??= (error, stack);
      // Missed where the key names it still: one its read noted is no
      // part of a screen's key, and the frame is laid without it — one
      // cel's failure is one cel's ([make]).
      if (_drawn(cel, looks)) {
        missed ??= (error, stack);
      }
    }

    final frame = stackedFrameOf(
      nodes,
      page: on,
      surfaceOf: (cel) => _drawn(cel, looks)
          ? _readNow(
              cel,
              on,
              (error, stack) => threw(cel, error, stack),
              looks: looks,
              ahead: ahead,
            )
          : null,
      revisionOf: _revisionOf,
    );
    return (frame: frame, thrown: thrown, missed: missed);
  }

  /// [readInStack] on this thread for the cels [onScreen] says are on screen
  /// already — a screen whose first frame may not go without them
  /// (`FramePictureView.alreadyShown`), a cel the canvas drew live that is
  /// a ghost now (`FramePictureView.drawnLive`), one the screen drew a
  /// frame ago that an edit took out of hand — each read as [drawingNow]
  /// reads it, and the first throw a reading gave.
  (Object, StackTrace)? readInStackNow(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture, {
    required bool Function(BrushFrameKey cel) onScreen,
  }) {
    final page = pageOf(picture);
    (Object, StackTrace)? thrown;
    for (final cel in stackedCelsOf(_drawnOf(nodes)).where(onScreen)) {
      if (!inHand(cel, picture)) {
        _readNow(cel, page, (error, stack) => thrown ??= (error, stack));
      }
    }
    return thrown;
  }

  /// [cel]'s stored pixels on [page], read on this thread — through
  /// [looks] where a render reads them ([drawingNow]), what its frame read
  /// [ahead] read by no one again — or null, the cel noted, where they are
  /// held at another canvas size or [thrown] says why they cannot be read.
  ///
  /// 🚨★A CEL HELD AT THE PAGE'S SIZE THAT READ AS NOTHING IS NOTED
  /// NOWHERE HERE — a frame's making notes one whose bytes would not read
  /// ([_notesTheRefusedOf]): it was not read this time, its kept bytes
  /// refused a moment ([BrushFrameStore.unreadNow], handed to [thrown] as a
  /// read that refused it is — said of the cel as the frame asks it), and its next
  /// read tries again. ↩️Till 2026-12-17 one read as nothing was told apart
  /// from one thrown (`CelReadAsNothing`), and why it was not read was
  /// lost: an export could not say it (card an-export-goes-out-without-a-
  /// cel-it-could-not-read-a-moment). ↩️It was noted as one drawn
  /// of nothing, held at another size ([_drawnNothing]), whatever answered
  /// null — every picture made without it till the store's content moved,
  /// and a frame whose rows changed by that cel alone kept the picture of
  /// it before (card stroke-tiles-show-another-frames-picture, 12-16:
  /// after a block moved, the cel was missing from the screen and shown
  /// only where a stroke's step was composed).
  BitmapSurface? _readNow(
    BrushFrameKey cel,
    FramePage page,
    void Function(Object error, StackTrace stack) thrown, {
    CelLooks? looks,
    LooksAhead? ahead,
  }) {
    final canvasSize = page.canvasSize;
    final BitmapSurface? stored;
    try {
      stored = looks == null
          ? layerImages.storedSurfaceOrNull(cel, canvasSize: canvasSize)
          : layerImages.unreadable.notingNow(
              cel,
              () => looks.surfaceOf(
                cel,
                canvasSize: canvasSize,
                ahead: ahead,
              ),
            );
    } on CelUnreadableNow catch (unread, stack) {
      thrown(unread.askedAs(cel), stack);
      return null;
    } on Object catch (error, stack) {
      thrown(error, stack);
      return null;
    }
    if (stored != null) {
      return stored;
    }
    if (layerImages.frameStore.holdsAt(cel, canvasSize)) {
      thrown(layerImages.frameStore.unreadNow(cel), StackTrace.current);
    } else {
      _drawnNothing.note(cel);
    }
    return null;
  }

  /// [nodes] for [picture] as they stand, drawn from the cels in hand
  /// alone — none is read here, and one not in hand is left out until it
  /// is — and, under [live], the rows a canvas that stands holds live: the
  /// frame a still screen shows while its picture is not there
  /// ([makeShown]), and the body its strokes are composed in by.
  ///
  /// 🚨★★★OF THE CELS ITS PICTURE IS MADE OF ([_drawn]), AS THE KEY
  /// ([keyOfStack]) AND THE DRAWING ([drawingNow]) ARE: a step is composed
  /// into the picture by this body, so a cel in hand that the picture is
  /// made without showed where the step was and nowhere else (card
  /// stroke-tiles-show-another-frames-picture, 12-16 — 관제 「같은 프레임을
  /// 두 길이 서로 다른 줄로 답하는 사본」). ↩️Every cel in hand stood here.
  ///
  /// ⛔Not [_drawnOf], which drops a row its picture is not made of: the
  /// row a pen is on stands with nothing stored on it — its stroke drawn
  /// live by that row's opacity, blend and pose, the first stroke on an
  /// empty cel included ([StackedFrame.of]). Its cel's stored pixels follow
  /// [_drawn] as every row's do.
  ///
  /// What it left out it says ([StackedFrame.leavesCelsOut]), asked of the
  /// cels in the same turn as they are drawn: a read may bring one in the
  /// turn after, and the frame stood still lacks it.
  StackedFrame frameAsItStands(
    List<CompositeNode<CanvasStackRow>> nodes,
    DemandedPicture picture, {
    ({LiveRows rows, LiftedRowPainters painters})? live,
  }) {
    final page = pageOf(picture);
    return stackedFrameOf(
      nodes,
      page: page,
      surfaceOf: (cel) => _drawn(cel) && inHand(cel, picture)
          ? layerImages.storedSurfaceOrNull(cel, canvasSize: page.canvasSize)
          : null,
      live: live,
      revisionOf: _revisionOf,
      leavesCelsOut: !allInHand(nodes, picture),
    );
  }

  /// How many steps on each frame's picture is next shown under [demand] —
  /// what the budget lets go of LATEST first — as far as the pictures
  /// still to come alone fill [room], weighed by [toComeWeighs] from
  /// [madeFrom] on: past there no picture is in the window the room holds
  /// ([windowOf], which weighs what is held too), and one held there is as
  /// one no step shows. Walked once, the first time it is asked: a budget
  /// with room asks nothing.
  ///
  /// 🗣️PAST THE WINDOW IS LET GO AS IT FALLS PAST IT (card cut-346-plays-
  /// with-frames-missing-on-the-galaxy-tab, Q4 = drop, 유저 2026-11-26): a
  /// picture there the walk lets go before it makes its next, so the order
  /// it goes by is asked no further. ↩️Walked every step of the demand —
  /// 🔬Surface Pro 11, the storyboard played over its 1500-cut test file
  /// (130,548 frames), 2026-12-03: 10 s of play took 231 s, a panel's shot
  /// asking it as it let its picture go (card conte-view-playback-costs-
  /// three-times-the-cpu-on-a-1500-cut-file).
  ///
  /// ⚠️What is held weighs nothing here: a line already overrun — a picture
  /// heavier than the room, made as a run waits for it — still lets go by
  /// the one order, never of the picture wanted soonest
  /// (`PictureRoom.makeRoomFor`). ↩️Walked as the window, the walk ended at
  /// that picture and let it go (🔬playback_prerender_scheduler_test, F-365,
  /// 2026-12-03).
  int? Function(FramePictureKey key) wantedAt(
    FrameDemand? demand, {
    required int room,
    required int toComeWeighs,
    int madeFrom = 0,
  }) {
    int? Function(FramePictureKey key)? soonest;
    return (key) {
      if (demand == null) {
        return null;
      }
      soonest ??= _wantedWithin(
        _walk(
          demand,
          room: room,
          weighs: _weighsToCome(toComeWeighs, madeFrom: madeFrom),
        ),
      );
      return soonest!(key);
    };
  }

  /// Whether a step of [demand] wants [key]'s picture within the window
  /// [room] holds — [wantedAt] of the one picture, the same walk ended at
  /// the first step that shows it ([_Walk]'s `until`).
  ///
  /// 🔬Walked whole for each picture a shot let go (`PlaybackCacheBudget
  /// .letGoUnwanted`): over the Surface's 1500-cut test file, whose cuts
  /// draw the same pictures, the room held every step to the film's end —
  /// 10 s of the conte playback walked it 44 times for the panels' shots,
  /// 445,000 steps with the walk's own 5, ~9,000 a shot for a picture the
  /// next few steps want (2026-12-03, card conte-view-playback-costs-
  /// three-times-the-cpu-on-a-1500-cut-file).
  ///
  /// [toCome] is what a picture still to come weighs from the step the walk
  /// makes them from ([wantedAt]'s `toComeWeighs` and `madeFrom`).
  bool wantedWithin(
    FramePictureKey key,
    FrameDemand demand, {
    required int room,
    required ({int bytes, int from}) toCome,
  }) =>
      _wantedWithin(
        _walk(
          demand,
          room: room,
          weighs: _weighsToCome(toCome.bytes, madeFrom: toCome.from),
          until: key,
        ),
      )(key) !=
      null;

  /// Reads the frames a walk of [demand] within [room] goes by, a turn's
  /// work ([TurnOfWork]) at a time, [aside] between two — so that the walk
  /// asked after it finds them read: [wantedAt]'s, or [wantedWithin]'s of
  /// the one picture [until]. [windowOf]'s goes no further: what is held
  /// takes of its room too. False where [aside] said to stop.
  ///
  /// 🚨A CUT'S FRAMES ARE NOT READ FOR THE FIRST TIME IN ONE TURN (card
  /// opening-a-cut-holds-the-ui-before-the-band-starts): a frame read is
  /// its tree stacked and signed, and a window is hundreds of frames —
  /// every one of them unread where a cut is stood on first, and again
  /// where an edit moved the tree ([_readUnder]). ↩️The walk read them as it
  /// went: 🔬main PC, profile, S5_BA cuts 352 · 353 · 354 stood on
  /// (2026-12-19), the event loop stopped 42–49 ms as the quiet came and
  /// the warmer asked the room for its first picture.
  ///
  /// Where the tree moves between two turns the reading ends: what was read
  /// is let go of with it, and the walk reads what it finds. Where a cel
  /// alone does — made, or read in, as the turns go by — the frames of the
  /// turns to come are read under the cels as they stand then. ↩️They were
  /// read under the first turn's to the end: a frame kept from before was
  /// handed out by the cel it had stood on (2026-12-20, card
  /// reading-a-cuts-frames-ahead-goes-by-the-cels-of-its-first-turn).
  Future<bool> readAhead(
    FrameDemand demand, {
    required int room,
    required ({int bytes, int from}) toCome,
    required Future<bool> Function() aside,
    FramePictureKey? until,
  }) async {
    var cels = _readUnder();
    if (cels == null) {
      return true; // Nothing read is kept.
    }
    final under = _stoodUnder;
    final walk = _Walk(
      _firstShownUnder(demand, () => cels),
      room: room,
      weighs: _weighsToCome(toCome.bytes, madeFrom: toCome.from),
      until: until,
    );
    final turn = TurnOfWork();
    while (!walk.goOn(enough: () => turn.isSpent)) {
      if (!await aside()) {
        return false;
      }
      cels = _readUnder();
      if (_stoodUnder != under) {
        return true;
      }
      turn.anew();
    }
    return true;
  }

  /// Whether the walk [readAhead] reads for finds its frames read — all of
  /// them, or all but what this turn may read besides ([TurnOfWork], from
  /// the first it reads anew).
  bool isReadAhead(
    FrameDemand demand, {
    required int room,
    required ({int bytes, int from}) toCome,
  }) {
    final signed = _keysSigned;
    TurnOfWork? turn;
    return _Walk(
      _firstShownOf(demand),
      room: room,
      weighs: _weighsToCome(toCome.bytes, madeFrom: toCome.from),
    ).goOn(
      enough: () =>
          _keysSigned != signed && (turn ??= TurnOfWork()).isSpent,
    );
  }

  /// What a picture still to come takes of a room ([_toCome]) as [wantedAt]
  /// and [wantedWithin] weigh it.
  int Function(FramePictureKey key, int step) _weighsToCome(
    int weighs, {
    required int madeFrom,
  }) =>
      (key, step) => _toCome(key, step, weighs: weighs, madeFrom: madeFrom);

  /// THE WINDOW [room] HOLDS of [demand]: its steps from the playhead on, in
  /// its one order, as far as their pictures fit — each picture once, a
  /// held one by what it keeps, one still to come by [toComeWeighs] (none
  /// before [madeFrom], where the walk starts: those it never makes), one a
  /// screen holds by nothing, its bytes off the room as the line counts
  /// them. Answers the soonest step each picture in it is wanted at — none
  /// for one past it — and the last step that fits; or null where every
  /// step fits: the whole demand is in the room, and nothing is past it.
  ///
  /// ⛔Walked only as far as the room: a film that plays is every frame of
  /// it, and the window is what a line holds.
  ///
  /// The tiles no picture weighs come off the room as they are
  /// ([EngineFramePictureStore.unownedBytes]). ↩️They were the line's count
  /// less what the pictures made, two sums over every picture held — 🔬
  /// such sums were 2.5% of the UI isolate's samples while the conte played
  /// the Surface's 1500-cut test file (2026-12-04, card
  /// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
  ({int? Function(FramePictureKey key) wantedAt, int last})? windowOf(
    FrameDemand demand, {
    required int room,
    required int toComeWeighs,
    int madeFrom = 0,
  }) {
    final window = _walk(
      demand,
      room: room - store.pinnedBytes - store.unownedBytes,
      weighs: (key, step) => store.isPinned(key)
          ? 0
          : store.bytesOf(key) ??
                _toCome(key, step, weighs: toComeWeighs, madeFrom: madeFrom),
    );
    return switch (window.last) {
      final last? => (wantedAt: _wantedWithin(window), last: last),
      null => null,
    };
  }

  /// What [key]'s picture, wanted [step] steps on, takes of a room while it
  /// is still to come: [weighs] — nothing before [madeFrom], where the walk
  /// starts (those it never makes), nor once it is there or given up on.
  int _toCome(
    FramePictureKey key,
    int step, {
    required int weighs,
    required int madeFrom,
  }) => weighs > 0 && step >= madeFrom && _stateAt(key) == PictureState.toCome
      ? weighs
      : 0;

  /// [_Walk] of [demand] to its end.
  _Walk _walk(
    FrameDemand demand, {
    required int room,
    required int Function(FramePictureKey key, int step) weighs,
    FramePictureKey? until,
  }) => _Walk(
    _firstShownOf(demand),
    room: room,
    weighs: weighs,
    until: until,
  )..goOn();

  /// The soonest step each picture is wanted at within [walked] — none for
  /// one past where it ended, though what it walked by was read further
  /// for a walk after it ([walkingOnce]).
  ///
  /// 🔬↩️Each walk gathered the steps it walked in a map of its own — some
  /// 1,800 pictures each, two walks of each picture made, while the conte
  /// played the Surface's 1500-cut test file — besides the one what it
  /// walked by keeps (2026-12-04, card conte-view-playback-costs-three-
  /// times-the-cpu-on-a-1500-cut-file).
  static int? Function(FramePictureKey key) _wantedWithin(_Walk walked) {
    final _Walk(:shown, :last) = walked;
    return (key) => switch (shown.stepOf(key)) {
      final step? when last == null || step <= last => step,
      _ => null,
    };
  }

  /// Runs [walks] with every walk of one demand asked inside it reading
  /// each frame once ([_FirstShown]): what a reading reads moves for none
  /// of them, as it moves for no step of one walk ([_readUnder]).
  ///
  /// 🔬The window let go past and the room made for the picture the walk
  /// makes next were two walks of each picture made, one after the other
  /// (`PlaybackPrerenderScheduler`): 161 and 161 in 5 s while the conte
  /// played the Surface's 1500-cut test file, each reading some 8,700
  /// steps for some 1,800 pictures shown first (2026-12-04, card
  /// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
  @override
  T walkingOnce<T>(T Function() walks) {
    if (_walkingOnce) {
      return walks();
    }
    _walkingOnce = true;
    try {
      return walks();
    } finally {
      _walkingOnce = false;
      _shownOnce = null;
    }
  }

  bool _walkingOnce = false;

  /// What the walks of [walkingOnce] read, held while it runs.
  _FirstShown? _shownOnce;

  /// [demand]'s steps that show a picture first, read under the readings
  /// as they stand ([_readUnder]) — the one [walkingOnce] holds, where it
  /// runs and holds [demand]'s.
  _FirstShown _firstShownOf(FrameDemand demand) {
    if (_shownOnce case final held? when identical(held.demand, demand)) {
      return held;
    }
    final cels = _readUnder();
    final shown = _firstShownUnder(demand, () => cels);
    if (_walkingOnce) {
      _shownOnce = shown;
    }
    return shown;
  }

  /// [demand]'s steps that show a picture first, each read under what [cels]
  /// answers as it is read: one answer for a walk that runs through, each
  /// turn's own for one that rests between two ([readAhead]).
  _FirstShown _firstShownUnder(
    FrameDemand demand,
    _CelsStamp? Function() cels,
  ) => _FirstShown(
    demand,
    (picture) => _standingUnder(picture, cels()).key,
  );
}

/// THE ONE WALK of a demand within a room: its steps from the playhead on,
/// in its one order, each picture once, as far as what [weighs] says they
/// take fits the room. It goes by [shown], and once at its end ([goOn])
/// [last] is the last step that fit — null where every step did
/// ([FramePictures._wantedWithin]). Asked [until] a picture, it ends at the
/// step that shows it, that step its last.
///
/// Walked by the steps that show a picture first: a step whose pictures
/// were all shown before takes nothing of the room.
final class _Walk {
  _Walk(this.shown, {required int room, required this.weighs, this.until})
    : _left = room;

  final _FirstShown shown;
  final int Function(FramePictureKey key, int step) weighs;
  final FramePictureKey? until;
  int _left;
  int _at = 0;
  int? last;

  /// Walks on to the end — or till [enough] says so, asked after each step:
  /// false then, and the next goes on from there.
  bool goOn({bool Function()? enough}) {
    for (; shown.reaches(_at, enough: enough); _at += 1) {
      final step = shown.stepAt(_at);
      final keys = shown.keysAt(_at);
      var taken = 0;
      for (final key in keys) {
        taken += weighs(key, step);
      }
      if (taken > _left) {
        last = step - 1;
        return true;
      }
      _left -= taken;
      if (until != null && keys.contains(until)) {
        last = step;
        return true;
      }
      if (enough != null && enough()) {
        _at += 1;
        return false;
      }
    }
    return shown.isReadWhole;
  }
}

/// The steps of [demand] that show a picture first from the playhead on —
/// each with the pictures it shows first, by their keys ([keyOf]) — read as
/// far as a walk has asked ([reaches]).
///
/// 🔬A step is a few pictures — one a track that shows one —, each picture
/// looked for among those shown before in one map, by the step that showed
/// it first. ↩️A walk looked for each among the steps it had walked and
/// the step's own in a list, and before that gathered them in a set,
/// filtered and listed anew at every step (2026-12-04, card
/// conte-view-playback-costs-three-times-the-cpu-
/// on-a-1500-cut-file).
final class _FirstShown {
  _FirstShown(this.demand, this.keyOf) : _length = demand.length;

  final FrameDemand demand;
  final FramePictureKey Function(DemandedPicture picture) keyOf;
  final int _length;
  final _firstStep = <FramePictureKey, int>{};
  final _steps = <int>[];
  final _keys = <List<FramePictureKey>>[];
  var _read = 0;



  /// Whether every step is read.
  bool get isReadWhole => _read >= _length;

  /// Whether there is an [at]th step that shows a picture first — reading
  /// on as far as it, or till [enough] says so after a step that shows
  /// none: false then too, with more to read ([isReadWhole]).
  bool reaches(int at, {bool Function()? enough}) {
    while (_steps.length <= at) {
      if (isReadWhole) {
        return false;
      }
      final step = _read;
      List<FramePictureKey>? first;
      for (final picture
          in demand.picturesAt(step) ?? const <DemandedPicture>[]) {
        final key = keyOf(picture);
        if (!_firstStep.containsKey(key)) {
          _firstStep[key] = step;
          (first ??= []).add(key);
        }
      }
      // The steps after it that show the same show none first.
      _read += demand.alikeFrom(step);
      if (first != null) {
        _steps.add(step);
        _keys.add(first);
      } else if (enough != null && enough()) {
        return false;
      }
    }
    return true;
  }

  /// The step of the [at]th that shows a picture first ([reaches]).
  int stepAt(int at) => _steps[at];

  /// The pictures the [at]th step shows first ([reaches]).
  List<FramePictureKey> keysAt(int at) => _keys[at];

  /// The step that shows [key]'s picture first, as far as read — none
  /// where no step read shows it.
  int? stepOf(FramePictureKey key) => _firstStep[key];
}
