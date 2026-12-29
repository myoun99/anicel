import 'dart:ffi';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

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
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/native/qa_cel_compressor.dart';
import 'package:anicel/src/native/tile_blocks.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_payload_codec.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';

import '../helpers/cels_kept_in_a_file.dart';

/// 🚨Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
/// (관제 2026-12-04): a look's thaw lays each tile of its drawing where it
/// lies in the bytes the cel was inflated into
/// ([AnicelCelBlob.laidInPlace]) — no block a tile — and the engine stores
/// its shell from there; those bytes are given back once nothing waits on
/// them ([LaidInPlace]). How the ledger hands the bytes back is the
/// ledger's (a_looks_thaw_stored_as_a_shell_gives_its_blocks_back_test).
///
/// ⚠️Blocks are counted as this isolate asked for them and let them go
/// ([TileBlocks.debugAskedHere], [TileBlocks.debugFreedHere]), not by the
/// process's books, which count every thread's and isolate's: they went
/// 28 → 29 twice in a busy wide run, green alone (관제 12-16, card
/// the-thaw-pin-counts-the-whole-process-s-blocks). 🔬Whose block it was
/// is not known: 400 looks in four processes at once laid none past their
/// own (브러시/렌더링 12-16, a probe of this file's look). What each test
/// says is what it counts — its own isolate's blocks, and the look's
/// tiles —, and a reason names which moved.
void main() {
  const side = defaultCelTileSize;
  final bytes = BitmapTile.bytesFor(side);
  const canvasSize = CanvasSize(width: 3 * side, height: side);
  final inked = TileCoord(x: 0, y: 0);
  final clear = TileCoord(x: 1, y: 0);
  final cut = TileCoord(x: 2, y: 0);

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  Uint8List inkOf(int seed) {
    final pixels = Uint8List(bytes);
    for (var i = 0; i < pixels.length; i += 4) {
      pixels[i] = (seed * 20 + i ~/ 4) % 251;
      pixels[i + 3] = 255;
    }
    return pixels;
  }

  /// A cel of an inked tile, a clear one and another inked one.
  BitmapSurface aCel() => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: side,
    tiles: {
      inked: BitmapTile(size: side, pixels: inkOf(4)),
      clear: BitmapTile(size: side, pixels: Uint8List(bytes)),
      cut: BitmapTile(size: side, pixels: inkOf(6)),
    },
  );

  AnicelCelBlob aBlob() =>
      AnicelCelBlob.ofSurface(key('f'), aCel(), bytesOf: readTilesInPlace);

  /// [blob] — [aCel]'s — laid in place, the cut making its third tile anew:
  /// a copy of its bytes, as a wall crossing it makes one.
  AnicelLaidInPlace laidInPlace([AnicelCelBlob? blob]) =>
      (blob ?? aBlob()).laidInPlace(
        (entry) => AnicelCelEntry(
          key: entry.key,
          canvasSize: entry.canvasSize,
          tileSize: entry.tileSize,
          tiles: [
            for (final (:x, :y, :pixels) in entry.tiles)
              (
                x: x,
                y: y,
                pixels: x == cut.x ? Uint8List.fromList(pixels) : pixels,
              ),
          ],
        ),
      );

  LaidPixels pixelsAt(AnicelLaidCel laid, TileCoord at) => laid.tiles
      .singleWhere((tile) => tile.x == at.x && tile.y == at.y)
      .pixels;

  /// A tile the engine stored, by the address it was stored from.
  BitmapTile aStoredTile() => BitmapTile.ofOneColour(size: side, word: 0);

  test('🚨the drawing\'s tiles are laid where they lie — no block asked '
      'for one —, one of one colour as its word, and one the cut made anew '
      'copied', () {
    final blob = aBlob();
    final blocks = TileBlocks.debugAskedHere(bytes);
    final laid = laidInPlace(blob);
    final held = LaidInPlace(laid);
    addTearDown(() {
      held.adopted(const {});
      pixelsAt(laid.laid, cut).giveBack();
    });

    final span = pixelsAt(laid.laid, inked);
    expect(span, isA<LaidSpan>());
    expect(
      Pointer<Uint8>.fromAddress((span as LaidSpan).address).asTypedList(bytes),
      inkOf(4),
      reason: 'its bytes where they lie',
    );
    expect(span.hasInk, isTrue);
    expect(pixelsAt(laid.laid, clear), isA<LaidWord>());
    expect(pixelsAt(laid.laid, cut), isA<LaidBlock>());
    expect(
      TileBlocks.debugAskedHere(bytes),
      blocks + 1,
      reason: 'the one block is the copy\'s',
    );
  });

  test('a cel deflate wrote — the floor — is laid in place as one zstd '
      'wrote', () {
    QaCelCompressor.debugForceRefusal = true;
    final AnicelCelBlob blob;
    try {
      blob = aBlob();
    } finally {
      QaCelCompressor.debugForceRefusal = false;
    }
    expect(blob.codec, anicelCodecDeflate, reason: '⛔premise');
    final held = LaidInPlace(laidInPlace(blob));
    addTearDown(() {
      held.adopted(const {});
      pixelsAt(held.cel, cut).giveBack();
    });

    final span = pixelsAt(held.cel, inked);
    expect(span, isA<LaidSpan>());
    expect(
      Pointer<Uint8>.fromAddress((span as LaidSpan).address).asTypedList(bytes),
      inkOf(4),
    );
  });

  test('a span adopted is a tile of its own bytes, the inflated bytes given '
      'back after', () {
    final holding = LaidInPlace.debugHolding;
    final held = LaidInPlace(laidInPlace());

    final BitmapSurface surface;
    try {
      surface = laidCelSurface(held.cel);
    } finally {
      held.adopted(const {});
    }

    expect(LaidInPlace.debugHolding, holding);
    expect(surface.tiles[inked]!.hasItsBytesHere, isTrue);
    expect(surface.tiles[inked]!.pixels, inkOf(4));
    expect(surface.tiles[cut]!.pixels, inkOf(6));
  });

  group('🚨the inflated bytes are given back once nothing waits on them', () {
    late AnicelLaidInPlace laid;
    late int span;
    late int holding;
    setUp(() {
      holding = LaidInPlace.debugHolding;
      laid = laidInPlace();
      span = (pixelsAt(laid.laid, inked) as LaidSpan).address;
      addTearDown(() => pixelsAt(laid.laid, cut).giveBack());
    });

    test('the engine\'s copy read after the adoption: at the copy', () {
      final held = LaidInPlace(laid)..adopted({span: aStoredTile()});
      expect(LaidInPlace.debugHolding, holding + 1, reason: 'the copy waits');

      held.copied([span]);

      expect(LaidInPlace.debugHolding, holding);
    });

    test('the engine\'s copy read before the adoption ends: at the '
        'adoption', () {
      final held = LaidInPlace(laid)..copied([span]);
      expect(
        LaidInPlace.debugHolding,
        holding + 1,
        reason: 'the adoption waits',
      );

      held.adopted({span: aStoredTile()});

      expect(LaidInPlace.debugHolding, holding);
    });

    test('a span the engine did not store: at the adoption', () {
      LaidInPlace(laid).adopted(const {});

      expect(LaidInPlace.debugHolding, holding);
    });
  });

  test('a block of its own the engine\'s copy has read is given back', () {
    final laid = laidInPlace();
    final held = LaidInPlace(laid);
    final block = (pixelsAt(laid.laid, cut) as LaidBlock).address;
    final freed = TileBlocks.debugFreedHere;

    held
      ..adopted({block: aStoredTile()})
      ..copied([block]);

    expect(TileBlocks.debugFreedHere, freed + 1);
  });

  test('🚨a look\'s thaw on the engine reads the cel\'s pixels — its bytes '
      'given back only once the engine\'s copy has read them — and asks no '
      'block for a tile', () async {
    expect(side, gpuTileSide, reason: '⛔premise: the engine stores it');
    final store = BrushFrameStore(shells: EngineTileLedger(appGpuEngine));
    keepInAFile(store, {key('f'): aCel()});
    final holding = LaidInPlace.debugHolding;
    final blocks = TileBlocks.debugAskedHere(bytes);

    final looked = (await store.lookAhead(key('f'), canvasSize: canvasSize))!;

    // No block a tile: laid where they lie on the worker — the codec's
    // laying, the first test's —, and each with ink stored on the engine,
    // none adopted as a copy of its own (a span the engine did not store
    // would be).
    for (final at in [inked, cut]) {
      expect(looked.tiles[at]!.isOnEngine, isTrue, reason: '$at');
      expect(looked.tiles[at]!.hasItsBytesHere, isFalse, reason: '$at');
    }
    expect(
      TileBlocks.debugAskedHere(bytes),
      blocks,
      reason: 'no block asked here as the look was adopted',
    );
    final tile = looked.tiles[inked]!;
    await appGpuEngine.done();
    await pumpEventQueue();
    expect(LaidInPlace.debugHolding, holding);
    // Spoiled as they are given back in a debug build: a copy that read
    // them after would read that.
    expect(tile.pixels, inkOf(4));
    expect(looked.tiles[cut]!.pixels, inkOf(6));
  });
}
