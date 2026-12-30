import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/scratch_file.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';

import '../helpers/a_room_that_refuses.dart';
import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/files_written_under.dart';
import '../helpers/os_file_modes.dart';
import '../helpers/shells_with_no_bytes.dart';

/// 🚨AN EDITED CEL HOLDS NO BYTE OF THE TILES ITS EDIT LEFT (card
/// `cel-originals-are-held-twice-in-ram-and-on-the-gpu`; 🗣️유저 2026-11-21
/// on Q4, 「최대한 사본안만드는게 중요」, and on Q6, 「사본이나 ram에있는걸
/// 최대한 없애고싶어서」): what kept the cel is held on in the run's room
/// for them (`BrushFrameStore._heldOn`), and a tile whose slot the engine
/// lets go reads it there. ↩️Till that day the first edit of a kept cel
/// handed every tile of it its bytes — 🔬the user's line art, 337 tiles a
/// cel the mean, where a long line crosses 12.
///
/// And the room lets go of what it holds so: with the last tile that waits
/// for it, or — the cel kept anew — once each that waits is that cel's
/// still (`BrushFrameStore._letGoOfHeldBytes`). That a tile nothing holds
/// waits no more is held_bytes_go_with_the_last_tile_that_waits_test.dart's.
///
/// Here a cel of two tiles, the edit drawing on its right one — and a
/// keeper whose shells hold no bytes (`ShellsWithNoBytes`).
void main() {
  const canvasSize = CanvasSize(
    width: 2 * defaultCelTileSize,
    height: defaultCelTileSize,
  );
  const tileBytes = defaultCelTileSize * defaultCelTileSize * 4;
  final left = TileCoord(x: 0, y: 0);
  final right = TileCoord(x: 1, y: 0);
  BrushFrameKey named(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );
  final f = named('f');

  Uint8List pixelsOf(int seed) {
    final pixels = Uint8List(tileBytes);
    for (var i = 0; i < pixels.length; i += 4) {
      pixels[i] = (seed * 20 + i ~/ 4) % 251;
      pixels[i + 3] = 255;
    }
    return pixels;
  }

  BitmapTile inked(int seed) =>
      BitmapTile(size: defaultCelTileSize, pixels: pixelsOf(seed));

  BitmapSurface cel(int onTheLeft, int onTheRight) => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: defaultCelTileSize,
    tiles: {left: inked(onTheLeft), right: inked(onTheRight)},
  );

  late ShellsWithNoBytes engine;
  late BrushFrameStore store;

  setUp(() {
    engine = ShellsWithNoBytes();
    store = BrushFrameStore(shells: engine);
  });

  /// The cel, used and at rest: its shell, no byte of it here.
  BitmapSurface itsShell() {
    expect(store.bakedSurfaceOrNull(f), isNotNull, reason: '⛔premise');
    store.letGoOfBytesTheEngineHolds();
    final shell = store.hotBakedSurfaceOrNull(f)!;
    expect(shell.keptTileBytes, 0, reason: '⛔premise: a shell');
    return shell;
  }

  /// The cel — a shell a use took — hot no more, as a full pool has one
  /// let go whose slots went: its tiles written down still, and no shell
  /// of the looks' — one not whole is not kept for them. The engine holds
  /// no slot from here, so a tile read is read where its bytes are kept.
  void cooled() {
    engine
      ..whole = false
      ..slots = false;
    store.coolWhereTheEngineLetGo(f);
    expect(store.hotBakedSurfaceOrNull(f), isNull, reason: '⛔premise');
  }

  /// The cel — a shell a use took — hot no more as the line lets go of its
  /// head, the engine holding it whole: the looks' shell again, its tiles
  /// written down still.
  Future<void> cooledWhole() async {
    final budget = store.hotCelByteBudget;
    // Newer, with bytes here: the line is over by it, and the newest
    // never cools.
    store.storeBakedSurface(named('g'), cel(1, 1));
    store.hotCelByteBudget = 0;
    store.coolToBudget();
    await store.drainCooling();
    store.hotCelByteBudget = budget;
    expect(store.hotBakedSurfaceOrNull(f), isNull, reason: '⛔premise');
    expect(store.shells, hasLength(1), reason: '⛔premise: the looks\'');
  }

  /// [from] drawn on at its right tile alone, and stored.
  BitmapSurface drawOn(BitmapSurface from, int seed) {
    final drawn = from.copyWith(
      tiles: {left: from.tiles[left]!, right: inked(seed)},
    );
    store.storeBakedSurface(f, drawn);
    return drawn;
  }

  /// The cel — [under] the name it has by then — kept anew as a save keeps
  /// it: a stretch of a file holding [picture], adopted.
  void savedAs(BitmapSurface picture, {BrushFrameKey? under}) {
    final as = under ?? f;
    keepAsASaveDoes(store, {as: picture});
    expect(store.isCelFileBacked(as), isTrue, reason: '⛔premise: kept anew');
  }

  /// [tile] waits no more — here by its bytes coming.
  void waitsNoMore(BitmapTile tile) =>
      tile.readPixels((_, pixels) => tile.keepBytesHere(pixels));

  /// How many files lie in the run's room — under it, a store's cels
  /// lying in a folder of its own.
  ///
  /// Once what was let go is gone: a file the test before had let go of
  /// was counted, and went before the next count (2026-12-27, a disk under
  /// load).
  Future<int> filesInTheRoom() async {
    await ScratchFile.lettingGo;
    return filesWrittenUnder(Directory(SessionScratch.stagedFolder())).length;
  }

  group('a cel the saved file keeps', () {
    late AnicelCelFileRef kept;

    setUp(() => kept = keepInAFile(store, {f: cel(4, 5)})[f]!);

    test('🚨drawn on, it weighs the tile drawn and no other — and the room '
        'holds what it was, once', () async {
      final shell = itsShell();
      final room = await filesInTheRoom();

      drawOn(shell, 9);

      expect(store.hotBakedBytes, tileBytes);
      expect(shell.tiles[left]!.hasItsBytesHere, isFalse);
      expect(shell.tiles[right]!.hasItsBytesHere, isFalse);
      expect(store.keptBytesHeldOn, 1);
      expect(store.coldBakedBytes, kept.length);
      expect(await filesInTheRoom(), room + 1);
      engine.slots = false;
      expect(shell.tiles[left]!.pixels, pixelsOf(4));
      expect(
        shell.tiles[right]!.pixels,
        pixelsOf(5),
        reason: 'the tile a step back holds: as it was',
      );
    });

    test('drawn on again, nothing more is held: the tiles that wait are '
        'of what it was first', () async {
      final drawn = drawOn(itsShell(), 9);
      final room = await filesInTheRoom();

      drawOn(drawn, 7);

      expect(store.keptBytesHeldOn, 1);
      expect(store.coldBakedBytes, kept.length);
      expect(await filesInTheRoom(), room);
    });

    test('🚨kept anew, its tiles read what it is kept as now and the room '
        'lets go of what it was — ⛔not while a tile a step back holds '
        'waits', () async {
      final shell = itsShell();
      final leftAlone = shell.tiles[left]!;
      final steppedBack = shell.tiles[right]!;
      drawOn(shell, 9);
      savedAs(cel(4, 9));

      store.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;

      expect(store.keptBytesHeldOn, 1, reason: 'one a step back holds waits');
      expect(store.coldBakedBytes, kept.length);
      engine.slots = false;
      expect(
        steppedBack.pixels,
        pixelsOf(5),
        reason: 'what the cel was, where it is kept as another now',
      );
      engine.slots = true;

      waitsNoMore(steppedBack);
      final room = await filesInTheRoom();
      store.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;

      expect(store.keptBytesHeldOn, 0);
      expect(store.coldBakedBytes, 0);
      expect(await filesInTheRoom(), room - 1, reason: 'what it was: gone');
      expect(leftAlone.hasItsBytesHere, isFalse);
      engine.slots = false;
      expect(
        leftAlone.pixels,
        pixelsOf(4),
        reason: 'read by its cel\'s name: in the file that keeps it now',
      );
    });

    test('and the edit after that holds what the cel is kept as then, for '
        'the tile left alone twice', () async {
      final shell = itsShell();
      final leftAlone = shell.tiles[left]!;
      drawOn(shell, 9);
      savedAs(cel(4, 9));
      waitsNoMore(shell.tiles[right]!);
      store.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;
      expect(store.keptBytesHeldOn, 0, reason: '⛔premise: let go');
      final drawn = store.hotBakedSurfaceOrNull(f)!;
      final drawnOver = drawn.tiles[right]!;
      expect(drawnOver.hasItsBytesHere, isFalse, reason: '⛔premise: a shell');

      drawOn(drawn, 7);

      expect(store.keptBytesHeldOn, 1);
      expect(leftAlone.hasItsBytesHere, isFalse);
      engine.slots = false;
      expect(leftAlone.pixels, pixelsOf(4));
      expect(drawnOver.pixels, pixelsOf(9));
    });

    test('renamed while held for, it is followed by its new name: kept '
        'anew under that, the room lets go', () async {
      final shell = itsShell();
      final leftAlone = shell.tiles[left]!;
      drawOn(shell, 9);
      final h = named('h');
      store.rekeyFrames([(f, h)]);
      savedAs(cel(4, 9), under: h);
      waitsNoMore(shell.tiles[right]!);

      store.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;

      expect(store.keptBytesHeldOn, 0);
      expect(store.coldBakedBytes, 0);
      engine.slots = false;
      expect(leftAlone.pixels, pixelsOf(4));
    });

    test('what is held goes for a cel a canvas stands on too: it is no '
        'pen\'s to wait for', () async {
      final shell = itsShell();
      drawOn(shell, 9);
      savedAs(cel(4, 9));
      waitsNoMore(shell.tiles[right]!);
      store.setCelsStoodOn(() => [f]);

      store.letGoOfBytesTheEngineHolds();

      expect(store.keptBytesHeldOn, 0);
    });

    test('🚨the tiles the room lets go for are written down as the '
        'cel\'s again — no shell made of it between, the engine with no '
        'room for what a rest lays: the edit after holds what it is kept '
        'as then for them', () async {
      final shell = itsShell();
      final leftAlone = shell.tiles[left]!;
      drawOn(shell, 9);
      savedAs(cel(4, 9));
      waitsNoMore(shell.tiles[right]!);
      engine
        ..holds = false
        ..takes = false;
      store.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;
      expect(store.keptBytesHeldOn, 0, reason: '⛔premise: let go');
      final drawn = store.hotBakedSurfaceOrNull(f)!;
      expect(
        drawn.tiles[right]!.hasItsBytesHere,
        isTrue,
        reason: '⛔premise: no shell made of it',
      );

      drawOn(drawn, 7);

      expect(store.keptBytesHeldOn, 1);
      engine.slots = false;
      expect(leftAlone.pixels, pixelsOf(4));
    });

    test('kept anew and hot no more, its tiles the looks\' shell\'s: the '
        'room lets go of what it was, as for a hot cel', () async {
      final shell = itsShell();
      final leftAlone = shell.tiles[left]!;
      final steppedBack = shell.tiles[right]!;
      drawOn(shell, 9);
      savedAs(cel(4, 9));
      store.letGoOfBytesTheEngineHolds();
      expect(store.keptBytesHeldOn, 1, reason: '⛔premise: one waits');
      await cooledWhole();
      waitsNoMore(steppedBack);

      store.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;

      expect(store.keptBytesHeldOn, 0);
      expect(store.coldBakedBytes, 0);
      // The engine lets go of it after: read where its bytes are kept.
      engine
        ..whole = false
        ..slots = false;
      expect(leftAlone.hasItsBytesHere, isFalse);
      expect(
        leftAlone.pixels,
        pixelsOf(4),
        reason: 'read by its cel\'s name: in the file that keeps it now',
      );
    });

    test('🚨laid on another canvas where it is not hot — its kept bytes '
        'remade — the tiles that wait read what it was kept as: at that '
        'door, and at the rests after', () async {
      final shell = itsShell();
      final waiting = shell.tiles[left]!;
      cooled();

      store.resizeBakedSurfaces(
        const CanvasSize(
          width: defaultCelTileSize ~/ 2,
          height: defaultCelTileSize,
        ),
        cutId: const CutId('c'),
      );

      expect(store.isCelFileBacked(f), isFalse, reason: '⛔premise: remade');
      expect(store.isCelParked(f), isTrue, reason: '⛔premise: and parked');
      expect(store.keptBytesHeldOn, 1);
      expect(waiting.pixels, pixelsOf(4));

      store.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;

      expect(
        store.keptBytesHeldOn,
        1,
        reason: 'the shell of what it was is no tile of what it is',
      );
      expect(waiting.pixels, pixelsOf(4));
    });

    // 🗣️Card an-edit-of-a-kept-cel-writes-its-room-copy-on-the-ui-thread
    // (저장 2026-12-01): what the edit holds on is written to the room on a
    // worker (`BrushFrameStore._heldReadBehind`).
    group('what its edit holds on, written on a worker', () {
      test('🚨nothing of it is written on this thread: the room has it once '
          'the write lands, and the tiles read it there', () async {
        final shell = itsShell();
        final room = await filesInTheRoom();
        final writtenHere = <String>[];
        ScratchFile.debugWritten = writtenHere.add;
        addTearDown(() => ScratchFile.debugWritten = null);
        debugWorkersRunHere = false;
        addTearDown(() => debugWorkersRunHere = true);

        drawOn(shell, 9);
        await store.drainTiering();

        expect(writtenHere, isEmpty);
        expect(await filesInTheRoom(), room + 1);
        expect(store.keptBytesHeldOn, 1);
        engine.slots = false;
        expect(shell.tiles[left]!.pixels, pixelsOf(4));
        expect(shell.tiles[right]!.pixels, pixelsOf(5));
      });

      test('🚨a tile read before the write lands reads the bytes in hand — '
          'none of them on disk yet', () async {
        final shell = itsShell();
        String? written;
        ScratchFile.debugWritten = (path) {
          written = path;
          File(path).renameSync('$path.aside');
        };
        addTearDown(() => ScratchFile.debugWritten = null);

        drawOn(shell, 9);
        engine.slots = false;

        final held = written;
        expect(held, isNotNull, reason: '⛔premise: written');
        expect(File(held!).existsSync(), isFalse, reason: '⛔premise');
        expect(shell.tiles[left]!.pixels, pixelsOf(4));
        expect(shell.tiles[right]!.pixels, pixelsOf(5));

        File('$held.aside').renameSync(held);
        await store.drainTiering();
        expect(
          shell.tiles[left]!.pixels,
          pixelsOf(4),
          reason: 'read where it landed',
        );
      });

      test('🚨refused by the room, the tiles that wait in it are handed its '
          'bytes as it lands — the engine holding none of them by then — and '
          'nothing is held on', () async {
        final shell = itsShell();
        refuseTheRoom();

        drawOn(shell, 9);
        expect(store.keptBytesHeldOn, 1, reason: '⛔premise: on its way');
        engine.slots = false;
        await store.drainTiering();

        expect(store.keptBytesHeldOn, 0);
        expect(store.coldBakedBytes, 0);
        expect(shell.tiles[left]!.hasItsBytesHere, isTrue);
        expect(shell.tiles[right]!.hasItsBytesHere, isTrue);
        expect(shell.tiles[left]!.pixels, pixelsOf(4));
        expect(shell.tiles[right]!.pixels, pixelsOf(5));
      });

      test('let go before its write lands, its file goes as it lands',
          () async {
        final shell = itsShell();
        final room = await filesInTheRoom();
        debugWorkersRunHere = false;
        addTearDown(() => debugWorkersRunHere = true);

        drawOn(shell, 9);
        waitsNoMore(shell.tiles[left]!);
        waitsNoMore(shell.tiles[right]!);
        store.letGoOfBytesTheEngineHolds();
        expect(store.keptBytesHeldOn, 0, reason: '⛔premise: let go');
        await store.drainTiering();
        await ScratchFile.lettingGo;

        expect(await filesInTheRoom(), room);
        expect(store.coldBakedBytes, 0);
      });
    });
  });

  group('a cel parked in the run\'s room', () {
    late String park;

    setUp(() {
      parkCold(store, {f: cel(4, 5)});
      park = store.bakedSnapshotForSave().cold[f]!.filePath;
      expect(File(park).existsSync(), isTrue, reason: '⛔premise: parked');
    });

    test('🚨drawn on, its park is held on as it lies: no file written, '
        'none read, and the park the cel\'s no more', () async {
      final shell = itsShell();
      final room = await filesInTheRoom();
      final held = store.coldBakedBytes;

      drawOn(shell, 9);
      await ScratchFile.lettingGo;

      expect(store.isCelParked(f), isFalse);
      expect(store.keptBytesHeldOn, 1);
      expect(await filesInTheRoom(), room);
      expect(store.coldBakedBytes, held);
      expect(File(park).existsSync(), isTrue);
      expect(engine.reads, 0);
      engine.slots = false;
      expect(shell.tiles[left]!.pixels, pixelsOf(4));
    });

    test('🚨and goes with the last tile that waits for it', () async {
      final shell = itsShell();
      drawOn(shell, 9);

      waitsNoMore(shell.tiles[right]!);
      store.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;
      expect(File(park).existsSync(), isTrue, reason: 'one waits still');

      waitsNoMore(shell.tiles[left]!);
      store.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;

      expect(store.keptBytesHeldOn, 0);
      expect(store.coldBakedBytes, 0);
      expect(File(park).existsSync(), isFalse);
    });

    test('a hand going down on it asks for nothing: its park is held on '
        'as it lies', () async {
      itsShell();
      final room = await filesInTheRoom();
      final held = store.coldBakedBytes;

      await store.holdOnAhead(f);
      await ScratchFile.lettingGo;

      expect(await filesInTheRoom(), room);
      expect(store.coldBakedBytes, held);
    });

    test('laid on another canvas where it is not hot, the park it was '
        'stays for the tiles that wait in it', () async {
      final shell = itsShell();
      final waiting = shell.tiles[left]!;
      cooled();

      store.resizeBakedSurfaces(
        const CanvasSize(
          width: defaultCelTileSize ~/ 2,
          height: defaultCelTileSize,
        ),
        cutId: const CutId('c'),
      );
      await ScratchFile.lettingGo;

      expect(File(park).existsSync(), isTrue);
      expect(store.keptBytesHeldOn, 1);
      expect(waiting.pixels, pixelsOf(4));
    });

    test('a park whose file is gone from the room holds nothing: the '
        'bytes come where the engine holds them', () async {
      final shell = itsShell();
      File(park).deleteSync();

      drawOn(shell, 9);

      expect(store.keptBytesHeldOn, 0);
      expect(shell.tiles[left]!.hasItsBytesHere, isTrue);
      expect(shell.tiles[left]!.pixels, pixelsOf(4));
    });

    /// What it was is held by another program, as a virus scan holds a
    /// file of the run's room. Answers how to let go.
    void Function() held() {
      final letGo = holdUnread(park);
      var let = false;
      void once() {
        if (!let) {
          let = true;
          letGo();
        }
      }

      addTearDown(once);
      return once;
    }

    /// The engine holds no slot of any tile from here.
    void slotsGone() => engine
      ..whole = false
      ..slots = false;

    test('🚨drawn on, a tile the edit left that would not read tells the cel '
        'unread — its reading anew takes it back', () async {
      final drawn = drawOn(itsShell(), 9);
      slotsGone();
      final letGo = held();

      expect(
        () => drawn.tiles[left]!.pixels,
        throwsA(isA<CelUnreadableNow>()),
      );
      // ⛔Mutation: thrown and told nowhere → the canvas blank with no word
      // of it, and nothing that reads the cel again (검증/서피스 12-23).
      expect(store.celsRefusedThisMoment, [f]);
      expect(
        store.unreadNow(f),
        isA<CelUnreadableNow>()
            .having((unread) => unread.why, 'why', CelReadMiss.busy)
            .having((unread) => unread.keptIn, 'in', CelKeptIn.runsRoom),
      );
      expect(await store.readAgain(f), isFalse);
      expect(store.celsRefusedThisMoment, [f], reason: 'held still');

      letGo();
      expect(await store.readAgain(f), isTrue);
      expect(store.celsRefusedThisMoment, isEmpty);
      expect(store.readsAgainOf(f), 1);
    }, skip: nothingIsHeldHere);

    test('🚨so does one whose bytes there are no cel\'s any more', () async {
      final drawn = drawOn(itsShell(), 9);
      slotsGone();
      final whole = File(park).readAsBytesSync();
      for (final torn in [
        Uint8List.fromList(whole)..fillRange(0, 16, 0xEE),
        Uint8List.fromList(whole)
          ..fillRange(whole.length ~/ 2, whole.length, 0),
      ]) {
        File(park).writeAsBytesSync(torn);

        // ⛔Mutation: the decoder's own error let out → no reader of a cel
        // catches it.
        expect(
          () => drawn.tiles[left]!.pixels,
          throwsA(isA<CelUnreadableNow>()),
        );
        expect(store.celsRefusedThisMoment, [f]);
        expect(await store.readAgain(f), isFalse);
      }

      File(park).writeAsBytesSync(whole);
      expect(await store.readAgain(f), isTrue);
      expect(drawn.tiles[left]!.pixels, pixelsOf(4));
    });

    test('one that reads by itself is told unread no more', () {
      final drawn = drawOn(itsShell(), 9);
      slotsGone();
      final letGo = held();
      expect(
        () => drawn.tiles[left]!.pixels,
        throwsA(isA<CelUnreadableNow>()),
      );
      expect(store.isRefusedThisMoment(f), isTrue, reason: '⛔premise');

      letGo();
      expect(drawn.tiles[left]!.pixels, pixelsOf(4));
      expect(store.isRefusedThisMoment(f), isFalse);
    }, skip: nothingIsHeldHere);

    test('a tile a step back holds that would not read tells nothing of a '
        'cel the engine holds whole', () {
      final shell = itsShell();
      drawOn(shell, 9);
      engine.slots = false;
      held();

      expect(
        () => shell.tiles[right]!.pixels,
        throwsA(isA<CelUnreadableNow>()),
      );
      expect(store.celsRefusedThisMoment, isEmpty);
    }, skip: nothingIsHeldHere);

    /// The cel pasted under a name of its own as it stands ([itsShell]):
    /// the very picture, its tiles the cel's.
    BitmapSurface pastedAs(BrushFrameKey under) {
      store.storeCopiedPicture(under, (
        surface: itsShell(),
        notAsSaved: false,
      ), source: f);
      final pasted = store.hotBakedSurfaceOrNull(under)!;
      expect(store.isCelParked(under), isFalse, reason: '⛔premise: its own');
      return pasted;
    }

    test('🚨pasted, the bytes it was kept as would not read: the cel pasted '
        'is told unread too, and its reading anew takes it back', () async {
      final g = named('g');
      final pasted = pastedAs(g);
      slotsGone();
      final letGo = held();

      expect(
        () => pasted.tiles[left]!.pixels,
        throwsA(isA<CelUnreadableNow>()),
      );
      // ⛔Mutation: told of the cel the bytes are kept as alone → the frame
      // the pasted one stands on blank for good (검증/서피스 12-23).
      expect(store.celsRefusedThisMoment, unorderedEquals([f, g]));
      expect(store.unreadNow(g).why, CelReadMiss.busy);
      expect(await store.readAgain(g), isFalse);

      letGo();
      expect(await store.readAgain(g), isTrue);
      expect(store.isRefusedThisMoment(g), isFalse);
    }, skip: nothingIsHeldHere);

    test('the cel pasted reads by itself: neither is told unread', () {
      final pasted = pastedAs(named('g'));
      slotsGone();
      final letGo = held();
      expect(
        () => pasted.tiles[left]!.pixels,
        throwsA(isA<CelUnreadableNow>()),
      );
      expect(store.celsRefusedThisMoment, hasLength(2), reason: '⛔premise');

      letGo();
      expect(pasted.tiles[left]!.pixels, pixelsOf(4));
      expect(store.celsRefusedThisMoment, isEmpty);
    }, skip: nothingIsHeldHere);

    test('🚨the bytes it was pasted with kept nowhere any more, the cel '
        'pasted is told unread, gone', () async {
      final g = named('g');
      final pasted = pastedAs(g);
      slotsGone();
      // Its file gone from the room, the cel it was pasted of moves on with
      // nothing to hold on.
      File(park).deleteSync();
      store.storeBakedSurface(f, cel(1, 1));
      expect(store.keptBytesHeldOn, 0, reason: '⛔premise');

      expect(
        () => pasted.tiles[left]!.pixels,
        throwsA(
          isA<CelUnreadableNow>().having(
            (miss) => miss.why,
            'why',
            CelReadMiss.gone,
          ),
        ),
      );
      // ⛔Mutation: thrown and told nowhere → the canvas blank with no word
      // of it.
      expect(store.celsRefusedThisMoment, [g]);
      expect(store.unreadNow(g).why, CelReadMiss.gone);
      expect(store.unreadNow(g).keptIn, CelKeptIn.runsRoom);
      expect(await store.readAgain(g), isFalse);

      store.storeBakedSurface(g, cel(2, 2));
      expect(store.celsRefusedThisMoment, isEmpty, reason: 'drawn anew');
    });

    test('the cel it was pasted of gone, the cel pasted is told unread '
        'alone', () {
      final g = named('g');
      final pasted = pastedAs(g);
      store.storeBakedSurface(f, BitmapSurface(canvasSize: canvasSize));
      expect(store.hotBakedSurfaceOrNull(f), isNull, reason: '⛔premise');
      slotsGone();
      held();

      expect(
        () => pasted.tiles[left]!.pixels,
        throwsA(isA<CelUnreadableNow>()),
      );
      expect(store.celsRefusedThisMoment, [g]);
    }, skip: nothingIsHeldHere);
  });
}
