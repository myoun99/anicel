import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/settle_async.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「RAM 에 사본을 두고 앱을
/// 유지한다」 — a device the driver takes away takes every tile on it, and
/// what is lost with it is what landed since the last copy came here: a
/// tile whose copy is here reads as itself, and one whose copy had not come
/// reads as the tile it landed on (`EngineTileLedger`).
///
/// On an engine and a ledger of the test's own: a device that is gone is
/// gone for its process, and the app has one.
void main() {
  late GpuEngine engine;
  late EngineTileLedger ledger;

  setUp(() {
    engine = GpuEngine.onFirstAdapter();
    ledger = EngineTileLedger(engine);
  });
  // The ledger is freed with its test: a tile collected after lets go of
  // nothing (`GpuPool.release`; card a-test-file-of-two-engines-a-test-
  // grows-past-the-8-gb-cut).
  tearDown(() {
    ledger.free();
    engine.close();
  });

  // A cel, by the name a painter gives one.
  const cel = (1, 1);

  /// A tile of [value] at every byte, its bytes here.
  BitmapTile tileOf(int value) => BitmapTile(
    size: gpuTileSide,
    pixels: Uint8List(gpuTileBytes)..fillRange(0, gpuTileBytes, value),
  );

  List<BitmapTile> landed(List<BitmapTile?> unders, int value) =>
      landedOn(ledger, unders, value);

  test('its device gone before its copy came, a tile reads as the tile it '
      'landed on — as nothing where it landed on none — and forgets what '
      'its maker said of its ink', () {
    const said = (left: 1, top: 2, right: 3, bottom: 4);
    final [onATile, onNone, read] = landedOn(ledger, [
      tileOf(7),
      null,
      null,
    ], 9, telling: said);
    expect(read.pixels, everyElement(9), reason: '⛔premise: what landed');
    expect(onATile.isOnlyOnEngine, isTrue, reason: '⛔premise: no copy here');
    expect(onNone.hasInk, isTrue, reason: '⛔premise: as its maker said');
    expect(
      onATile.inkBounds,
      (left: 1, top: 2, rightExclusive: 3, bottomExclusive: 4),
      reason: '⛔premise: as its maker said',
    );

    engine.debugLose();

    expect(onATile.pixels, everyElement(7));
    expect(onNone.pixels, everyElement(0));
    expect(onNone.hasInk, isFalse);
    expect(onATile.hasInk, isTrue);
    expect(onATile.inkBounds, tileOf(7).inkBounds);
    expect(read.pixels, everyElement(9), reason: 'its bytes were here');
  });

  test('a tile that landed on one whose own copy had not come reads as the '
      'last picture under it that is here', () {
    final first = landed([tileOf(7)], 8).single;
    final second = landed([first], 9).single;

    engine.debugLose();

    expect(second.pixels, everyElement(7));
    expect(first.pixels, everyElement(7));
  });

  test('a copy is a batch of the oldest tiles the engine alone holds, '
      'their slots kept — and a tile whose copy is here reads as itself '
      'once the device is gone', () async {
    const batch = EngineTileLedger.copyBatch;
    final tiles = landed(List.filled(batch + 1, null), 9);
    final slots = [for (final tile in tiles) ledger.slotOf(tile)];

    expect(await ledger.copyHereABatch(), isTrue, reason: 'one is left');
    expect(
      [for (final tile in tiles) tile.isOnlyOnEngine],
      [...List.filled(batch, false), true],
      reason: 'the oldest, a batch of them',
    );
    expect(await ledger.copyHereABatch(), isFalse, reason: 'none is left');
    expect(tiles.last.isOnlyOnEngine, isFalse);
    expect([for (final tile in tiles) ledger.slotOf(tile)], slots);
    expect(await ledger.copyHereABatch(), isFalse, reason: 'nothing to copy');

    engine.debugLose();

    expect(tiles.first.pixels, everyElement(9));
    expect(tiles.last.pixels, everyElement(9));
  });

  test('a copy asked for once the device is gone gives each tile the '
      'picture it landed on', () async {
    final tile = landed([tileOf(7)], 9).single;

    engine.debugLose();
    expect(await ledger.copyHereABatch(), isFalse);

    expect(tile.isOnlyOnEngine, isFalse);
    expect(tile.pixels, everyElement(7));
  });

  // What a save, a cel cooled and an undo record parked ask.
  test('a read of many gives each tile its bytes in order once the device '
      'is gone: its own where they are here, else the one under it', () async {
    final copied = landed([tileOf(1)], 2).single;
    await ledger.copyHereABatch();
    final lost = landed([tileOf(3)], 4).single;
    final here = tileOf(5);
    final asked = [lost, here, copied];
    final into = calloc<Uint8>(asked.length * gpuTileBytes);
    addTearDown(() => calloc.free(into));

    engine.debugLose();
    ledger.read(cel, asked, into);

    final bytes = into.asTypedList(asked.length * gpuTileBytes);
    expect(
      [for (var at = 0; at < asked.length; at++) bytes[at * gpuTileBytes]],
      [3, 5, 2],
    );
    expect(bytes.toSet(), {3, 5, 2});
  });

  // ⛔What the engine refuses with its device still there is no loss: it
  // is thrown on, as it was (a_read_the_engine_refuses_changes_no_file).
  test('a read refused by a device that is not gone is still refused — of '
      'one tile and of many', () {
    final tile = landed([tileOf(7)], 9).single;
    // Let go behind the ledger: the pool refuses a read of a slot not held.
    expect(ledger.pool.release(ledger.slotOf(tile)!), isTrue);
    final into = calloc<Uint8>(gpuTileBytes);
    addTearDown(() => calloc.free(into));

    expect(() => tile.pixels, throwsA(isA<GpuReadFailed>()));
    expect(
      () => ledger.read(cel, [tile], into),
      throwsA(isA<GpuReadFailed>()),
    );
    expect(tile.isOnlyOnEngine, isTrue);
  });

  testWidgets('a landing asks for the copies once the hand has rested, and '
      'a landing meanwhile puts them off', (tester) async {
    EngineTileLedger.copiesAtRest = true;
    addTearDown(() => EngineTileLedger.copiesAtRest = false);
    const rest = EngineTileLedger.rest;
    const tick = Duration(milliseconds: 1);
    const batch = EngineTileLedger.copyBatch;

    final first = landed(List.filled(batch + 1, null), 9);
    await tester.pump(rest - tick);
    expect(first.first.isOnlyOnEngine, isTrue, reason: 'not rested yet');

    final second = landed([null], 9).single;
    await tester.pump(rest - tick);
    expect(first.first.isOnlyOnEngine, isTrue, reason: 'put off');

    await tester.pump(tick);
    expect(first.first.isOnlyOnEngine, isTrue, reason: 'on its way');
    // Each batch is told from the engine's thread once the GPU is done,
    // which a pumped clock lends no time.
    expect(
      await settleAsync(
        tester,
        () => [...first, second].every((tile) => !tile.isOnlyOnEngine),
      ),
      isTrue,
      reason: 'every batch, one behind another',
    );
  });

  testWidgets('a landing while the copies go puts off the batches not yet '
      'asked for', (tester) async {
    EngineTileLedger.copiesAtRest = true;
    addTearDown(() => EngineTileLedger.copiesAtRest = false);
    const rest = EngineTileLedger.rest;
    const batch = EngineTileLedger.copyBatch;

    final first = landed(List.filled(batch + 1, null), 9);
    await tester.pump(rest);
    final since = landed([null], 9).single;
    expect(
      await settleAsync(tester, () => !first.first.isOnlyOnEngine),
      isTrue,
      reason: 'the batch on its way came',
    );
    // ⛔A window, not a wait: what is watched is that no batch more goes.
    await lendBothClocks(tester, rounds: 12);
    expect(first.last.isOnlyOnEngine, isTrue, reason: 'put off');
    expect(since.isOnlyOnEngine, isTrue, reason: 'put off');

    await tester.pump(rest);
    expect(
      await settleAsync(
        tester,
        () => [...first, since].every((tile) => !tile.isOnlyOnEngine),
      ),
      isTrue,
      reason: 'asked for once the hand has rested again',
    );
  });

  testWidgets('no landing asks for copies where no launch said so', (
    tester,
  ) async {
    final tile = landed([null], 9).single;
    await tester.pump(EngineTileLedger.rest);
    expect(tile.isOnlyOnEngine, isTrue);
  });

  test('a launch says so before its first frame', () {
    final launch = File('lib/main.dart').readAsStringSync();
    final said = launch.indexOf('EngineTileLedger.copiesAtRest = true;');
    expect(said, isNonNegative);
    expect(said, lessThan(launch.indexOf('runApp(')));
  });
}
