import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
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
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:anicel/src/services/persistence/scratch_cel_files.dart';

import '../helpers/a_project_showing_its_cels.dart';
import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/project_scratch_folder.dart';

/// R20-A1 two-tier baked truth: cold cels are encoded+compressed blobs
/// (the same bytes the archive stores), materialize byte-exactly on
/// first access, and over-budget hot cels cool back down in LRU order.
/// Representation must never change existence or bytes.
void main() {
  // Two tiles across and down, on the engine's side.
  const canvasSize = CanvasSize(
    width: 2 * defaultCelTileSize,
    height: 2 * defaultCelTileSize,
  );

  BrushFrameKey key({String layer = 'l', String frame = 'f'}) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(layer),
    frameId: FrameId(frame),
  );

  BitmapSurface inkSurface({int seed = 1}) {
    final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
    for (var i = 0; i < pixels.length; i += 1) {
      pixels[i] = (i * seed * 31 + seed) & 0xFF;
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: defaultCelTileSize,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: defaultCelTileSize,
          pixels: pixels,
        ),
      },
    );
  }

  test('a restore ACCOUNTS for the bytes it took on — a tier put that '
      'forgot its increment would read as free RAM', () {
    final store = BrushFrameStore();
    final a = key(frame: 'a');
    final b = key(frame: 'b');
    final blobs = parkCold(store, {a: inkSurface(), b: inkSurface(seed: 3)});

    expect(
      store.coldBakedBytes,
      blobs.values.fold<int>(0, (sum, blob) => sum + blob.bytes.length),
    );
    expect(store.hotBakedBytes, 0);

    // …and a swap to the FILE tier hands the whole cold account back.
    store.restoreFromFile(const {});
    expect(store.coldBakedBytes, 0);
  });

  test('a restored (cold) cel counts as content, materializes byte-exactly '
      'on first access and promotes to hot', () {
    final store = BrushFrameStore();
    final k = key();
    final source = inkSurface();
    parkCold(store, {k: source});

    expect(
      store.celHasRenderableContent(k),
      isTrue,
      reason: 'representation is not existence',
    );
    expect(store.isCelCold(k), isTrue);
    expect(store.hotBakedBytes, 0);

    final materialized = store.bakedSurfaceOrNull(k)!;
    expect(store.isCelCold(k), isFalse);
    expect(
      materialized.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      source.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'cold → hot round trip is byte-exact',
    );
    expect(
      identical(store.bakedSurfaceOrNull(k), materialized),
      isTrue,
      reason: 'promotion is once — later reads hit the hot tier',
    );
    expect(
      identical(store.displayCacheOrNull(k)?.previewSurface, materialized),
      isTrue,
      reason: 'promotion reseeds the display cache like open used to',
    );
  });

  test('currentSurfaceWithoutReplay materializes a size-matched cold cel '
      'and rejects a mismatched one', () {
    final store = BrushFrameStore();
    final k = key();
    parkCold(store, {k: inkSurface()});

    expect(
      store.currentSurfaceWithoutReplay(
        k,
        canvasSize: const CanvasSize(width: 99, height: 99),
      ),
      isNull,
      reason: 'the cold header carries the size — no inflate to reject',
    );
    expect(store.isCelCold(k), isTrue, reason: 'rejection must not promote');

    expect(
      store.currentSurfaceWithoutReplay(k, canvasSize: canvasSize),
      isNotNull,
    );
    expect(store.isCelCold(k), isFalse);
  });

  test('over-budget hot cels COOL in LRU order; the most recent never '
      'cools; cooled bytes survive exactly', () async {
    final store = BrushFrameStore()..hotCelByteBudget = 0;
    final k1 = key(frame: 'f1');
    final k2 = key(frame: 'f2');
    final s1 = inkSurface(seed: 3);
    store.storeBakedSurface(k1, s1);
    store.storeBakedSurface(k2, inkSurface(seed: 5));
    await store.drainCooling();

    expect(store.isCelCold(k1), isTrue, reason: 'LRU victim cools first');
    expect(
      store.isCelCold(k2),
      isFalse,
      reason: 'the most recently used cel NEVER cools',
    );
    expect(
      store.displayCacheOrNull(k1),
      isNull,
      reason: 'the derived alias must drop or nothing frees',
    );
    expect(store.celHasRenderableContent(k1), isTrue);

    final back = store.bakedSurfaceOrNull(k1)!;
    expect(
      back.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      s1.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'hot → cold → hot round trip is byte-exact',
    );
  });

  test(
    'a donation onto a cold key replaces it (hot wins, cold dropped)',
    () async {
      final store = BrushFrameStore();
      final k = key();
      parkCold(store, {k: inkSurface(seed: 7)});

      final donated = inkSurface(seed: 9);
      store.storeBakedSurface(k, donated);
      expect(store.isCelParked(k), isFalse);
      expect(identical(store.bakedSurfaceOrNull(k), donated), isTrue);
    },
  );

  test('🚨 bakedSnapshotForSave hands the save a REF to the parked bytes, '
      'not the bytes — nothing re-encodes and nothing is resident', () {
    // 🪦This used to assert `identical(snapshot.cold[k], blob)`: the cold
    // tier was RAM, so the save was handed the very blob object. That is
    // the thing this round removed — a save of a project big enough to
    // have cooled anything had every one of those blobs resident at once,
    // on top of what the save itself needed. The claim that survives is
    // the one that mattered: **the save re-encodes nothing**, which a ref
    // to the already-encoded bytes says just as well.
    final store = BrushFrameStore();
    final k = key();
    final blob = parkCold(store, {k: inkSurface()})[k]!;

    final snapshot = store.bakedSnapshotForSave();
    expect(snapshot.hot, isEmpty);
    final parked = snapshot.cold[k];
    expect(parked, isNotNull);
    expect(
      parked!.length,
      blob.bytes.length,
      reason: 'the same encoded bytes, whole — a re-encode would land on '
          'a different length as often as not',
    );
    expect(
      File(parked.filePath).readAsBytesSync(),
      blob.bytes,
      reason: '⛔byte for byte. This is the only copy of that picture '
          'outside the hot tier, so「a ref exists」is not the claim — the '
          'bytes behind it are.',
    );
    expect(
      parked.dataOffset,
      0,
      reason: 'one cel, one file: a scratch ref is always at the start',
    );
  });

  test('rekeyFrames moves a COLD cel with its key', () {
    final store = BrushFrameStore();
    final from = key(layer: 'a');
    final to = key(layer: 'b');
    parkCold(store, {from: inkSurface()});

    store.rekeyFrames([(from, to)]);

    expect(store.celHasRenderableContent(from), isFalse);
    expect(store.isCelCold(to), isTrue);
    expect(store.bakedSurfaceOrNull(to), isNotNull);
  });

  test('a FILE-BACKED cel counts as content, materializes byte-exactly, '
      'keeps its ref through the clean promotion, and re-cools for FREE '
      '(no encode, no cold blob) — R22-C', () async {
    final store = BrushFrameStore();
    final k = key(frame: 'f1');
    final s = inkSurface(seed: 19);
    keepInAFile(store, {k: s});

    expect(store.celHasRenderableContent(k), isTrue);
    expect(store.isCelFileBacked(k), isTrue);
    expect(store.hotBakedBytes, 0);
    expect(store.dirtyCelKeysSinceSave, isEmpty);
    expect(
      store.currentSurfaceWithoutReplay(
        k,
        canvasSize: const CanvasSize(width: 99, height: 99),
      ),
      isNull,
      reason: 'the ref carries the size — no disk read to reject',
    );

    final surface = store.bakedSurfaceOrNull(k)!;
    expect(
      surface.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      s.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'file → hot round trip is byte-exact',
    );
    expect(
      store.isCelFileBacked(k),
      isTrue,
      reason: 'a CLEAN promotion keeps the ref — the file bytes still match',
    );

    // Re-cooling the clean cel drops the hot bytes for free.
    store.hotCelByteBudget = 0;
    final k2 = key(frame: 'f2');
    store.storeBakedSurface(k2, inkSurface(seed: 21));
    await store.drainCooling();
    expect(store.isCelCold(k), isFalse, reason: 'free drop — no cold blob');
    expect(store.isCelFileBacked(k), isTrue);
    expect(store.celHasRenderableContent(k), isTrue);
    expect(
      store.bakedSurfaceOrNull(k)!.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      s.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'the dropped cel reads back from the file byte-exactly',
    );
  });

  test('edits mark cels dirty, adoptSavedFile clears and refs them, and '
      'a re-edit kills the stale ref', () {
    final store = BrushFrameStore();
    final k = key();
    store.storeBakedSurface(k, inkSurface());
    expect(store.dirtyCelKeysSinceSave, {k});

    store.adoptSavedFile({
      k: const AnicelCelFileRef(
        filePath: 'unused.anicel',
        dataOffset: 0,
        length: 1,
        canvasSize: canvasSize,
        tileSize: defaultCelTileSize,
        photoPaths: [],
        showsSomething: true,
      ),
    }, dirtyTicksAtSnapshot: store.bakedSnapshotForSave().dirtyTicks);
    expect(store.dirtyCelKeysSinceSave, isEmpty);
    expect(store.isCelFileBacked(k), isTrue);
    expect(
      store.bakedSurfaceOrNull(k),
      isNotNull,
      reason: 'the hot surface stays resident through adoption',
    );

    // Session seeding re-donates the IDENTICAL surface on every cel
    // view — that must stay a clean no-op or every viewed cel would
    // re-save.
    store.storeBakedSurface(k, store.bakedSurfaceOrNull(k)!);
    expect(store.dirtyCelKeysSinceSave, isEmpty);
    expect(store.isCelFileBacked(k), isTrue);

    store.storeBakedSurface(k, inkSurface(seed: 3));
    expect(store.dirtyCelKeysSinceSave, {k});
    expect(
      store.isCelFileBacked(k),
      isFalse,
      reason: 'an edit invalidates the saved bytes',
    );
  });

  test('a stroke landing WHILE a save is in flight survives the adoption', () {
    // The save snapshots at its start and adopts at its end; a cel edited
    // in between holds pixels the save never wrote. Adopting its ref
    // anyway — which the old wholesale dirty-clear paired with — marked
    // the stroke clean (the next incremental save skipped it) and handed
    // cooling a "free drop" that reverted the pixels to the file's:
    // total, silent loss. The pen already down when Ctrl+S fired was the
    // reachable case.
    final store = BrushFrameStore();
    final edited = key(frame: 'edited');
    final untouched = key(frame: 'untouched');
    store.storeBakedSurface(edited, inkSurface());
    store.storeBakedSurface(untouched, inkSurface(seed: 11));

    // The save begins: snapshot captured.
    final snapshot = store.bakedSnapshotForSave();
    // ...and while it runs, the pen lands on one cel.
    final midSaveInk = inkSurface(seed: 3);
    store.storeBakedSurface(edited, midSaveInk);

    AnicelCelFileRef ref() => const AnicelCelFileRef(
      filePath: 'unused.anicel',
      dataOffset: 0,
      length: 1,
      canvasSize: canvasSize,
      tileSize: defaultCelTileSize,
      photoPaths: [],
      showsSomething: true,
    );
    store.adoptSavedFile({
      edited: ref(),
      untouched: ref(),
    }, dirtyTicksAtSnapshot: snapshot.dirtyTicks);

    expect(
      store.dirtyCelKeysSinceSave,
      {edited},
      reason: 'the mid-save edit keeps its mark — the next save writes it',
    );
    expect(
      store.isCelFileBacked(edited),
      isFalse,
      reason: 'the stale ref must not land: cooling would treat it as a '
          'free drop and revert the cel to the pre-stroke bytes',
    );
    expect(
      identical(store.bakedSurfaceOrNull(edited), midSaveInk),
      isTrue,
      reason: 'the new pixels stay the truth',
    );
    expect(store.isCelFileBacked(untouched), isTrue);
    expect(store.dirtyCelKeysSinceSave.contains(untouched), isFalse);
  });

  test('FULL save adopts file refs and OPEN lands every cel file-backed, '
      'byte-exact on first access', () async {
    final directory = await Directory.systemTemp.createTemp('qa-full-save');
    deleteAfterSessionEnds(directory);
    final store = BrushFrameStore();
    final k = key();
    final s = inkSurface(seed: 17);
    parkCold(store, {k: s});

    final path = '${directory.path}/full.anicel';
    await const AnicelFileService().save(
      project: showingCuts(createDefaultProject(), const [CutId('c'), CutId('other-8k-cut')]),
      brushFrameStore: store,
      filePath: path,
    );
    expect(
      store.isCelFileBacked(k),
      isTrue,
      reason: 'the saved .anicel IS the disk tier now',
    );
    expect(store.isCelCold(k), isFalse, reason: 'the RAM blob is redundant');
    expect(store.dirtyCelKeysSinceSave, isEmpty);

    final result = await const AnicelFileService().open(filePath: path);
    expect(result.cels.keys, [k]);
    final store2 = BrushFrameStore()..restoreFromFile(result.cels);
    expect(store2.isCelFileBacked(k), isTrue);
    expect(
      store2.bakedSurfaceOrNull(k)!.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      s.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'save → open → materialize is byte-exact',
    );
  });

  test('INCREMENTAL save appends ONLY the dirty cel: the clean cel keeps '
      'its exact data offset', () async {
    final directory = await Directory.systemTemp.createTemp('qa-incr-save');
    deleteAfterSessionEnds(directory);
    const service = AnicelFileService();
    final store = BrushFrameStore();
    final k1 = key(frame: 'f1');
    final k2 = key(frame: 'f2');
    final s1 = inkSurface(seed: 5);
    store.storeBakedSurface(k1, s1);
    store.storeBakedSurface(k2, inkSurface(seed: 7));

    final path = '${directory.path}/incr.anicel';
    final project = showingCuts(createDefaultProject(), const [CutId('c'), CutId('other-8k-cut')]);
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );
    final firstRefs = store.bakedSnapshotForSave().fileRefs;
    final firstLength = File(path).lengthSync();

    final s2Edited = inkSurface(seed: 9);
    store.storeBakedSurface(k2, s2Edited);
    expect(store.dirtyCelKeysSinceSave, {k2});
    final stretches = <SaveStretch>[];
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
      onStretch: stretches.add,
    );

    final secondRefs = store.bakedSnapshotForSave().fileRefs;
    expect(
      secondRefs[k1]!.dataOffset,
      firstRefs[k1]!.dataOffset,
      reason: 'an append never moves existing entry data',
    );
    // ⚠️Not 「a new offset」 and not 「the file grows」: what the save wrote
    // goes where its last version and the old manifest lay (H110, and the
    // holes card 11-30) — the very shape a whole write leaves. A silent
    // full rewrite is told apart by the stretch only the incremental save
    // has: pushing down what it wrote. That the edited cel was written anew
    // is the read below.
    expect(
      stretches,
      contains(SaveStretch.compacting),
      reason: 'the save was incremental (first $firstLength bytes)',
    );

    final result = await const AnicelFileService().open(filePath: path);
    final store2 = BrushFrameStore()..restoreFromFile(result.cels);
    expect(
      store2.bakedSurfaceOrNull(k1)!.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      s1.tiles[TileCoord(x: 0, y: 0)]!.pixels,
    );
    expect(
      store2.bakedSurfaceOrNull(k2)!.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      s2Edited.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'the reader sees the LATEST shadowing entry',
    );
  });

  test('a removed cel vanishes from the file on the next incremental '
      'save', () async {
    final directory = await Directory.systemTemp.createTemp('qa-remove-save');
    deleteAfterSessionEnds(directory);
    const service = AnicelFileService();
    final store = BrushFrameStore();
    final k1 = key(frame: 'f1');
    final k2 = key(frame: 'f2');
    store.storeBakedSurface(k1, inkSurface(seed: 5));
    store.storeBakedSurface(k2, inkSurface(seed: 7));
    final path = '${directory.path}/remove.anicel';
    final project = showingCuts(createDefaultProject(), const [CutId('c'), CutId('other-8k-cut')]);
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    // An empty donation IS the removal signal (undo of a first stroke).
    store.storeBakedSurface(
      k1,
      BitmapSurface(
        canvasSize: canvasSize,
        tileSize: defaultCelTileSize,
        tiles: const {},
      ),
    );
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    final result = await service.open(filePath: path);
    expect(result.cels.keys, [k2]);
  });

  test('a REKEYED cel re-labels in the file across an incremental save '
      'with its pixels intact', () async {
    final directory = await Directory.systemTemp.createTemp('qa-rekey-save');
    deleteAfterSessionEnds(directory);
    const service = AnicelFileService();
    final store = BrushFrameStore();
    final from = key(layer: 'a');
    final to = key(layer: 'b');
    final s = inkSurface(seed: 23);
    store.storeBakedSurface(from, s);
    final path = '${directory.path}/rekey.anicel';
    final project = showingCuts(createDefaultProject(), const [CutId('c'), CutId('other-8k-cut')]);
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    store.rekeyFrames([(from, to)]);
    expect(store.dirtyCelKeysSinceSave, {from, to});
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    final result = await service.open(filePath: path);
    expect(result.cels.keys, [to], reason: 'old label gone, new label in');
    final store2 = BrushFrameStore()..restoreFromFile(result.cels);
    expect(
      store2.bakedSurfaceOrNull(to)!.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      s.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'rekey re-splices the header — pixels never re-encode',
    );
  });

  test('garbage past the threshold forces COMPACTION: the file shrinks '
      'and every ref stays valid', () async {
    final directory = await Directory.systemTemp.createTemp('qa-compact');
    deleteAfterSessionEnds(directory);
    const service = AnicelFileService();
    final store = BrushFrameStore();
    final k = key();

    // Incompressible-ish pixels so the cel dominates project.json and
    // the garbage ratio is deterministic.
    BitmapSurface noisySurface(int seed) {
      final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
      var state = seed * 2654435761 & 0x7FFFFFFF;
      for (var i = 0; i < pixels.length; i += 1) {
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
        pixels[i] = (state >> 16) & 0xFF;
      }
      return BitmapSurface(
        canvasSize: const CanvasSize(
          width: defaultCelTileSize,
          height: defaultCelTileSize,
        ),
        tileSize: defaultCelTileSize,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(
            size: defaultCelTileSize,
            pixels: pixels,
          ),
        },
      );
    }

    // A cel three tiles big IN FRONT of the one kept. Clearing it leaves
    // its bytes dead in front of a cel that stays — past half the file —
    // so that save packs the whole file. ⚠️Not one cel drawn save after
    // save, as this test was until H110: each save packs its own tail now,
    // so that makes no garbage for the ratio to see.
    final big = key(frame: 'a-big');
    final bigSurface = noisySurface(100);
    final bigTile = bigSurface.tiles[TileCoord(x: 0, y: 0)]!;
    final path = '${directory.path}/compact.anicel';
    final project = showingCuts(createDefaultProject(), const [CutId('c'), CutId('other-8k-cut')]);
    store.storeBakedSurface(
      big,
      BitmapSurface(
        canvasSize: const CanvasSize(
          width: 2 * defaultCelTileSize,
          height: 2 * defaultCelTileSize,
        ),
        tileSize: defaultCelTileSize,
        tiles: {
          TileCoord(x: 0, y: 0): bigTile,
          TileCoord(x: 1, y: 0): noisySurface(101).tiles.values.single,
          TileCoord(x: 0, y: 1): noisySurface(102).tiles.values.single,
        },
      ),
    );
    store.storeBakedSurface(k, noisySurface(103));
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );
    final whole = parseAnicelZipLayoutFile(path);
    expect(
      whole.entryNamed(anicelCelEntryName(big))!.localHeaderOffset,
      lessThan(whole.entryNamed(anicelCelEntryName(k))!.localHeaderOffset),
      reason: '⛔fixture: the big cel lies in front of the one kept',
    );
    final before = File(path).lengthSync();

    store.storeBakedSurface(
      big,
      BitmapSurface(
        canvasSize: canvasSize,
        tileSize: defaultCelTileSize,
        tiles: const {},
      ),
    );
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    expect(
      File(path).lengthSync(),
      lessThan(before * 2 ~/ 3),
      reason: 'the save past the ratio packed the whole file — packing its '
          'own tail alone leaves the big hole where it is',
    );
    final result = await service.open(filePath: path);
    final store2 = BrushFrameStore()..restoreFromFile(result.cels);
    expect(
      store2.bakedSurfaceOrNull(k)!.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      noisySurface(103).tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'compaction preserves the pixels of the cel it moved',
    );
  });

  test('R27 DATA-LOSS PIN: resize is CUT-SCOPED — another cut\'s cels '
      'are never clipped by a differently-sized active cut', () {
    final store = BrushFrameStore();
    const otherCutKey = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('other-8k-cut'),
      layerId: LayerId('l'),
      frameId: FrameId('f'),
    );
    // A cel with content BEYOND a smaller canvas (tile at (3,3) of a
    // canvas four tiles across — outside one two tiles across).
    const bigCanvas = CanvasSize(
      width: 4 * defaultCelTileSize,
      height: 4 * defaultCelTileSize,
    );
    final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
    for (var i = 0; i < pixels.length; i += 1) {
      pixels[i] = (i * 31 + 7) & 0xFF;
    }
    final big = BitmapSurface(
      canvasSize: bigCanvas,
      tileSize: defaultCelTileSize,
      tiles: {
        TileCoord(x: 3, y: 3): BitmapTile(
          size: defaultCelTileSize,
          pixels: pixels,
        ),
      },
    );
    store.storeBakedSurface(otherCutKey, big);
    store.adoptSavedFile({
      otherCutKey: const AnicelCelFileRef(
        filePath: 'unused.anicel',
        dataOffset: 0,
        length: 1,
        canvasSize: bigCanvas,
        tileSize: defaultCelTileSize,
        photoPaths: [],
        showsSomething: true,
      ),
    }, dirtyTicksAtSnapshot: store.bakedSnapshotForSave().dirtyTicks);

    // The OLD bug: switching to a smaller cut ran a store-GLOBAL resize
    // that clipped this bigger cel's outer tiles. Scoped resize of the
    // ACTIVE (different) cut must leave it byte-identical, clean and
    // still file-backed.
    store.resizeBakedSurfaces(canvasSize, cutId: const CutId('c'));
    final after = store.bakedSurfaceOrNull(otherCutKey)!;
    expect(after.canvasSize, bigCanvas);
    expect(
      after.tiles[TileCoord(x: 3, y: 3)]!.pixels,
      pixels,
      reason: 'the outer tile survives byte-exactly',
    );
    expect(store.dirtyCelKeysSinceSave, isEmpty);
    expect(store.isCelFileBacked(otherCutKey), isTrue);
  });

  test('resizeBakedSurfaces transforms cold cels WITHOUT materializing '
      'them into the hot tier', () {
    final store = BrushFrameStore();
    final k = key();
    final source = inkSurface();
    parkCold(store, {k: source});

    const grown = CanvasSize(
      width: 4 * defaultCelTileSize,
      height: 4 * defaultCelTileSize,
    );
    store.resizeBakedSurfaces(grown, cutId: const CutId('c'));

    expect(store.isCelCold(k), isTrue, reason: '1500 cels must not blow RAM');
    final resized = store.bakedSurfaceOrNull(k)!;
    expect(resized.canvasSize, grown);
    expect(
      resized.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      source.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'top-left anchored resize keeps the tile bytes',
    );
  });

  // 🗣️I-109-Q2 (유저 2026-10-20: 「페이스트보드쪽에 그림이 기록되는게
  // 싫은것임」): a kept cel is laid to its new size behind its store's wall,
  // or what the shrink put past the wall stays written in its bytes, unseen
  // until a read walls it — and saved.
  test('a kept cel a shrink lays smaller keeps no tile past the wall in '
      'its bytes', () {
    final store = BrushFrameStore();
    final k = key();
    final ink = inkSurface();
    final tile = ink.tiles[TileCoord(x: 0, y: 0)]!;
    keepInAFile(store, {
      k: BitmapSurface(
        canvasSize: canvasSize,
        tileSize: defaultCelTileSize,
        tiles: {TileCoord(x: 0, y: 0): tile, TileCoord(x: 1, y: 1): tile},
      ),
    }, pasteboardReach: PasteboardReach.none);
    const shrunk = CanvasSize(
      width: defaultCelTileSize,
      height: defaultCelTileSize,
    );

    store.resizeBakedSurfaces(shrunk, cutId: const CutId('c'));

    final parked = store.bakedSnapshotForSave().cold[k]!;
    expect(ScratchCelFiles.read(parked.filePath)!.toSurface().tiles.keys, [
      TileCoord(x: 0, y: 0),
    ]);
  });

  test('an empty donation kills the cel in EVERY tier — a cold blob or a '
      'file ref must not resurrect the deleted picture through a save',
      () async {
    // The empty arm (an all-undone/all-erased cel) was pinned on the HOT
    // tier only; the cold and file arms carried the resurrection risk: a
    // leftover blob or ref rides the next save, and the reload's
    // first-sight trust cements the deleted picture back into the file.

    // COLD arm.
    final store = BrushFrameStore();
    final k = key(frame: 'cold-victim');
    parkCold(store, {k: inkSurface()});
    expect(store.isCelCold(k), isTrue, reason: 'fixture: really cold');
    store.storeBakedSurface(k, BitmapSurface(canvasSize: canvasSize));
    expect(store.celHasRenderableContent(k), isFalse);
    expect(store.bakedSurfaceOrNull(k), isNull);
    final coldSnap = store.bakedSnapshotForSave();
    expect(
      coldSnap.cold.containsKey(k),
      isFalse,
      reason: 'the blob must die with the cel or the save resurrects it',
    );
    expect(
      store.dirtyCelKeysSinceSave,
      contains(k),
      reason: 'the removal is a CHANGE — an incremental save that does '
          'not see it keeps the old bytes in the archive',
    );

    // FILE arm.
    final fileStore = BrushFrameStore();
    final fk = key(frame: 'file-victim');
    keepInAFile(fileStore, {fk: inkSurface(seed: 7)});
    expect(fileStore.isCelFileBacked(fk), isTrue, reason: 'fixture');
    fileStore.storeBakedSurface(fk, BitmapSurface(canvasSize: canvasSize));
    expect(fileStore.celHasRenderableContent(fk), isFalse);
    expect(fileStore.bakedSurfaceOrNull(fk), isNull);
    final fileSnap = fileStore.bakedSnapshotForSave();
    expect(
      fileSnap.fileRefs.containsKey(fk),
      isFalse,
      reason: 'a leftover ref points the NEXT save at the deleted '
          'picture\'s bytes inside the old archive',
    );
    expect(fileStore.dirtyCelKeysSinceSave, contains(fk));
  });
}
