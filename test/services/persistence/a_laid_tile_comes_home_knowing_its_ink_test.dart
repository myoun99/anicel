import 'dart:ffi';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/native/tile_blocks.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';

/// A tile a worker lays comes home knowing whether it shows anything: the
/// worker read every byte, and the thread that adopts it reads none to know
/// (card `a-picture-lay-holds-the-raster-thread`, 2026-11-17 — a look
/// letting go of its cels asked it of every tile it shelled, on the UI
/// thread, some 27,000 tiles a sweep of the onion on).
///
/// What the worker said is told apart from what the bytes say by changing
/// the bytes after it laid them: an adoption that read them again would
/// answer the new bytes.
void main() {
  const side = 6;
  final length = BitmapTile.bytesFor(side);

  /// One pixel of red ink at the start, the rest clear: not one colour, so
  /// it lays a block.
  Uint8List inked() => Uint8List(length)
    ..[0] = 200
    ..[3] = 255;

  /// No alpha anywhere, but the colour bytes of the first pixel left
  /// behind — what an eraser leaves: not one colour, and nothing shows.
  Uint8List clearButColoured() => Uint8List(length)..[0] = 200;

  Uint8List bytesOf(LaidPixels laid) =>
      Pointer<Uint8>.fromAddress(
        (laid as LaidBlock).address,
      ).asTypedList(length);

  group('laid as a copy (LaidPixels.copyOf — a cel a worker thaws)', () {
    test('ink comes home known, its bytes unread', () {
      final laid = LaidPixels.copyOf(inked(), tileSize: side);
      expect(laid, isA<LaidBlock>());
      bytesOf(laid).fillRange(0, length, 0);

      expect(laid.adopted(side).hasInk, isTrue);
    });

    test('nothing shows comes home known too — colour bytes left behind '
        'are no ink', () {
      final laid = LaidPixels.copyOf(clearButColoured(), tileSize: side);
      expect(laid, isA<LaidBlock>());
      bytesOf(laid)[3] = 255;

      expect(laid.adopted(side).hasInk, isFalse);
    });
  });

  group('laid keeping its block (LaidPixels.keeping — a cut tile)', () {
    Pointer<Uint8> blockOf(Uint8List pixels) {
      final block = TileBlocks.alloc(length);
      block.asTypedList(length).setAll(0, pixels);
      return block;
    }

    test('ink comes home known, its bytes unread', () {
      final block = blockOf(inked());
      final laid = LaidPixels.keeping(
        block,
        block.asTypedList(length),
        tileSize: side,
      );
      expect(laid, isA<LaidBlock>());
      bytesOf(laid).fillRange(0, length, 0);

      expect(laid.adopted(side).hasInk, isTrue);
    });

    test('nothing shows comes home known too', () {
      final block = blockOf(clearButColoured());
      final laid = LaidPixels.keeping(
        block,
        block.asTypedList(length),
        tileSize: side,
      );
      expect(laid, isA<LaidBlock>());
      bytesOf(laid)[3] = 255;

      expect(laid.adopted(side).hasInk, isFalse);
    });
  });

  test('what a laid tile knows is what a tile of the same bytes answers '
      '(anyInkIn, the one asker)', () {
    for (final pixels in [inked(), clearButColoured()]) {
      expect(
        LaidPixels.copyOf(pixels, tileSize: side).adopted(side).hasInk,
        BitmapTile(size: side, pixels: pixels).hasInk,
      );
    }
  });

  // Card the-ui-isolate-still-waits-for-the-gpu-in-places, the ink box: a
  // block is a cel's that is stood on or edited, and a transform asks its
  // box at once; a span is a look's, which asks none.
  group('and the box its ink fills (inkBoundsIn)', () {
    /// Ink at (1, 4) and (3, 2): a box from (1, 2) to past (3, 4).
    Uint8List boxed() => Uint8List(length)
      ..[(4 * side + 1) * 4 + 3] = 9
      ..[(2 * side + 3) * 4 + 3] = 255;
    const box = (left: 1, top: 2, rightExclusive: 4, bottomExclusive: 5);

    test('a block comes home knowing it, its bytes unread', () {
      final copied = LaidPixels.copyOf(boxed(), tileSize: side);
      final block = TileBlocks.alloc(length);
      final bytes = block.asTypedList(length)..setAll(0, boxed());
      final kept = LaidPixels.keeping(block, bytes, tileSize: side);
      for (final laid in [copied, kept]) {
        bytesOf(laid).fillRange(0, length, 0);
        final tile = laid.adopted(side);
        expect(tile.inkBoundsKnown, isTrue);
        expect(tile.inkBounds, box);
      }
    });

    test('a span comes home knowing whether it shows anything alone', () {
      final bytes = TileBlocks.alloc(length);
      addTearDown(() => TileBlocks.free(bytes));
      for (final (pixels, shows) in [
        (boxed(), true),
        (clearButColoured(), false),
      ]) {
        final lying = bytes.asTypedList(length)..setAll(0, pixels);
        final laid = LaidPixels.inPlace(lying, bytes.address);
        expect(laid, isA<LaidSpan>());
        lying.fillRange(0, length, 0);
        final tile = laid.adopted(side);
        expect(tile.hasInk, shows);
        expect(tile.inkBoundsKnown, !shows, reason: 'none to know of');
      }
    });
  });
}
