import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/tiles_on_the_engine.dart';

/// 🗣️유저 (멈칫): 「멈칫은 최대한 근본적으로 해결되면 좋겠어」 — a read of tiles
/// stood the user's app 1.37 s (2026-12-26, card the-ui-isolate-still-waits-
/// for-the-gpu-in-places). What a panel reads of the cels, while the hand
/// goes on, is gathered and waited for on the engine's thread
/// (`EngineTileLedger.readEachOnceTold`), and hands over what a read here
/// would.
///
/// On an engine and a ledger of the test's own: a device that is gone is
/// gone for its process, and the app has one.
void main() {
  late GpuEngine engine;
  late EngineTileLedger ledger;
  late int readouts;

  setUp(() {
    engine = GpuEngine.onFirstAdapter();
    ledger = EngineTileLedger(engine);
    readouts = GpuReadout.liveBytes;
  });
  tearDown(() {
    GpuReadout.debugBeforeMapping = null;
    EngineTileLedger.debugBeforeRead = null;
    expect(GpuReadout.liveBytes, readouts, reason: 'a readout left alive');
    ledger.free();
    engine.close();
  });

  /// A tile of [value] at every byte, its bytes here.
  BitmapTile tileOf(int value) => BitmapTile(
    size: gpuTileSide,
    pixels: Uint8List(gpuTileBytes)..fillRange(0, gpuTileBytes, value),
  );

  BitmapTile landed(BitmapTile? under, int value) =>
      landedOn(ledger, [under], value).single;

  /// The values at the bytes of each of [tiles] as they are read, in turn.
  Future<List<Set<int>>> readOf(List<BitmapTile> tiles) async {
    final read = <Set<int>>[];
    await ledger.readEachOnceTold(
      BrushFrameKey.noCel,
      tiles,
      (bytes) => read.add(bytes.toSet()),
    );
    return read;
  }

  test('each tile is handed over in turn, one whose bytes are here among '
      'those the engine holds, with no wait for the GPU here — and none '
      'keeps bytes for it', () async {
    final tiles = [landed(null, 1), tileOf(2), landed(null, 3)];

    final waits = debugWaitsHere;
    final read = await readOf(tiles);

    expect(debugWaitsHere, waits, reason: 'no wait for the GPU here');
    expect(read, [
      {1},
      {2},
      {3},
    ]);
    expect(tiles[0].isOnlyOnEngine, isTrue);
    expect(tiles[2].isOnlyOnEngine, isTrue);
  });

  test('no more than a batch is read at once', () async {
    final tile = tileOf(1);

    await expectLater(
      readOf(List.filled(EngineTileLedger.readBatch + 1, tile)),
      throwsA(isA<AssertionError>()),
    );
    expect(
      await readOf(List.filled(EngineTileLedger.readBatch, tile)),
      everyElement({1}),
    );
  });

  test('a device that goes under the wait takes its tiles: each reads as '
      'the picture it landed on', () async {
    final tiles = [landed(tileOf(7), 9), tileOf(5)];

    GpuReadout.debugBeforeMapping = engine.debugLose;

    expect(await readOf(tiles), [
      {7},
      {5},
    ]);
  });

  test('a read refused by a device that is not gone is refused — and not '
      'asked again here', () async {
    final tile = landed(tileOf(7), 9);
    // Let go behind the ledger: the pool refuses a read of a slot not held.
    expect(ledger.pool.release(ledger.slotOf(tile)!), isTrue);
    var asked = 0;
    EngineTileLedger.debugBeforeRead = (_) => asked += 1;

    await expectLater(readOf([tile]), throwsA(isA<GpuReadFailed>()));
    expect(asked, 1, reason: 'a second would be a read here, waited for');
  });
}
