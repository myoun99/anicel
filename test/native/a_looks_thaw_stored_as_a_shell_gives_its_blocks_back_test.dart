import 'dart:ffi';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/drawing_engines.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/native/tile_blocks.dart';
import 'package:anicel/src/native/tiles_stood_on.dart';
import 'package:anicel/src/services/cel_shells.dart';

import '../helpers/the_apps_engine_let_go.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🚨Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
/// (관제 2026-12-03, D′): a look's thaw is stored on the engine as its
/// shell ([EngineTileLedger.shellsOfLaid]) — the bytes of each tile a
/// worker laid handed back to the asker once the engine's copy has read
/// them, and adopted by no tile. When a look's thaw goes there is the
/// store's (a_looks_thaw_is_handed_as_its_shell_test.dart); when the bytes
/// it was inflated into go, `LaidInPlace`'s
/// (a_looks_thaw_is_laid_where_it_was_inflated_test.dart).
void main() {
  // A cel by the name a painter gives one.
  const a = (3, 1);
  final canvasSize = CanvasSize(width: 2 * gpuTileSide, height: gpuTileSide);
  final left = TileCoord(x: 0, y: 0);
  final right = TileCoord(x: 1, y: 0);

  /// A block a worker laid, every byte [value].
  Pointer<Uint8> aBlockOf(int value) {
    final block = TileBlocks.alloc(gpuTileBytes);
    block.asTypedList(gpuTileBytes).fillRange(0, gpuTileBytes, value);
    return block;
  }

  LaidBlockAt laidAt(TileCoord at, Pointer<Uint8> block) =>
      (at: at, address: block.address, hasInk: true);

  BitmapTile aTileOf(int value) => BitmapTile.written(
    size: gpuTileSide,
    write: (pixels) => pixels.fillRange(0, gpuTileBytes, value),
  );

  /// The cel [values] are the tiles of, as its kept bytes hold it.
  BitmapSurface aCelOf(int leftValue, int rightValue) => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: gpuTileSide,
    tiles: {left: aTileOf(leftValue), right: aTileOf(rightValue)},
  );

  BitmapSurface neverReadAgain() =>
      fail('a shell whose slots stand reads nothing again');

  void unheard() {}

  /// The blocks the engine's copy has read, given back.
  void givenBack(List<int> addresses) {
    for (final address in addresses) {
      TileBlocks.free(Pointer.fromAddress(address));
    }
  }

  test('🚨the bytes of each tile stored are handed back once the engine\'s '
      'copy has read them — not before —, and its shell\'s tile reads its '
      'slot — nothing again', () async {
    final ledger = EngineTileLedger(appGpuEngine);
    final seven = aBlockOf(7);
    final nine = aBlockOf(9);
    final told = <int>[];

    final stored = ledger.shellsOfLaid(
      (
        tileSize: gpuTileSide,
        tiles: [laidAt(left, seven), laidAt(right, nine)],
        copied: (addresses) {
          told.addAll(addresses);
          // Spoiled as they are handed back: a tile that read them after
          // would read this.
          for (final address in addresses) {
            Pointer<Uint8>.fromAddress(
              address,
            ).asTypedList(gpuTileBytes).fillRange(0, gpuTileBytes, 0xDD);
          }
          givenBack(addresses);
        },
      ),
      cel: a,
      readAgain: neverReadAgain,
      lost: unheard,
    );

    expect(told, isEmpty, reason: 'the copy is the engine thread\'s');
    expect(stored.keys, unorderedEquals([seven.address, nine.address]));
    for (final tile in stored.values) {
      expect(ledger.slotOf(tile), isNotNull);
      expect(tile.isOnEngine, isTrue);
      expect(tile.hasItsBytesHere, isFalse, reason: 'no byte of it here');
    }
    await appGpuEngine.done();
    await pumpEventQueue();
    expect(told, unorderedEquals([seven.address, nine.address]));
    expect(stored[seven.address]!.pixels, everyElement(7));
    expect(stored[nine.address]!.pixels, everyElement(9));
  });

  test('🚨a slot of its shell a full pool lets go is told, once, and its '
      'tile reads the cel\'s kept bytes again', () async {
    // A batch of two: the two oldest slots no hold has go, the rest of the
    // page standing.
    final ledger = EngineTileLedger(
      appGpuEngine,
      byteBudget: 0,
      roomBatch: 2,
    );
    final seven = aBlockOf(7);
    var told = 0;
    var readsAgain = 0;
    final [shell] = ledger
        .shellsOfLaid(
          (
            tileSize: gpuTileSide,
            tiles: [laidAt(left, seven), laidAt(right, aBlockOf(9))],
            copied: givenBack,
          ),
          cel: a,
          readAgain: () {
            readsAgain += 1;
            return aCelOf(7, 9);
          },
          lost: () => told += 1,
        )
        .entries
        .where((stored) => stored.key == seven.address)
        .map((stored) => stored.value)
        .toList();
    await appGpuEngine.done();
    // The rest of its page, so the next store finds the pool full.
    final slots = ledger.pool.bytes ~/ gpuTileBytes;
    final rest = [for (var n = 2; n < slots; n++) aTileOfItsOwn()];
    ledger.held((hold) => hold.slotsOf(a, rest));
    expect(told, 0, reason: '⛔premise');

    ledger.held((hold) => hold.slotsOf(a, [aTileOfItsOwn()]));

    expect(ledger.slotOf(shell), isNull, reason: '⛔premise');
    expect(told, 1, reason: 'the two oldest went, and it is told once');
    expect(shell.pixels, everyElement(7));
    expect(readsAgain, 1);
  });

  test('🚨its own slots stay while room is made for the rest of it', () {
    final ledger = EngineTileLedger(
      appGpuEngine,
      byteBudget: 0,
      roomBatch: 2,
    );
    // A tile no hold has, the oldest: the one slot room is made of.
    ledger.held((hold) => hold.slotsOf(a, [aTileOfItsOwn()]));
    final slots = ledger.pool.bytes ~/ gpuTileBytes;
    // Every other slot of the page but one held as the look's store
    // comes: room for the rest of it is made of that tile's, and of none
    // of its own.
    final others = [for (var n = 2; n < slots; n++) aTileOfItsOwn()];
    // Told as late as its tiles are collected, past this test's end.
    var lost = 0;
    final stored = ledger.held((hold) {
      hold.slotsOf(a, others);
      return ledger.shellsOfLaid(
        (
          tileSize: gpuTileSide,
          tiles: [
            for (var n = 0; n < 3; n++)
              laidAt(TileCoord(x: n, y: 0), aBlockOf(n + 1)),
          ],
          copied: givenBack,
        ),
        cel: a,
        readAgain: neverReadAgain,
        lost: () => lost += 1,
      );
    });

    expect(stored, hasLength(3));
    expect(lost, 0, reason: 'none of its slots went');
    for (final tile in stored.values) {
      expect(ledger.slotOf(tile), isNotNull);
    }
  });

  test('🚨stood on by the looks that hold it, it keeps its slots through a '
      'full pool — nothing read again', () async {
    // A pool of one page and no budget, a slot let go at a time.
    final stoodOn = TilesStoodOn();
    // Told as late as its tiles are collected, past this test's end.
    var lost = 0;
    final ledger = EngineTileLedger(
      appGpuEngine,
      byteBudget: 0,
      roomBatch: 1,
      stoodOn: stoodOn,
    );
    final stored = ledger.shellsOfLaid(
      (
        tileSize: gpuTileSide,
        tiles: [laidAt(left, aBlockOf(7)), laidAt(right, aBlockOf(9))],
        copied: givenBack,
      ),
      cel: a,
      readAgain: neverReadAgain,
      lost: () => lost += 1,
    );
    final looks = Object();
    stoodOn.standsOn(looks, () => stored.values);
    await appGpuEngine.done();
    final slots = ledger.pool.bytes ~/ gpuTileBytes;
    final rest = [for (var n = 2; n < slots; n++) aTileOfItsOwn()];
    ledger.held((hold) => hold.slotsOf(a, rest));

    for (var n = 0; n < 4; n++) {
      ledger.held((hold) => hold.slotsOf(a, [aTileOfItsOwn()]));
    }

    expect(stored.values.map(ledger.slotOf), everyElement(isNotNull));
    expect(
      rest.take(4).map(ledger.slotOf),
      everyElement(isNull),
      reason: 'the room was made of the others',
    );
    expect(
      [for (final tile in stored.values) tile.pixels.first],
      unorderedEquals([7, 9]),
    );
    expect(lost, 0, reason: 'none of its slots went');
    expect(stoodOn.debugStands(looks), isTrue);
  });

  test('🚨the app\'s keeper stands the looks where the app\'s ledger asks',
      () {
    final looks = Object();
    addTearDown(() => TilesStoodOn.app.standDown(looks));

    DrawingEngines.celShells.standsOn(looks, () => const []);

    expect(TilesStoodOn.app.debugStands(looks), isTrue);
    expect(EngineTileLedger.instance.debugAsks(TilesStoodOn.app), isTrue);
  });

  test('a ledger stands the looks where it asks what is stood on', () {
    final stoodOn = TilesStoodOn();
    final ledger = EngineTileLedger(appGpuEngine, stoodOn: stoodOn);
    final looks = Object();

    ledger.standsOn(looks, () => const []);

    expect(stoodOn.debugStands(looks), isTrue);
  });

  test('a laid cel of a tile size the engine does not store is stored '
      'nowhere: its blocks stay the asker\'s', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final block = aBlockOf(7);
    addTearDown(() => TileBlocks.free(block));

    final stored = ledger.shellsOfLaid(
      (
        tileSize: gpuTileSide * 2,
        tiles: [laidAt(left, block)],
        copied: (_) => fail('it stored nothing'),
      ),
      cel: a,
      readAgain: neverReadAgain,
      lost: unheard,
    );

    expect(stored, isEmpty);
    expect(ledger.slotCount, 0);
    expect(
      ledger.storesLaidOf(gpuTileSide * 2),
      isFalse,
      reason: 'asked before a cel is laid, it says so too',
    );
    expect(ledger.storesLaidOf(gpuTileSide), isTrue);
  });

  // 🔬The Surface, a copy of S5_BA v41 opened (캔버스 베이스 2026-12-04):
  // looks that ran before the app's ledger was opened had their tiles laid
  // in place, and copied each on the UI thread as it was adopted.
  test('🚨with no ledger opened the app\'s keeper stores no laid tile — '
      'and once one is, of its size alone', () {
    theAppsEngineLostAndLetGo();
    expect(EngineTileLedger.opened, isNull, reason: '⛔premise');

    expect(DrawingEngines.celShells.storesLaidOf(gpuTileSide), isFalse);

    final opened = EngineTileLedger.instance;
    expect(EngineTileLedger.opened, same(opened), reason: '⛔premise');
    expect(DrawingEngines.celShells.storesLaidOf(gpuTileSide), isTrue);
    expect(DrawingEngines.celShells.storesLaidOf(gpuTileSide * 2), isFalse);
  });
}
