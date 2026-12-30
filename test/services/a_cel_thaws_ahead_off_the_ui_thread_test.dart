@TestOn('vm')
library;

import 'dart:async';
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
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:anicel/src/services/persistence/thaw_in_worker.dart'
    show celThawTurns;

import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/no_worker_free.dart';

/// 🚨Card `cel-thaw-holds-the-ui-thread`: a cel's thaw — zstd, then a copy
/// per tile — ran on the UI thread, 60–70 ms of a first playback's late
/// frames. [BrushFrameStore.thawAhead] makes it ahead, on a worker, and
/// keeps the card's promises: it completes when the read thaws nothing
/// here, a second ask is the same thaw, a cel that moved on keeps what it
/// has, and a failure is quiet.
void main() {
  // The road production takes — a REAL worker. The corpus runs every
  // worker's job here (`flutter_test_config.dart`).
  setUp(() => debugWorkersRunHere = false);
  tearDown(() => debugWorkersRunHere = true);

  // Two tiles across and down, on the engine's side.
  const canvasSize = CanvasSize(
    width: 2 * defaultCelTileSize,
    height: 2 * defaultCelTileSize,
  );
  const bigger = CanvasSize(
    width: 4 * defaultCelTileSize,
    height: 4 * defaultCelTileSize,
  );

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  /// Two tiles of distinct bytes — a thaw that laid one tile's pixels in
  /// the other's block reads wrong.
  BitmapSurface inkSurface({int seed = 1, CanvasSize canvas = canvasSize}) {
    BitmapTile tile(int salt) {
      final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
      for (var i = 0; i < pixels.length; i += 1) {
        pixels[i] = (i * seed * 31 + salt) & 0xFF;
      }
      return BitmapTile(size: defaultCelTileSize, pixels: pixels);
    }

    return BitmapSurface(
      canvasSize: canvas,
      tileSize: defaultCelTileSize,
      tiles: {
        TileCoord(x: 0, y: 0): tile(3),
        TileCoord(x: 1, y: 1): tile(7),
      },
    );
  }

  Map<TileCoord, List<int>> pixelsOf(BitmapSurface surface) => {
    for (final entry in surface.tiles.entries)
      entry.key: entry.value.pixels.toList(),
  };

  /// Whether [thaws] have all answered once what is queued has run — none
  /// of them waiting for a worker's turn.
  Future<bool> answeredAtOnce(List<Future<void>> thaws) async {
    var answered = false;
    unawaited(Future.wait(thaws).then((_) => answered = true));
    await pumpEventQueue();
    return answered;
  }

  test('🚨a parked cel thawed ahead is hot when it completes — the read '
      'after it thaws nothing, and shows the picture the read here '
      'would have made', () async {
    final store = BrushFrameStore();
    final k = key('a');
    final source = inkSurface();
    parkCold(store, {k: source});
    expect(store.isCelCold(k), isTrue, reason: 'premise');

    await store.thawAhead(k, canvasSize: canvasSize);

    expect(store.isCelCold(k), isFalse, reason: 'kept hot');
    expect(store.isCelParked(k), isTrue, reason: 'and its park with it');
    final hot = store.hotBakedSurfaceOrNull(k);
    expect(hot, isNotNull);
    expect(
      store.validPreviewSurfaceOrNull(k),
      same(hot),
      reason: 'kept as a read keeps it — its display cache seeded from it',
    );
    expect(store.bakedSurfaceOrNull(k), same(hot), reason: 'nothing thawed');
    expect(pixelsOf(hot!), pixelsOf(source));
  });

  test('a cel in the saved file thawed ahead is hot, and its ref stays — '
      'the file still holds those bytes', () async {
    final store = BrushFrameStore();
    final k = key('f');
    final source = inkSurface(seed: 5);
    keepInAFile(store, {k: source});

    await store.thawAhead(k, canvasSize: canvasSize);

    expect(pixelsOf(store.hotBakedSurfaceOrNull(k)!), pixelsOf(source));
    expect(store.isCelFileBacked(k), isTrue);
  });

  // A close lets each park's file go (2026-12-27): a worker may be reading
  // one, or about to.
  for (final alreadyReading in [false, true]) {
    final when = alreadyReading ? 'while a worker is at it' : 'before one is';
    test('🚨its project closed $when, '
        'the thaw ends with nothing kept and nothing told', () async {
      final store = BrushFrameStore();
      final k = key('a');
      parkCold(store, {k: inkSurface()});

      final thaw = store.thawAhead(k, canvasSize: canvasSize);
      if (alreadyReading) {
        await pumpEventQueue();
      }
      store.dispose();
      await thaw;

      expect(store.hotBakedSurfaceOrNull(k), isNull);
      expect(store.isCelParked(k), isFalse);
      expect(store.celsRefusedThisMoment, isEmpty);
    });
  }

  test('asked again while it runs, the same thaw — the cel is thawed '
      'once', () async {
    final store = BrushFrameStore();
    final k = key('a');
    parkCold(store, {k: inkSurface()});

    final first = store.thawAhead(k, canvasSize: canvasSize);
    final second = store.thawAhead(k, canvasSize: canvasSize);

    expect(second, same(first));
    await first;
    final hot = store.hotBakedSurfaceOrNull(k);
    await store.thawAhead(k, canvasSize: canvasSize);
    expect(
      store.hotBakedSurfaceOrNull(k),
      same(hot),
      reason: 'asked once it is hot, nothing is thawed again',
    );
  });

  test('nothing to thaw, nothing moves, and nothing waits for a worker — a '
      'hot cel, an empty one, and one kept at another size, which a read at '
      'this size never thaws', () async {
    final store = BrushFrameStore();
    final other = key('other');
    // A restore swaps the WHOLE store, so it goes first.
    parkCold(store, {other: inkSurface()});
    final hotKey = key('hot');
    final hot = inkSurface();
    store.storeBakedSurface(hotKey, hot);

    await whileNoWorkerIsFree(() async {
      expect(
        await answeredAtOnce([
          store.thawAhead(hotKey, canvasSize: canvasSize),
          store.thawAhead(key('empty'), canvasSize: canvasSize),
          store.thawAhead(other, canvasSize: bigger),
        ]),
        isTrue,
        reason: 'none of them stood in line',
      );
    });

    expect(store.hotBakedSurfaceOrNull(hotKey), same(hot));
    expect(store.celHasRenderableContent(key('empty')), isFalse);
    expect(store.isCelCold(other), isTrue, reason: 'still parked');
  });

  test('a cel hot and still in its file answers at once too — read here, it '
      'keeps its ref, and nothing is left to thaw', () async {
    final store = BrushFrameStore();
    final k = key('f');
    keepInAFile(store, {k: inkSurface(seed: 5)});
    final read = store.bakedSurfaceOrNull(k);
    expect(store.isCelFileBacked(k), isTrue, reason: 'premise: still kept');

    await whileNoWorkerIsFree(() async {
      expect(
        await answeredAtOnce([store.thawAhead(k, canvasSize: canvasSize)]),
        isTrue,
      );
    });

    expect(store.hotBakedSurfaceOrNull(k), same(read));
  });

  test('a cel kept anew at another size while it waits for a worker thaws '
      'nothing — a read at the size it was asked at never would', () async {
    final store = BrushFrameStore();
    final k = key('a');
    parkCold(store, {k: inkSurface()});
    late final Future<void> thaw;

    await whileNoWorkerIsFree(() async {
      thaw = store.thawAhead(k, canvasSize: canvasSize);
      parkCold(store, {k: inkSurface(canvas: bigger)});
    });
    await thaw;

    expect(store.isCelCold(k), isTrue, reason: 'still parked, at its size');
  });

  test('🚨a cel drawn on while it thaws keeps the drawing — the thaw is let '
      'go, never written over it', () async {
    final store = BrushFrameStore();
    final k = key('a');
    parkCold(store, {k: inkSurface()});

    final thaw = store.thawAhead(k, canvasSize: canvasSize);
    final drawn = inkSurface(seed: 9);
    store.storeBakedSurface(k, drawn);
    await thaw;

    expect(store.bakedSurfaceOrNull(k), same(drawn));
  });

  test('🚨a cel READ here while it thaws keeps what the read made — the '
      'thaw is let go, though the file still holds the bytes both '
      'read', () async {
    final store = BrushFrameStore();
    final k = key('f');
    keepInAFile(store, {k: inkSurface(seed: 5)});

    final thaw = store.thawAhead(k, canvasSize: canvasSize);
    final read = store.bakedSurfaceOrNull(k);
    await thaw;

    expect(read, isNotNull, reason: 'premise: the read thawed it here');
    expect(store.hotBakedSurfaceOrNull(k), same(read));
  });

  test('a cel that cooled after its thaw thaws again when asked — a thaw '
      'that ended is no answer for ever', () async {
    final store = BrushFrameStore();
    final k = key('f');
    final source = inkSurface(seed: 5);
    keepInAFile(store, {k: source});
    await store.thawAhead(k, canvasSize: canvasSize);
    // The cel used last never cools, so another is used after it.
    store
      ..storeBakedSurface(key('after'), inkSurface())
      ..hotCelByteBudget = 0
      ..coolToBudget();
    await store.drainCooling();
    expect(store.hotBakedSurfaceOrNull(k), isNull, reason: 'premise: cooled');
    store.hotCelByteBudget = 1 << 30;

    await store.thawAhead(k, canvasSize: canvasSize);

    expect(pixelsOf(store.hotBakedSurfaceOrNull(k)!), pixelsOf(source));
  });

  test('a linked row\'s key thaws the one cel its rows share', () async {
    final store = BrushFrameStore();
    final bank = key('a');
    const window = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('c'),
      layerId: LayerId('linked'),
      pictureId: PictureId.first(FrameId('a')),
    );
    parkCold(store, {bank: inkSurface()});
    store.setLinkResolver((k) => k == window ? bank : k);

    await store.thawAhead(window, canvasSize: canvasSize);

    expect(store.isCelCold(bank), isFalse);
  });

  test('a cel emptied while it thaws stays empty', () async {
    final store = BrushFrameStore();
    final k = key('a');
    parkCold(store, {k: inkSurface()});

    final thaw = store.thawAhead(k, canvasSize: canvasSize);
    store.storeBakedSurface(k, BitmapSurface(canvasSize: canvasSize));
    await thaw;

    expect(store.bakedSurfaceOrNull(k), isNull);
    expect(store.celHasRenderableContent(k), isFalse);
  });

  test('a cel parked anew while it thaws keeps its new bytes — the thaw of '
      'the old ones is let go', () async {
    final store = BrushFrameStore();
    final k = key('a');
    parkCold(store, {k: inkSurface()});

    final thaw = store.thawAhead(k, canvasSize: canvasSize);
    final again = inkSurface(seed: 11);
    parkCold(store, {k: again});
    await thaw;

    expect(store.isCelCold(k), isTrue, reason: 'the new bytes stay parked');
    expect(pixelsOf(store.bakedSurfaceOrNull(k)!), pixelsOf(again));
  });

  /// [k] parked as bytes no read decodes.
  BrushFrameStore storeOfBrokenBytes(BrushFrameKey k) {
    final bytes = Uint8List.fromList(coldBlobOf(k, inkSurface()).bytes);
    for (var i = bytes.length - 16; i < bytes.length; i += 1) {
      bytes[i] ^= 0xFF;
    }
    expect(
      () => BrushFrameStore()
        ..restoreBaked({k: AnicelCelBlob(bytes)})
        ..bakedSurfaceOrNone(k),
      throwsA(isA<CelUnreadableNow>()),
      reason: 'premise: the read here refuses them too',
    );
    return BrushFrameStore()..restoreBaked({k: AnicelCelBlob(bytes)});
  }

  test('🚨bytes that will not decode: the thaw completes and throws '
      'nothing, and the cel stays parked — its only copy', () async {
    final k = key('a');
    final store = storeOfBrokenBytes(k);

    await store.thawAhead(k, canvasSize: canvasSize);

    expect(store.isCelCold(k), isTrue);
  });

  group('a look made ahead ([BrushFrameStore.lookAhead]) — card '
      'one-cut-of-fnk02-holds-nine-gigabytes, Q1', () {
    test('🚨a parked cel looked at ahead is handed over, and the store is '
        'as it stood — parked, nothing hot, no picture seeded', () async {
      final store = BrushFrameStore();
      final k = key('a');
      final source = inkSurface();
      parkCold(store, {k: source});

      final looked = await store.lookAhead(k, canvasSize: canvasSize);

      expect(pixelsOf(looked!), pixelsOf(source));
      expect(store.isCelCold(k), isTrue);
      expect(store.hotBakedSurfaceOrNull(k), isNull);
      expect(store.hotBakedBytes, 0);
      expect(store.displayCacheOrNull(k), isNull);
    });

    test('🚨a cel in the saved file is thawed on a worker — while none is '
        'free the look waits, the cel not read here', () async {
      final store = BrushFrameStore();
      final k = key('f');
      final source = inkSurface(seed: 5);
      keepInAFile(store, {k: source});
      late final Future<BitmapSurface?> look;

      await whileNoWorkerIsFree(() async {
        look = store.lookAhead(k, canvasSize: canvasSize);
        expect(
          await answeredAtOnce([look]),
          isFalse,
          reason: 'it waits for a worker\'s turn',
        );
      });

      expect(pixelsOf((await look)!), pixelsOf(source));
      expect(store.isCelFileBacked(k), isTrue);
      expect(store.hotBakedBytes, 0);
    });

    test('nothing to thaw answers at once, as a look reads it — a hot cel '
        'as it is, an empty one, and one kept at another size', () async {
      final store = BrushFrameStore();
      final other = key('other');
      // A restore swaps the WHOLE store, so it goes first.
      parkCold(store, {other: inkSurface()});
      final hotKey = key('hot');
      store.storeBakedSurface(hotKey, inkSurface());
      final hot = store.hotBakedSurfaceOrNull(hotKey);

      await whileNoWorkerIsFree(() async {
        final looks = [
          store.lookAhead(hotKey, canvasSize: canvasSize),
          store.lookAhead(key('empty'), canvasSize: canvasSize),
          store.lookAhead(other, canvasSize: bigger),
        ];
        expect(
          await answeredAtOnce(looks),
          isTrue,
          reason: 'none of them stood in line',
        );
        expect(await looks[0], same(hot));
        expect(await looks[1], isNull);
        expect(await looks[2], isNull);
      });

      expect(store.isCelCold(other), isTrue, reason: 'still parked');
    });

    test('🚨a cel drawn on while it is looked at ahead: the look is of the '
        'drawing, which stays', () async {
      final store = BrushFrameStore();
      final k = key('a');
      parkCold(store, {k: inkSurface()});

      final look = store.lookAhead(k, canvasSize: canvasSize);
      final drawn = inkSurface(seed: 9);
      store.storeBakedSurface(k, drawn);

      expect(pixelsOf((await look)!), pixelsOf(drawn));
      expect(store.bakedSurfaceOrNull(k), same(drawn));
    });

    test('🚨a cel a use is thawing ahead is thawed once — a look of it '
        'waits for that thaw and reads the cel hot', () async {
      final store = BrushFrameStore();
      final k = key('a');
      parkCold(store, {k: inkSurface()});

      final thaw = store.thawAhead(k, canvasSize: canvasSize);
      final look = store.lookAhead(k, canvasSize: canvasSize);

      expect(
        celThawTurns.running,
        1,
        reason: 'one worker thaws it (⚠️a machine of one worker says so '
            'either way)',
      );
      await thaw;
      final looked = await look;
      expect(looked, isNotNull);
      expect(looked, same(store.hotBakedSurfaceOrNull(k)));
    });

    // ↩️It threw what the decode threw, where one whose file would not be
    // read answered none and was told (저장 2026-12-25).
    test('🚨bytes that will not decode: the look answers none, as the read '
        'here does, it is told torn, and the cel stays parked — its only '
        'copy', () async {
      final k = key('a');
      final store = storeOfBrokenBytes(k);

      expect(await store.lookAhead(k, canvasSize: canvasSize), isNull);

      expect(store.bakedSurfaceOrNull(k), isNull);
      expect(store.celsRefusedThisMoment, [k]);
      expect(store.unreadNow(k).why, CelReadMiss.torn);
      expect(store.isCelCold(k), isTrue);
    });
  });
}
