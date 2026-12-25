import 'dart:ffi';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/qa_cel_compressor.dart';
import 'package:anicel/src/native/qa_cel_unpress.dart';
import 'package:anicel/src/services/persistence/anicel_payload_codec.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:anicel/src/services/persistence/payload_stretches.dart';

import '../../helpers/cel_photo_fixture.dart';
import '../../helpers/cel_text_fixture.dart';

/// Card opening-one-big-picture-asks-for-twice-its-size (검증/서피스
/// 2026-12-26: a picture of 1,243 MB took the app from 1.84 to 3.86 GB as it
/// was opened): a cel past [PayloadStretches.whole] is read as it is
/// decompressed, holding what was drawn on it and not all it holds — and is
/// the very cel read whole.
void main() {
  const side = defaultCelTileSize;
  final tileBytes = BitmapTile.bytesFor(side);
  const across = 10;

  /// [name]'s tile, one of a kind.
  BitmapTile inkOf(int name) {
    final pixels = Uint8List(tileBytes);
    for (var at = 0; at < pixels.length; at += 4) {
      pixels[at] = (name * 20 + at ~/ 4) % 251;
      pixels[at + 1] = (at * name) % 199;
      pixels[at + 3] = 255;
    }
    return BitmapTile(size: side, pixels: pixels);
  }

  BitmapTile pouredWith(int word) => BitmapTile.ofOneColour(
    size: side,
    word: word,
  );

  /// [rows] of tiles, one in [inkEvery] drawn on and the rest one of three
  /// colours, with a text, photos and a file laid on it.
  BitmapSurface aCel({required int rows, required int inkEvery}) =>
      BitmapSurface(
        canvasSize: CanvasSize(width: across * side, height: rows * side),
        tiles: {
          for (var at = 0; at < across * rows; at += 1)
            TileCoord(x: at % across, y: at ~/ across): at % inkEvery == 0
                ? inkOf(at + 1)
                : pouredWith(const [0, 0xFF2040A0, 0x01020304][at % 3]),
        },
        texts: [
          textOf(7, words: '글자 하나', plate: {TileCoord(x: 1, y: 0): inkOf(9)}),
          textOf(8, plate: {TileCoord(x: 0, y: 0): pouredWith(0xFF000000)}),
        ],
        photos: [photoOf(3), photoOf(4, path: 'C:/pool/그림.png')],
        laidBounds: DirtyRegion(
          left: -5,
          top: 0,
          rightExclusive: 40,
          bottomExclusive: 30,
        ),
      );

  AnicelCelBlob blobOf(BitmapSurface surface) =>
      AnicelCelBlob.ofSurface(celTextTestKey, surface);

  /// What [entry] says, in values that outlive its reader.
  List<Object?> saidBy(AnicelCelEntry entry) {
    List<Object?> all(List<AnicelTileRecord> tiles) => [
      for (final (:x, :y, :pixels) in tiles) ...[
        (x, y),
        Uint8List.fromList(pixels),
      ],
    ];
    return [
      entry.key,
      entry.canvasSize,
      entry.tileSize,
      ...all(entry.tiles),
      for (final text in entry.texts) ...[
        text.id,
        text.content,
        ...all(text.plate),
      ],
      entry.photos,
      entry.laidBounds,
    ];
  }

  /// [read] with every cel read as it is decompressed.
  T asItIsRead<T>(T Function() read) {
    final whole = PayloadStretches.whole;
    PayloadStretches.whole = 0;
    try {
      return read();
    } finally {
      PayloadStretches.whole = whole;
    }
  }

  void nothingIsHeld() {
    expect(PayloadStretches.debugBlocks, 0);
    expect(QaCelUnpress.debugHeld, 0);
  }

  tearDown(nothingIsHeld);

  // Of several windows' length (4 MiB each), and of one tile's.
  final cels = {
    'drawn all over': aCel(rows: 16, inkEvery: 1),
    'poured': aCel(rows: 16, inkEvery: 7),
    'of a few tiles': aCel(rows: 1, inkEvery: 2),
    'of nothing': BitmapSurface(
      canvasSize: const CanvasSize(width: 10, height: 10),
    ),
  };

  for (final MapEntry(key: name, value: cel) in cels.entries) {
    test('🚨a cel $name read as it is decompressed is the cel read '
        'whole', () {
      final blob = blobOf(cel);
      final said = asItIsRead(() => blob.decoded(saidBy));

      final whole = blob.decoded(saidBy);
      expect(said.length, whole.length);
      for (var at = 0; at < said.length; at += 1) {
        expect(said[at], whole[at], reason: 'the ${at}th it says');
      }
    });
  }

  test('🚨a cel laid for a look so holds what was drawn on it, its spans '
      'lying there, and is given back whole', () {
    final blob = blobOf(aCel(rows: 16, inkEvery: 40));
    final AnicelLaidInPlace laid = asItIsRead(
      () => blob.laidInPlace((entry) => entry),
    );
    nothingIsHeld();

    final (inflated: whole, laid: _) = blob.laidInPlace((entry) => entry);
    addTearDown(() => LaidInPlace((laid: laid.laid, inflated: whole)));
    int bytesIn(List<BlockAt> blocks) =>
        blocks.fold(0, (sum, block) => sum + block.length);
    expect(bytesIn(whole), greaterThan(160 * tileBytes), reason: '⛔premise');
    expect(bytesIn(laid.inflated), 4 << 20);

    // The one list of a colour is asked its word once: past the first three,
    // every such tile is told the word one before it was.
    expect(
      Set<LaidPixels>.identity()
        ..addAll([
          for (final tile in laid.laid.tiles)
            if (tile.pixels is LaidWord) tile.pixels,
        ]),
      hasLength(3),
    );

    blob.decoded((entry) {
      for (final (at, tile) in laid.laid.tiles.indexed) {
        expect((tile.x, tile.y), (entry.tiles[at].x, entry.tiles[at].y));
        switch (tile.pixels) {
          case LaidWord(:final word):
            expect(at % 40, isNot(0));
            expect(oneWordOf(entry.tiles[at].pixels), word, reason: '$at');
          case LaidSpan(:final address, :final hasInk):
            expect(at % 40, 0);
            expect(hasInk, isTrue);
            expect(
              Pointer<Uint8>.fromAddress(address).asTypedList(tileBytes),
              entry.tiles[at].pixels,
              reason: '$at',
            );
          case LaidBlock():
            fail('a block was asked for the ${at}th');
        }
      }
    });

    final holding = LaidInPlace.debugHolding;
    LaidInPlace(laid).adopted(const {});
    expect(LaidInPlace.debugHolding, holding);
    for (final text in laid.laid.texts) {
      for (final tile in text.plate) {
        tile.pixels.giveBack();
      }
    }
  });

  test('a tile the cut made anew is laid in a block of its own', () {
    final blob = blobOf(aCel(rows: 1, inkEvery: 1));
    final laid = asItIsRead(
      () => blob.laidInPlace(
        (entry) => AnicelCelEntry(
          key: entry.key,
          canvasSize: entry.canvasSize,
          tileSize: entry.tileSize,
          tiles: [
            for (final (at, (:x, :y, :pixels)) in entry.tiles.indexed)
              (x: x, y: y, pixels: at == 3 ? Uint8List.fromList(pixels) : pixels),
          ],
        ),
      ),
    );
    for (final (at, tile) in laid.laid.tiles.indexed) {
      expect(tile.pixels, at == 3 ? isA<LaidBlock>() : isA<LaidSpan>());
    }
    LaidInPlace(laid).adopted(const {});
    laid.laid.tiles[3].pixels.giveBack();
  });

  group('🚨what is refused whole is refused so, and nothing is held '
      'after:', () {
    late AnicelCelBlob blob;
    setUp(() => blob = blobOf(aCel(rows: 16, inkEvery: 3)));

    /// [blob] with its payload as [damage] leaves it.
    AnicelCelBlob damaged(void Function(Uint8List bytes) damage, {int cut = 0}) {
      final bytes = Uint8List.fromList(
        Uint8List.sublistView(blob.bytes, 0, blob.byteLength - cut),
      );
      damage(bytes);
      return AnicelCelBlob(bytes);
    }

    void refused(AnicelCelBlob torn) {
      final asWhole = throwsA(isA<FormatException>());
      expect(() => torn.decoded(saidBy), asWhole, reason: '⛔premise');
      asItIsRead(() {
        expect(() => torn.decoded(saidBy), asWhole);
        expect(() => torn.laidInPlace((entry) => entry), asWhole);
      });
      nothingIsHeld();
    }

    test('a payload cut short', () => refused(damaged((_) {}, cut: 2000)));

    test('one whose last block is torn, past all the reader reads', () {
      refused(damaged((bytes) => bytes[bytes.length - 1] ^= 0x55));
    });

    test('one with more after its frame', () {
      refused(
        AnicelCelBlob(Uint8List.fromList([...blob.bytes, 1, 2, 3])),
      );
    });

    test('a cel whose stream ends before it does — in the last of what it '
        'says, in its texts, a tile short', () {
      final stream = decompressAnicelPayload(blob.codec, _payloadOf(blob));
      final head = blob.byteLength - _payloadOf(blob).length;
      for (final missing in [1, 16, 20000, tileBytes, 100 * tileBytes]) {
        final short = compressAnicelPayload(
          Uint8List.sublistView(stream, 0, stream.length - missing),
        );
        expect(short.codec, anicelCodecZstd, reason: '⛔premise');
        refused(
          AnicelCelBlob(
            Uint8List.fromList([
              ...Uint8List.sublistView(blob.bytes, 0, head),
              ...short.bytes,
            ]),
          ),
        );
      }
    });
  });

  test('one deflate wrote, and one of ${PayloadStretches.whole >> 20} MB at '
      'the most, is decompressed whole', () {
    final blob = blobOf(aCel(rows: 1, inkEvery: 2));
    expect(PayloadStretches.of(blob.codec, _payloadOf(blob)), isNull);
    QaCelCompressor.debugForceRefusal = true;
    final AnicelCelBlob deflated;
    try {
      deflated = blobOf(aCel(rows: 1, inkEvery: 2));
    } finally {
      QaCelCompressor.debugForceRefusal = false;
    }
    asItIsRead(() {
      expect(PayloadStretches.of(deflated.codec, _payloadOf(deflated)), isNull);
      expect(deflated.decoded(saidBy).length, blob.decoded(saidBy).length);
      final so = PayloadStretches.of(blob.codec, _payloadOf(blob));
      expect(so, isNotNull);
      so!.letGo();
    });
  });
}

/// The payload [blob] wraps: what follows its head.
Uint8List _payloadOf(AnicelCelBlob blob) =>
    Uint8List.sublistView(blob.bytes, AnicelCelBlob.headerLengthOf(blob.bytes));
