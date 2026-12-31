import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/caught_errors.dart';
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

import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/cels_parked_cold.dart';

/// [BrushFrameStore.readWhetherOnePicture]: whether two cels that were one
/// still show one picture — what the re-link window says of each (card
/// a-cel-changed-apart-is-replaced-without-a-word, 2026-12-31) — and how
/// much of it is known with nothing read
/// ([BrushFrameStore.knownToShowOnePicture]).
void main() {
  const side = defaultCelTileSize;
  const size = CanvasSize(width: 2 * side, height: 2 * side);

  BrushFrameKey key(String cut) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: CutId(cut),
    layerId: const LayerId('l'),
    pictureId: const PictureId.first(FrameId('x')),
  );
  final one = key('one');
  final two = key('two');

  /// Two tiles, the second one [seed]'s.
  BitmapSurface inked(int seed, {CanvasSize canvasSize = size}) {
    BitmapTile tile(int seed) {
      final pixels = Uint8List(side * side * 4);
      for (var i = 0; i < pixels.length; i += 1) {
        pixels[i] = (i * seed * 31 + seed) & 0xFF;
      }
      return BitmapTile(size: side, pixels: pixels);
    }

    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: side,
      tiles: {
        TileCoord(x: 0, y: 0): tile(7),
        TileCoord(x: 1, y: 0): tile(seed),
      },
    );
  }

  /// What [store] says of the two, asked either way round and read where it
  /// has to be — and whether it knew it with nothing read.
  Future<({bool one, bool known})> told(BrushFrameStore store) async {
    final known = store.knownToShowOnePicture(one, two);
    final read = await store.readWhetherOnePicture(one, two);
    expect(store.knownToShowOnePicture(two, one), known);
    expect(await store.readWhetherOnePicture(two, one), read);
    expect(known, anyOf(isNull, read));
    return (one: read, known: known != null);
  }

  final keeps =
      <
        String,
        void Function(BrushFrameStore, Map<BrushFrameKey, BitmapSurface>)
      >{
        'in hand': (store, cels) => cels.forEach(store.storeBakedSurface),
        'parked': parkCold,
        'in the saved file, each under its name': keepInAFile,
      };
  for (final MapEntry(key: how, value: keep) in keeps.entries) {
    test('kept $how: one picture is one, and another pixel makes two', () async {
      final known = how == 'in hand';
      final store = BrushFrameStore();
      keep(store, {one: inked(1), two: inked(1)});
      expect(await told(store), (one: true, known: known));

      final apart = BrushFrameStore();
      keep(apart, {one: inked(1), two: inked(2)});
      expect(await told(apart), (one: false, known: known));
    });

    test('one kept $how, the other in hand: the same, and none is kept hot '
        'for it', () async {
      for (final (seed, answer) in [(1, true), (2, false)]) {
        final store = BrushFrameStore();
        keep(store, {one: inked(1)});
        store.storeBakedSurface(two, inked(seed));
        final hot = store.hotBakedBytes;

        expect((await told(store)).one, answer);
        expect(store.hotBakedBytes, hot);
      }
    });
  }

  test('a copy never drawn on is known by where it lies: no file is '
      'read', () async {
    final store = BrushFrameStore();
    final refs = keepInAFile(store, {one: inked(1)});
    store.copyCel(one, two);
    for (final ref in refs.values) {
      File(ref.filePath).deleteSync();
    }

    expect(await told(store), (one: true, known: true));
  });

  test('two whose bytes are one\'s under another name are one, unthawed — '
      'these no thaw could read', () async {
    final torn = _torn(coldBlobOf(one, inked(1)));
    expect(torn.toSurface, throwsA(anything), reason: '⛔premise: torn');
    final store = BrushFrameStore();
    final refs = keepInAFile(store, {one: inked(1), two: inked(1)});
    store.restoreFromFile({
      for (final MapEntry(:key, value: ref) in refs.entries)
        key: ref.movedTo(length: _written(ref.filePath, torn.named(key))),
    });

    expect(await told(store), (one: true, known: false));
  });

  test('two that will not read are not said to be one', () async {
    final store = BrushFrameStore();
    keepInAFileThatIsGone(store, {one: inked(1), two: inked(1)});

    expect(await told(store), (one: false, known: false));
  });

  test('nor is one whose kept bytes are torn — and that is heard', () async {
    CaughtErrors.forget();
    addTearDown(CaughtErrors.forget);
    final store = BrushFrameStore();
    final refs = keepInAFile(store, {one: inked(1), two: inked(1)});
    final torn = _torn(coldBlobOf(two, inked(1)));
    store.restoreFromFile({
      one: refs[one]!,
      two: refs[two]!.movedTo(length: _written(refs[two]!.filePath, torn)),
    });

    expect(await told(store), (one: false, known: false));
    expect(CaughtErrors.lines(), isNotEmpty);
  });

  test('a cel that shows nothing is one with another that does — never '
      'drawn, or cleared', () async {
    final cleared = BitmapSurface(
      canvasSize: size,
      tileSize: side,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: side,
          pixels: Uint8List(side * side * 4),
        ),
      },
    );
    final store = BrushFrameStore();
    expect(await told(store), (one: true, known: true));

    store.storeBakedSurface(one, cleared);
    expect(await told(store), (one: true, known: true));

    store.storeBakedSurface(two, inked(1));
    expect(await told(store), (one: false, known: true));
  });

  test('on another canvas it is another picture', () async {
    final store = BrushFrameStore()
      ..storeBakedSurface(one, inked(1))
      ..storeBakedSurface(
        two,
        inked(1, canvasSize: const CanvasSize(width: 3 * side, height: side)),
      );

    expect(await told(store), (one: false, known: true));
  });

  test('two rows on one cel show one picture, whatever it is', () async {
    final store = BrushFrameStore()
      ..setLinkResolver((key) => key == two ? one : key);
    keepInAFileThatIsGone(store, {one: inked(1)});

    expect(await told(store), (one: true, known: true));
  });
}

/// [blob] with the last half of its bytes gone: no thaw reads it.
AnicelCelBlob _torn(AnicelCelBlob blob) => AnicelCelBlob(
  Uint8List.fromList(blob.bytes)
    ..fillRange(blob.bytes.length ~/ 2, blob.bytes.length, 7),
);

/// [blob] written over the file at [path]: how many bytes it is.
int _written(String path, AnicelCelBlob blob) {
  File(path).writeAsBytesSync(blob.bytes);
  return blob.byteLength;
}
