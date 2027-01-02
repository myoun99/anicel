import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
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
import 'package:anicel/src/services/persistence/scratch_file.dart';

import '../helpers/a_cel_of_one_tile.dart' show aCelFilled;
import '../helpers/a_project_showing_its_cels.dart';
import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/temp_dir.dart';

/// Card a-picture-written-over-is-kept-for-the-undo (관제 2026-12-31): a
/// picture laid on a cel — moved there, copied, or hung by a trade — is laid
/// over none. What stood there steps aside as it was kept, and stands there
/// again once the step is taken back ([CelsLaid]).
void main() {
  const size = CanvasSize(
    width: 2 * defaultCelTileSize,
    height: 2 * defaultCelTileSize,
  );

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );
  final from = key('from');
  final to = key('to');

  BitmapSurface inked(int seed) {
    final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
    for (var i = 0; i < pixels.length; i += 1) {
      pixels[i] = (i * seed * 31 + seed) & 0xFF;
    }
    return BitmapSurface(
      canvasSize: size,
      tileSize: defaultCelTileSize,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: defaultCelTileSize,
          pixels: pixels,
        ),
      },
    );
  }

  Uint8List? pixelsOf(BitmapSurface? surface) =>
      surface?.tiles[TileCoord(x: 0, y: 0)]?.pixels;

  /// What [store] shows for [cel], read as a render reads it.
  Uint8List? shown(BrushFrameStore store, BrushFrameKey cel) =>
      pixelsOf(store.bakedSurfaceOrNull(cel, read: CelRead.look));

  /// Every cel [store] keeps, in whichever tier.
  Set<BrushFrameKey> keptIn(BrushFrameStore store) {
    final kept = store.bakedSnapshotForSave();
    return {...kept.hot.keys, ...kept.cold.keys, ...kept.fileRefs.keys};
  }

  final moved = pixelsOf(inked(1));
  final stood = pixelsOf(inked(9));

  final tiers =
      <
        String,
        void Function(BrushFrameStore, Map<BrushFrameKey, BitmapSurface>)
      >{
        'in hand': (store, cels) => cels.forEach(store.storeBakedSurface),
        'parked in the room': parkCold,
        'kept in the saved file': keepInAFile,
      };
  final doors = <String, CelsLaid Function(BrushFrameStore)>{
    'a cel moved there': (store) => store.rekeyFrames([(from, to)]),
    'a cel carried there': (store) => store.carryCels([(from, to)]),
    'a cel copied there': (store) => store.copyCel(from, to),
    'a cel handed on there': (store) => store.celsHandedOn({
      to: [from],
    }),
  };

  for (final MapEntry(key: tier, value: keep) in tiers.entries) {
    for (final MapEntry(key: door, value: lay) in doors.entries) {
      test('🎯$door over a picture $tier: taken back, each stands where it '
          'did, kept as it was', () async {
        final store = BrushFrameStore();
        keep(store, {from: inked(1), to: inked(9)});
        final before = store.bakedSnapshotForSave();

        final laid = lay(store);
        expect(shown(store, to), moved);

        laid.takeBack();
        await ScratchFile.lettingGo;
        expect(shown(store, to), stood);
        expect(shown(store, from), moved);
        final after = store.bakedSnapshotForSave();
        expect(after.hot.keys.toSet(), before.hot.keys.toSet());
        expect(after.cold, before.cold, reason: 'the very parks');
        expect(after.fileRefs, before.fileRefs, reason: 'the very stretches');
      });
    }

    // The two kept each its own way: the one laid came to stand under what
    // stood there, or over it.
    for (final kept in [from, to]) {
      test('a cel laid where the one $tier is ${kept == from ? 'the cel laid' : 'what stood there'} '
          'and the other in hand: the same', () {
        for (final lay in doors.values) {
          final store = BrushFrameStore();
          keep(store, {kept: inked(kept == from ? 1 : 9)});
          final other = kept == from ? to : from;
          store.storeBakedSurface(other, inked(other == from ? 1 : 9));

          final laid = lay(store);
          expect(shown(store, to), moved);

          laid.takeBack();
          expect(shown(store, to), stood);
          expect(shown(store, from), moved);
          expect(keptIn(store), {from, to});
        }
      });
    }

    test('🎯two cels $tier handed on to each other at once: each shows what '
        'the other did, and back', () async {
      final store = BrushFrameStore();
      keep(store, {from: inked(1), to: inked(9)});
      final before = store.bakedSnapshotForSave();

      final laid = store.celsHandedOn({
        to: [from],
        from: [to],
      });
      expect(shown(store, to), moved);
      expect(shown(store, from), stood);

      laid.takeBack();
      await ScratchFile.lettingGo;
      expect(shown(store, to), stood);
      expect(shown(store, from), moved);
      final after = store.bakedSnapshotForSave();
      expect(after.cold, before.cold, reason: 'the very parks');
      expect(after.fileRefs, before.fileRefs, reason: 'the very stretches');
    });

    test('a cel hung there by another door over a picture $tier: the same',
        () {
      final store = BrushFrameStore();
      keep(store, {to: inked(9)});

      final laid = store.setAside([to]);
      expect(shown(store, to), isNull, reason: 'nothing to be laid over');
      store.storeBakedSurface(to, inked(1));

      laid.takeBack();
      expect(shown(store, to), stood);
      expect(keptIn(store), {to});
    });
  }

  test('a picture back in its stretch of the saved file is as saved as it '
      'was', () {
    for (final lay in doors.values) {
      final store = BrushFrameStore();
      keepInAFile(store, {from: inked(1), to: inked(9)});
      final unsaved = store.dirtyCelKeysSinceSave;

      final laid = lay(store);
      expect(store.dirtyCelKeysSinceSave, contains(to));

      laid.takeBack();
      expect(store.dirtyCelKeysSinceSave.intersection({from, to}), unsaved);
    }
  });

  test('a cel handed on shows the first of those that show anything — its '
      'own left as it is, and none where none does', () {
    final cleared = key('cleared');
    final third = key('third');
    final store = BrushFrameStore()
      ..storeBakedSurface(from, inked(1))
      ..storeBakedSurface(to, inked(9))
      ..storeBakedSurface(cleared, aCelFilled(size, const [0, 0, 0, 0]));

    store.celsHandedOn({
      third: [cleared, from, to],
      to: [to, from],
      from: const [],
    }).forGood();

    expect(shown(store, third), moved);
    expect(shown(store, to), stood);
    expect(shown(store, from), isNull);
    expect(keptIn(store), {third, to, cleared}, reason: 'nothing aside');
  });

  test('a cel handed on to itself stays in its stretch of the saved file, as '
      'saved as it was', () {
    final store = BrushFrameStore();
    keepInAFile(store, {to: inked(9)});
    final unsaved = store.dirtyCelKeysSinceSave;

    store.celsHandedOn({
      to: [to, from],
    }).forGood();

    expect(store.dirtyCelKeysSinceSave, unsaved);
    expect(store.fileCelKeys, [to]);
  });

  test('a cel hung where none stood is gone once it is taken back', () {
    final store = BrushFrameStore();

    final laid = store.setAside([to]);
    store.storeBakedSurface(to, inked(1));
    laid.takeBack();

    expect(shown(store, to), isNull);
    expect(store.celHasRenderableContent(to), isFalse);
  });

  test('what is told of the picture that steps aside goes with it and comes '
      'back with it', () {
    for (final lay in doors.values) {
      final store = BrushFrameStore()
        ..storeBakedSurface(from, inked(1))
        ..storeBakedSurface(to, inked(9))
        ..tellNotAsSaved(to);

      final laid = lay(store);
      expect(store.isNotAsSaved(to), isFalse, reason: "not the other's");

      laid.takeBack();
      expect(store.isNotAsSaved(to), isTrue);
      expect(store.isNotAsSaved(from), isFalse);
    }
  });

  test('said of a row that shows another\'s cel, it is said of that cel — '
      'told, settled, or come with a copy', () {
    final window = key('window');
    final store = BrushFrameStore()
      ..storeBakedSurface(to, inked(9))
      ..setLinkResolver((key) => key == window ? to : key);
    bool ofTheCel() {
      store.setLinkResolver(null);
      final told = store.isNotAsSaved(to);
      store.setLinkResolver((key) => key == window ? to : key);
      return told;
    }

    store.tellNotAsSaved(window);
    expect(ofTheCel(), isTrue);
    store.settleAsItIs(window);
    expect(ofTheCel(), isFalse);
    store.storeCopiedPicture(
      window,
      (surface: inked(1), notAsSaved: true),
      source: null,
    );
    expect(ofTheCel(), isTrue);
  });

  test('a copy told not to be what was saved leaves nothing of it on the '
      'cel it was laid on, drawn or not', () {
    for (final drawn in [true, false]) {
      final store = BrushFrameStore()
        ..storeBakedSurface(from, inked(1))
        ..tellNotAsSaved(from);
      if (drawn) {
        store.storeBakedSurface(to, inked(9));
      }

      final laid = store.copyCel(from, to);
      expect(store.isNotAsSaved(to), isTrue);

      laid.takeBack();
      expect(store.isNotAsSaved(to), isFalse, reason: 'drawn: $drawn');
      expect(store.isNotAsSaved(from), isTrue);
    }
  });

  test('an empty cel moved or copied over a picture shows nothing there — '
      'and the picture comes back', () {
    for (final lay in doors.values) {
      final store = BrushFrameStore()..storeBakedSurface(to, inked(9));

      final laid = lay(store);
      expect(shown(store, to), isNull);

      laid.takeBack();
      expect(shown(store, to), stood);
      expect(shown(store, from), isNull);
    }
  });

  test('a cel moved or copied onto itself, or moved twice in one step, is '
      'laid over nothing of its own', () {
    for (final lay in <CelsLaid Function(BrushFrameStore)>[
      (store) => store.rekeyFrames([(to, to)]),
      (store) => store.copyCel(to, to),
      (store) => store.celsHandedOn({
        to: [to],
      }),
      (store) => store.rekeyFrames([(from, to), (from, to)]),
    ]) {
      final store = BrushFrameStore()
        ..storeBakedSurface(from, inked(9))
        ..storeBakedSurface(to, inked(9));

      final laid = lay(store);
      expect(shown(store, to), stood);

      laid.takeBack();
      expect(shown(store, to), stood);
      expect(shown(store, from), stood);
    }
  });

  test('a cel named by the row that shows it through a link: what stands '
      'under it steps aside', () {
    final window = key('window');
    for (final lay in <CelsLaid Function(BrushFrameStore)>[
      (store) => store.carryCels([(from, window)]),
      (store) => store.copyCel(from, window),
      (store) {
        final laid = store.setAside([window]);
        store.storeBakedSurface(window, inked(1));
        return laid;
      },
    ]) {
      final store = BrushFrameStore()
        ..setLinkResolver((key) => key == window ? to : key)
        ..storeBakedSurface(from, inked(1))
        ..storeBakedSurface(to, inked(9));

      final laid = lay(store);
      expect(shown(store, window), moved);

      laid.takeBack();
      expect(shown(store, window), stood);
      expect(keptIn(store), {from, to});
    }
  });

  // 상담 2026-12-31: the table of links and the pictures are not put back in
  // one breath — a cel moves while the table still names it by what it was,
  // or by what it is again.
  group('a cel moved while the links name it another', () {
    late bool linked;
    late BrushFrameStore store;
    final picture = inked(1);

    /// A store in which [window] shows [cel] while they are [linked].
    void linking(BrushFrameKey window, BrushFrameKey cel) => store =
        BrushFrameStore()
          ..setLinkResolver((key) => linked && key == window ? cel : key);

    void showPicture(BrushFrameKey cel) => store
      ..storeBakedSurface(cel, picture)
      ..storeRebuiltDisplayCache(key: cel, previewSurface: picture)
      ..tellNotAsSaved(cel);

    test('🎯handed on to the row that showed it, and home again after the '
        'links are: it is drawn from the preview it had, and told of', () {
      linked = true;
      linking(to, from);
      showPicture(from);

      final laid = store.rekeyFrames([(from, to)]);
      linked = false;
      expect(store.isNotAsSaved(to), isTrue);
      expect(store.isNotAsSaved(from), isFalse);
      expect(store.validPreviewSurfaceOrNull(to), same(picture));

      linked = true;
      laid.takeBack();
      expect(store.validPreviewSurfaceOrNull(from), same(picture));
      expect(store.isNotAsSaved(from), isTrue);
      expect(shown(store, from), moved);
    });

    test('cleared once it was handed on, it is said to show nothing any '
        'more', () {
      linked = true;
      linking(to, from);
      showPicture(from);
      store.rekeyFrames([(from, to)]);
      linked = false;
      final told = store.celContentRevision.value;

      store.storeBakedSurface(
        to,
        BitmapSurface(
          canvasSize: size,
          tileSize: defaultCelTileSize,
          tiles: const {},
        ),
      );
      expect(store.celContentRevision.value, told + 1);
      expect(store.celsLastCrossed, {to});
    });

    test('🎯moved in with another, and home again while it still shows that '
        'one: the same', () {
      linked = false;
      linking(from, to);
      showPicture(from);

      final laid = store.rekeyFrames([(from, to)]);
      linked = true;
      laid.takeBack();
      linked = false;
      expect(store.validPreviewSurfaceOrNull(from), same(picture));
      expect(store.isNotAsSaved(from), isTrue);
      expect(store.isNotAsSaved(to), isFalse);
      expect(shown(store, to), isNull);
    });
  });

  test('a cel laid where an empty one was looked at is not drawn from what '
      'was seen there', () {
    for (final MapEntry(key: door, value: lay) in doors.entries) {
      final store = BrushFrameStore();
      keepInAFile(store, {from: inked(1)});
      store.storeRebuiltDisplayCache(
        key: to,
        previewSurface: BitmapSurface(
          canvasSize: size,
          tileSize: defaultCelTileSize,
          tiles: const {},
        ),
      );

      lay(store);
      expect(store.validPreviewSurfaceOrNull(to), isNull, reason: door);
      expect(shown(store, to), moved, reason: door);
    }
  });

  test('moves that lean on one another come back whole', () {
    final on = key('on');
    final store = BrushFrameStore()
      ..storeBakedSurface(from, inked(1))
      ..storeBakedSurface(to, inked(9))
      ..storeBakedSurface(on, inked(5));

    store.rekeyFrames([(from, to), (to, on)]).takeBack();

    expect(shown(store, from), moved);
    expect(shown(store, to), stood);
    expect(shown(store, on), pixelsOf(inked(5)));
    expect(keptIn(store), {from, to, on});
  });

  test('a copy is at a revision of its own each time, and the preview it '
      'was drawn from goes with it', () {
    final store = BrushFrameStore();
    keepInAFile(store, {to: inked(9)});
    final revisions = <int>{store.sourceRevisionOf(to)};
    for (final seed in [1, 2]) {
      final picture = inked(seed);
      store
        ..storeBakedSurface(from, picture)
        ..storeRebuiltDisplayCache(key: from, previewSurface: picture);

      final laid = store.copyCel(from, to);
      expect(store.validPreviewSurfaceOrNull(to), same(picture));
      expect(revisions.add(store.sourceRevisionOf(to)), isTrue);

      laid.takeBack();
      expect(store.validPreviewSurfaceOrNull(to), isNull);
      expect(revisions.add(store.sourceRevisionOf(to)), isTrue);
    }
  });

  test('laid for good, what stepped aside is let go of', () async {
    final store = BrushFrameStore();
    parkCold(store, {from: inked(1), to: inked(9)});
    final parked = store.coldBakedBytes;

    final laid = store.rekeyFrames([(from, to)])..forGood();
    await ScratchFile.lettingGo;
    expect(keptIn(store), {to});
    expect(store.coldBakedBytes, lessThan(parked));

    laid.takeBack();
    expect(shown(store, to), moved, reason: 'nothing is taken back');
  });

  group('a save between a step and its undo', () {
    const service = AnicelFileService();
    late Directory directory;
    late String path;
    setUp(() {
      directory = Directory.systemTemp.createTempSync('anicel-laid-over');
      path = '${directory.path}/project.anicel'.replaceAll(r'\', '/');
    });
    tearDown(() => deleteTempQuietly(directory));

    final project = showingCels(createDefaultProject(), [from, to]);

    for (final whole in [false, true]) {
      for (final MapEntry(key: door, value: lay) in doors.entries) {
        test('$door, the file ${whole ? 'written whole' : 'appended to'}: '
            'what it was laid over is there after the undo, and in the file '
            'the next save writes', () async {
          Future<void> save(BrushFrameStore store, {bool whole = false}) =>
              service.save(
                project: project,
                brushFrameStore: store,
                filePath: path,
                rewriteWhole: whole,
              );
          final first = BrushFrameStore()
            ..storeBakedSurface(from, inked(1))
            ..storeBakedSurface(to, inked(9));
          await save(first);
          final opened = await service.open(filePath: path);
          final store = BrushFrameStore()..restoreFromFile(opened.cels);

          final laid = lay(store);
          await save(store, whole: whole);
          expect(shown(store, to), moved);

          laid.takeBack();
          expect(shown(store, to), stood);
          expect(shown(store, from), moved);

          await save(store);
          final read = await service.open(filePath: path);
          final again = BrushFrameStore()..restoreFromFile(read.cels);
          expect(shown(again, to), stood);
          expect(shown(again, from), moved);
          expect(read.cels.keys.toSet(), {from, to});
        });
      }
    }
  });
}
