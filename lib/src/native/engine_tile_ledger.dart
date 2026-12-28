import 'dart:async';
import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart' show ListExtensions;
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show Listenable, visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../core/stroke_by_the_span.dart';
import '../core/telling.dart';
import '../core/zero_bytes.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/tile_coord.dart';
import '../services/cel_shells.dart';
import 'app_gpu_engine.dart';
import 'engine_selection_masks.dart';
import 'tiles_at_rest.dart';
import 'tiles_stood_on.dart';

/// The engine's copy of each tile asked for — a slot of a pool of its own
/// ([pool]) — found FROM the tile object and let go WITH it, as the tile's
/// picture is (`BitmapTileImageCache`): a tile is immutable, so the object
/// is the key, and a tile of other bytes is another object, stored once
/// (캔버스 베이스 2026-11-08 00:27 ⓐ). `==` compares pixels and is not
/// asked: two tiles alike are two slots.
///
/// 🚨BUT THE TILES OF ONE COLOUR ARE ONE SLOT (card
/// uniform-tiles-take-a-pool-slot-each, 관제 2026-11-16 「① 네가 먼저」):
/// a tile of one colour holds its colour's block, one object for every
/// tile of the colour alive, and the block is their key
/// ([BitmapTile.pixelsKey]) — what a hold holds, what a full pool lets go
/// once no hold has it, and what lets the slot go as it is collected, with
/// the last tile of the colour. No pixel is compared for it, still: two
/// tiles alike of bytes of their own are two slots. 🔬Why: a user's file
/// kept 30,536 tiles of one clear word and 8,753 of one opaque colour
/// (`BitmapTile`'s note), and each was a slot of its own and a copy up.
///
/// 🚨A TILE IS STORED INSIDE THE CALL THAT ASKS FOR ITS SLOT
/// ([TileHold.slotsOf]), not at the commit that made it (ⓑ, 브러시/렌더링
/// 01:10): a commit makes the tiles of surfaces nothing shows or scans — an
/// import, an undo brought back, a verb over every cel — and the first ask
/// after a commit stores only the tiles it made, the rest being the same
/// objects. The door a tile's picture comes through keeps the same law.
///
/// ⛔THE SLOTS A CALL IS HANDED STAY TILL IT RETURNS ([held], ⓓ). Only a
/// store the pool is full at lets slots go, only the ones no open hold
/// has and no canvas stands on ([TilesStoodOn]), and the ones stored
/// longest ago first — as many as it is short, a
/// page's worth at the least ([_shortAsRoomIsMade]): a tile whose bytes
/// are here is stored again when asked, never read back
/// (screen-on-the-engine c4, 관제 2026-11-07). The tiles a hold has are
/// then stored past [byteBudget], as the pictures' budget lets go what
/// nobody shows and never what a paint did (`TilePictureBudget`): a
/// budget refusing what a call holds would be a failure with no fallback
/// — a cel of 5800² inked whole is past the 128 MB it gives a device of
/// 2 GB.
///
/// 🚨A TILE THE ENGINE ALONE HOLDS GIVES ITS SLOT ONLY ONCE ITS BYTES ARE
/// HERE ([BitmapTile.isOnlyOnEngine]), and a pool still full reads them
/// here to have it: the oldest no hold has, a read's batch at the least —
/// then, still short, makes a page past the budget the OS gives (Windows
/// only advises one; past it the process's video memory moves to system
/// memory, packages/gpu_engine/rust/src/platform/windows.rs). ↩️Till 11-10
/// such a slot never went and the OS's budget was final: at that line a
/// stroke's landing threw inside paint and the stroke was gone with no
/// word, and tiles read from a file were refused their slots — neither of
/// which master did, its slots all copies of bytes in RAM (measured by
/// 브러시/렌더링 11-10 on a line lowered in a test, card
/// gpu-canonical-store). The 11-07 law — 「Full → 셀을 식혀 칸을 놓는다」 —
/// stood in the pool's notes and nowhere in the code. 🔢"Oldest" is stored
/// longest ago, not shown longest ago — 브러시/렌더링's pick, to measure.
/// Only a driver refusing a page fails now.
///
/// 🚨A TILE THE ENGINE ALONE HOLDS IS COPIED HERE ONCE THE HAND RESTS
/// ([copyHereABatch]), AND TILL THEN KEEPS THE TILE IT LANDED ON
/// ([_Slot.under]) — 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「RAM 에
/// 사본을 두고 앱을 유지한다」. A device the driver takes away (a reset, an
/// update, a wake from sleep) takes every tile on it. A tile whose copy is
/// here loses nothing; one whose copy had not come reads as the picture it
/// landed on ([readInto]) — the last strokes on that tile are gone, the
/// picture they were laid on is not, and a save after it has every tile to
/// read. ↩️Till then such a tile had no bytes anywhere once its device
/// went: every read of it was refused, a save among them, and what could
/// be kept of the session was the last save.
///
/// 🚨AND ONE WHOSE LANDING SAID HOW IT IS MADE READS AS ITSELF, MADE AGAIN
/// ([LandsAgain], [_Slot.made]) — 🗣️유저 2026-11-19
/// (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q2): 「픽셀 대신 「한
/// 일의 기록」을 들고, 잃으면 다시 그린다」. Where the app stands on another
/// engine by then, the landing is made there once more, over the tile it
/// landed on — itself made again the same way, where its own copy had not
/// come — and the last strokes are not gone. Kept as long as the tile it
/// landed on is: till its bytes come here.
///
/// 🚨AND ITS RECORD IS ITS COPY: A REST COPIES IT NOT ([copyHereABatch]) —
/// 🗣️유저 2026-11-21 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4):
/// 「Q2 대로 끝까지 — 기록이 있는 타일은 RAM 사본을 안 만든다」 · 「장치를
/// 잃는다는게 애초에 별로 일어날 일도 아니라서 다시그리는거는 문제없음. 최대한
/// 사본안만드는게 중요」. Lost with its device, it is made with every tile
/// of its landing at once ([_makesAgain]). The cost they chose with it: a
/// device that goes twice in a minute, or opens no other, leaves nothing
/// to make it on, and it reads as the picture it landed on. ⚖️But one in
/// every [copyEvery] such landings laid one over another ([_Made.deep]):
/// the rest copies that one, and what it stood on is its to keep no
/// longer — so no chain of them grows without end (Q4's 「같은 자리에 여러
/// 번 겹쳐 그리면 몇 번째마다 한 번만 사본을 떠 사슬을 끊습니다」).
/// ↩️Till 2026-11-24 every rest copied each, and a record stood for its
/// tile half a second.
/// ⛔Not a full pool's: the slot it lets go has to have its bytes here
/// first, or what the slot held is gone ([_moveBytesHere]) — a slot is
/// given back only so.
/// ↩️What had no record was copied (Q4: 「기록이 생길 때까지 지금처럼 사본을
/// 뜹니다」): a stamp's — a paste's, a box's, a fill's, a text's —, a
/// blur's and a pixel pass's till 2026-11-26 (`StampLandsAgain`, a
/// `StrokeLandsAgain` that holds the cel it rubbed, `CelPassLandsAgain`);
/// a plug-in's tile and the letters' plates' till 2026-11-27 — pictures
/// made whole, each made again by its maker on the next engine
/// ([landWhole]); a .clip vector layer's till 2026-11-30
/// (`ClipLayerLandsAgain`, its strokes drawn again from the file's
/// bodies). A landing read and let go at once (a stroke's view on the
/// CPU) leaves nothing for a rest to copy.
///
/// The pages nobody holds are given back ([respondToMemoryPressure],
/// [byteBudget] falling under them) — the slots of tiles collected let go
/// first, their finalizers' messages or not (pool-pages-given-back): a
/// closed project's tiles are collected with it, and the give-back its
/// collection brings (`DrawingEngines.giveBackOnceCollected`) may land
/// before them.
///
/// The main isolate's alone ([instance]): a worker that asked would open an
/// engine of its own and read its tiles there — stored over from the CPU's
/// bytes today, and nothing at all once the engine's are the only ones
/// (저장's review of the flip lane, 11-09; ⓗ had let a worker open its own).
// ⏳The screen asks after its view is swapped (screen-on-the-engine c6).
class EngineTileLedger implements TilePixelsOnEngine, CelShells {
  /// A ledger of a pool of its own on [engine], making no page past
  /// [byteBudget] but for the tiles a call holds — none but the OS's where
  /// null —, a full pool letting go [roomBatch] slots at the least: a
  /// page's worth where null. Its tiles are folded by what [foldKernels]
  /// answers — the fold's kernels on [engine] once they are compiled,
  /// null till then — and by nothing where it is null ([foldABatch]).
  /// The tiles [stoodOn] answers keep their slots where it makes room
  /// ([_shortAsRoomIsMade]); none do where it is null. [atRest] is told
  /// as its tiles come to rest ([_foldFromHere]); nobody where it is
  /// null.
  /// A page of its pool holds [debugTilesAPage] tiles where a test says
  /// so ([GpuPool.new]).
  EngineTileLedger(
    GpuEngine engine, {
    int? byteBudget,
    int? roomBatch,
    GpuFold? Function()? foldKernels,
    TilesStoodOn? stoodOn,
    TilesAtRest? atRest,
    int? debugTilesAPage,
  }) : _engine = engine,
       pool = GpuPool(
         engine,
         byteBudget ?? _unbounded,
         debugTilesAPage: debugTilesAPage,
       ),
       _byteBudget = byteBudget,
       _roomBatch = roomBatch ?? EngineTileLedger.roomBatch,
       _foldKernels = foldKernels,
       _stoodOn = stoodOn,
       _toldAtRest = atRest {
    pool.onUnwritten = _letGoUnwritten;
  }

  /// The app's, on its engine — opened the first time anything asks, and
  /// another on the next engine once the app lets this one go
  /// ([KeptOnTheAppsEngine]).
  ///
  /// Refused on a worker, by name ([TileLedgerAskedOnAWorker]).
  static EngineTileLedger get instance {
    if (!appGpuEngineIsHere) {
      throw TileLedgerAskedOnAWorker();
    }
    return _instance.of(() {
      final ledger = EngineTileLedger(
        appGpuEngine,
        byteBudget: _appByteBudget,
        foldKernels: () => appGpuFoldKernels.compiled,
        stoodOn: TilesStoodOn.app,
        atRest: TilesAtRest.app,
      );
      holdTheAppsEngineTill(ledger.letGoOnceThrough);
      _ofTheApp.add(ledger);
      return ledger;
    });
  }

  /// The app's ledgers not freed yet ([free]): the one it stands on, and
  /// each it let go till that one is through ([letGoOnceThrough]) — what
  /// [readHereWhatWentWithItsDevice] asks.
  static final Set<EngineTileLedger> _ofTheApp = {};

  /// Every tile a ledger of the app alone held on a device that went, read
  /// here now as a save would read it ([readInto]): made again on the
  /// engine the app stands on, else the picture it landed on — and then
  /// [lostItsLanding] says which.
  ///
  /// 🗣️Q9 (유저 2026-12-01, card the-screen-stands-again-but-the-apps-own-
  /// pictures-do-not): 「프로젝트 파일은 두고 따로 남긴 뒤 알린다」 — a save
  /// that would write a picture without its last strokes is not made over
  /// the project file. So the reads it would make come first, and whether
  /// any lost a landing is known before a byte is written (card
  /// a-restart-save-with-strokes-lost-keeps-the-project-file). ⚠️A tile
  /// another reader read first — a frame, a rest's copy, the next ledger's
  /// store — was read by this same [readInto], so its mark is there
  /// already.
  static void readHereWhatWentWithItsDevice() {
    for (final ledger in [..._ofTheApp]) {
      if (ledger._engine.isGone) {
        ledger._copyHere([
          for (final (:tile, slot: _) in ledger._engineAlone) tile,
        ]);
      }
    }
  }

  /// Whether [tile] was read as the picture it landed on
  /// ([_layThePictureUnder]): its last strokes went with its device, not
  /// made again, and a save writes it without them.
  static bool lostItsLanding(BitmapTile tile) =>
      _landingsLost[tile] ?? false;

  /// The tiles [lostItsLanding] — by the tile object itself, which the
  /// cel keeps: no ledger of its own outlives it.
  static final Expando<bool> _landingsLost = Expando('landingsLost');

  /// ⛔Let go with nothing freed: the ledger of an engine the app has let
  /// go is its tiles' still. Each reads through it once more — its own
  /// bytes where their copy came, else the picture it landed on
  /// ([_layThePictureUnder]) — which is how the next ledger, asked for a
  /// tile it never stored, comes by the bytes it stores ([_put]); and each
  /// lets its slot go there when it is collected.
  ///
  /// 🚨…AND FREED ONCE THEY ARE THROUGH (card a-test-file-of-two-engines-a-
  /// test-grows-past-the-8-gb-cut, 관제 2026-11-25: 「장부가 스스로 놓일 수
  /// 있게」): the app holds its engine let go open till this ledger is
  /// through ([holdTheAppsEngineTill], [letGoOnceThrough]) — each tile the
  /// engine alone held read here once, or collected —, and its pool is
  /// freed then, the engine closed. ↩️Till then neither was, ever: 🔬a lost
  /// device let go twelve times took the app 639 → 4256 MB (보드/인프라,
  /// 11-25), a pool's pages and a device each time.
  static final _instance = KeptOnTheAppsEngine<EngineTileLedger>();

  /// The app's, where anything has opened it — none for a warning to open.
  static EngineTileLedger? get opened => _instance.orNull;

  /// A project opened: the app's ledger makes its pool's first page ahead
  /// of the first store — on the engine open now, else as it opens —, so a
  /// blank project's first stroke stores on a page made, not one it waits
  /// for ([GpuPool.pageAhead]; a pool with pages has its next asked by the
  /// half-page law, as a store asks it).
  ///
  /// 🗣️유저 2026-12-14 (card the-start-of-every-stroke-stalls-on-the-galaxy-
  /// tab, 「미리만들기 대가 24mb쓰는거정도는 문제없어보이는데. 어차피 새
  /// 프로젝트라 메모리 남을거고 언젠간 쓸 메모리기도하고」 — and told the
  /// page is a binding of the device and 128 MiB at most, 🔬128 MiB on the
  /// main PC, not the 24 MB first said, -Q3: 「추천대로 어차피 채워질
  /// 메모리라 문제없어」): the page is held from the open, drawn on or not.
  /// 🔬Build 1109 on a Galaxy Tab: the first
  /// stroke of an app run painted 39 to 52 ms, a stroke after it, its cel
  /// emptied again by an undo, as little as 1 — its pool had no page till
  /// that first stroke stored one (검증/메인PC 12-14).
  static void aProjectOpens() {
    _projectsOpen += 1;
    pageAheadForTheOpen();
  }

  /// A project closed ([aProjectOpens]): what is given back as it closes
  /// takes the page made ahead too ([DrawingEngines]), and the projects
  /// still open ask it again ([pageAheadForTheOpen]).
  static void aProjectCloses() =>
      _projectsOpen = math.max(0, _projectsOpen - 1);

  /// The page [aProjectOpens] asks, where a project is open — after a
  /// closed project's pages were given back, which takes it too. ⛔Not after
  /// the OS's word that memory is tight: what it asked back stays given.
  static void pageAheadForTheOpen() {
    if (_projectsOpen == 0 || !appGpuEngineIsHere) {
      return;
    }
    if (appGpuEngineOpen.value == null) {
      appGpuEngineOpen
        ..removeListener(_pageAheadAsTheEngineOpens)
        ..addListener(_pageAheadAsTheEngineOpens);
      return;
    }
    instance.pool.pageAhead();
  }

  static void _pageAheadAsTheEngineOpens() {
    if (appGpuEngineOpen.value == null) {
      return;
    }
    appGpuEngineOpen.removeListener(_pageAheadAsTheEngineOpens);
    pageAheadForTheOpen();
  }

  /// The projects open, as [aProjectOpens] and [aProjectCloses] count them.
  static int _projectsOpen = 0;

  /// The budget of the app's ledger: the tile pictures' line
  /// (`CacheBudgetLine.tileImages`), which the session gives both — before
  /// the ledger is opened too. Null till it does: none but the OS's.
  static int? get appByteBudget => _appByteBudget;
  static set appByteBudget(int? bytes) {
    _appByteBudget = bytes;
    opened?.byteBudget = bytes;
  }

  static int? _appByteBudget;

  /// The bytes of the pages the app's ledger has made — none before
  /// anything asks it — for the memory census: the page its pool made ahead
  /// of the store that needs it among them (관제 2026-11-15,
  /// a-picture-lay-holds-the-raster-thread), which the pool's own `bytes`
  /// leaves to its budget.
  static int get appPoolBytes {
    final (:pages, :folded, :ahead) = appPoolParts;
    return pages + folded + ahead;
  }

  /// [appPoolBytes] parted: the pages of tiles, the pages of folded tiles,
  /// and the page made ahead — the debug window's memory shows each (card
  /// one-debug-window-shows-everything).
  static ({int pages, int folded, int ahead}) get appPoolParts =>
      switch (opened?.pool) {
        null => (pages: 0, folded: 0, ahead: 0),
        final pool => (
          pages: pool.bytes - pool.foldedBytes,
          folded: pool.foldedBytes,
          ahead: pool.aheadBytes,
        ),
      };

  /// The most a pool is told it may make: past any device.
  static const int _unbounded = 0x7fffffffffffffff;

  /// The pool the slots are of — what a plan over them runs on.
  final GpuPool pool;
final GpuEngine _engine;

  /// The bytes past which no page is made but for the tiles a call holds
  /// and the page a fold lays its tiles on ([foldABatch] —
  /// [GpuPool.makeNoPagePast] has why); none but the OS's where null.
  /// Falling under the pages made, it gives back those nobody holds till
  /// they keep within it.
  int? get byteBudget => _byteBudget;
  set byteBudget(int? bytes) {
    final past = bytesPastTheBudget;
    _byteBudget = bytes;
    pool.makeNoPagePast(bytes ?? _unbounded);
    _giveBackPast(bytes ?? _unbounded);
    _tellIfThePastMovedFrom(past);
  }

  int? _byteBudget;

  /// The bytes of the pages past [byteBudget] — what the tiles a call
  /// holds and the ones a canvas stands on took past the tile pictures'
  /// line ([_shortAsRoomIsMade]), and a fold's page ([foldABatch]); none
  /// where there is no line, nor once the pool is freed ([free]).
  int get bytesPastTheBudget => switch (_byteBudget) {
    final budget? when !_freed => math.max(0, pool.bytes - budget),
    _ => 0,
  };

  /// [bytesPastTheBudget] of the app's ledger — none where nothing opened
  /// it: what the playback lines lend the tiles past their line, the
  /// pictures they make ahead giving way to it.
  ///
  /// 🗣️conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file-Q1
  /// (유저 2026-12-03): 「붙잡되, 예산을 넘는 몫은 재생 그림 줄에서
  /// 빌린다」 — the cels of the frames being made ahead are held on the GPU
  /// whatever the line, and what they take past it comes off the playback
  /// pictures' line, so the two keep within the allowance together.
  /// ↩️Till then no line counted it: 🔬the Surface, the 1500-cut copy at a
  /// line of 128 MB, two pages (+256 MB) past it as a conte played.
  static int get appBytesPastTheBudget => opened?.bytesPastTheBudget ?? 0;

  /// Ticks where a ledger's [bytesPastTheBudget] moved — a page made past
  /// its line, pages given back, the line moved —: a playback line that
  /// lends them keeps to what is left, and one resting for room looks
  /// again.
  static Listenable get pastTheBudgetMoved => _pastTheBudgetMoved;
  static final _pastTheBudgetMoved = Telling();

  void _tellIfThePastMovedFrom(int past) {
    if (bytesPastTheBudget != past) {
      _pastTheBudgetMoved.tell();
    }
  }

  /// Test seam: keeps the pool to [bytes] in place of the budget the OS
  /// gives — a device at its line, which no test fills a device to reach;
  /// the OS's again where null.
  @visibleForTesting
  void debugKeepToOsBudget(int? bytes) => pool.keepToInsteadOfTheOs(bytes);

  /// The OS says memory is tight, or a closed project was collected: every
  /// page nobody holds goes back — what only makes the next store cheaper.
  void respondToMemoryPressure() {
    final past = bytesPastTheBudget;
    _giveBackPast(0);
    _tellIfThePastMovedFrom(past);
  }

  void _giveBackPast(int bytes) {
    _letGoWhere((key, _) => key == null);
    pool.giveBackPast(bytes);
  }

  /// The place of every key given a slot here ([_give]): a tile, or the
  /// block every tile of a colour holds ([BitmapTile.pixelsKey]).
  final Expando<_Place> _places = Expando<_Place>('engineTilePlaces');

  /// What each tile the engine alone holds keeps while it does ([_Keeps]),
  /// held by the tile: its slot reads it there.
  final Expando<_Keeps> _keeps = Expando<_Keeps>('engineTileKeeps');

  /// The slot [tile] has now, or null: never stored, or let go since — its
  /// colour's, for a tile of one colour.
  _Slot? _slotNow(BitmapTile tile) => _places[tile.pixelsKey]?.slot;

  /// Every slot handed out here and not yet swept, the one stored longest
  /// ago first — the walk a full pool and a give-back let slots go by,
  /// since [_places] cannot be walked.
  final List<_Slot> _stored = [];

  /// Lets a key's slot go with the key: handed its place once the
  /// collector finds the key — a tile, or a colour's block once the last
  /// tile of the colour is —, it lets go the slot that holds, none where a
  /// full pool came first. Attached once a key ([_give]), with no token to
  /// detach it by ([_Place]).
  late final Finalizer<_Place> _letGoWithKey = Finalizer<_Place>((place) {
    final slot = place.slot;
    if (slot != null) {
      _letGo(slot);
    }
  });

  /// How many slots tiles have here — let go of with their key or by a
  /// full pool: one for every tile of a colour. A probe.
  int get slotCount => _slotCount;
  int _slotCount = 0;

  /// How many slots [retire] has let go, and [shellOf] moved, that
  /// [_stored] still lists.
  int _retired = 0;

  /// Retired slots [_stored] may list before they are swept out.
  static const int _retiredSwept = 4096;

  /// Lets [tile]'s slot go now, not with the tile: a tile its maker knows
  /// nothing reads again — the result a stroke showed, made anew at the next
  /// frame. Asked for pixels after this, the tile throws. Its collection
  /// would be seconds away, and a stroke's slots a frame's worth each.
  ///
  /// ⛔A TILE OF ONE COLOUR LETS NOTHING GO: its slot is its colour's
  /// ([BitmapTile.pixelsKey]), which other tiles of the colour may be
  /// drawing from inside a call that holds them — one tile cannot say
  /// nothing reads the rest (uniform-tiles-take-a-pool-slot-each, 11-16).
  /// It goes with the colour, or by a full pool.
  void retire(BitmapTile tile) {
    final slot = _slotNow(tile);
    if (slot == null || !identical(tile.pixelsKey, tile)) {
      return;
    }
    _letGo(slot);
    _countedOut();
  }

  /// One more slot [_stored] lists that is out — all of them swept out once
  /// they are [_retiredSwept].
  void _countedOut() {
    _retired += 1;
    if (_retired > _retiredSwept) {
      _stored.removeWhere((slot) => slot.out);
      _retired = 0;
    }
  }

  /// 🚨A CEL A LOOK LETS GO KEEPS WHAT THE ENGINE HOLDS OF IT (card
  /// let-go-cels-keep-their-gpu-tiles, 유저 2026-11-16 03:10 on Q3: 「지금
  /// 착지하고, GPU 타일을 남기는 일을 바로 다음으로」): each tile of
  /// [surface] with bytes of its own and a slot here gives that slot to a
  /// tile of the same pixels that holds none here, a shell's — and the
  /// tile with the bytes goes with the look, its slot no longer its. 🔬What
  /// it was for: a ghost turned on read every cel from the file again and
  /// put every tile back on the engine once the walk let go of its cels
  /// (FNK_02 copy, main PC, 11-16).
  ///
  /// A tile of a colour, one with no slot here and a shell's already stay
  /// as they are: the first two hold their bytes already. None where no
  /// tile is a shell's.
  ///
  /// 🚨ONE THE ENGINE ALONE HOLDS IS MADE A SHELL IN PLACE
  /// ([BitmapTile.keepsItsPixelsBesides]) — the same tile, read through
  /// the cel's kept bytes from here on, and keeping nothing of how it was
  /// made, nor the tile it landed on ([_Slot.keepsNothing]): what [surface]
  /// holds is what the cel is kept as, so its kept bytes say all of it.
  /// 🗣️a-transform-box-that-ended-keeps-its-mask-and-pictures-alive ⓐ
  /// (관제 2026-12-01 07:40: 「파일·방이 지키는 셀의 엔진만 쥔 타일도 쉼에서
  /// 껍데기로 — 기록과 그 아래 타일을 놓는다」; in place, 브러시/렌더링 08:56).
  /// 🔬A confirm over S5_BA cut 352's 218 cels left 7,538 such tiles, 471
  /// MB on the engine with what made each held beside it (Surface Pro 11,
  /// 12-01 08:42). ↩️Till then they stayed as they were — 「a hot cel's,
  /// which keeps no shell」 — for as long as their cel stayed hot, kept or
  /// not; and a new tile given the slot left the one a step back held
  /// with none to read.
  ///
  /// A shell's slots go as freely as any whose bytes are here
  /// ([TilePixelsKeptBesides]): a tile whose slot went reads the cel's kept
  /// bytes again ([readAgain]) — once for every tile a turn reads so
  /// ([_KeptCel]) — as the cel's next thaw would. A shell's tile weighs
  /// nothing here ([BitmapTile.ownBytes]), as any the engine made does
  /// till its bytes come: what the looks hold of a shell is the
  /// engine's, in the pool's count and no row of RAM. ↩️It weighed a
  /// tile's bytes till 2026-11-19, a tile the engine made weighing them
  /// wherever they lay.
  @override
  BitmapSurface? shellOf(
    BitmapSurface surface, {
    required BitmapSurface Function() readAgain,
    required void Function() lost,
  }) {
    if (surface.tileSize != gpuTileSide) {
      return null;
    }
    final kept = _KeptCel(readAgain, lost);
    var shelled = 0;
    var already = 0;
    final tiles = <TileCoord, BitmapTile>{};
    for (final MapEntry(key: at, value: tile) in surface.tiles.entries) {
      final slot = _slotNow(tile);
      if (slot == null || !identical(tile.pixelsKey, tile)) {
        tiles[at] = tile;
      } else if (tile.isOnlyOnEngine) {
        slot
          ..keepsNothing()
          ..shell = kept;
        tile.keepsItsPixelsBesides(_ShellPixels(this, kept, at));
        tiles[at] = tile;
        shelled += 1;
      } else if (tile.isOnEngine) {
        // A shell's tile already: the slot is this shell's to tell of now.
        slot.shell = kept;
        tiles[at] = tile;
        already += 1;
      } else {
        tiles[at] = _shellOf(tile, slot, _ShellPixels(this, kept, at));
        shelled += 1;
      }
    }
    if (shelled == 0) {
      return already == 0 ? null : surface;
    }
    return surface.copyWith(tiles: tiles);
  }

  /// Whether every tile of [shell] the engine holds has its slot here: a
  /// full pool lets a shell's go, and a shell kept from the ledger of an
  /// engine the app let go has none here.
  @override
  bool isWhole(BitmapSurface shell) => shell.tiles.values.every(
    (tile) => !tile.isOnEngine || _slotNow(tile) != null,
  );

  /// Each tile of [surface] kept besides whose slot went read as a reader
  /// would read it ([BitmapTile.readPixels] — its cel's kept bytes, once a
  /// turn): a read that would not throws out of here. ⛔No tile with a slot
  /// is read: that is a read back off the engine, and asks nothing of what
  /// is kept.
  @override
  void readWhatWasLetGo(BitmapSurface surface) {
    for (final tile in surface.tiles.values) {
      if (tile.isOnEngine &&
          !tile.isOnlyOnEngine &&
          !tile.hasItsBytesHere &&
          _slotNow(tile) == null) {
        tile.readPixels((_, _) {});
      }
    }
  }

  /// [looks] stands on what [tiles] answers where this ledger asks what is
  /// stood on as it makes room ([stoodOn]); nowhere where it asks nothing.
  @override
  void standsOn(Object looks, Iterable<BitmapTile> Function() tiles) =>
      _stoodOn?.standsOn(looks, tiles);

  /// 🚨A KEPT CEL'S TILES ARE STORED HERE AT A REST, NOT ONLY WHERE A
  /// SCREEN LAID THEM ([CelShells.lay]): each tile of [surface] with
  /// bytes of its own and no slot is given one of [cel]'s, so the shell
  /// made of it next ([shellOf]) leaves no byte of it in RAM. A tile of a
  /// colour stays as it is, as a shell leaves it.
  ///
  /// 🔢브러시/렌더링's (2026-11-21, card
  /// cel-originals-are-held-twice-in-ram-and-on-the-gpu — no rule of the
  /// user's; theirs are Q3 「놓는다」 and Q6 「사본이나 ram에있는걸 최대한
  /// 없애고싶어서」). ↩️Till then a rest made a shell only of the tiles a
  /// screen had laid, and a cel thawed here that none had — the cel of
  /// the next cut, thawed ahead of a step into it — kept every byte for
  /// as long as it was hot. 🔬The main PC, a copy of S5_BA cut 352 opened
  /// from its file, played ten seconds and left to rest, no window
  /// (k1947 before, k1965 with this): the drawings' bytes in RAM 43.7
  /// MiB at that rest, three cels of 14 MiB — two thawed ahead so, the
  /// third stood on —, and 1.2 with their tiles stored here; 28.5 and
  /// none once the band was full. The pool's pages stood at 193.3 MiB
  /// either way: the tiles went on pages already made.
  ///
  /// ⛔WITHIN THE BUDGET AS IT STANDS, AND NO ROOM MADE (the same hand's,
  /// that day): a store a call holds has room made every way
  /// ([_shortAsRoomIsMade]) since what is on its way to the screen has
  /// no fallback — slots let go, the budget lifted, bytes read back from
  /// the engine while this thread waits. A rest's has one: the tiles
  /// left out stay as they are, and a rest after stores them once there
  /// is room.
  @override
  void lay(BitmapSurface surface, {required Object cel}) {
    final loose = _looseOf(surface);
    if (loose.isNotEmpty) {
      _put(_cels.putIfAbsent(cel, pool.cel), loose);
    }
  }

  /// 🚨ROOM IS MADE FOR IT, unlike a rest's ([CelShells.layAhead]): it is
  /// on its way to the screen as what a frame asks is, and goes the frame's
  /// own way ([TileHold.slotsOf]). ↩️By [lay], in the lane that brought it
  /// (2026-12-26, never landed): once the pool stood at its line — as it
  /// does in a project worked in — not a tile was laid ahead, and the frame
  /// put them all as before (🔬stacks of 24 layers of 4000×2500 one after
  /// another, the Surface, test engine: the fourth laid a third of them,
  /// the sixth none).
  @override
  void layAhead(BitmapSurface surface, {required Object cel}) {
    final loose = _looseOf(surface);
    if (loose.isEmpty) {
      return;
    }
    try {
      held((hold) => hold.slotsOf(cel, loose));
    } on TileRoomRefused {
      // The frame that shows them asks for them itself, and says so there.
      // ⚠️No test reaches this, as none reaches [_allPlaced]'s throw for a
      // store.
    }
  }

  /// The tiles of [surface] that hold bytes of their own here and have no
  /// slot: what [lay] and [layAhead] put. None of a surface whose tiles are
  /// not the engine's size ([gpuTileSide]).
  List<BitmapTile> _looseOf(BitmapSurface surface) => [
    if (surface.tileSize == gpuTileSide)
      for (final tile in surface.tiles.values)
        if (tile.hasItsBytesHere &&
            identical(tile.pixelsKey, tile) &&
            _slotNow(tile) == null)
          tile,
  ];

  /// 🚨A LOOK'S THAW IS STORED HERE AS ITS SHELL, ITS BYTES HANDED BACK
  /// ([CelShells.shellsOfLaid]): the bytes of each tile stored as a shell's
  /// are told to [laid]'s `copied` once the engine's copy has read them
  /// ([GpuPool.store]'s `read`) — no tile ever held them, so nothing reads
  /// them after — and its slot is [lost]'s to tell of, as a shell's is
  /// ([shellOf]). Room is made as a screen's store makes it
  /// ([_allPlaced]), the store's own slots held while it is ([held]);
  /// bytes left out where the device refuses room are answered with none,
  /// the asker's to adopt.
  ///
  /// 🗣️관제 (2026-12-03, card
  /// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file,
  /// D′). ↩️Till then a look's thaw adopted every block as its tile's
  /// (`laidCelSurface`), freed as the collector found the tile. 🔬The
  /// Surface, a copy of the 1,500-cut file, its conte played: it thaws
  /// cels it has not looked at every frame — 1,095 in 13 s, some 8.7 ms
  /// each on a worker (h46) —; their blocks' weight was 345 to 469 MB/s
  /// of what the collector promoted (h44), and the process stood at 2.7
  /// GB after ten seconds, 6.3 with that weight told nowhere (h34) — the
  /// blocks of tiles let go waiting for the collector.
  @override
  Map<int, BitmapTile> shellsOfLaid(
    LaidBlocks laid, {
    required Object cel,
    required BitmapSurface Function() readAgain,
    required void Function() lost,
  }) {
    final (:tileSize, tiles: blocks, :copied) = laid;
    if (!storesLaidOf(tileSize) || blocks.isEmpty) {
      return const {};
    }
    final kept = _KeptCel(readAgain, lost);
    final shells = {
      for (final (:at, :address, :hasInk) in blocks)
        address: BitmapTile.onEngine(
          size: gpuTileSide,
          on: _ShellPixels(this, kept, at),
          hasInk: hasInk,
        ),
    };
    // Its own slots held while room is made for the rest: a store would
    // make room of the tiles it has just stored.
    return held((hold) {
      hold._keys.addAll(shells.values.map((shell) => shell.pixelsKey));
      return _storedLaid(
        _cels.putIfAbsent(cel, pool.cel),
        shells,
        kept,
        copied,
      );
    });
  }

  /// A tile of the engine's own size ([gpuTileSide]) — the one size a slot
  /// holds.
  @override
  bool storesLaidOf(int tileSize) => tileSize == gpuTileSide;

  /// [shells] — a look's shell's tiles, each by the address of the bytes
  /// a worker laid ([shellsOfLaid]) — stored from those bytes on pages of
  /// [cel]'s, as room is made ([_allPlaced]), each slot [kept]'s to tell
  /// of: those stored, whatever becomes of their slots, as each address
  /// told to [copied] once the store's copy has read it is one of them and
  /// no other — none answered as the asker's to adopt is one told.
  Map<int, BitmapTile> _storedLaid(
    int cel,
    Map<int, BitmapTile> shells,
    _KeptCel kept,
    void Function(List<int> addresses) copied,
  ) {
    final waiting = shells.entries.toList();
    final stored = <int, BitmapTile>{};
    int put(int from) {
      final going = waiting.sublist(from);
      // Told before the store answers where it stored none: none is
      // told of then.
      var took = 0;
      final given = _putFrom(
        cel,
        [for (final MapEntry(value: shell) in going) shell],
        [
          for (final MapEntry(key: address) in going)
            (holds: null, bytes: Pointer<Uint8>.fromAddress(address)),
        ],
        read: () => copied([
          for (final MapEntry(key: address) in going.take(took)) address,
        ]),
      );
      took = given.length;
      for (final (at, slot) in given.indexed) {
        slot.shell = kept;
        stored[going[at].key] = going[at].value;
      }
      return took;
    }

    try {
      _allPlaced(
        waiting.length,
        put(0),
        put,
        (took) =>
            'the device stores $took of the ${waiting.length} tiles a look '
            'laid',
      );
    } on TileRoomRefused {
      // Those left out are adopted, as a look's thaw always was.
    }
    return stored;
  }

  /// A shell's tile of [tile]'s pixels, read through [pixels], given
  /// [slot] — [tile]'s till now, which has none from here on: moved, not
  /// let go ([_letGo]), so its shell is told nothing.
  BitmapTile _shellOf(BitmapTile tile, _Slot slot, _ShellPixels pixels) {
    final shell = BitmapTile.onEngine(
      size: tile.size,
      on: pixels,
      hasInk: tile.hasInk,
    );
    if (tile.inkBoundsKnown) {
      shell.rememberInkBounds(tile.inkBounds);
    }
    slot.goesOut(_goneFrom);
    slot.place.slot = null;
    _slotCount -= 1;
    _give(shell, slot.at).shell = pixels._cel;
    _countedOut();
    return shell;
  }

  /// Whether [tile]'s slot here read into [into] — not where it has none,
  /// or the device went with it.
  bool _readsItsSlot(BitmapTile tile, Pointer<Uint8> into) {
    final slot = _slotNow(tile);
    if (slot == null) {
      return false;
    }
    debugTileReads += 1;
    return _reads(() => pool.read([slot.at], into));
  }

  /// The tiles the engine made that were read back: what a landing must not
  /// wait for.
  @visibleForTesting
  int debugTileReads = 0;

  @override
  void readInto(BitmapTile tile, Pointer<Uint8> into) {
    debugTileReads += 1;
    final slot = _slotNow(tile);
    if (slot == null) {
      throw StateError('a tile the engine made was read after it was let go');
    }
    if (!_reads(() => pool.read([slot.at], into)) &&
        !_makesAgain(tile, slot, into)) {
      _layThePictureUnder(tile, slot, into.asTypedList(gpuTileBytes));
    }
    // Its bytes are here: the tile it landed on is its to keep no longer,
    // nor how it was made.
    slot.keepsNothing();
    // Nor its slot, where the app has let this engine go: it is read here
    // no more ([letGoOnceThrough]).
    if (_through != null) {
      _letGo(slot);
    }
  }

  /// Whether [slot]'s tile, gone with the device, was made again in
  /// [into]: its landing once more ([_Slot.made]), over the tile it landed
  /// on, on the engine the app stands on now.
  ///
  /// Not where its landing said nothing of how it is made; nor while the
  /// app still stands on this ledger's engine ([opened]) — one device went
  /// within a minute of another (`EngineRefusals.openAnotherApart`), or no
  /// other opened —, where there is nothing to make it on; nor where the
  /// making is refused in its turn, that engine's device gone too. Each
  /// then reads as the picture it landed on ([_layThePictureUnder]).
  ///
  /// 🚨ITS LANDING'S TILES ARE MADE AT ONCE ([_lostWith]), each kept here as
  /// a read of its own would keep it — 🗣️Q4's 「획 하나를 한 번에 다시
  /// 그리도록 되살리기를 고칩니다」. 🔬Q4's measurement (2026-11-21, the
  /// main PC, no window): a tile at a time was 5–14 ms a tile of a stroke
  /// over it — 160 ms a line over twelve —, a stroke over all its tiles
  /// 6–16 ms. ↩️Till 2026-11-24 each tile was made alone as it was read.
  bool _makesAgain(BitmapTile tile, _Slot slot, Pointer<Uint8> into) =>
      !identical(opened, this) &&
      _madeAgain(tile, slot, into.asTypedList(gpuTileBytes));

  /// [_makesAgain] on the engine the app stands on, this ledger's or another
  /// ([notPut]). False where nothing says how [tile] is made, or the making
  /// is refused.
  bool _madeAgain(BitmapTile tile, _Slot slot, Uint8List into) {
    final made = slot.made;
    if (made == null) {
      return false;
    }
    final lost = _lostWith((tile: tile, slot: slot), made.by);
    try {
      final again = EngineSelectionMasks.layingAgain(
        () => made.by.again([
          for (final (tile: _, slot: one) in lost)
            (column: one.made!.column, row: one.made!.row, under: one.under),
        ]),
      );
      for (final (at, (:tile, slot: one)) in lost.indexed) {
        final (:change, tile: remade) = again[at];
        // The landing left the tile under it as it was: that tile's bytes.
        final source = change == GpuChange.same ? one.under : remade;
        if (identical(one, slot)) {
          _layBytesOf(source, into);
        } else if (tile.isOnlyOnEngine) {
          // Not one that came to hold its bytes inside the making: a tile
          // it landed on, read as its own lost tile.
          final bytes = Uint8List(gpuTileBytes);
          _layBytesOf(source, bytes);
          tile.keepBytesHere(bytes);
          one.keepsNothing();
        }
      }
      return true;
    } on GpuRefused {
      return false;
    }
  }

  /// [read] — a tile read, so one the engine alone held till its read
  /// began ([BitmapTile.isOnlyOnEngine]) — first, and every other the
  /// engine alone holds here whose landing [by] says how it is made: but
  /// one landed on another of them, or landed on by one, each made where
  /// it is read in its turn — a landing lays every tile over the tile
  /// under it as it stands, and that one is read as the landing is made.
  List<({BitmapTile tile, _Slot slot})> _lostWith(
    ({BitmapTile tile, _Slot slot}) read,
    LandsAgain by,
  ) {
    final made = [
      read,
      for (final held in _engineAlone)
        if (!identical(held.slot, read.slot) &&
            identical(held.slot.made?.by, by))
          held,
    ];
    // By identity: a tile's == reads its pixels, and these are lost.
    final tiles = Set<BitmapTile>.identity()
      ..addAll([for (final (:tile, slot: _) in made) tile]);
    final under = Set<BitmapTile?>.identity()
      ..addAll([for (final (tile: _, :slot) in made) slot.under]);
    return [
      read,
      for (final held in made.skip(1))
        if (!tiles.contains(held.slot.under) && !under.contains(held.tile))
          held,
    ];
  }

  /// Whether [read] reads what it asks of the device: not where the device
  /// is gone ([GpuEngine.isGone]), the only copy of what was asked with it
  /// — a tile asked then reads as the picture it landed on
  /// ([_layThePictureUnder]). What else the engine refuses is thrown on.
  ///
  /// ⚠️ASKED OF THE DEVICE EVEN ONCE IT IS GONE, and told by its refusal:
  /// a device goes when its driver says, between any two lines here, so
  /// the refusal is the one place that hears it (the engine refuses every
  /// wait of a device that is gone — rust/src/device.rs `wait_within`).
  bool _reads(void Function() read) {
    try {
      read();
      return true;
    } on GpuRefused {
      if (!_engine.isGone) {
        rethrow;
      }
      return false;
    }
  }

  /// Lays in [into], [tile]'s bytes, the picture it landed on
  /// ([_Slot.under]) — nothing, where it landed on no tile — in place of
  /// its own, which went with the device.
  ///
  /// 🚨THE ONE WAY A TILE'S PIXELS ARE NOT THE ONES ITS MAKER MADE, so what
  /// the tile remembers of them is forgotten ([BitmapTile.forgetInk]).
  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「RAM 에 사본을 두고 앱을
  /// 유지한다」 — what is lost with a device is what landed since the last
  /// copy came here ([copyHereABatch]), tile by tile; never the picture it
  /// landed on.
  void _layThePictureUnder(BitmapTile tile, _Slot slot, Uint8List into) {
    _layBytesOf(slot.under, into);
    tile.forgetInk();
    _landingsLost[tile] = true;
  }

  /// The engine told that it did not put [tiles], landed here on their way
  /// (`GpuStroke.landOnItsWay`'s `unput`): each one a cel has already —
  /// handed over with how it is made ([makesAgain]) — is made so again, its
  /// landing once more over the tile it landed on, and its bytes are kept
  /// here. Its slot goes, which holds whatever tile lay there before: the
  /// next frame that draws it stores it from its bytes. Where the making is
  /// refused in its turn it reads as the picture it landed on, and a save
  /// says so ([lostItsLanding]).
  ///
  /// One handed to nobody is its stroke's, which lands it again itself at
  /// its next step. A device gone takes every tile it held: each is made
  /// again where it is next read ([_makesAgain]), on the engine after it.
  ///
  /// 🐞↩️Until 12-19 a tile refused after pen-up stayed as it was (card
  /// a-tile-refused-after-pen-up-is-not-made-again): the stroke that heard
  /// of it was over, and the cel kept another tile's pixels, saved as its
  /// own.
  void notPut(Iterable<BitmapTile> tiles) {
    final handedOver = [
      for (final tile in tiles)
        if (_slotNow(tile) case final slot? when slot.made != null)
          (tile: tile, slot: slot),
    ];
    for (final (:tile, :slot) in handedOver) {
      // Not one made with the one before it, its landing's.
      if (tile.isOnlyOnEngine) {
        final bytes = Uint8List(gpuTileBytes);
        final made = !_engine.isGone && _madeAgain(tile, slot, bytes);
        if (_engine.isGone) {
          return;
        }
        if (!made) {
          _layThePictureUnder(tile, slot, bytes);
        }
        tile.keepBytesHere(bytes);
        slot.keepsNothing();
      }
      tile.forgetInk();
      _tilesNotPut[tile] = true;
      _letGo(slot);
    }
  }

  /// Whether [tile] was handed over and not put ([notPut]): its pixels are
  /// not the ones a frame drew of it before, nor what was asked of its slot
  /// ([toldOf]) said of it.
  static bool wasNotPut(BitmapTile tile) => _tilesNotPut[tile] ?? false;

  static final Expando<bool> _tilesNotPut = Expando('notPut');

  /// A tile of the slot [at], which it now holds: the only copy of its
  /// pixels till they are read here ([BitmapTile.isOnlyOnEngine]), so till
  /// then nothing but its collection or [retire] lets it go — and till then
  /// it keeps [under], the tile it landed on ([_Slot.under]), and [made],
  /// how its landing is made again ([_Slot.made]).
  BitmapTile _adopted(GpuTile at, {BitmapTile? under, _Made? made}) {
    final tile = BitmapTile.onEngine(size: gpuTileSide, on: this);
    final slot = _give(tile, at);
    if (under != null || made != null) {
      slot
        ..under = under
        ..made = made;
    }
    return tile;
  }

  /// Gives [tile] the slot [at], in its key's place — made, and the key's
  /// finalizer attached, where this is the first slot the key is given:
  /// every tile of [tile]'s colour has it, for a tile of one colour.
  _Slot _give(BitmapTile tile, GpuTile at) {
    final key = tile.pixelsKey;
    var place = _places[key];
    if (place == null) {
      place = _places[key] = _Place();
      _letGoWithKey.attach(key, place);
    }
    final slot = place.slot = _Slot(key, at, place, _keeps);
    _stored.add(slot);
    _slotCount += 1;
    return slot;
  }

  /// Test seam: [tile]'s pixels as a tile the engine alone holds, as a
  /// landing leaves one.
  @visibleForTesting
  BitmapTile debugOnEngine(BitmapTile tile) => _adopted(
    pool.store(_cels.putIfAbsent(landedCel, pool.cel), [tile], _bytesOf).single,
  );

  /// Where [tile]'s bytes are, for a store that holds [tile] while they are
  /// read ([GpuPool.store]) — the one way a pointer outlives the read it
  /// comes from (BitmapTile.readPixels). ⚠️Of a tile whose bytes are here
  /// ([_storedFrom]): one kept besides is lent its bytes for the read
  /// alone.
  static Pointer<Uint8> _bytesOf(BitmapTile tile) =>
      tile.readPixels((pointer, _) => pointer);

  /// The tile [tile] is stored from: what holds, till the store's copy
  /// has read them ([GpuPool.store]), the bytes [_bytesOf] points at —
  /// itself where its bytes are here, else a tile of them made for the
  /// store, and gone with it. A shell's tile whose slot a full pool let
  /// go is stored again so: read from its cel's kept bytes
  /// ([_ShellPixels]), it keeps none of them ([BitmapTile.readPixels]).
  static BitmapTile _storedFrom(BitmapTile tile) => tile.hasItsBytesHere
      ? tile
      : BitmapTile.written(size: tile.size, write: tile.copyPixelsInto);

  /// The pages what lands takes: every stroke's and stamp's result, a few
  /// pages between them, whatever cels they land on.
  static final Object landedCel = Object();

  /// What [by] makes of the tiles [asks] — `GpuStroke.land`,
  /// `GpuStampLanding.land` —, each result a tile of its own, on the pages
  /// of what lands ([landedCel]); [tellsInk], [by]'s, says it told each
  /// result the box its ink fills ([GpuLanded]) — a landing that compares,
  /// and a cel pass, which compares nothing. A full pool has room made as
  /// [_store]'s is ([_shortAsRoomIsMade]): what is on the way to the screen
  /// has no fallback.
  ///
  /// ↩️It was `compared` till 2026-12-04, when a landing that compares was
  /// the one that told: a cel pass came to tell its own (`Passed::land`,
  /// rust/src/kernels/cel_pixel/mod.rs), and said `compared` it would have
  /// claimed a test it never ran.
  ///
  /// [again] makes the same landing on another engine, where the caller
  /// can say how ([LandsAgain]): what each tile landed reads as should this
  /// engine's device go before the tile's bytes are here ([_makesAgain]).
  ///
  /// [ofTheHand] says whether a hand at work landed it — a stroke's step,
  /// a stamp, a verb: the folds wait a rest from it, and those under way
  /// stop behind their batch ([_foldOnceTheHandRests]). A picture made as
  /// a frame is — the letters' plate, a cel's texts laid, a plug-in's
  /// step, an import's raster — asks for them as a store does, and puts
  /// none off ([_foldBeforeLong]).
  ///
  /// 🚨ONLY A HAND PUTS THE FOLDS OFF (🔢브러시/렌더링's, 2026-11-20, said
  /// on F-610: no rule of the user's — theirs is F-610-Q5, 「할수있는거
  /// 다하면서」). ↩️Till that day every landing did, and a band being made
  /// lands at its frames too. 🔬The main PC, S5_BA cut 352 with every eye
  /// on, opened from its file — the app whole, no window, a line a
  /// quarter second: 36 landings in the 8 s its band filled, 18 plates of
  /// cel numbers, 13 cels' texts laid and 5 name tags' plates, none a
  /// hand's, began the rest again each time and stopped the folds under
  /// way all three times they had begun. Three runs each way in a quiet
  /// window: the pool stood at 928 to 960 MiB at its most and fell to
  /// 352 once all rested; 736 to 864 at its most now, and 320 to 352
  /// at rest — the page made ahead its room there
  /// (rust/src/kernels/pool/folded.rs). 🔬The Surface,
  /// FNK_02 opened (검증 11-20): the pool's most the same to the decimal
  /// with and without 「a store puts no fold off」, 1,442.6 MB.
  /// ⚠️The copies at rest are put off by every landing still
  /// ([_copyHereOnceTheHandRests]) — a picture made whole among them,
  /// which makes none to copy ([landWhole]) —, and nothing measured says
  /// what a picture's landing costs them.
  ///
  /// ↩️It took the cel whose pages it landed on till 2026-11-19: every
  /// caller named [landedCel], since what lands has pages of its own, and
  /// [landWhole] never asked.
  List<LandedTile> land(
    List<TileAsk> asks, {
    required LandedBy by,
    required bool ofTheHand,
    bool tellsInk = false,
    LandsAgain? again,
  }) => held((hold) {
    final asked = _askedOf(hold, asks);
    List<GpuLanded> landOf(List<GpuTileAsk> asked) =>
        by(pool, _cels.putIfAbsent(landedCel, pool.cel), asked);
    final landed = landOf(asked);
    _allPlaced(
      asked.length,
      landed.length,
      (from) {
        final more = landOf(asked.sublist(from));
        landed.addAll(more);
        return more.length;
      },
      (landed) =>
          'the device lands $landed of the ${asked.length} tiles it was '
          'asked for',
    );
    _copyHereOnceTheHandRests();
    if (ofTheHand) {
      _foldOnceTheHandRests();
    } else {
      _foldBeforeLong();
    }
    return _adoptedOf(asks, landed, tellsInk: tellsInk, again: again);
  });

  /// [asks] as the engine takes them: each over the slot of the tile it
  /// names, held by [hold] on the pages of what lands.
  List<GpuTileAsk> _askedOf(TileHold hold, List<TileAsk> asks) {
    final under = hold.slotsOfThose(landedCel, [
      for (final ask in asks) ask.under,
    ]);
    return [
      for (final (at, ask) in asks.indexed)
        (column: ask.column, row: ask.row, under: under[at]),
    ];
  }

  /// What [landed] made of [asks], in their order: a tile of its own
  /// where one landed ([_adopted]) — the box its ink fills known where the
  /// landing [tellsInk], as it was told it —, which keeps the tile it
  /// landed on and, where [again] says how, the way its landing is made
  /// again.
  ///
  /// 🗣️유저 2026-11-24 (card the-ui-isolate-still-waits-for-the-gpu-in-
  /// places-Q1 「A 를 커널 안에서 — 비교 커널이 상자도 같이 쓴다」): what [toldOf]
  /// is told a stroke's tiles, every landing that compares is told — a
  /// blur's, a fill's, a stamp's, a plug-in's —, and a cel pass its own
  /// (2026-12-04), so the move tool's box and a cel's tint ask no scan of
  /// a tile they landed. ↩️Till then such a tile knew it held ink, and not
  /// where.
  List<LandedTile> _adoptedOf(
    List<TileAsk> asks,
    List<GpuLanded> landed, {
    required bool tellsInk,
    LandsAgain? again,
  }) {
    final adopted = <LandedTile>[];
    for (final (at, (:change, :tile, :box)) in landed.indexed) {
      final ask = asks[at];
      final made = again == null
          ? null
          : (
              by: again,
              column: ask.column,
              row: ask.row,
              deep: _deepOver(ask.under),
            );
      final one = tile == null
          ? null
          : _adopted(tile, under: ask.under, made: made);
      if (tellsInk) {
        one?.rememberInkBounds(_boundsOf(box));
      }
      adopted.add((change: change, tile: one));
    }
    return adopted;
  }

  /// [land] compared, with no wait for the GPU: [by] —
  /// `GpuStampLanding.finished`, `finishedMask` — is asked what it makes
  /// of [asks] over the tiles they name, as the pool holds them now; and
  /// once it is told what each is, the inked are given their slots and
  /// put there on their way (`GpuFinished.landOnItsWay`). [unput] is
  /// called where they were not put, as a stroke on its way is told
  /// (`GpuStroke.landOnItsWay`): what the caller made of the tiles handed
  /// back is forgotten there. Fails as its asking does, and where the
  /// landing was not finished.
  ///
  /// 🗣️opening-a-transform-box-holds-the-ui-over-half-a-second (브러시/렌더링
  /// 2026-11-20): what a box at rest cuts ahead of the press — a cel's
  /// hole, its float's stamp — lands through here, a turn of the UI's
  /// thread standing for none of it; a press, whose frame shows the cut,
  /// lands through [land].
  ///
  /// ⚠️THE HOLD ENDS WITH THE ASKING. The engine reads the tiles under
  /// on its own thread, off the pool's pages as they stood at the asking
  /// (rust/src/kernels/dab/abi.rs, `finishing`), whatever a store or a
  /// fold makes of their slots meanwhile — nothing need hold them through
  /// the wait, which a hold of [held]'s could not: it ends with the call
  /// it is handed to.
  ///
  /// No hand's landing: it puts no fold off ([_foldBeforeLong]).
  ///
  /// [again] makes the same landing on another engine, as [land]'s does.
  Future<List<LandedTile>> landOnceTold(
    List<TileAsk> asks, {
    required FinishedBy by,
    required void Function() unput,
    LandsAgain? again,
  }) async {
    final finished = await held((hold) => by(pool, _askedOf(hold, asks)));
    try {
      final cel = _cels.putIfAbsent(landedCel, pool.cel);
      List<GpuTile> putFrom(int first) =>
          finished.landOnItsWay(pool, cel, first: first, unput: unput);
      final places = putFrom(0);
      _allPlaced(
        finished.inked,
        places.length,
        (from) {
          final more = putFrom(from);
          places.addAll(more);
          return more.length;
        },
        (put) =>
            'the device puts $put of the ${finished.inked} tiles a landing '
            'finished',
      );
      _copyHereOnceTheHandRests();
      _foldBeforeLong();
      var next = 0;
      return _adoptedOf(asks, [
        for (final (at, change) in finished.changes.indexed)
          (
            change: change,
            tile: change == GpuChange.inked ? places[next++] : null,
            box: finished.inks[at],
          ),
      ], tellsInk: true, again: again);
    } finally {
      finished.free();
    }
  }

  /// [tiles] — each the engine's alone, landed here at its [column] and
  /// [row] — made again by [by] should the device go with them: what a
  /// landing handed [land]'s `again` keeps of each it made ([_Slot.made]).
  void makesAgain(
    List<({BitmapTile tile, int column, int row})> tiles,
    LandsAgain by,
  ) {
    for (final (:tile, :column, :row) in tiles) {
      final slot = _slotNow(tile);
      if (slot != null && tile.isOnlyOnEngine) {
        slot.made = (
          by: by,
          column: column,
          row: row,
          deep: _deepOver(slot.under),
        );
      }
    }
  }

  /// How deep a landing made again over [under] stands ([_Made.deep]).
  int _deepOver(BitmapTile? under) =>
      (under == null ? 0 : _slotNow(under)?.made?.deep ?? 0) + 1;

  /// What each of [tiles] — tiles landed here, each at its [column] and
  /// [row] — is beside the tile it landed on ([_Slot.under]), asked by [by]
  /// with no wait for the GPU (`GpuStroke.toldOf`) and told once it has
  /// said: each one's ink, its own from then on ([BitmapTile.toldInk]),
  /// and the box it fills ([BitmapTile.rememberInkBounds]).
  /// Till then each shows what its stroke showed under the pen
  /// ([BitmapTile.showsInkNow]): ink, or where [erases], what the tile it
  /// landed on showed — an eraser adds no ink. Where the engine
  /// could not tell (a tile that lies folded), each is read as
  /// it would have been ([BitmapTile.hasInk]). Done once all are told.
  ///
  /// Asked of the tiles the engine alone holds: one whose bytes are here
  /// reads its ink for nothing, and one with no slot here was not landed
  /// here.
  ///
  /// 🗣️관제 2026-11-24 (card the-start-of-every-stroke-stalls-on-the-galaxy-
  /// tab ③-2): pen-up hands the cel the tiles the stroke's steps put on
  /// their way ([land], uncompared — their ink not known), where it laid
  /// the stroke again compared, the UI's thread waiting for the GPU to say
  /// what each is. 「모름 → 아는 것으로 그리고, 답이 오면 고침」: what [land]
  /// compared waits for, this is told — as a cut ahead is ([landOnceTold]).
  ///
  /// 🗣️유저 2026-11-24 (card the-ui-isolate-still-waits-for-the-gpu-in-
  /// places-Q1 「A 를 커널 안에서 — 비교 커널이 상자도 같이 쓴다」): the move
  /// tool's box (`bitmapSurfaceContentBounds`) scanned a stroke's tiles for
  /// their ink the moment it was asked, waiting for the GPU on the UI's
  /// thread — and a box drawn wide while that was told would open Ctrl+T on
  /// the wrong centre. The test that tells what each tile is tells its box
  /// too, so it is remembered here, before anything asks. ↩️Till then a tile
  /// told the same was told the ink of the tile under it, unknown where
  /// that one's was: the box is the one answer now — a tile the same holds
  /// the bytes it was compared with, and the box is of those.
  Future<void> toldOf(
    List<({BitmapTile tile, int column, int row})> tiles, {
    required ToldBy by,
    required bool erases,
  }) async {
    final told = Completer<void>();
    final asked = <({BitmapTile tile, BitmapTile? under})>[];
    final asks = <TileAsk>[];
    for (final (:tile, :column, :row) in tiles) {
      final slot = _slotNow(tile);
      if (slot == null || !tile.isOnlyOnEngine) {
        continue;
      }
      final under = slot.under;
      tile.inkToBeTold(
        told.future,
        showsInk: !erases || (under?.showsInkNow ?? false),
      );
      asked.add((tile: tile, under: under));
      asks.add((column: column, row: row, under: under));
    }
    ({List<GpuChange> changes, List<GpuInkBox?> inks})? said;
    try {
      if (asked.isNotEmpty) {
        final finished = await held(
          (hold) => by(pool, [
            for (final (at, ask) in _askedOf(hold, asks).indexed)
              (_slotNow(asked[at].tile)!.at, ask),
          ]),
        );
        try {
          said = (changes: finished.changes, inks: finished.inks);
        } finally {
          finished.free();
        }
      }
    } on GpuRefused {
      said = null;
    } finally {
      _tell(asked, said);
      told.complete();
    }
  }

  /// Each of [asked] told what [said] — null where the engine could not
  /// tell — says of it, as [toldOf] has it.
  void _tell(
    List<({BitmapTile tile, BitmapTile? under})> asked,
    ({List<GpuChange> changes, List<GpuInkBox?> inks})? said,
  ) {
    for (final (at, (:tile, :under)) in asked.indexed) {
      // What was said of a slot nothing was put in is no word of its tile.
      final change = wasNotPut(tile) ? null : said?.changes[at];
      if (said != null && change != null) {
        final box = _boundsOf(said.inks[at]);
        tile.rememberInkBounds(box);
        // 🗣️브러시/렌더링 2026-11-24: a tile told the same is the tile
        // under it in the cel from here on ([toldInPlaceOf] · the commit's
        // `toldTidied`), and the box goes with it — it is that tile's
        // bytes the test read.
        if (change == GpuChange.same) {
          under?.rememberInkBounds(box);
        }
      }
      tile.toldInk(null);
      // ⚠️Only while its bytes are still the engine's alone: one whose
      // bytes came here meanwhile has let the tile it landed on go
      // ([_Slot.keepsNothing]), and told the same then it would read as
      // told the same as none.
      final slot = _slotNow(tile);
      if (slot != null && tile.isOnlyOnEngine) {
        slot.told = change;
      }
    }
  }

  /// What a compared landing would have left where [tile] lies, as [toldOf]
  /// was told it: the tile it landed on where told the same as that, a blank
  /// one where told no ink is left or the same as none — null where [tile]
  /// stays: told ink of its own, not told, or its bytes here.
  ///
  /// 🗣️관제 2026-11-24 (card the-start-of-every-stroke-stalls-on-the-galaxy-
  /// tab ③-1): the tiles pen-up hands over are the cel's whatever they turn
  /// out to be, and a tile told the same as the one under it is that tile's
  /// pixels held twice — 「Same → 원래 객체 · Cleared → 버림」, where the cel
  /// still holds it (`toldTidied`).
  BitmapTile? toldInPlaceOf(BitmapTile tile) {
    final slot = _slotNow(tile);
    return switch (slot?.told) {
      GpuChange.same => slot!.under ?? BitmapTile.blank(size: tile.size),
      GpuChange.cleared => BitmapTile.blank(size: tile.size),
      GpuChange.inked || null => null,
    };
  }

  /// The tiles at [places] on the canvas's grid landed by [by] on the pages
  /// of what lands ([landedCel]), each a tile where it lies: of a picture
  /// its maker makes ([landWhole] has what that is), those that are its own
  /// — a mask's, whose tiles all in its shape are one white tile
  /// (`EngineMaskPlates`).
  Map<TileCoord, BitmapTile> landMade(
    List<TileCoord> places, {
    required LandedBy by,
  }) {
    final landed = land(
      [for (final at in places) (column: at.x, row: at.y, under: null)],
      by: by,
      ofTheHand: false,
      again: _MadeByItsMaker(),
    );
    return {
      for (final (at, place) in places.indexed) place: landed[at].tile!,
    };
  }

  /// Every tile of [rect] — a rectangle of tiles on the canvas's grid: its
  /// first tile's column and row, and how many columns and rows it spans —
  /// landed by [by] on the pages of what lands ([landedCel]), each a tile
  /// where it lies: a picture the engine made whole over its rectangle,
  /// landed as it lies on the device — the letters' plate
  /// (`EngineLetters`), what a plug-in's step made (`GpuFxPlugin`). No
  /// hand's, either: each is made as a frame is ([land]).
  ///
  /// 🚨AND ITS MAKER MAKES IT AGAIN ON THE NEXT ENGINE: A REST COPIES IT
  /// NOT ([_MadeByItsMaker]) — 🗣️유저 2026-11-21
  /// (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4): 「최대한
  /// 사본안만드는게 중요」, by Q2's 「잃으면 다시 그린다」.
  ///
  /// ⚠️One at the second, not the third (캔버스 베이스 2026-11-15): the
  /// plug-in's landing spelled the plate's steps token for token, and all
  /// that differs between the two is what [land] takes already ([by]) —
  /// nothing to reconcile and no flag to invent, so the clone ratchet read
  /// the pair as what it was (`one_algorithm_one_place_test`). The engine's
  /// two doors stay two: each lands a thing of its own (`GpuLetters.land` ·
  /// `GpuPluginMade.land`) — the letters' laid on the engine's thread
  /// unwaited (2026-11-18), the plug-in's waited for.
  Map<TileCoord, BitmapTile> landWhole(
    ({int x0, int y0, int columns, int rows}) rect, {
    required LandedBy by,
  }) {
    final (:x0, :y0, :columns, :rows) = rect;
    return landMade([
      for (var down = 0; down < rows; down++)
        for (var across = 0; across < columns; across++)
          TileCoord(x: x0 + across, y: y0 + down),
    ], by: by);
  }

  /// Lets [slot] go, once — its tile's finalizer and a walk that found the
  /// tile collected first both come to it —, and its tile's place empty:
  /// the tile has no slot till it is stored again. A shell whose tile held
  /// it is told so ([CelShells.shellOf]'s `lost`) — the one door every
  /// slot leaves by: a full pool's walk, a tile collected, a [retire], the
  /// engine let go ([letGoOnceThrough]).
  void _letGo(_Slot slot) {
    if (slot.out) {
      return;
    }
    slot.goesOut(_goneFrom);
    slot.keepsNothing();
    slot.place.slot = null;
    pool.release(slot.at);
    _slotCount -= 1;
    _freeOnceThrough();
    // Out, it waits in [_stored] till a sweep: it holds no keeper so long.
    final shell = slot.shell;
    slot.shell = null;
    shell?.lose();
  }

  /// Whether [free] has let the pool go.
  bool _freed = false;

  /// Told once this ledger is through and freed, where the app has let its
  /// engine go ([letGoOnceThrough]); null while it has not.
  Completer<void>? _through;

  /// Frees the pool, and puts off for good what a rest was to do here: what
  /// asks of the ledger after is refused as an ask of a freed pool is, and
  /// a tile let go after lets go of nothing ([GpuPool.release]). Before its
  /// engine is closed; asked again, nothing.
  void free() {
    if (_freed) {
      return;
    }
    _freed = true;
    _ofTheApp.remove(this);
    _atRest?.cancel();
    _atRest = null;
    _foldRest?.cancel();
    _foldRest = null;
    _folds = null;
    pool.free();
  }

  /// The app has let this ledger's engine go: done once the ledger is
  /// through, its pool freed ([free]) — each tile the engine alone held
  /// here read once more ([readInto]) or collected. What has its bytes
  /// elsewhere — a tile's own, a colour's, a shell's kept cel — lets its
  /// slot go now: nothing reads it here again.
  Future<void> letGoOnceThrough() {
    final through = _through ??= Completer<void>();
    _letGoWhere((key, _) => _Slot.onlyOnEngineOf(key) == null);
    _freeOnceThrough();
    return through.future;
  }

  void _freeOnceThrough() {
    final through = _through;
    if (through == null || through.isCompleted || _slotCount > 0) {
      return;
    }
    free();
    through.complete();
  }

  /// The pool's cel of each cel asked for, by the name the caller gives it.
  final Map<Object, int> _cels = {};

  final List<TileHold> _holds = [];

  /// How many holds are open ([held], [heldTill]).
  @visibleForTesting
  int get debugHoldCount => _holds.length;

  /// [use]'s answer — the slots it is handed through [TileHold.slotsOf]
  /// staying till it returns, whatever is asked meanwhile, a hold inside
  /// this one's too.
  T held<T>(T Function(TileHold hold) use) {
    final hold = _opened();
    try {
      return use(hold);
    } finally {
      _closed(hold);
    }
  }

  /// [held] for an answer told later: the slots [use] is handed staying
  /// till its future is through. A pass handed the engine's thread in
  /// steps reads its tiles' slots again at each (`GpuCelPixels.ran`), and
  /// a slot let go between them would be another tile's by the next.
  Future<T> heldTill<T>(Future<T> Function(TileHold hold) use) async {
    final hold = _opened();
    try {
      return await use(hold);
    } finally {
      _closed(hold);
    }
  }

  TileHold _opened() {
    final hold = TileHold._(this);
    _holds.add(hold);
    return hold;
  }

  void _closed(TileHold hold) {
    hold._open = false;
    _holds.remove(hold);
  }

  /// [tiles]' bytes in [into] — [gpuTileBytes] each, in order: what a save,
  /// a cel cooled and an undo record parked read of the tiles (flip lane ⓓ).
  /// The engine's are read back, which waits for the GPU, on pages of
  /// [cel]'s; the rest give the bytes they hold.
  ///
  /// A shell's tile is read as the engine's own while it has its slot, in
  /// the one read with them; one whose slot went gives the bytes its cel
  /// keeps ([_ShellPixels]) — and either way keeps none here
  /// ([BitmapTile.readPixels]).
  ///
  /// 🚨A TILE WHOSE BYTES ARE HERE GOES NOWHERE NEAR THE POOL. ↩️They were
  /// stored and read straight back while the CPU's tiles were the canonical
  /// ones (flip lane ⓓ, till ⓒ): a park, which runs when memory is tight,
  /// took slots to read what it held, and a full pool threw on the way to
  /// the user's file (저장's review of the lane, 11-10). A tile the engine
  /// alone holds has its slot, so a read stores nothing and that throw has
  /// no way here; one whose bytes are here gives those, as a tile of the
  /// CPU's does.
  void read(Object cel, List<BitmapTile> tiles, Pointer<Uint8> into) {
    _refuseOtherGrids(tiles);
    final asked = _askedOfTheEngine(tiles);
    if (asked.isNotEmpty) {
      final read = held((hold) {
        debugBeforeRead?.call(asked);
        return _reads(() => pool.read(hold.slotsOf(cel, asked), into));
      });
      if (!read) {
        // The device is gone: each gives the bytes it comes to hold, as a
        // tile whose bytes are here — the picture it landed on ([readInto]).
        asked.clear();
      }
    }
    if (asked.length < tiles.length) {
      _laidInPlace(
        tiles,
        asked,
        into.asTypedList(tiles.length * gpuTileBytes),
      );
    }
  }

  /// Those of [tiles] whose bytes are not here and whose slot is: one of
  /// another ledger's, or a shell's whose slot went, reads through its own
  /// reader ([_laidInPlace]), and is stored nowhere for it.
  List<BitmapTile> _askedOfTheEngine(List<BitmapTile> tiles) => [
    for (final tile in tiles)
      if (!tile.hasItsBytesHere && _slotNow(tile) != null) tile,
  ];

  /// [read], this isolate waiting for no GPU, nor for the turn of the
  /// engine's thread ([_readOut]): each tile's bytes are those it held as
  /// it was asked, whatever became of its slot since.
  ///
  /// A device that goes under the wait took these tiles with it: they are
  /// read as [read] reads such a one's.
  Future<void> readOnceTold(
    Object cel,
    List<BitmapTile> tiles,
    Pointer<Uint8> into,
  ) async {
    _refuseOtherGrids(tiles);
    final asked = _askedOfTheEngine(tiles);
    if (asked.isNotEmpty) {
      try {
        debugBeforeRead?.call(asked);
        await _readOut(cel, asked, into);
      } on GpuRefused {
        if (!_engine.isGone) {
          rethrow;
        }
        return read(cel, tiles, into);
      }
    }
    if (asked.length < tiles.length) {
      _laidInPlace(
        tiles,
        asked,
        into.asTypedList(tiles.length * gpuTileBytes),
      );
    }
  }

  /// [tiles]' bytes in [block] — [gpuTileBytes] each, in order — once the
  /// engine has them ([GpuPool.readingOut]): those their slots, on pages of
  /// [cel]'s, hold as it is asked.
  Future<void> _readOut(
    Object cel,
    List<BitmapTile> tiles,
    Pointer<Uint8> block,
  ) async {
    final readout = await held(
      (hold) => pool.readingOut(hold.slotsOf(cel, tiles)),
    );
    try {
      readout.rows(
        block,
        offset: 0,
        stride: gpuTileBytes,
        rowBytes: gpuTileBytes,
        rows: tiles.length,
        dstStride: gpuTileBytes,
      );
    } finally {
      readout.free();
    }
  }

  /// [tiles] each at its place in [block], the first places of which hold
  /// the bytes of [readBack] — those of [tiles] read from the engine, in
  /// their order — side by side: from the last tile back, so where a tile
  /// goes is past every tile still to move.
  void _laidInPlace(
    List<BitmapTile> tiles,
    List<BitmapTile> readBack,
    Uint8List block,
  ) {
    var next = readBack.length;
    for (var at = tiles.length - 1; at >= 0; at--) {
      final tile = tiles[at];
      final start = at * gpuTileBytes;
      final end = start + gpuTileBytes;
      if (next > 0 && identical(tile, readBack[next - 1])) {
        next -= 1;
        block.setRange(start, end, block, next * gpuTileBytes);
      } else {
        tile.readPixels((_, view) => block.setRange(start, end, view));
      }
    }
  }

  /// Test seam: told the tiles each [read] and [readOnceTold] asks the
  /// engine for, before it asks — how a test counts them, or has one
  /// refused as a device refuses it.
  @visibleForTesting
  static void Function(List<BitmapTile> tiles)? debugBeforeRead;

  /// Each of [tiles]' bytes read back ([read]) and handed to [use] in order
  /// — a view good only inside [use] —, [readBatch] tiles a read, through
  /// one block [blocks] gives.
  ///
  /// 🚨A READ ASKS FOR NO MORE THAN ONE BATCH: a cel is parked when memory
  /// is tight (`AnicelCelBlob.ofSurface`), so its bytes go a batch at a
  /// time through one block, never the cel whole. 🔢64 tiles, 4 MiB here
  /// and as much on the GPU's side, a cel of 2116 tiles (5800² inked
  /// whole) in 34 maps — 브러시/렌더링's pick (flip lane ⓓ), to measure.
  void readEach(
    Object cel,
    List<BitmapTile> tiles,
    void Function(Uint8List bytes) use, {
    Allocator blocks = malloc,
  }) {
    // No block of none: C may answer a malloc of 0 with null, which
    // package:ffi throws for.
    if (tiles.isEmpty) {
      return;
    }
    final into = blocks<Uint8>(
      math.min(tiles.length, readBatch) * gpuTileBytes,
    );
    try {
      for (final batch in tiles.slices(readBatch)) {
        read(cel, batch, into);
        _eachIn(into, batch.length).forEach(use);
      }
    } finally {
      blocks.free(into);
    }
  }

  /// [readEach] of one batch at most, this isolate waiting for no GPU, nor
  /// for the turn of the engine's thread: handed to [use] once the engine
  /// has told it is read ([readOnceTold]). Who has more asks again, and
  /// gives way in between (`readEachOnce`).
  ///
  /// 🚨What reads for a panel, while the hand goes on, reads by this. ↩️The
  /// finishing panel's colours and gaps read by [readEach] till 2026-12-27,
  /// sixteen tiles at a time behind every stroke, and this isolate stood for
  /// as long as the GPU did (card the-ui-isolate-still-waits-for-the-gpu-in-
  /// places: a read of tiles stood the user's app 1.37 s, 12-26).
  Future<void> readEachOnceTold(
    Object cel,
    List<BitmapTile> tiles,
    void Function(Uint8List bytes) use,
  ) async {
    assert(tiles.isNotEmpty && tiles.length <= readBatch);
    final into = malloc<Uint8>(tiles.length * gpuTileBytes);
    try {
      await readOnceTold(cel, tiles, into);
      _eachIn(into, tiles.length).forEach(use);
    } finally {
      malloc.free(into);
    }
  }

  /// The bytes of each of the [count] tiles laid in [block].
  static Iterable<Uint8List> _eachIn(Pointer<Uint8> block, int count) {
    final bytes = block.asTypedList(count * gpuTileBytes);
    return Iterable.generate(
      count,
      (at) => Uint8List.sublistView(
        bytes,
        at * gpuTileBytes,
        (at + 1) * gpuTileBytes,
      ),
    );
  }

  /// What the engine finds of each of [tiles]' ink, told to the tile
  /// ([BitmapTile.rememberInkBounds]) — the tiles laid side by side as a
  /// cel of those tiles alone, as the scan takes them. Waits for the GPU.
  void rememberInk(Object cel, List<BitmapTile> tiles) => held((hold) {
    debugInkScans += 1;
    final slots = hold.slotsOf(cel, tiles);
    for (final walked in _ink.run(pool, 0, 0, tiles.length, 1, slots)) {
      tiles[walked.column].rememberInkBounds(_boundsOf(walked.box));
    }
  });

  @override
  void tellInkOf(BitmapSurface surface) =>
      unawaited(rememberInkOnceTold(surface.tiles.values));

  /// [rememberInk] of those of [tiles] that have a slot here and do not
  /// know their box, with no wait for the GPU: each is told it once the
  /// engine has said, and the rest are asked nothing. Done once they are
  /// told.
  ///
  /// ⛔Not where its slot went meanwhile: a tile lost with its device reads
  /// as another picture ([BitmapTile.forgetInk]), and what was said is of
  /// the pixels that are gone. Where the engine could not say, none is
  /// told, and whoever asks next has it found as ever ([rememberInk]).
  Future<void> rememberInkOnceTold(Iterable<BitmapTile> tiles) async {
    final asked = [
      for (final tile in tiles)
        if (!tile.inkBoundsKnown)
          if (_slotNow(tile) case final slot?) (tile: tile, slot: slot),
    ];
    if (asked.isEmpty) {
      return;
    }
    try {
      final told = await _ink.scanned(pool, 0, 0, asked.length, 1, [
        for (final (tile: _, :slot) in asked) slot.at,
      ]);
      for (final (:column, row: _, :box) in told) {
        final (:tile, :slot) = asked[column];
        if (identical(_slotNow(tile), slot)) {
          tile.rememberInkBounds(_boundsOf(box));
        }
      }
    } on GpuRefused {
      return;
    }
  }

  /// The engine's [box] of a tile's ink as the app keeps one — none where
  /// it holds none.
  static TileInkBounds? _boundsOf(GpuInkBox? box) => box == null
      ? null
      : (
          left: box.left,
          top: box.top,
          rightExclusive: box.right,
          bottomExclusive: box.bottom,
        );

  /// The scans [rememberInk] asked of the engine — each a wait of the
  /// GPU's: what a walk over many pictures asks once.
  @visibleForTesting
  int debugInkScans = 0;

  late final GpuInk _ink = GpuInk(_engine);

  /// The tiles a read of [readEach] reads at once.
  static const int readBatch = 64;

  /// The slots a full pool lets go at the least ([_shortAsRoomIsMade]): a
  /// page's worth of the pool's, 128 MiB of tiles.
  static const int roomBatch = 2048;

  final int _roomBatch;

  /// What the canvases that stand say they stand on, whose slots a full
  /// pool leaves ([_shortAsRoomIsMade]); null for a ledger nothing
  /// stands on.
  final TilesStoodOn? _stoodOn;

  /// Who is told as the tiles here come to rest ([_foldFromHere]); null
  /// for a ledger that tells nobody.
  final TilesAtRest? _toldAtRest;

  /// Whether this ledger asks [stoodOn] as it makes room.
  @visibleForTesting
  bool debugAsks(TilesStoodOn stoodOn) => identical(_stoodOn, stoodOn);

  /// The slot [tile] has, or null — nothing is stored here. A probe: a
  /// call that runs over slots asks [held].
  GpuTile? slotOf(BitmapTile tile) => _slotNow(tile)?.at;

  /// The record of the slot [tile] has, or null — a probe of what holds a
  /// record once its slot goes, which a test reads off the heap.
  @visibleForTesting
  Object? recordOf(BitmapTile tile) => _slotNow(tile);

  /// How [tile]'s landing is made again, where its slot keeps that
  /// ([_Slot.made]), or null — a probe of what a tile holds while it waits
  /// for its bytes, and lets go of once they are here.
  @visibleForTesting
  LandsAgain? madeBy(BitmapTile tile) => _slotNow(tile)?.made?.by;

  /// What the records of the landings made here still hold
  /// ([LandsAgain.countHeld]) — each thing once, however many tiles and
  /// records stand on it: none [counted] has, which an identity set of
  /// what other rows count hands in, and each counted here put in it.
  ///
  /// A record lives as long as a tile it stands for keeps it ([_Keeps]),
  /// which a slot let go of keeps no more ([_letGo]): every slot that does
  /// is on [_stored], so the walk reaches all.
  int recordsHold(Set<Object> counted) {
    var bytes = 0;
    for (final slot in _stored) {
      slot.made?.by.countHeld((what, held) {
        if (counted.add(what)) {
          bytes += held;
        }
      });
    }
    return bytes;
  }

  /// Test seam: how deep [tile] stands on landings made again
  /// ([_Made.deep]) — null where its landing said nothing of how.
  @visibleForTesting
  int? recordsDeep(BitmapTile tile) => _slotNow(tile)?.made?.deep;

  /// The place [tile]'s key has ([BitmapTile.pixelsKey]), or null before
  /// its first store — a probe: a key stored again is in the one it had,
  /// its finalizer attached once.
  @visibleForTesting
  Object? placeOf(BitmapTile tile) => _places[tile.pixelsKey];

  static void _refuseOtherGrids(List<BitmapTile> tiles) {
    for (final tile in tiles) {
      if (tile.size != gpuTileSide) {
        throw StateError(
          'a tile of ${tile.size}² — the engine stores $gpuTileSide²',
        );
      }
    }
  }

  /// [TileHold.gridOf]: the grid answered for [tiles] the last time, where
  /// none of the slots it answered is out ([_Slot.out]) — [hold] then
  /// holds its keys as they were kept —, else the grid asked anew, and
  /// kept.
  ///
  /// 🚨A MAP OF TILES IS ASKED AGAIN AT EVERY PLAN (card
  /// every-plan-asks-every-rows-tile-slots-again): a plan asks every row's
  /// tiles whole (`composite_tree_plan.dart`), at every step of a stroke
  /// as its frame's picture is patched and at every frame the band bakes,
  /// and a row that did not change hands over the same map — its
  /// surface's own, which no one writes to. A slot changes only where it
  /// is let go, or moved to a shell's tile ([_shellOf]) — out, either
  /// way —, so a grid stands while none of its own is. 🔬The test VM,
  /// S5_BA cut 352 (68 rows), a stroke on a full band: 282 ms of the UI
  /// thread's 1,566 asking every row's slots, 18% (2026-11-18).
  /// ↩️It stood while no slot at all had been let go since (cd6c872a6,
  /// mine): the tiles a stroke leaves behind are collected as it goes,
  /// each letting its slot go, so hardly a plan found its grids — 🔬the
  /// same stroke after it, 159 ms of 1,279 still asking, 118 of them each
  /// tile's slot (k1279).
  ///
  /// 🚨ITS PAGES ARE ASKED BEFORE ITS SLOTS ([_stands], card
  /// a-stroke-trails-three-times-tvpaints, 2026-12-24): what a stroke leaves
  /// behind goes from the pages of what lands ([landedCel]), and a cel read
  /// from its file lies on pages of its own. ↩️Every slot of every row was
  /// asked at every step — a cut of sixty rows, each slot read from where it
  /// lies in memory, which a busy machine is slowest at.
  _KeptGrid _gridOf(
    TileHold hold,
    Object cel,
    Map<TileCoord, BitmapTile> tiles,
  ) {
    final kept = _grids[tiles];
    if (kept != null && _stands(kept)) {
      hold._keptKeys.add(kept.keys);
      return kept;
    }
    final coords = tiles.keys;
    final (firstX: x0, :lastX, firstY: y0, :lastY) = tileRangeOf(coords)!;
    final columns = lastX - x0 + 1;
    final rows = lastY - y0 + 1;
    final slots = _heldSlotsOf(hold, cel, tiles.values.toList());
    final grid = List<GpuTile?>.filled(columns * rows, null);
    for (final (at, coord) in coords.indexed) {
      grid[(coord.y - y0) * columns + coord.x - x0] = slots[at].at;
    }
    final answered = (
      x0: x0,
      y0: y0,
      columns: columns,
      rows: rows,
      tiles: List<GpuTile?>.unmodifiable(grid),
    );
    final pages = {for (final slot in slots) slot.at.page};
    return _grids[tiles] = _KeptGrid(
      slots: slots,
      keys: Set<Object>.identity()
        ..addAll(tiles.values.map((tile) => tile.pixelsKey)),
      grid: answered,
      pages: pages,
      gone: _goneFromAny(pages),
    );
  }

  /// Whether none of [kept]'s slots is out: none is where its pages have
  /// lost none since it was last seen to stand, and each is asked where they
  /// have.
  bool _stands(_KeptGrid kept) {
    final gone = _goneFromAny(kept.pages);
    if (gone == kept.gone) {
      return true;
    }
    if (kept.slots.any((slot) => slot.out)) {
      return false;
    }
    kept.gone = gone;
    return true;
  }

  /// The sets of all of [asked], each as [_gridOf] answers it — those last
  /// answered where none of their pages lost a slot since: a page's count
  /// never goes down, so where the sum of all is what it was, each is.
  List<GpuTileSet> _setsOf(TileHold hold, TilesAskedAtOnce asked) {
    final last = asked._answered;
    if (last != null &&
        identical(last.by, this) &&
        _goneFromAny(last.pages) == last.gone) {
      hold._keptKeys.addAll(last.keys);
      return last.sets;
    }
    final grids = [
      for (final (:cel, :tiles) in asked._asks) _gridOf(hold, cel, tiles),
    ];
    final pages = {for (final grid in grids) ...grid.pages};
    final sets = [for (final grid in grids) grid.set];
    asked._answered = (
      by: this,
      sets: sets,
      keys: [for (final grid in grids) grid.keys],
      pages: pages,
      gone: _goneFromAny(pages),
    );
    return sets;
  }

  /// How many slots went out of each page of the pool's, by its number
  /// ([_Slot.goesOut]) — never fewer, whatever is stored there next.
  final Map<int, int> _goneFrom = {};

  int _goneFromAny(Iterable<int> pages) =>
      pages.fold(0, (sum, page) => sum + (_goneFrom[page] ?? 0));

  /// The grid each map of tiles was last answered ([_gridOf]).
  final Expando<_KeptGrid> _grids = Expando('engine tile grids');

  /// How many tiles were asked their slots ([_slotsOf]) — what a kept
  /// grid ([_gridOf]) spares.
  @visibleForTesting
  int debugSlotsAsked = 0;

  List<GpuTile> _slotsOf(TileHold hold, Object cel, List<BitmapTile> tiles) =>
      [for (final slot in _heldSlotsOf(hold, cel, tiles)) slot.at];

  /// The slot of each of [tiles], held by [hold] — stored on [cel]'s pages
  /// where it has none ([_slotsOf]).
  List<_Slot> _heldSlotsOf(
    TileHold hold,
    Object cel,
    List<BitmapTile> tiles,
  ) {
    debugSlotsAsked += tiles.length;
    _refuseOtherGrids(tiles);
    hold._keys.addAll(tiles.map((tile) => tile.pixelsKey));
    var missing = _withNoSlot(tiles);
    // 🚨A TILE ANOTHER ENGINE ALONE HELD IS READ HERE BEFORE THE STORE, NOT
    // INSIDE IT: with no slot here and no bytes, it is a tile of an engine
    // that went, and its read may make it again ([_makesAgain]) — a
    // landing on THIS ledger, which stores the tile it lands on. Read while
    // the store gathered its bytes, that tile was stored there and then
    // and, listed with no slot before, once more by the store around it
    // (🔬found by reading, 2026-11-19: six slots for five tiles).
    final lost = [
      for (final tile in missing)
        if (tile.isOnlyOnEngine) tile,
    ];
    if (lost.isNotEmpty) {
      for (final tile in lost) {
        tile.readPixels((_, _) {});
      }
      missing = _withNoSlot(tiles);
    }
    if (missing.isNotEmpty) {
      _store(_cels.putIfAbsent(cel, pool.cel), missing);
    }
    return [for (final tile in tiles) _slotNow(tile)!];
  }

  /// Those of [tiles] with no slot here, once a key: two tiles of a colour
  /// asked together are one store.
  List<BitmapTile> _withNoSlot(List<BitmapTile> tiles) {
    final asked = Set<Object>.identity();
    return [
      for (final tile in tiles)
        if (_slotNow(tile) == null && asked.add(tile.pixelsKey)) tile,
    ];
  }

  /// [tiles], none with a slot, each given one of [cel]'s: within the
  /// budget, else as room is made ([_shortAsRoomIsMade]).
  void _store(int cel, List<BitmapTile> tiles) => _allPlaced(
    tiles.length,
    _put(cel, tiles),
    (from) => _put(cel, tiles.sublist(from)),
    (stored) =>
        'the device stores $stored of the ${tiles.length} tiles a call holds',
  );

  /// All [count] placed — [placed] of them are, the first —, [more]
  /// placing what it can from the one it is handed on, and answering how
  /// many, as room is made ([_shortAsRoomIsMade]): a store's tiles
  /// ([_store]), a landing's ([land]), the inked of one finished
  /// ([landOnceTold]). Where room made every way leaves some out it is
  /// refused as [refused] says of how many were placed.
  ///
  /// ↩️Each of the three spelled it till 2026-11-20 — a store and a
  /// landing since they were written, and the finished landing would
  /// have been the third.
  void _allPlaced(
    int count,
    int placed,
    int Function(int from) more,
    String Function(int placed) refused,
  ) {
    if (placed == count) {
      return;
    }
    final short = _shortAsRoomIsMade(count - placed, () {
      placed += more(placed);
      return count - placed;
    });
    // ⚠️No test reaches the throw for a store: past both budgets one
    // falls short only where the driver refuses a page, which no test
    // has one do.
    if (short > 0) {
      throw TileRoomRefused(refused(placed));
    }
  }

  /// How many of the [short] tiles a store had no slot for are still
  /// without one once room is made for them: [placeRest] places what is
  /// left and answers how many still are, asked again after each step —
  /// the slots no hold has and no canvas stands on ([TilesStoodOn],
  /// asked once a call), of tiles whose bytes are here, let go, the
  /// ones stored longest ago first, as many as the store is short and
  /// [roomBatch] at the least, and [byteBudget] lifted; the bytes of tiles
  /// the engine alone holds moved here ([_moveBytesHere]); a page past the
  /// OS's budget.
  ///
  /// ↩️Till 2026-11-15 the first step let go EVERY slot no hold had (캔버스
  /// 베이스's own, 11-08 — nobody's order): the pictures' budget, which it
  /// was written after, lets go the least recently shown till the rest fit
  /// (`TilePictureBudget.letGo`), not all of them. 🔬The Surface, FNK_02
  /// cut 59 as the onion's ghosts were laid, the pool's 22,000 slots
  /// turning over 3.7 times a pass whatever the law (2026-11-15, card
  /// a-picture-lay-holds-the-raster-thread, a quiet run each): let go
  /// whole, 4 times a pass, 15.2 to 22.0 ms of the UI thread a time and 40
  /// to 50 ms a pass; as many as each store was short and no more, some
  /// 600 times a pass, 0.17 ms a time and 92 to 123 ms a pass — a walk's
  /// own cost at every store; a page's worth at the least, 35 times a
  /// pass, 1.2 ms a time (6.6 once) and 18 to 29 ms a pass.
  int _shortAsRoomIsMade(int short, int Function() placeRest) {
    final past = bytesPastTheBudget;
    final stoodOn = _stoodOn?.keysNow() ?? const <Object>{};
    bool mayGo(Object? key) => _noHoldHas(key) && !stoodOn.contains(key);
    _letGoWhere((key, _) => mayGo(key), most: math.max(short, _roomBatch));
    pool.makeNoPagePast(_unbounded);
    try {
      short = placeRest();
      if (short > 0 && _moveBytesHere(short, mayGo)) {
        short = placeRest();
      }
      if (short > 0) {
        // ↩️The ledger kept a word of its own of the budget kept to instead,
        // and set that back: a pool told one where it was made — a test's
        // (GpuPool.debugBudgetTillOneIsSet) — would go back to the OS's.
        final instead = pool.budgetInstead;
        pool.keepToInsteadOfTheOs(_unbounded);
        try {
          short = placeRest();
        } finally {
          pool.keepToInsteadOfTheOs(instead);
        }
      }
      return short;
    } finally {
      pool.makeNoPagePast(_byteBudget ?? _unbounded);
      _tellIfThePastMovedFrom(past);
    }
  }

  /// Moves here the bytes of the oldest tiles the engine alone holds that
  /// [mayGo] — [short] of them, a read's batch at the least: one wait of
  /// the GPU's frees as many slots as it reads — and lets go the slots
  /// that may; whether there was one.
  bool _moveBytesHere(int short, bool Function(Object? key) mayGo) {
    final going = [
      for (final (:tile, slot: _)
          in _engineAlone
              .where((held) => mayGo(held.tile))
              .take(math.max(short, readBatch)))
        tile,
    ];
    if (going.isEmpty) {
      return false;
    }
    _copyHere(going);
    _letGoWhere((key, _) => mayGo(key));
    return true;
  }

  /// The tiles the engine alone holds, each with its slot, the oldest
  /// first.
  Iterable<({BitmapTile tile, _Slot slot})> get _engineAlone sync* {
    for (final slot in _stored) {
      final tile = slot.out ? null : slot.onlyOnEngine;
      if (tile != null) {
        yield (tile: tile, slot: slot);
      }
    }
  }

  /// Reads back the bytes of [tiles], each the engine's alone, and has each
  /// keep its own ([BitmapTile.keepBytesHere]) — its slot staying, and the
  /// tile it landed on its to keep no longer ([_Slot.under]).
  void _copyHere(List<BitmapTile> tiles) {
    var next = 0;
    readEach(landedCel, tiles, (bytes) {
      final tile = tiles[next++];
      // Not one that came to hold bytes inside the read: the picture it
      // landed on, its device gone ([readInto]).
      if (tile.isOnlyOnEngine) {
        tile.keepBytesHere(bytes);
        _slotNow(tile)?.keepsNothing();
      }
    });
  }

  /// Copies here the bytes of the oldest tiles the engine alone holds that
  /// no copy on its way was asked for ([_Slot.onItsWay]) and whose record
  /// is not their copy ([_copiedAtRest]) — [copyBatch] of them —, their
  /// slots kept; whether there may be more.
  ///
  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「RAM 에 사본을 두고 앱을
  /// 유지한다」 — a device the driver takes away takes every tile on it. One
  /// whose copy is here is stored again from it on the next device; one
  /// whose copy had not come reads as the picture it landed on
  /// ([_layThePictureUnder]).
  ///
  /// 🚨THIS ISOLATE WAITS FOR NO GPU HERE (🗣️관제 2026-11-12,
  /// a-lost-gpu-device-keeps-the-unsaved-tiles: 「UI(또는 래스터) 스레드를
  /// 붙잡는가? 붙잡으면 (B) 안에서 엔진 스레드 비동기로 옮긴 뒤 착지한다
  /// (구형 기기 방침 — 서피스는 더 느리다)」). The tiles are named here,
  /// where the pool is this isolate's alone, and gathered and waited for
  /// on the engine's thread ([GpuPool.readingOut]) — this isolate waiting
  /// for none of it, nor for that thread's turn — which tells it once the
  /// bytes are mapped: a press, a frame of a playback started as the hand
  /// came to rest go between the two.
  /// ⚠️What they submit meanwhile goes behind that thread's poll — for as
  /// long as the GPU still takes over what was submitted before it
  /// (rust/src/device.rs, `Engine::map_then`). ↩️Read here ([_copyHere])
  /// till 2026-11-12, a batch held this isolate for the GPU, one behind
  /// another.
  ///
  /// 🚨WHAT COMES BACK IS KEPT BY THE TILE IT WAS ASKED OF, AND ONLY WHERE
  /// THAT TILE STILL WAITS FOR IT ([_stillWaits]). The bytes are its own
  /// whatever landed since: they are the ones its slot held as the copy
  /// was asked (rust/src/kernels/pool/mod.rs, `Pool::read_out_then`), and a
  /// stroke over it lands on a tile of its own. But meanwhile it may have
  /// come to hold them by a read here — a save's, a full pool's
  /// ([_moveBytesHere]) — or been retired ([retire]).
  ///
  /// A device that goes under the wait takes these tiles with it: each
  /// reads as the picture it landed on, as under a read here ([_copyHere]).
  ///
  /// The bytes come through one block [blocks] gives, given back whatever
  /// becomes of the copy.
  Future<bool> copyHereABatch({Allocator blocks = malloc}) async {
    final asked = _engineAlone
        .where((held) => !held.slot.onItsWay && _copiedAtRest(held.slot))
        .take(copyBatch)
        .toList();
    if (asked.isEmpty) {
      return false;
    }
    await _copiedHereOnceTold(asked, blocks);
    StrokeByTheSpan.did(StrokeDid.copied);
    return asked.length == copyBatch;
  }

  /// The bytes of [tiles] copied here as a rest copies its batches
  /// ([copyHereABatch]) — this isolate waiting for no GPU — where the
  /// engine alone holds them and no copy of them is on its way: what a
  /// picture read whole off the tiles it landed asks first, so that its
  /// read waits for nothing (a brush's swatch, `bakeBrushStrokeSample`).
  Future<void> copyHereOnceTold(
    List<BitmapTile> tiles, {
    Allocator blocks = malloc,
  }) async {
    final asked = [
      for (final tile in tiles)
        if (_slotNow(tile) case final slot?
            when tile.isOnlyOnEngine && !slot.out && !slot.onItsWay)
          (tile: tile, slot: slot),
    ];
    if (asked.isNotEmpty) {
      await _copiedHereOnceTold(asked, blocks);
    }
  }

  /// [asked]'s bytes copied here, each kept by its tile where it still
  /// waits for them ([copyHereABatch] has the law).
  Future<void> _copiedHereOnceTold(
    List<({BitmapTile tile, _Slot slot})> asked,
    Allocator blocks,
  ) async {
    final tiles = [for (final (:tile, slot: _) in asked) tile];
    final block = blocks<Uint8>(tiles.length * gpuTileBytes);
    for (final (tile: _, :slot) in asked) {
      slot.onItsWay = true;
    }
    try {
      await _readOut(landedCel, tiles, block);
      final bytes = block.asTypedList(tiles.length * gpuTileBytes);
      for (final (at, (:tile, :slot)) in asked.indexed) {
        if (_stillWaits(tile, slot)) {
          final from = at * gpuTileBytes;
          tile.keepBytesHere(
            Uint8List.sublistView(bytes, from, from + gpuTileBytes),
          );
          slot.keepsNothing();
        }
      }
    } on GpuRefused {
      if (!_engine.isGone) {
        rethrow;
      }
      _copyHere([
        for (final (:tile, :slot) in asked)
          if (_stillWaits(tile, slot)) tile,
      ]);
    } finally {
      for (final (tile: _, :slot) in asked) {
        slot.onItsWay = false;
      }
      blocks.free(block);
    }
  }

  /// Whether a rest copies [slot]'s tile ([copyHereABatch]): one with no
  /// record, and one in every [copyEvery] laid one over another.
  static bool _copiedAtRest(_Slot slot) =>
      (slot.made?.deep ?? 0) % copyEvery == 0;

  /// One in how many landings made again, laid one over another
  /// ([_Made.deep]), a rest copies all the same: what that one stands on is
  /// its to keep no longer then, and the chain is cut there — what is laid
  /// over it after stands on its bytes here.
  ///
  /// ⚖️FOUR, WHERE THE CHAIN'S RECORDS COME TO WEIGH ITS COPY (브러시/렌더링
  /// 2026-11-25 — Q4 gave the number to the one who measures: 「그 숫자는
  /// 브러시가 재서 고릅니다」). 🔬Measured with no window, the test VM, the
  /// main PC, beside two other runs: a dab weighs 294 bytes as a record
  /// holds it (400,000 held: +112 MB); a 300-dab line over four tiles is an
  /// 88 KB record, 0.34 of the four copies it stands for — the 1,428-dab
  /// line of [StrokeLandsAgain]'s count, over twelve, 0.55. So a chain
  /// whose tiles no undo step holds any more keeps, per level, a third to
  /// a half of a copy in records, and reaches one copy's weight at two to
  /// three levels; at four the rest copies, and what it keeps is a copy
  /// and at most three records. Where an undo step still holds them, a
  /// rest copies a quarter of what it copied before 2026-11-24 — the RAM,
  /// reckoned from that 0.34, at 0.51 of what it was, 0.42 at eight, never
  /// under 0.34. Making a lost chain again was 6.6 to 13.9 ms a level over
  /// 1 to 32 levels, three rounds — ⚠️an app another session ran went
  /// beside those times (관제 2026-11-25), so they are no basis: the choice
  /// is the weights'.
  static const int copyEvery = 4;

  /// Whether [tile] still waits for the bytes asked of [slot], its own as
  /// they were asked ([copyHereABatch]): the engine still holds the only
  /// copy of them, in that slot.
  bool _stillWaits(BitmapTile tile, _Slot slot) =>
      tile.isOnlyOnEngine && !slot.out;

  /// The tiles a batch of the copies at rest copies ([copyHereABatch]):
  /// what this isolate is held for in one turn is a batch's asking, or its
  /// bytes' keeping. 🔢브러시/렌더링's pick. 🔬Main PC (RTX 4080, DX12),
  /// 2026-11-12, 512 tiles (test/native/copies_at_rest_benchmark_test.dart),
  /// medians: a batch holds this isolate 0.2 ms as it is asked and 0.2 ms
  /// as its bytes are kept, and has come 0.7 ms after it was asked — 0.1 ms
  /// of that the wait for the GPU, the engine's thread's (1.3 ms at its
  /// longest; 36 ms beside a busy test line, where each part is 3–5 times
  /// as long). Read here, as till that day, a batch held this isolate
  /// 0.24 ms and its keeping — that wait in it. 🔬A Surface Pro 11
  /// (검증/서피스, the same day, the same test): 0.2 ms as it is asked and
  /// 0.3 ms as its bytes are kept, come 1.0–1.2 ms after — 0.5 ms of that
  /// the engine's thread's wait (5.3 ms at its longest) — and no turn of
  /// this isolate over 8 ms while the batches went; read here, a batch
  /// held it 0.65 ms and its keeping.
  static const int copyBatch = 8;

  /// How long after the last landing the hand is taken to rest, and the
  /// copies begin ([copyHereABatch]). 🔢브러시/렌더링's pick, to measure: a
  /// landing comes at every frame of a stroke and at each pen's lift.
  static const Duration rest = Duration(milliseconds: 500);

  /// Whether a landing asks for copies once the hand rests: a launch's
  /// word, before its first frame (`main`). False where no launch said so
  /// — a test's ledger arms no timer, which a widget test's clock would
  /// not end of its own accord; the pins of the copies say so themselves.
  static bool copiesAtRest = false;

  Timer? _atRest;

  /// Copies what the engine alone holds here once the hand has rested
  /// ([rest]) from the last landing: one more puts the copies off.
  void _copyHereOnceTheHandRests() {
    if (!copiesAtRest || _freed) {
      return;
    }
    _atRest?.cancel();
    _atRest = Timer(rest, () => unawaited(_copyHereAtRest()));
  }

  /// The batches of a rest, one behind another ([copyHereABatch]), till
  /// none is left or a landing puts them off ([_atRest] armed again). A
  /// rest that ends while the last one's batch is still on its way asks
  /// for the tiles after it: no tile is asked for twice ([_Slot.onItsWay]).
  Future<void> _copyHereAtRest() async {
    _atRest = null;
    while (!_freed && _atRest == null && await copyHereABatch()) {}
  }

  /// The fold's kernels on this ledger's engine where they are compiled,
  /// null till then; none for a ledger that folds nothing. The app's
  /// ledger is handed the app's (`appGpuFoldKernels`), which the list a
  /// launch runs compiles off this isolate.
  final GpuFold? Function()? _foldKernels;

  /// Folds the tiles of the pool next to fold — [foldBatch] of them, by
  /// the fold's kernels where they are compiled ([_foldKernels]) —, this
  /// isolate waiting for none of it ([GpuPool.fold]); whether any was
  /// folded, so that there may be more — none by a fold that failed,
  /// whose tiles the next rest's takes again.
  ///
  /// 🗣️F-610-Q5 (유저 2026-11-19, 채팅): 「압축은 일단 중복줄이면서 하는데
  /// 결국은 3번대로 하자. 결과가 제일 좋으니까」. A tile folded keeps its
  /// slot's name, so nothing here is told of it: its hold, its copy and
  /// what lays it on a screen read it as they did. The pool says which
  /// tiles are next — a page's before the next page's —, and each is
  /// asked once.
  ///
  /// THE MEMORY COMES BACK AS A PAGE EMPTIES: a page of tiles whose every
  /// tile lies folded is given back by the pool, its slots their names
  /// still; and the page with the most slots free is not folded — the
  /// pool's room, where the next tile goes —, till a page made ahead
  /// stands beside it at a rest and is the room in its place
  /// (rust/src/kernels/pool/folded.rs has the three, and why). 🔬The main PC
  /// (2026-11-19, F-610): the user's line art, its cels' 14,509 tiles,
  /// took 1,024 MiB of pool as they were and 256 MiB folded, in 224
  /// batches and 0.5–1.0 s; S5 cut 352 with every eye on, 896 MiB and
  /// 352 MiB. The band made again of the tiles folded took as long as
  /// of the tiles as they were, within what that measurement tells
  /// apart (a frame's 32 ms, beside other runs).
  Future<bool> foldABatch() async {
    final kernels = _foldKernels?.call();
    // A ledger whose engine the app let go reads the next one's kernels,
    // and its device is gone.
    if (kernels == null || _engine.isGone) {
      return false;
    }
    final past = bytesPastTheBudget;
    final folded = await pool.fold(kernels, foldBatch);
    _tellIfThePastMovedFrom(past);
    if (folded > 0) {
      StrokeByTheSpan.did(StrokeDid.folded);
    }
    return folded > 0;
  }

  /// The tiles a batch of the folds at rest takes ([foldABatch]): what
  /// the engine's thread is held for at a time. 🔢브러시/렌더링's pick
  /// (2026-11-19), to measure on the Surface.
  static const int foldBatch = 64;

  /// Whether the pool's tiles are folded a rest ([rest]) after they
  /// come, and after the hand's last landing ([_foldOnceTheHandRests]): a
  /// launch's word, before its first frame (`main`). False where no
  /// launch said so — the pins and the measurements of the fold say it
  /// themselves.
  static bool foldsAtRest = false;

  /// The folds asked for, a rest from now ([rest]).
  Timer? _foldRest;

  /// The folds under way ([_foldAtRest]): let go of here, they stop
  /// behind the batch they wait for.
  Object? _folds;

  /// The hand is at work: the folds wait a rest from this landing, and
  /// those under way stop behind their batch — a stroke's dab stands
  /// behind no more than the one. A landing that is no hand's comes
  /// nowhere near ([land]).
  void _foldOnceTheHandRests() {
    if (!foldsAtRest || _freed) {
      return;
    }
    _folds = null;
    _foldRest?.cancel();
    _foldRest = Timer(rest, _foldFromHere);
  }

  /// Asks for the folds a rest from now where none are asked for, and
  /// puts none off — those under way neither: what a store does, and a
  /// landing that is no hand's ([land]).
  ///
  /// 🚨A STORE PUTS NO FOLD OFF (🔢브러시/렌더링's, 2026-11-20, said on
  /// F-610: no rule of the user's — theirs is F-610-Q5, 「할수있는거
  /// 다하면서」). ↩️Till that day a store put the folds off as a landing
  /// does, and they began once NOTHING had come for a rest: a band
  /// being made stores at every frame, so the pool stood as its tiles
  /// were stored for as long as the band filled — at its highest, which
  /// the fold is there to lower. 🔬The main PC that day
  /// (folds_at_rest_benchmark_test.dart, its `coming`): 2,048 tiles
  /// stored eight a beat over 4.5 s, on pages of 256 — the pool stood
  /// at the 128 MiB they take as stored till the last store, and at 48
  /// at its most now, 32 at the last store (16 folded, either way).
  /// The copies' law already ([_copyHereOnceTheHandRests]): a frame
  /// played stores, and what a hand drew before it is copied
  /// meanwhile. ⚠️A timer of its own beside theirs: a store asks for no
  /// copy, and for these.
  void _foldBeforeLong() {
    if (foldsAtRest && !_freed) {
      _foldRest ??= Timer(rest, _foldFromHere);
    }
  }

  /// The rest asked for is over: the folds begin — or, where some are
  /// under way still, are asked for again behind them: what was stored
  /// once their last batch was asked is no batch's of theirs.
  void _foldFromHere() {
    _foldRest = null;
    // Before the folds: what a store lets go of here moves no tile on
    // the engine — a slot is its shell's from there on ([shellOf]).
    _toldAtRest?.rested();
    if (_folds == null) {
      unawaited(_foldAtRest());
    } else {
      _foldBeforeLong();
    }
  }

  /// What the launch's list says once the fold's kernels are compiled
  /// (`compileAppKernelsAhead`, which compiles them last): a rest that
  /// came before them folded nothing ([foldABatch]), and where nothing
  /// is stored or landed after it — a project opened as the app
  /// launched, and only looked at — none would come to ask again. The
  /// rest is taken from here.
  void theFoldKernelsCame() => _foldBeforeLong();

  /// [CelShells.restBeforeLong]: a rest is asked for where none is —
  /// what its bytes come here asks of a kept cel's store
  /// (`BrushFrameStore.letGoOfBytesTheEngineHolds` hears it), where
  /// nothing stored or landed since would bring one.
  @override
  void restBeforeLong() => _foldBeforeLong();

  /// The batches of the folds, one behind another ([foldABatch]), till
  /// none is left or the hand comes ([_foldOnceTheHandRests]).
  Future<void> _foldAtRest() async {
    final mine = _folds = Object();
    while (!_freed && identical(_folds, mine) && await foldABatch()) {}
    if (identical(_folds, mine)) {
      _folds = null;
    }
  }

  bool _noHoldHas(Object? key) => !_holds.any((hold) => hold._has(key));

  /// Stores [tiles] in one store and gives each landed its slot; how many
  /// landed, the first of them.
  int _put(int cel, List<BitmapTile> tiles) => _putFrom(cel, tiles, [
    for (final tile in tiles)
      if (_storedFrom(tile) case final from)
        (holds: from, bytes: _bytesOf(from)),
  ]).length;

  /// [_put], each of [tiles] stored from the bytes at the same place of
  /// [from] — a tile's own ([_storedFrom]), or a block a worker laid
  /// ([shellsOfLaid]) —, held with what holds them till the store's copy
  /// has read them; [read] as [GpuPool.store] tells it. The slots given,
  /// in order.
  List<_Slot> _putFrom(
    int cel,
    List<BitmapTile> tiles,
    List<_BytesHeld> from, {
    void Function()? read,
  }) {
    final slots = pool.store(cel, from, (each) => each.bytes, read: read);
    final given = [
      for (var at = 0; at < slots.length; at++) _give(tiles[at], slots[at]),
    ];
    // ⛔Not where none landed: a rest that stores what it can
    // ([lay]) would, on a full pool, ask for the rest after it for
    // as long as the pool stayed full.
    if (slots.isNotEmpty) {
      _foldBeforeLong();
    }
    return given;
  }

  /// Lets go the slots whose copy the engine's thread did not write
  /// ([GpuPool.onUnwritten]): their tiles are stored again where they are
  /// next asked for, from the bytes they still hold.
  void _letGoUnwritten(List<GpuTile> unwritten) {
    final places = unwritten.toSet();
    _letGoWhere((_, at) => places.contains(at));
  }

  /// Lets go the slot of every key [goes] names — null for a key collected
  /// —, at its place, but a tile's the engine alone holds, which has no
  /// bytes to be stored again from: the ones stored longest ago first and
  /// no more than [most] of them, where given. What is let go is swept out
  /// of [_stored], as far as the walk went.
  ///
  /// 🚨THE CALLER'S QUESTION FIRST (card a-closed-projects-collection-
  /// walks-the-tile-ledger, 2026-11-18): [goes] is what the walk is for,
  /// and whether the engine alone holds a tile only guards a slot it would
  /// let go. A collected key's walk passes every live slot — some 22,000
  /// of them (FNK_02 cut 59) — to find the few whose key is gone.
  /// ↩️Asked the other way round since the walk was written (nobody's
  /// order): 🔬the test VM, a closed project collected as an eye was
  /// toggled (S5_BA cut 352, a second copy handed over), 194 ms of the UI
  /// thread, 161 of them asking each live slot whether the engine alone
  /// held its tile.
  void _letGoWhere(
    bool Function(Object? key, GpuTile at) goes, {
    int? most,
  }) {
    var gone = 0;
    var kept = 0;
    var walked = 0;
    for (; walked < _stored.length && gone != most; walked++) {
      final slot = _stored[walked];
      if (slot.out) {
        continue;
      }
      final key = slot.key.target;
      if (!goes(key, slot.at) || _guards(key)) {
        _stored[kept++] = slot;
        continue;
      }
      _letGo(slot);
      gone += 1;
    }
    _stored.removeRange(kept, walked);
  }

  /// Whether [key] is a tile the engine alone holds — a slot no walk lets
  /// go ([_letGoWhere]).
  bool _guards(Object? key) {
    debugGuardsAsked += 1;
    return _Slot.onlyOnEngineOf(key) != null;
  }

  /// How many slots a walk asked whether the engine alone holds their
  /// tile ([_guards]): those its caller's question let through.
  @visibleForTesting
  int debugGuardsAsked = 0;
}

/// A tile a landing was asked for: its [column] and [row], and the cel's
/// tile there, if it has one.
typedef TileAsk = ({int column, int row, BitmapTile? under});

/// What a landing made of a tile asked: what it is beside the tile under
/// it, and the tile, where one landed.
typedef LandedTile = ({GpuChange change, BitmapTile? tile});

/// What makes a landing of the tiles asked, on a cel of a pool.
typedef LandedBy =
    List<GpuLanded> Function(GpuPool pool, int cel, List<GpuTileAsk> asked);

/// What asks a landing's finish of the tiles asked, on a pool, and is
/// told it ([EngineTileLedger.landOnceTold]): no cel named — what is
/// finished takes its slots once told.
typedef FinishedBy =
    Future<GpuFinished> Function(GpuPool pool, List<GpuTileAsk> asked);

/// What asks the engine what tiles landed are, each beside the tile it
/// landed on, on a pool, and is told it ([EngineTileLedger.toldOf]):
/// `GpuStroke.toldOf`.
typedef ToldBy =
    Future<GpuFinished> Function(
      GpuPool pool,
      List<(GpuTile, GpuTileAsk)> tiles,
    );

/// How a landing is made again once the engine it was made on is gone:
/// what it laid, as values — nothing of that engine's, which a [LandedBy]
/// holds.
///
/// 🗣️유저 2026-11-19 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q2):
/// 「픽셀 대신 「한 일의 기록」을 들고, 잃으면 다시 그린다」.
abstract interface class LandsAgain {
  /// The landing of [asks] — each as it was asked, its `under` the tile it
  /// landed on — made on the engine the app stands on now: what it makes
  /// of each, in order. Refused as that engine refuses.
  List<LandedTile> again(List<TileAsk> asks);

  /// What it holds here to be made again, past the tiles it stands for and
  /// those they landed on: each thing told to [count] with its bytes — the
  /// thing, so that one several records hold, or one another row counts,
  /// is counted once by what adds them up ([EngineTileLedger.recordsHold]).
  ///
  /// 🗣️유저 2026-12-01 (F-627): 「RAM에 남는 그림 항목? 아직 뭐가 있는지
  /// 확인하고」.
  void countHeld(void Function(Object what, int bytes) count);
}

/// What a picture made whole ([EngineTileLedger.landWhole]) is made again
/// by: its maker, on the next engine, as that engine's frames ask it — the
/// letters' plate by the letters the next engine opens with
/// (`appEngineFrameTools`, an LRU of plates each), a plug-in's step by the
/// build opened there: a step is kept under a sample that names its build
/// (`FxPluginRun`'s `==`), so no frame asks one past its engine. A bake
/// reads back what it rendered (`ExportFrameRenderer`), not these tiles.
/// So nothing is made here: read all the same past its engine, each reads
/// as what it landed on — none. One a landing, so a tile read is made with
/// its own landing's alone ([EngineTileLedger._lostWith]).
///
/// ↩️Till 2026-11-27 a rest copied each: bytes held beside the engine's,
/// read by nobody once it went.
final class _MadeByItsMaker implements LandsAgain {
  @override
  List<LandedTile> again(List<TileAsk> asks) => [
    for (final _ in asks) (change: GpuChange.cleared, tile: null),
  ];

  @override
  void countHeld(void Function(Object what, int bytes) count) {}
}

/// How a landed tile's landing is made again, where the tile lies in it,
/// and how [deep] it stands on such landings, its own among them — one more
/// than the tile it landed on, where that one is the engine's alone and was
/// made so too, else one ([EngineTileLedger._deepOver]) ([_Slot.made]).
typedef _Made = ({LandsAgain by, int column, int row, int deep});

/// What a key has here for as long as it lives — a tile, or a colour's
/// block ([BitmapTile.pixelsKey]): the slot it has now — none once a full
/// pool, a give-back or [EngineTileLedger.retire] let that go, till it is
/// stored again. One a key, made at its first store, and what its
/// finalizer is handed: attached once, and never detached.
///
/// ↩️Till 2026-11-15 the finalizer was handed the slot — attached at every
/// store, the slot its own token, and detached where a full pool let it
/// go: left attached, a tile that lived on kept one record each time a
/// full pool let it go and it was stored again (mutant D10, 관제 11-08
/// 07:11). A detach looks its token up in a table of the finalizer's and a
/// store writes it there, and a full pool did both for every slot it had:
/// 🔬the Surface, FNK_02 cut 59 as the onion's ghosts were laid (캔버스
/// 베이스 2026-11-15, card a-picture-lay-holds-the-raster-thread) — four
/// times a pass, some 21,000 slots each, 10.9 to 22.8 ms of the UI thread
/// a time. With one place a tile nothing piles up to detach: a slot let go
/// leaves the place empty ([EngineTileLedger._letGo]) and the next store
/// fills it — what the heap is still asked
/// (a_tile_collected_lets_its_engine_slot_go_test.dart).
final class _Place {
  _Slot? slot;
}

/// What a tile the engine alone holds keeps while it does — the tile it
/// landed on, how its landing is made again, what it was told it is
/// beside that ([_Slot.under], [_Slot.made], [_Slot.told]) — held by the
/// tile, never by its slot ([EngineTileLedger._keeps]).
///
/// 🚨THE TILE UNDER MAY KEEP THE VERY TILE THAT KEEPS IT (관제 2026-12-01,
/// card a-transform-box-that-ended-keeps-its-mask-and-pictures-alive): what
/// is laid over a tile is kept beside it, keyed by it (cel_text_laying's
/// laid pairs). A slot is held whatever its tile — by the ledger's list of
/// slots ([EngineTileLedger._stored]), and by its place, which its key's
/// finalizer holds —, so the tile under, kept on the slot, kept what was
/// laid over it, the slot's own tile, and the finalizer that lets the
/// slot go never came: neither tile went, nor what each keeps beside it.
/// 🔬The Surface, S5_BA cut 352, a transform box opened and cancelled five
/// times, a full collection after each: a selection mask and the pictures
/// of a stamp kept a box, 54–123 MB, by the float's tiles text was laid
/// over (a heap read, the stamps held through a slot). Held by the tile,
/// what it keeps goes with it, whatever keeps the tile: two tables keyed
/// by tiles hold each other's tiles only while one of them is held.
/// 🗣️브러시/렌더링 (2026-12-01 06:0x, the same card): nothing reads what a
/// collected tile kept — each reader holds the tile it asks of —, and
/// keeping it on the place would hold it as the slot did.
/// ↩️Till then it was the slot's own fields, since the slot kept them.
final class _Keeps {
  BitmapTile? under;
  _Made? made;
  GpuChange? told;
}

/// A slot a key has here — a tile, or a colour's block
/// ([BitmapTile.pixelsKey]) —, its key held weakly: being stored must not
/// keep a tile, or a colour, alive.
final class _Slot {
  _Slot(Object key, this.at, this.place, this._keeps)
    : key = WeakReference(key);

  final WeakReference<Object> key;
  final GpuTile at;

  /// Its key's place, which holds it till it is let go.
  final _Place place;

  /// Its ledger's, where its tile's [_Keeps] are, held by the tile.
  final Expando<_Keeps> _keeps;

  /// The shell its tile is a tile of, told as it is let go
  /// ([EngineTileLedger._letGo]) — the last to take the tile
  /// ([EngineTileLedger.shellOf]); none for a tile of no shell.
  _KeptCel? shell;

  /// Its tile, where the engine holds the only copy of that tile's pixels
  /// ([BitmapTile.isOnlyOnEngine]) — null for a tile collected or one whose
  /// pixels are here, and for a colour's block, whose tiles' pixels are
  /// here from the start.
  BitmapTile? get onlyOnEngine => onlyOnEngineOf(key.target);

  /// [key] where it is a tile the engine holds the only copy of the
  /// pixels of ([onlyOnEngine]), else null.
  static BitmapTile? onlyOnEngineOf(Object? key) => switch (key) {
    final BitmapTile tile when tile.isOnlyOnEngine => tile,
    _ => null,
  };

  /// What its tile keeps, where it keeps any — none for a tile collected.
  _Keeps? get _kept {
    final key = this.key.target;
    return key == null ? null : _keeps[key];
  }

  /// [_kept], made where there is none yet: asked only of a tile the
  /// engine alone holds, which is its own key — never a colour's block,
  /// which every tile of the colour shares ([BitmapTile.pixelsKey]).
  _Keeps get _keeping {
    final key = this.key.target!;
    assert(
      onlyOnEngineOf(key) != null,
      'only a tile the engine alone holds keeps anything',
    );
    return _keeps[key] ??= _Keeps();
  }

  /// The tile [onlyOnEngine] landed on — null where it landed on none, or
  /// was not landed — kept while the engine holds the only copy of its
  /// pixels: what it reads as where a device goes with them
  /// (`EngineTileLedger._layThePictureUnder`). Let go once its bytes are
  /// here, and with the slot.
  BitmapTile? get under => _kept?.under;
  set under(BitmapTile? under) => _keeping.under = under;

  /// How the landing that made [onlyOnEngine] is made again, where it said
  /// ([LandsAgain]) — what the tile reads as before [under], should the
  /// device go with its pixels (`EngineTileLedger._makesAgain`). Kept and
  /// let go as [under] is.
  _Made? get made => _kept?.made;
  set made(_Made? made) => _keeping.made = made;

  /// What [onlyOnEngine] was told it is beside [under]
  /// (`EngineTileLedger.toldOf`) — what a compared landing would have left
  /// in its place (`EngineTileLedger.toldInPlaceOf`). Kept and let go as
  /// [under] is: the tile it was told the same as is [under].
  GpuChange? get told => _kept?.told;
  set told(GpuChange? told) => _keeping.told = told;

  /// Its tile's bytes are here, or it is let go: none of them is its to
  /// keep any longer — nor the next slot its tile is given's.
  void keepsNothing() {
    final key = this.key.target;
    if (key != null) {
      _keeps[key] = null;
    }
  }

  /// Let go already — by its key's finalizer, a full pool or a give-back.
  bool get out => _out;
  bool _out = false;

  /// Out from here on, and counted among those [goneFrom] says its page
  /// lost ([EngineTileLedger._goneFrom]): none goes uncounted.
  void goesOut(Map<int, int> goneFrom) {
    _out = true;
    goneFrom.update(at.page, (gone) => gone + 1, ifAbsent: () => 1);
  }

  /// Asked for by a copy that is still on its way
  /// (`EngineTileLedger.copyHereABatch`): not one the next batch asks for
  /// again.
  bool onItsWay = false;
}

/// What reads a shell's tile ([EngineTileLedger.shellOf]): its slot where
/// the ledger still has one, else the tile [at] of its cel's kept bytes,
/// read again.
final class _ShellPixels implements TilePixelsKeptBesides {
  _ShellPixels(this._ledger, this._cel, this.at);

  final EngineTileLedger _ledger;
  final _KeptCel _cel;
  final TileCoord at;

  @override
  void readInto(BitmapTile tile, Pointer<Uint8> into) {
    if (!_ledger._readsItsSlot(tile, into)) {
      _layBytesOf(_cel.read().tiles[at], into.asTypedList(gpuTileBytes));
    }
  }
}

/// Lays [tile]'s bytes in [bytes], a tile's worth — none, where there is no
/// tile: what a tile reads as where its slot cannot be read.
void _layBytesOf(BitmapTile? tile, Uint8List bytes) {
  if (tile == null) {
    zeroBytes(bytes);
  } else {
    tile.readPixels((_, view) => bytes.setAll(0, view));
  }
}

/// A shell's cel as its kept bytes hold it, read again where the engine
/// let a slot of it go: once for every tile a turn reads so, then let go.
/// And who keeps the shell, told once as the first of its slots goes
/// ([lose]).
final class _KeptCel {
  _KeptCel(this._readAgain, this._lost);

  final BitmapSurface Function() _readAgain;
  final void Function() _lost;
  bool _told = false;
  BitmapSurface? _read;

  /// A slot a tile of the shell held was let go: its keeper is told, the
  /// first time ([CelShells.shellOf]'s `lost`).
  void lose() {
    if (_told) {
      return;
    }
    _told = true;
    _lost();
  }

  BitmapSurface read() {
    final read = _read;
    if (read != null) {
      return read;
    }
    scheduleMicrotask(() => _read = null);
    return _read = _readAgain();
  }
}

/// Bytes a store copies ([EngineTileLedger._putFrom]) and what holds them
/// where [bytes] says till its copy has read them: a tile, whose pointer
/// outlives the read it comes from (BitmapTile.readPixels) — or none, for
/// bytes a worker laid, handed back to the asker once read
/// ([EngineTileLedger.shellsOfLaid]).
typedef _BytesHeld = ({Object? holds, Pointer<Uint8> bytes});

/// A grid answered for a map of tiles ([EngineTileLedger._gridOf]): the
/// slots it answered, its tiles' keys, and the grid — with the pages those
/// slots are on, and how many went out of them as it was last seen to stand
/// ([EngineTileLedger._stands]).
final class _KeptGrid {
  _KeptGrid({
    required this.slots,
    required this.keys,
    required this.grid,
    required this.pages,
    required this.gone,
  });

  final List<_Slot> slots;
  final Set<Object> keys;
  final TileGrid grid;
  final Set<int> pages;
  int gone;

  /// It as the engine keeps it for the plans that lay it
  /// ([TileHold.setOf]).
  late final GpuTileSet set = GpuTileSet(
    grid.x0,
    grid.y0,
    grid.columns,
    grid.rows,
    grid.tiles,
  );
}

/// Maps of tiles asked for again and again, all of them together
/// ([TileHold.setsOf]): the rows of a frame that stay what they are while a
/// stroke goes on another, at each of its steps.
///
/// 🔬Main PC, a cut of 63 rows, by the app's own marks (2026-12-29): asked
/// one by one, each found where it was, they took 0.02 ms of a step — and
/// 0.12 to 0.16 beside a load on the memory, a tenth of it.
final class TilesAskedAtOnce {
  TilesAskedAtOnce(this._asks);

  final List<({Object cel, Map<TileCoord, BitmapTile> tiles})> _asks;

  /// What they were answered last, and by whom, with the pages they lie on
  /// and how many slots had gone out of those by then.
  ({
    EngineTileLedger by,
    List<GpuTileSet> sets,
    List<Set<Object>> keys,
    Set<int> pages,
    int gone,
  })?
  _answered;
}

/// What [TileHold.gridOf] answers.
typedef TileGrid = ({
  int x0,
  int y0,
  int columns,
  int rows,
  List<GpuTile?> tiles,
});

/// What a call of [EngineTileLedger.held] is handed: the slots asked for
/// through it stay till that call returns.
final class TileHold {
  TileHold._(this._ledger);

  final EngineTileLedger _ledger;

  /// The key of every tile asked for through this hold
  /// ([BitmapTile.pixelsKey]) — by identity, as `==` reads every pixel.
  final Set<Object> _keys = Set<Object>.identity();

  /// The keys of the grids answered as they were kept
  /// ([EngineTileLedger._gridOf]): held as their sets, and put in [_keys]
  /// the first time a walk asks ([_has]) — a plan asks every row's grid,
  /// and a walk that lets slots go is rare.
  final List<Set<Object>> _keptKeys = [];

  /// Whether a tile of [key] was asked for through this hold.
  bool _has(Object? key) {
    for (final keys in _keptKeys) {
      _keys.addAll(keys);
    }
    _keptKeys.clear();
    return _keys.contains(key);
  }

  bool _open = true;

  /// The slot of each of [tiles], in order — the ones without one stored
  /// now, together, on pages of [cel]'s. [cel] is the name a painter gives
  /// its cel (`BrushFrameKey.cel`, and `BrushFrameKey.noCel` for a surface
  /// that is nobody's): what keeps a cel's tiles to pages of its own, which
  /// a pass binds few of (1a ④).
  ///
  /// Throws, nothing stored, for a tile of a side the engine does not
  /// store (ⓖ — no fallback), and where the device stores no more.
  List<GpuTile> slotsOf(Object cel, List<BitmapTile> tiles) {
    if (!_open) {
      throw StateError('a hold is asked inside the call it was handed to');
    }
    return _ledger._slotsOf(this, cel, tiles);
  }

  /// The box [tiles]' coordinates span and, row by row, the slot of each
  /// — null at a place with none: a cel as a kernel reads one. [tiles] is
  /// not empty.
  TileGrid gridOf(Object cel, Map<TileCoord, BitmapTile> tiles) =>
      _gridOf(cel, tiles).grid;

  /// [gridOf] as a plan lays it ([GpuPlan.lays]): the engine's once, while
  /// the grid stands.
  GpuTileSet setOf(Object cel, Map<TileCoord, BitmapTile> tiles) =>
      _gridOf(cel, tiles).set;

  /// [setOf] each of [asked], in their order.
  List<GpuTileSet> setsOf(TilesAskedAtOnce asked) {
    if (!_open) {
      throw StateError('a hold is asked inside the call it was handed to');
    }
    return _ledger._setsOf(this, asked);
  }

  _KeptGrid _gridOf(Object cel, Map<TileCoord, BitmapTile> tiles) {
    if (!_open) {
      throw StateError('a hold is asked inside the call it was handed to');
    }
    return _ledger._gridOf(this, cel, tiles);
  }

  /// [slotsOf] for a list with gaps: null where [tiles] has none.
  List<GpuTile?> slotsOfThose(Object cel, List<BitmapTile?> tiles) {
    final slots = slotsOf(cel, tiles.nonNulls.toList());
    var next = 0;
    return [
      for (final tile in tiles)
        if (tile == null) null else slots[next++],
    ];
  }
}

/// The device had no room for tiles asked of it, room made every way the
/// ledger makes it ([EngineTileLedger._shortAsRoomIsMade]): the stroke, the
/// paste or the confirm that asked is not landed. A cause of its own among
/// what the engine refuses, told as one (`EngineRefusals`,
/// 🗣️gpu-canonical-store-Q14, 유저 2026-11-11: 「같은 실행에서 같은
/// 까닭으로는 다시 띄우지 않는다」).
final class TileRoomRefused extends GpuRefused {
  TileRoomRefused(super.message);
}

/// A worker asked for the app's ledger ([EngineTileLedger.instance]): the
/// engine and the tiles' slots are the main isolate's.
final class TileLedgerAskedOnAWorker extends StateError {
  TileLedgerAskedOnAWorker()
    : super('the tile ledger is the main isolate\'s; a worker asked for it');
}
