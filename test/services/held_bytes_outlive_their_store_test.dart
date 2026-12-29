import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/on_a_worker.dart';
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
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/compress_in_worker.dart';
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:anicel/src/services/persistence/scratch_file.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';

import '../helpers/a_picture_kept_nowhere.dart';
import '../helpers/a_room_that_refuses.dart';
import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/files_written_under.dart';
import '../helpers/shells_with_no_bytes.dart';

/// 🚨THE BYTES A TILE WAITS IN STAY TILL THE LAST SUCH TILE GOES, NOT TILL
/// ITS STORE DOES (`BrushFrameStore._letGoOfEveryCel`; card a-cel-pasted-
/// into-another-project-loses-its-picture-once-its-source-closes, 공통
/// 2026-12-23): a picture is handed on by its surface — a paste into
/// another project, what the clipboard holds —, and the tiles of a kept
/// cel's shell hold no byte. ↩️The store cleared what they read as its
/// project closed: the picture was nowhere once the engine let its slots
/// go, and every save of the project it was pasted in threw.
///
/// ⛔Asked of the TILE, never of who holds it: the project it was pasted
/// in, that one's undo, a clipboard are one case here — a surface somebody
/// has. ⚠️And of the tiles a copy took alone
/// (`BrushFrameStore.pictureForACopy`): of a project nothing was copied of,
/// a close holds nothing on.
void main() {
  const canvasSize = CanvasSize(
    width: 2 * defaultCelTileSize,
    height: defaultCelTileSize,
  );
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
    final pixels = Uint8List(BitmapTile.bytesFor(defaultCelTileSize));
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
  late BrushFrameStore source;
  late BrushFrameStore other;

  setUp(() {
    engine = ShellsWithNoBytes();
    source = BrushFrameStore(shells: engine);
    other = BrushFrameStore(shells: engine);
  });

  /// [source]'s cel as its shell, no byte of it here: what a copy of it
  /// takes.
  BitmapSurface copied() {
    expect(source.bakedSurfaceOrNone(f), isNotNull, reason: '⛔premise');
    source.letGoOfBytesTheEngineHolds();
    final shell = source.pictureForACopy(f)!.surface;
    expect(shell.keptTileBytes, 0, reason: '⛔premise: a shell');
    return shell;
  }

  /// The engine holds no slot of any tile from here.
  void slotsGone() => engine
    ..whole = false
    ..slots = false;

  void readsWhole(BitmapSurface surface) {
    expect(surface.tiles[left]!.pixels, pixelsOf(4));
    expect(surface.tiles[right]!.pixels, pixelsOf(5));
  }

  void waitsNoMore(BitmapTile tile) =>
      tile.readPixels((_, pixels) => tile.keepBytesHere(pixels));

  /// How many files lie in the run's room, once what was let go is gone: a
  /// file the test before had let go of was counted, and went before the
  /// next count (2026-12-27, a disk under load).
  Future<int> filesInTheRoom() async {
    await ScratchFile.lettingGo;
    return filesWrittenUnder(Directory(SessionScratch.stagedFolder())).length;
  }

  /// Every file of the run's room gone from its name, as a volume that
  /// blinked leaves it — and back, by what this answers.
  void Function() theRoomAway() {
    final room = SessionScratch.stagedFolder();
    final away = [
      for (final name in filesWrittenUnder(Directory(room)))
        (
          path: '$room/$name',
          away: File('$room/$name').renameSync('$room/$name.away'),
        ),
    ];
    void back() {
      for (final (:path, :away) in away) {
        if (away.existsSync()) {
          away.renameSync(path);
        }
      }
    }

    addTearDown(back);
    return back;
  }

  test('🚨pasted into another project, the one it came of open still: both '
      'are told unread, and neither once a tile of either reads', () {
    final g = named('g');
    parkCold(source, {f: cel(4, 5)});
    other.storeBakedSurface(g, copied());
    slotsGone();
    final back = theRoomAway();
    final pasted = other.hotBakedSurfaceOrNull(g)!;

    expect(() => pasted.tiles[left]!.pixels, throwsA(isA<CelUnreadableNow>()));
    expect(source.celsRefusedThisMoment, [f]);
    expect(other.celsRefusedThisMoment, [g]);

    back();
    readsWhole(pasted);
    expect(source.celsRefusedThisMoment, isEmpty);
    expect(other.celsRefusedThisMoment, isEmpty);
  });

  /// What every way of keeping the cel answers alike.
  void whicheverKeepsIt(void Function() keep) {
    setUp(keep);

    test('🚨pasted into another project, the cel reads once the one it came '
        'of is closed', () async {
      other.storeBakedSurface(named('g'), copied());

      source.dispose();
      await source.drainTiering();
      slotsGone();

      readsWhole(other.hotBakedSurfaceOrNull(named('g'))!);
    });

    test('🚨pasted into another project, the one it came of closed and the '
        'room away a moment: it is told unread there, and no more once it '
        'reads', () async {
      final g = named('g');
      other.storeBakedSurface(g, copied());
      source.dispose();
      await source.drainTiering();
      slotsGone();
      final back = theRoomAway();
      final pasted = other.hotBakedSurfaceOrNull(g)!;

      expect(
        () => pasted.tiles[left]!.pixels,
        throwsA(isA<CelUnreadableNow>()),
      );
      // ⛔Mutation: told of the store's own cels alone → the frame it stands
      // on blank with no word, and nothing that reads it again.
      expect(other.celsRefusedThisMoment, [g]);
      expect(other.unreadNow(g).why, CelReadMiss.gone);
      expect(other.unreadNow(g).keptIn, CelKeptIn.runsRoom);
      expect(await other.readAgain(g), isFalse);

      back();
      expect(await other.readAgain(g), isTrue);
      expect(other.celsRefusedThisMoment, isEmpty);
      readsWhole(pasted);
    });

    test('🚨held by a clipboard alone, it reads once every cel of its store '
        'was let go of for another project\'s', () async {
      final clipboards = copied();

      parkCold(source, const {});
      await source.drainTiering();
      slotsGone();

      readsWhole(clipboards);
    });

    test('🚨drawn over since it was copied, what the copy took reads once '
        'the project is closed', () async {
      final before = copied();
      source.storeBakedSurface(
        f,
        before.copyWith(tiles: {left: before.tiles[left]!, right: inked(9)}),
      );
      expect(source.keptBytesHeldOn, 1, reason: '⛔premise');

      source.dispose();
      await source.drainTiering();
      slotsGone();

      readsWhole(before);
    });

    // 검증/서피스 2026-12-23, the 1114 app: pasted, a stroke on it, saved,
    // the source closed, forty drawings looked at, Ctrl+Z — the stroke
    // stayed on the screen, the cel shown anew was empty paper and no save
    // went through. What the step holds is the tiles from before the
    // stroke, which the project's own file never had.
    test('🚨drawn on where it was pasted and saved, the one it came of '
        'closed: stepped back to before the stroke, it reads', () async {
      final g = named('g');
      final beforeTheStroke = copied();
      other.storeBakedSurface(g, beforeTheStroke);
      other.storeBakedSurface(
        g,
        beforeTheStroke.copyWith(
          tiles: {left: inked(9), right: beforeTheStroke.tiles[right]!},
        ),
      );
      keepAsASaveDoes(other, {g: cel(9, 5)});
      source.dispose();
      await source.drainTiering();
      slotsGone();

      other.storeBakedSurface(g, beforeTheStroke);
      readsWhole(other.hotBakedSurfaceOrNull(g)!);
      // And as a save writes it.
      final blob = await blobPressedOnAWorker(g, beforeTheStroke);
      readsWhole(blob.toSurface());
    });

    test('🚨saved where it was pasted, the one it came of closed: laid anew '
        'it is read of its own file', () async {
      final g = named('g');
      final pasted = copied();
      other.storeBakedSurface(g, pasted);
      keepAsASaveDoes(other, {g: cel(4, 5)});
      source.dispose();
      await source.drainTiering();
      slotsGone();

      await other.thawAhead(g, canvasSize: canvasSize);

      final laid = other.hotBakedSurfaceOrNull(g)!;
      expect(laid, isNot(same(pasted)));
      readsWhole(laid);
    });

    test('🚨of one no copy took nothing is held on, its tiles alive or not',
        () async {
      source.bakedSurfaceOrNone(f);
      source.letGoOfBytesTheEngineHolds();
      final own = source.hotBakedSurfaceOrNull(f)!;
      expect(own.keptTileBytes, 0, reason: '⛔premise: a shell, held here');
      final room = await filesInTheRoom();
      final parks = source.bakedSnapshotForSave().cold.length;

      source.dispose();
      expect(source.keptBytesHeldOn, 0);
      await source.drainTiering();

      expect(await filesInTheRoom(), room - parks, reason: 'its park too');
      expect(own.tiles, hasLength(2), reason: 'alive till here');
    });

    test('🚨nor what an edit held on for tiles no copy took: it goes at the '
        'rest after, the tiles alive or not', () async {
      source.bakedSurfaceOrNone(f);
      source.letGoOfBytesTheEngineHolds();
      final own = source.hotBakedSurfaceOrNull(f)!;
      source.storeBakedSurface(
        f,
        own.copyWith(tiles: {left: own.tiles[left]!, right: inked(9)}),
      );
      expect(source.keptBytesHeldOn, 1, reason: '⛔premise');

      source.dispose();
      await source.drainTiering();
      other.letGoOfBytesTheEngineHolds();

      expect(source.keptBytesHeldOn, 0);
      expect(own.tiles, hasLength(2), reason: 'alive till here');
    });

    test('and the room lets go of it with the last tile that waits, as a '
        'store still open rests', () async {
      final pasted = copied();
      source.dispose();
      await source.drainTiering();
      final room = await filesInTheRoom();
      expect(room, isPositive, reason: '⛔premise: held in the room');

      waitsNoMore(pasted.tiles[left]!);
      other.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;
      expect(await filesInTheRoom(), room, reason: 'one waits still');

      waitsNoMore(pasted.tiles[right]!);
      other.letGoOfBytesTheEngineHolds();
      await ScratchFile.lettingGo;
      expect(await filesInTheRoom(), room - 1);
      expect(source.keptBytesHeldOn, 0);
      expect(source.coldBakedBytes, 0);
    });

    // 저장 2026-12-24, the Surface: four cuts pasted, their source closed,
    // the project they were pasted in saved — 144 MB in the run's room till
    // the app was closed (card the-bytes-held-for-a-pasted-cel-are-let-go-
    // late).
    group('once the cel pasted of it is kept', () {
      final g = named('g');
      late int empty;
      late BitmapSurface pasted;

      setUp(() async {
        empty = await filesInTheRoom();
        pasted = copied();
        other.storeBakedSurface(g, pasted);
      });

      Future<void> sourceClosed() async {
        source.dispose();
        await source.drainTiering();
      }

      Future<void> rested() async {
        final asked = engine.restsAsked;
        expect(asked, isPositive, reason: 'nothing else would bring one');
        other.letGoOfBytesTheEngineHolds();
        await ScratchFile.lettingGo;
      }

      Future<void> nothingIsHeldFor() async {
        expect(source.keptBytesHeldOn, 0);
        expect(await filesInTheRoom(), lessThanOrEqualTo(empty));
        slotsGone();
        readsWhole(pasted);
      }

      test('🚨saved after its source was closed, the room lets go of it and '
          'its tiles read its own file', () async {
        await sourceClosed();
        await rested();
        expect(source.keptBytesHeldOn, 1, reason: '⛔premise: not saved yet');

        engine.restsAsked = 0;
        keepAsASaveDoes(other, {g: cel(4, 5)});
        await rested();

        await nothingIsHeldFor();
      });

      test('🚨saved before its source is closed, likewise', () async {
        keepAsASaveDoes(other, {g: cel(4, 5)});
        engine.restsAsked = 0;
        await sourceClosed();
        await rested();

        await nothingIsHeldFor();
      });

      test('🚨drawn on after, what its tiles read is held on by its own '
          'store: the picture and the step back over it', () async {
        await sourceClosed();
        keepAsASaveDoes(other, {g: cel(4, 5)});
        await rested();
        expect(source.keptBytesHeldOn, 0, reason: '⛔premise');

        other.storeBakedSurface(
          g,
          pasted.copyWith(
            tiles: {left: inked(9), right: pasted.tiles[right]!},
          ),
        );
        await other.drainTiering();
        slotsGone();

        final now = other.hotBakedSurfaceOrNull(g)!;
        expect(now.tiles[left]!.pixels, pixelsOf(9));
        expect(now.tiles[right]!.pixels, pixelsOf(5));
        readsWhole(pasted);
      });

      test('🚨its own project closed after, a clipboard\'s picture reads '
          'still', () async {
        await sourceClosed();
        keepAsASaveDoes(other, {g: cel(4, 5)});
        await rested();

        other.dispose();
        await other.drainTiering();
        slotsGone();

        readsWhole(pasted);
      });

      for (final drawnLast in [true, false]) {
        test('🚨pasted twice and one drawn on, the other is what keeps it — '
            'the one drawn on the ${drawnLast ? 'last' : 'first'} used',
            () async {
          final h = named('h');
          await sourceClosed();
          other.storeBakedSurface(h, pasted);
          other.storeBakedSurface(
            g,
            pasted.copyWith(
              tiles: {left: pasted.tiles[left]!, right: inked(9)},
            ),
          );
          if (!drawnLast) {
            other.storeBakedSurface(h, pasted);
          }
          keepAsASaveDoes(other, {g: cel(4, 9), h: cel(4, 5)});
          await rested();

          await nothingIsHeldFor();
        });
      }

      test('🚨the cel cooled, the shell the looks have of it is what keeps it '
          'once no step back does', () async {
        await sourceClosed();
        other.storeBakedSurface(
          g,
          pasted.copyWith(tiles: {left: inked(9), right: pasted.tiles[right]!}),
        );
        keepAsASaveDoes(other, {g: cel(9, 5)});
        await rested();
        // Newer, with bytes here: the newest never cools.
        other.storeBakedSurface(named('newer'), cel(1, 1));
        other.hotCelByteBudget = 0;
        other.coolToBudget();
        await other.drainCooling();
        expect(other.shells, hasLength(1), reason: '⛔premise: cooled');
        expect(source.keptBytesHeldOn, 1, reason: '⛔premise: a step back');

        waitsNoMore(pasted.tiles[left]!);
        await rested();

        await nothingIsHeldFor();
      });

      test('⛔not while a tile of it waits that no kept cel shows', () async {
        await sourceClosed();
        other.storeBakedSurface(
          g,
          pasted.copyWith(tiles: {left: inked(9), right: pasted.tiles[right]!}),
        );
        keepAsASaveDoes(other, {g: cel(9, 5)});
        await rested();

        expect(source.keptBytesHeldOn, 1);
        slotsGone();
        readsWhole(pasted);
      });

      test('⛔nor by a cel kept at another size', () async {
        const wider = CanvasSize(
          width: 3 * defaultCelTileSize,
          height: defaultCelTileSize,
        );
        await sourceClosed();
        other.storeBakedSurface(g, pasted.copyWith(canvasSize: wider));
        keepAsASaveDoes(other, {g: cel(4, 5).copyWith(canvasSize: wider)});
        await rested();

        expect(source.keptBytesHeldOn, 1);
        slotsGone();
        readsWhole(pasted);
      });
    });
  }

  // What a paste saved is safe by in a build that holds nothing on: the
  // cel's own file, asked once the engine lets its slots go.
  test('🚨a cel its own project keeps is read as that keeps it once its slots '
      'went, whatever its tiles were made to read', () async {
    parkCold(source, {f: cel(4, 5)});
    source.bakedSurfaceOrNone(f);
    source.letGoOfBytesTheEngineHolds();
    final g = named('g');
    // Past the door a copy goes by: nothing is held on for these tiles.
    other.storeBakedSurface(g, source.bakedSurfaceOrNone(f)!);
    keepAsASaveDoes(other, {g: cel(4, 5)});
    source.dispose();
    slotsGone();
    expect(
      () => other.hotBakedSurfaceOrNull(g)!.tiles[left]!.pixels,
      throwsKeptNowhere,
      reason: '⛔premise: what they read is gone',
    );

    await other.thawAhead(g, canvasSize: canvasSize);

    readsWhole(other.hotBakedSurfaceOrNull(g)!);
  });

  group('a cel parked in the run\'s room', () {
    whicheverKeepsIt(() => parkCold(source, {f: cel(4, 5)}));

    test('is held on as it lies: no file written, and none gone', () async {
      final pasted = copied();
      final park = source.bakedSnapshotForSave().cold[f]!;
      final room = await filesInTheRoom();

      source.dispose();
      await ScratchFile.lettingGo;

      expect(await filesInTheRoom(), room);
      expect(File(park.filePath).existsSync(), isTrue);
      expect(source.coldBakedBytes, park.length);
      readsWhole(pasted);
    });

    test('🚨opened again at once, a project of the very same cel keeps its '
        'own file while the closed one\'s goes', () async {
      final closed = source.bakedSnapshotForSave().cold[f]!;

      source.dispose();
      parkCold(other, {f: cel(4, 5)});
      await ScratchFile.lettingGo;

      expect(File(closed.filePath).existsSync(), isFalse);
      expect(other.isCelCold(f), isTrue, reason: '⛔premise: read below');
      readsWhole(other.bakedSurfaceOrNone(f)!);
    });

    // 🚨Card a-closed-projects-parked-cels-stay-on-the-disk-till-the-app-ends
    // (2026-12-27): only an edit let a park's file go, never a close.
    test('🚨its file goes as its project closes, one two cels keep too — and '
        'the one a copy waits in alone stays', () async {
      final g = named('g');
      final h = named('h');
      parkCold(source, {f: cel(4, 5), g: cel(6, 7)});
      source.copyCel(g, h);
      final parks = source.bakedSnapshotForSave().cold;
      expect(parks[h], same(parks[g]), reason: '⛔premise: one file of two');
      final pasted = copied();

      source.dispose();
      await source.drainTiering();
      await ScratchFile.lettingGo;

      expect(File(parks[g]!.filePath).existsSync(), isFalse);
      expect(File(parks[f]!.filePath).existsSync(), isTrue);
      expect(source.coldBakedBytes, parks[f]!.length);
      slotsGone();
      readsWhole(pasted);
    });
  });

  group('a cel the saved file keeps', () {
    late AnicelCelFileRef kept;

    whicheverKeepsIt(() => kept = keepInAFile(source, {f: cel(4, 5)})[f]!);

    test('🚨its file gone after, it reads: its bytes were brought out of it',
        () async {
      final pasted = copied();
      source.dispose();
      // As its session lets go of its file, once its stores are closed.
      OpenProjectFile.instance.releaseFor(kept.filePath);
      await source.drainTiering();
      File(kept.filePath).deleteSync();
      slotsGone();

      readsWhole(pasted);
      expect(BrushFrameStore.comingOutOf(kept.filePath), isNull);
    });

    test('🚨read before they are out of it, it reads the file — who writes '
        'that file is told to wait', () async {
      debugWorkersRunHere = false;
      addTearDown(() => debugWorkersRunHere = true);
      final pasted = copied();
      source.dispose();
      slotsGone();

      final comingOut = BrushFrameStore.comingOutOf(kept.filePath);
      expect(comingOut, isNotNull);
      expect(BrushFrameStore.comingOutOf('${kept.filePath}.other'), isNull);
      readsWhole(pasted);

      await comingOut;
      File(kept.filePath).writeAsBytesSync(Uint8List(kept.length));
      readsWhole(pasted);
      expect(BrushFrameStore.comingOutOf(kept.filePath), isNull);
    });

    test('🚨an archive to go stays till they are out of it', () async {
      debugWorkersRunHere = false;
      addTearDown(() => debugWorkersRunHere = true);
      final pasted = copied();
      source.dispose();
      OpenProjectFile.instance.releaseFor(kept.filePath);

      AnicelFileService.retireWhenUnread(kept.filePath, const []);
      expect(File(kept.filePath).existsSync(), isTrue);
      await source.drainTiering();
      AnicelFileService.retireWhenUnread(kept.filePath, const []);
      expect(File(kept.filePath).existsSync(), isFalse);

      slotsGone();
      readsWhole(pasted);
    });

    test('🚨the file cut short before they are out of it, its tiles are '
        'handed what the engine holds', () async {
      debugWorkersRunHere = false;
      addTearDown(() => debugWorkersRunHere = true);
      final pasted = copied();
      source.dispose();
      OpenProjectFile.instance.releaseFor(kept.filePath);
      File(kept.filePath).writeAsBytesSync(Uint8List(kept.length ~/ 2));
      await source.drainTiering();
      slotsGone();

      readsWhole(pasted);
    });

    test('🚨one whose tiles are gone by its turn is not brought, and leaves '
        'no file', () async {
      final room = await filesInTheRoom();
      debugWorkersRunHere = false;
      addTearDown(() => debugWorkersRunHere = true);
      keepInAFile(source, {f: cel(4, 5), named('g'): cel(6, 7)});
      final first = copied();
      source.bakedSurfaceOrNone(named('g'));
      source.letGoOfBytesTheEngineHolds();
      final second = source.pictureForACopy(named('g'))!.surface;
      expect(second.keptTileBytes, 0, reason: '⛔premise: a shell');

      source.dispose();
      expect(source.keptBytesHeldOn, 2, reason: '⛔premise');
      waitsNoMore(second.tiles[left]!);
      waitsNoMore(second.tiles[right]!);
      await source.drainTiering();
      await ScratchFile.lettingGo;

      expect(await filesInTheRoom(), room + 1);
      expect(source.keptBytesHeldOn, 1);
      slotsGone();
      readsWhole(first);
    });

    test('🚨the room refusing it, its tiles are handed their bytes',
        () async {
      final pasted = copied();
      refuseTheRoom();
      slotsGone();

      source.dispose();
      await source.drainTiering();

      expect(pasted.tiles[left]!.hasItsBytesHere, isTrue);
      expect(pasted.tiles[right]!.hasItsBytesHere, isTrue);
      readsWhole(pasted);
      expect(source.keptBytesHeldOn, 0);
    });

    test('🚨looked at and copied by no one, nothing is on its way out of its '
        'file: who writes it waits for nothing', () {
      debugWorkersRunHere = false;
      addTearDown(() => debugWorkersRunHere = true);
      source.bakedSurfaceOrNone(f);
      source.letGoOfBytesTheEngineHolds();
      final own = source.hotBakedSurfaceOrNull(f)!;

      source.dispose();

      expect(BrushFrameStore.comingOutOf(kept.filePath), isNull);
      expect(own.tiles, hasLength(2), reason: 'alive till here');
    });
  });
}
