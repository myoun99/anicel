import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/native/qa_cel_compressor.dart' show QaCelPress;
import 'package:anicel/src/native/tile_blocks.dart';
import 'package:anicel/src/services/persistence/anicel_payload_codec.dart'
    show inOneList;
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:anicel/src/services/persistence/thaw_in_worker.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuReadFailed, debugWaitsHere;

import '../../helpers/cel_photo_fixture.dart' show photoOf;
import '../../helpers/cel_text_fixture.dart' show textOf;
import '../../helpers/tiles_on_the_engine.dart';

/// A worker has no engine, so it asks the main isolate for a hot cel's
/// tiles, a batch at a time through one block — never the cel whole (저장's
/// review of the flip lane, 11-09: 132 MiB for a cel of 5800² inked whole).
/// It is answered with the block's address and copies the batch out there
/// (card `a-save-serialises-each-hot-cel-on-the-ui-isolate` ⓑ, 2026-11-14).
void main() {
  final bytes = BitmapTile.bytesFor(defaultCelTileSize);
  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );

  BitmapTile tile(int seed) => tileOnEngine(
    BitmapTile(
      size: defaultCelTileSize,
      pixels: Uint8List(bytes)..fillRange(0, bytes, seed),
    ),
  );

  /// The engine's alone, and nobody told whether it holds ink: as what a
  /// stroke's step lands on its way is, till the GPU has said.
  BitmapTile untold(int seed) => EngineTileLedger.instance.debugOnEngine(
    BitmapTile(
      size: defaultCelTileSize,
      pixels: Uint8List(bytes)..fillRange(0, bytes, seed),
    ),
  );

  BitmapTile poured(int word) =>
      BitmapTile.ofOneColour(size: defaultCelTileSize, word: word);

  BitmapSurface surfaceOf(
    List<BitmapTile> tiles, {
    PasteboardReach reach = PasteboardReach.whole,
  }) => BitmapSurface(
    canvasSize: const CanvasSize(
      width: 200 * defaultCelTileSize,
      height: 8 * defaultCelTileSize,
    ),
    pasteboardReach: reach,
    tileSize: defaultCelTileSize,
    tiles: {
      for (final (at, tile) in tiles.indexed) TileCoord(x: at, y: 0): tile,
    },
  );

  List<BitmapTile> seeded(int count) => [
    for (var at = 0; at < count; at++) tile(at % 250 + 1),
  ];

  late List<int> reads;
  setUp(() {
    reads = [];
    EngineTileLedger.debugBeforeRead = (tiles) => reads.add(tiles.length);
  });
  tearDown(() {
    EngineTileLedger.debugBeforeRead = null;
    debugWorkersRunHere = true;
  });

  test('the copy holds each tile\'s bytes at its place, and the one block '
      'goes when the work is done', () async {
    final (a, b) = (tile(3), tile(5));
    final counted = _Counted();

    final read = await onAWorkerWithCelCopy(
      key.cel,
      surfaceOf([a, b]),
      _pixelsAcross,
      blocks: counted,
    );

    expect(read, [a.pixels, b.pixels]);
    expect(counted.asked, [2 * bytes]);
    expect(counted.givenBack, 1);
  });

  test('🚨 a cel past a batch is read a batch at a time through a block of '
      'one batch, given back only once every batch is read', () async {
    final counted = _Counted(onFree: () => reads.length);
    final tiles = seeded(130);

    final read = await onAWorkerWithCelCopy(
      key.cel,
      surfaceOf(tiles),
      _pixelsAcross,
      blocks: counted,
    );

    expect(reads, [64, 64, 2]);
    expect(counted.asked, [64 * bytes]);
    expect(counted.freedAfter, [3]);
    expect(read.map((pixels) => pixels.first), tiles.map((t) => t.pixels[0]));
  });

  test('a cel of exactly a batch is one read', () async {
    await onAWorkerWithCelCopy(key.cel, surfaceOf(seeded(64)), _pixelsAcross);

    expect(reads, [64]);
  });

  test("🚨each batch's copies are weighed once (TileWeight) — the worker "
      "shares the app's heap, and a weight a tile was the app's scavenge "
      'every few tiles', () async {
    final inked = [
      for (var at = 0; at < 130; at++)
        tileOnEngine(
          BitmapTile(
            size: defaultCelTileSize,
            // Of two colours: a tile of one is no block of its own.
            pixels: Uint8List(bytes)
              ..fillRange(0, bytes, at % 250 + 1)
              ..[0] = 0,
          ),
        ),
    ];
    final told = TileWeight.debugTold;
    final toldBytes = TileWeight.debugToldBytes;

    await onAWorkerWithCelCopy(key.cel, surfaceOf(inked), _pixelsAcross);

    expect(reads, [64, 64, 2], reason: 'fixture: three batches');
    expect(TileWeight.debugTold - told, 3);
    expect(TileWeight.debugToldBytes - toldBytes, 130 * bytes);
  });

  test('one tile at two places is read once, and is one tile there too',
      () async {
    final same = tile(3);
    final counted = _Counted();

    final twoPlaces = await onAWorkerWithCelCopy(
      key.cel,
      surfaceOf([same, same]),
      _firstTwoAreOne,
      blocks: counted,
    );

    expect(twoPlaces, isTrue);
    expect(reads, [1]);
    expect(counted.asked, [bytes]);
  });

  test('🚨a tile known to be one colour crosses as it: none of its bytes is '
      'read, and it is that colour there, at each of its places', () async {
    final (red, blue) = (poured(0xFF0000FF), poured(0xFFFF0000));
    final inked = tile(3);
    final counted = _Counted();

    final read = await onAWorkerWithCelCopy(
      key.cel,
      surfaceOf([red, inked, blue, red, inked, poured(0xFF0000FF)]),
      (copy) => [
        for (var x = 0; x < copy.tiles.length; x++)
          copy.tiles[TileCoord(x: x, y: 0)]!,
      ],
      blocks: counted,
    );

    expect(reads, [1], reason: 'the inked one, once');
    expect(counted.asked, [bytes]);
    expect(
      [for (final tile in read) tile.oneColour],
      // The inked one's bytes are one word too, found there.
      [0xFF0000FF, 0x03030303, 0xFFFF0000, 0xFF0000FF, 0x03030303, 0xFF0000FF],
    );
    expect(identical(read[0], read[3]), isTrue);
    expect(identical(read[1], read[4]), isTrue);
    expect(identical(read[0], read[5]), isFalse);
  });

  test('two tiles of the same bytes are still two tiles', () async {
    final twoPlaces = await onAWorkerWithCelCopy(
      key.cel,
      surfaceOf([tile(3), tile(3)]),
      _firstTwoAreOne,
    );

    expect(twoPlaces, isFalse);
    expect(reads, [2]);
  });

  test('a picture of no tiles asks for none, and has a block to free',
      () async {
    final counted = _Counted();

    final read = await onAWorkerWithCelCopy(
      key.cel,
      surfaceOf(const []),
      _pixelsAcross,
      blocks: counted,
    );

    expect(read, isEmpty);
    expect(reads, isEmpty);
    expect(counted.asked, [bytes]);
    expect(counted.givenBack, 1);
  });

  test('the copy stands behind the wall the picture stands behind', () async {
    final reach = await onAWorkerWithCelCopy(
      key.cel,
      surfaceOf([tile(3)], reach: PasteboardReach.quarter),
      (copy) => copy.pasteboardReach,
    );

    expect(reach, PasteboardReach.quarter);
  });

  test('work that fails gives the block back, and the failure is its '
      'caller\'s', () async {
    final counted = _Counted();

    await expectLater(
      onAWorkerWithCelCopy<void>(
        key.cel,
        surfaceOf([tile(3)]),
        (_) => throw StateError('the worker died'),
        blocks: counted,
      ),
      throwsStateError,
    );

    expect(counted.givenBack, 1);
  });

  test('🚨 a read the engine refuses stops the work, by its own name, and '
      'gives the block back', () async {
    final counted = _Counted();
    EngineTileLedger.debugBeforeRead = (_) => throw GpuReadFailed('lost');
    var worked = false;

    await expectLater(
      onAWorkerWithCelCopy<void>(
        key.cel,
        surfaceOf([tile(3)]),
        (_) => worked = true,
        blocks: counted,
      ),
      throwsA(isA<GpuReadFailed>()),
    );

    expect(worked, isFalse);
    expect(counted.givenBack, 1);
  });

  // ↩️Till 2026-12-29 each batch was read here with the GPU waited for, and
  // so was whether the cel shows anything (card
  // opening-a-clip-stalls-the-ui-at-its-two-ends).
  test('🚨this isolate waits for the GPU nowhere in it, whichever way the cel '
      'reaches the worker', () async {
    for (final here in [true, false]) {
      debugWorkersRunHere = here;
      final surface = surfaceOf([
        for (var at = 0; at < 70; at++) untold(at + 1),
      ]);
      expect(
        surface.tiles.values.map((tile) => tile.inkWithNoWait),
        everyElement(isNull),
        reason: '⛔premise: nobody has said their ink',
      );
      final waits = debugWaitsHere;

      final bytes = await onAWorkerWithCelCopy(
        key.cel,
        surface,
        _pixelsAcross,
      );
      final blob = await onAWorkerWithCelBlob(key, surface, inOneList);

      expect(debugWaitsHere, waits);
      expect(reads, [64, 6, 64, 6], reason: '⛔premise: they were asked');
      expect(bytes, hasLength(70));
      expect(AnicelCelBlob(blob).showsSomething, isTrue);
      reads.clear();
    }
  });

  test('a cel whose tiles hold no ink is found to show nothing as they are '
      'pressed, and one with ink in its last tile to show it', () async {
    for (final here in [true, false]) {
      debugWorkersRunHere = here;
      final blank = [for (var at = 0; at < 66; at++) untold(0)];

      Future<bool> shows(List<BitmapTile> tiles) async {
        final surface = surfaceOf(tiles);
        final blob = AnicelCelBlob(
          await onAWorkerWithCelBlob(key, surface, inOneList),
        );
        expect(
          blob.showsSomething,
          AnicelCelBlob.ofSurface(key, surface).showsSomething,
        );
        return blob.showsSomething;
      }

      Future<bool> showsWithAPhoto(List<BitmapTile> tiles) async {
        final surface = surfaceOf(tiles).withPhotos([photoOf(1)]);
        return AnicelCelBlob(
          await onAWorkerWithCelBlob(key, surface, inOneList),
        ).showsSomething;
      }

      expect(await shows(blank), isFalse);
      expect(await showsWithAPhoto(const []), isTrue, reason: 'no tile at all');
      expect(await showsWithAPhoto(blank), isTrue);
      expect(await shows([...blank, untold(9)]), isTrue);
    }
  });

  test('🚨 a batch crosses as the block\'s address — no copy of it is made '
      'here for the message', () {
    final source = File(
      'lib/src/services/persistence/brush_drawing_binary_codec.dart',
    ).readAsStringSync();

    expect(source, isNot(contains('TransferableTypedData.fromList(')));
  });

  group('🚨pressed as it comes, a cel is the blob it is held whole — and '
      'asks for a batch of it at a time', () {
    for (final here in [true, false]) {
      final where = here ? 'here' : 'on a real worker';

      Future<AnicelCelBlob> pressed(BitmapSurface surface, _Counted blocks) =>
          onAWorkerWithCelBlob(
            key,
            surface,
            inOneList,
            blocks: blocks,
          ).then(AnicelCelBlob.new);

      test('three batches, $where', () async {
        debugWorkersRunHere = here;
        final counted = _Counted(onFree: () => reads.length);
        final surface = surfaceOf(seeded(130));

        final blob = await pressed(surface, counted);

        expect(reads, [64, 64, 2]);
        expect(counted.asked, [64 * bytes]);
        expect(counted.freedAfter, [3]);
        expect(blob.bytes, AnicelCelBlob.ofSurface(key, surface).bytes);
        expect(blob.toSurface(), surface);
      });

      test('one tile at two places, a batch apart, $where', () async {
        debugWorkersRunHere = here;
        final counted = _Counted();
        final tiles = seeded(100);
        final surface = surfaceOf([...tiles, tiles[3], tiles[70]]);

        final blob = await pressed(surface, counted);

        // Its own batch again, and then the other's.
        expect(reads, [64, 36, 64, 36]);
        expect(counted.asked, [64 * bytes]);
        expect(blob.bytes, AnicelCelBlob.ofSurface(key, surface).bytes);
        expect(blob.toSurface(), surface);
      });

      test('tiles of one colour among the rest, a text\'s too, none of them '
          'read, $where', () async {
        debugWorkersRunHere = here;
        final counted = _Counted();
        final (red, blue) = (poured(0xFF0000FF), poured(0xFFFF0000));
        final surface = surfaceOf([red, tile(3), blue, tile(5), red])
            .withTexts([
              textOf(
                1,
                plate: {
                  TileCoord(x: 0, y: 0): poured(0x80402010),
                  TileCoord(x: 1, y: 0): tile(7),
                },
              ),
            ]);

        final blob = await pressed(surface, counted);

        expect(reads, [3]);
        expect(counted.asked, [3 * bytes]);
        expect(blob.bytes, AnicelCelBlob.ofSurface(key, surface).bytes);
        expect(blob.toSurface(), surface);
      });

      test('a picture of no tiles, $where', () async {
        debugWorkersRunHere = here;
        final counted = _Counted();
        final surface = surfaceOf(const []);

        final blob = await pressed(surface, counted);

        expect(reads, isEmpty);
        expect(counted.givenBack, 1);
        expect(blob.showsSomething, isFalse);
        expect(blob.toSurface(), surface);
      });
    }

    test('a read the engine refuses stops it by its own name, and gives '
        'everything back', () async {
      final counted = _Counted();
      var left = 2;
      EngineTileLedger.debugBeforeRead = (_) {
        left -= 1;
        if (left == 0) {
          throw GpuReadFailed('lost');
        }
      };
      var made = false;

      await expectLater(
        onAWorkerWithCelBlob(
          key,
          surfaceOf(seeded(130)),
          (_) => made = true,
          blocks: counted,
        ),
        throwsA(isA<GpuReadFailed>()),
      );

      expect(made, isFalse);
      expect(counted.givenBack, 1);
      expect(QaCelPress.debugHeld, 0);
    });

    test('and so does one refused to a blob made here', () {
      EngineTileLedger.debugBeforeRead = (_) => throw GpuReadFailed('lost');

      expect(
        () => AnicelCelBlob.ofSurface(key, surfaceOf(seeded(2))),
        throwsA(isA<GpuReadFailed>()),
      );
      expect(QaCelPress.debugHeld, 0);
    });
  });

  group('on a real worker', () {
    setUp(() => debugWorkersRunHere = false);

    test('🚨 the closures cross, and the batches come back in order', () async {
      final tiles = seeded(130);

      final read = await onAWorkerWithCelCopy(
        key.cel,
        surfaceOf(tiles),
        _pixelsAcross,
      );

      expect(reads, [64, 64, 2]);
      expect(read.map((pixels) => pixels.first), tiles.map((t) => t.pixels[0]));
    });

    test('🚨 a move and a cut do their work without asking for the ledger — '
        'a tile fresh from bytes knows no ink box, and a scan of one there '
        'would be refused by name', () async {
      final surface = surfaceOf([tile(200)]);

      final moved = await moveHotCelInWorker(
        key,
        surface,
        move: (
          canvasSize: surface.canvasSize,
          dx: defaultCelTileSize,
          dy: 0,
        ),
      );

      expect(moved.tiles.keys, [TileCoord(x: 1, y: 0)]);
      expect(
        moved.tiles[TileCoord(x: 1, y: 0)]!.pixels,
        surface.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      );

      final cut = await cutHotCelInWorker(
        key,
        BitmapSurface(
          canvasSize: surface.canvasSize,
          pasteboardReach: PasteboardReach.whole,
          tileSize: defaultCelTileSize,
          tiles: {
            TileCoord(x: 0, y: 0): tile(200),
            TileCoord(x: 0, y: 10): tile(90),
          },
        ),
        PasteboardReach.none,
      );

      expect(cut!.tiles.keys, [TileCoord(x: 0, y: 0)]);
    });

    test('a move keeps the wall its picture stands behind', () async {
      final surface = surfaceOf([tile(200)], reach: PasteboardReach.quarter);

      final moved = await moveHotCelInWorker(
        key,
        surface,
        move: (
          canvasSize: surface.canvasSize,
          dx: defaultCelTileSize,
          dy: 0,
        ),
      );

      expect(moved.pasteboardReach, PasteboardReach.quarter);
    });

    test('🚨 a read refused here is thrown by its own name, not as a '
        'worker\'s error', () async {
      final counted = _Counted();
      var left = 2;
      EngineTileLedger.debugBeforeRead = (_) {
        left -= 1;
        if (left == 0) {
          throw GpuReadFailed('lost');
        }
      };

      await expectLater(
        onAWorkerWithCelCopy(
          key.cel,
          surfaceOf(seeded(130)),
          _pixelsAcross,
          blocks: counted,
        ),
        throwsA(isA<GpuReadFailed>()),
      );

      expect(counted.givenBack, 1);
    });
  });
}

/// The bytes of each of [copy]'s tiles, from the left — a job that carries
/// nothing across.
List<Uint8List> _pixelsAcross(BitmapSurface copy) => [
  for (var x = 0; x < copy.tiles.length; x++)
    copy.tiles[TileCoord(x: x, y: 0)]!.pixels,
];

bool _firstTwoAreOne(BitmapSurface copy) => identical(
  copy.tiles[TileCoord(x: 0, y: 0)],
  copy.tiles[TileCoord(x: 1, y: 0)],
);

final class _Counted implements Allocator {
  _Counted({this.onFree});

  /// What a free records ([freedAfter]) — how far the work was when the
  /// block went.
  final int Function()? onFree;

  final asked = <int>[];
  int givenBack = 0;
  final freedAfter = <int>[];

  @override
  Pointer<T> allocate<T extends NativeType>(int byteCount, {int? alignment}) {
    asked.add(byteCount);
    return malloc.allocate<T>(byteCount, alignment: alignment);
  }

  @override
  void free(Pointer pointer) {
    givenBack += 1;
    if (onFree case final onFree?) {
      freedAfter.add(onFree());
    }
    malloc.free(pointer);
  }
}
