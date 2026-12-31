import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';

import '../helpers/cels_parked_cold.dart';

/// R19 P3b store contract: the baked raster IS the cel; the drawing
/// state is a mutation ledger; display caches are aliases.
void main() {
  BrushFrameKey key({
    String project = 'p',
    String cut = 'c',
    String layer = 'l',
    String frame = 'f',
  }) => BrushFrameKey(
    projectId: ProjectId(project),
    trackId: const TrackId('t'),
    cutId: CutId(cut),
    layerId: LayerId(layer),
    pictureId: PictureId.first(FrameId(frame)),
  );

  // One tile on the engine's side, and a canvas of just that tile.
  const oneTile = CanvasSize(
    width: defaultCelTileSize,
    height: defaultCelTileSize,
  );

  BitmapSurface surfaceWithInk({int size = defaultCelTileSize}) {
    final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4)
      ..fillRange(0, 16, 255);
    return BitmapSurface(
      canvasSize: CanvasSize(width: size, height: size),
      tileSize: defaultCelTileSize,
    ).putTiles([
      (
        coord: TileCoord(x: 0, y: 0),
        tile: BitmapTile(size: defaultCelTileSize, pixels: pixels),
      ),
    ]);
  }

  group('link resolver (L1): linked members address ONE physical cel', () {
    /// cut-b/layer-9 links to canonical cut-a/layer-1.
    void installLink(BrushFrameStore store) {
      final registry = LayerLinkRegistry(
        groups: [
          LayerLinkGroup(
            id: 'g1',
            members: const [
              LayerLinkMember(
                trackId: TrackId('t'),
                cutId: CutId('c'),
                layerId: LayerId('l'),
              ),
              LayerLinkMember(
                trackId: TrackId('t'),
                cutId: CutId('cut-b'),
                layerId: LayerId('layer-9'),
              ),
            ],
          ),
        ],
      );
      store.setLinkResolver(registry.canonicalCelKey);
    }

    test('writes through a member land under the canonical key and reads '
        'through EITHER member see them', () {
      final store = BrushFrameStore();
      installLink(store);
      final memberKey = key(cut: 'cut-b', layer: 'layer-9');
      final canonicalKey = key();

      store.storeBakedSurface(memberKey, surfaceWithInk());

      expect(store.celHasRenderableContent(canonicalKey), isTrue);
      expect(store.celHasRenderableContent(memberKey), isTrue);
      expect(
        identical(
          store.bakedSurfaceOrNull(memberKey),
          store.bakedSurfaceOrNull(canonicalKey),
        ),
        isTrue,
        reason: 'one physical surface — the member is a window onto it',
      );
      // The invariant: non-canonical keys never enter storage, so the
      // save payload holds the linked bank exactly once.
      expect(store.bakedSnapshotForSave().hot.keys, [canonicalKey]);
    });

    test('an edit through a member bumps the revision the OTHER member '
        'reads (cache validity propagates with zero fan-out)', () {
      final store = BrushFrameStore();
      installLink(store);
      final memberKey = key(cut: 'cut-b', layer: 'layer-9');
      final canonicalKey = key();
      store.storeBakedSurface(canonicalKey, surfaceWithInk());
      final before = store.getOrCreateFrame(canonicalKey).sourceRevision;

      store.markCelEdited(memberKey);

      final after = store.frameOrNull(canonicalKey)!.sourceRevision;
      expect(after, greaterThan(before));
      expect(store.frameOrNull(memberKey)!.sourceRevision, after);
    });

    test('unlinked keys resolve to themselves', () {
      final store = BrushFrameStore();
      installLink(store);
      final unlinked = key(cut: 'cut-x', layer: 'layer-1');
      store.storeBakedSurface(unlinked, surfaceWithInk());
      expect(store.bakedSnapshotForSave().hot.keys, [unlinked]);
    });

    // 🚨F-413: a block carried across rows in the cut its groups are not
    // canonical in.
    test('a carry between two member rows moves the canonical cel, its '
        'preview with it', () {
      final store = BrushFrameStore();
      store.setLinkResolver(
        LayerLinkRegistry(
          groups: [
            for (final row in ['x', 'y'])
              LayerLinkGroup(
                id: row,
                members: [
                  LayerLinkMember(
                    trackId: const TrackId('t'),
                    cutId: const CutId('c'),
                    layerId: LayerId(row),
                  ),
                  LayerLinkMember(
                    trackId: const TrackId('t'),
                    cutId: const CutId('cut-b'),
                    layerId: LayerId('$row-b'),
                  ),
                ],
              ),
          ],
        ).canonicalCelKey,
      );
      final from = key(cut: 'cut-b', layer: 'x-b');
      final to = key(cut: 'cut-b', layer: 'y-b');
      final surface = surfaceWithInk();
      store.storeBakedSurface(from, surface);
      store.storeRebuiltDisplayCache(key: from, previewSurface: surface);

      store.carryCels([(from, to)]);

      expect(store.celHasRenderableContent(to), isTrue);
      expect(store.celHasRenderableContent(from), isFalse);
      expect(
        store.bakedSnapshotForSave().hot.keys,
        [key(layer: 'y')],
        reason: 'under the landing row\'s canonical key, the one saved',
      );
      expect(
        store.hasValidDisplayCache(to),
        isTrue,
        reason: 'the frame the cel lands on draws it from its preview while '
            'its picture is laid (F-313)',
      );

      store.carryCels([(to, from)]);

      expect(store.celHasRenderableContent(from), isTrue);
      expect(store.bakedSnapshotForSave().hot.keys, [key(layer: 'x')]);
    });

    test('a cel carried onto paper of its own size is moved, not copied: it '
        'is held once, with no copy kept for the undo', () {
      final store = BrushFrameStore();
      final (from, to) = (key(layer: 'x'), key(layer: 'y'));
      final surface = surfaceWithInk();
      store.storeBakedSurface(from, surface);

      store.carryCels([(from, to)], paperOf: (_) => surface.canvasSize);

      expect(store.bakedSnapshotForSave().hot.keys, [to]);
    });
  });

  test('storeBakedSurface is the content oracle; empty tiles REMOVE the '
      'cel (an all-undone cel is empty)', () {
    final store = BrushFrameStore();
    final k = key();
    expect(store.celHasRenderableContent(k), isFalse);

    store.storeBakedSurface(k, surfaceWithInk());
    expect(store.celHasRenderableContent(k), isTrue);

    store.storeBakedSurface(k, BitmapSurface(canvasSize: oneTile));
    expect(store.celHasRenderableContent(k), isFalse);
    expect(store.bakedSurfaceOrNull(k), isNull);
  });

  test('markCelEdited bumps the revision and dirties an existing display '
      'cache; the follow-up donation refreshes it', () {
    final store = BrushFrameStore();
    final k = key();
    final surface = surfaceWithInk();
    store.storeBakedSurface(k, surface);
    store.storeRebuiltDisplayCache(key: k, previewSurface: surface);
    final revisionBefore = store.getOrCreateFrame(k).sourceRevision;

    store.markCelEdited(k);

    expect(
      store.getOrCreateFrame(k).sourceRevision,
      greaterThan(revisionBefore),
    );
    expect(store.hasValidDisplayCache(k), isFalse);

    store.storeRebuiltDisplayCache(key: k, previewSurface: surface);
    expect(store.hasValidDisplayCache(k), isTrue);
  });

  test('currentSurfaceWithoutReplay: valid cache first, else baked, null '
      'for a size mismatch', () {
    final store = BrushFrameStore();
    final k = key();
    final surface = surfaceWithInk();
    store.storeBakedSurface(k, surface);

    expect(
      identical(
        store.currentSurfaceWithoutReplay(k, canvasSize: oneTile),
        surface,
      ),
      isTrue,
    );
    expect(
      store.currentSurfaceWithoutReplay(
        k,
        canvasSize: const CanvasSize(
          width: 2 * defaultCelTileSize,
          height: 2 * defaultCelTileSize,
        ),
      ),
      isNull,
    );
  });

  test('rekeyFrames moves ledger, cache and baked truth together', () {
    final store = BrushFrameStore();
    final from = key(layer: 'a');
    final to = key(layer: 'b');
    final surface = surfaceWithInk();
    store.storeBakedSurface(from, surface);
    store.storeRebuiltDisplayCache(key: from, previewSurface: surface);
    store.markCelEdited(from);

    store.rekeyFrames([(from, to)]);

    expect(store.bakedSurfaceOrNull(from), isNull);
    expect(identical(store.bakedSurfaceOrNull(to), surface), isTrue);
    expect(store.displayCacheOrNull(to), isNotNull);
    expect(store.frameOrNull(to)?.key, to);
  });

  test('🚨a cel never stands at a revision it once held at other pixels — '
      'a movie\'s picture installed, a cel carried onto a key, drawn on, '
      'carried back', () {
    // A frame's picture is kept under its cels' revisions: a revision a
    // key comes back to names the pixels it named then.
    final store = BrushFrameStore();
    final a = key(layer: 'a');
    final b = key(layer: 'b');
    final c = key(layer: 'c');
    final movie = key(layer: 'movie');
    parkCold(store, {
      a: surfaceWithInk(),
      b: surfaceWithInk(),
      c: surfaceWithInk(),
    });
    final pixelsAt = {a: 'a as opened', b: 'b as opened', c: 'c as opened'};
    final named = <(BrushFrameKey, int), String>{};
    void look(BrushFrameKey cel) {
      final at = (cel, store.frameOrNull(cel)!.sourceRevision);
      expect(
        named.putIfAbsent(at, () => pixelsAt[cel]!),
        pixelsAt[cel],
        reason: '$at named other pixels before',
      );
    }

    void carry(BrushFrameKey from, BrushFrameKey to) {
      store.rekeyFrames([(from, to)]);
      pixelsAt[to] = pixelsAt.remove(from)!;
      look(to);
    }

    void drawOn(BrushFrameKey cel, String pixels) {
      store.storeBakedSurface(cel, surfaceWithInk());
      store.markCelEdited(cel);
      pixelsAt[cel] = pixels;
      look(cel);
    }

    void install(BrushFrameKey cel, String pixels) {
      store.installMovieCel(cel, surfaceWithInk());
      pixelsAt[cel] = pixels;
      look(cel);
    }

    look(a);
    look(b);
    install(movie, 'a frame of the movie');
    install(movie, 'another frame of it');
    carry(c, movie);
    carry(a, b);
    drawOn(b, 'b drawn once');
    drawOn(b, 'b drawn twice');
    carry(b, a);
    drawOn(a, 'a drawn');
    carry(a, b);
  });

  test('storeCopiedPicture shares its source\'s preview only where the copy '
      'is the very surface its source holds (F-275)', () {
    final store = BrushFrameStore();
    final source = key(layer: 'a');
    final surface = surfaceWithInk();
    store.storeBakedSurface(source, surface);
    store.storeRebuiltDisplayCache(key: source, previewSurface: surface);

    final copy = key(layer: 'b');
    store.storeCopiedPicture(copy, (
      surface: surface,
      notAsSaved: false,
    ), source: source);
    expect(store.hasValidDisplayCache(copy), isTrue);
    expect(identical(store.bakedSurfaceOrNull(copy), surface), isTrue);

    // Pixels taken before the source was drawn over are not its preview.
    final older = key(layer: 'c');
    final olderSurface = surfaceWithInk();
    store.storeCopiedPicture(older, (
      surface: olderSurface,
      notAsSaved: false,
    ), source: source);
    expect(store.hasValidDisplayCache(older), isFalse);
    expect(identical(store.bakedSurfaceOrNull(older), olderSurface), isTrue);
  });

  test('a crossing NAMES its cels — one bump for a batch, every cel of it '
      'named, a whole-store swap naming every cel it held', () {
    final store = BrushFrameStore();
    final a = key(layer: 'a');
    final b = key(layer: 'b');
    final other = key(cut: 'other');

    store.storeBakedSurface(other, surfaceWithInk());
    expect(store.celsLastCrossed, {other});

    final before = store.celContentRevision.value;
    store.restoreBakedForCut(const CutId('c'), {
      a: surfaceWithInk(),
      b: surfaceWithInk(),
    });
    expect(store.celContentRevision.value, before + 1);
    expect(store.celsLastCrossed, {a, b});

    final beforeSwap = store.celContentRevision.value;
    parkCold(store, const {});
    expect(store.celContentRevision.value, beforeSwap + 1);
    expect(store.celsLastCrossed, {other, a, b});
  });

  test('rekeyFrames is a content CROSSING the timeline hears: '
      'celContentRevision bumps for both ends of the move', () {
    final store = BrushFrameStore();
    final from = key(layer: 'a');
    final to = key(layer: 'b');
    store.storeBakedSurface(from, surfaceWithInk());

    final before = store.celContentRevision.value;
    store.rekeyFrames([(from, to)]);
    expect(
      store.celContentRevision.value,
      greaterThan(before),
      reason:
          'the move flips [from] to empty and [to] to has-picture; without '
          'a bump the timeline tile store keeps serving tiles whose pixels '
          'answered for the pre-move world (the open-staleness family)',
    );

    // The inverse pair crosses back — same law, same signal.
    final beforeUndo = store.celContentRevision.value;
    store.rekeyFrames([(to, from)]);
    expect(store.celContentRevision.value, greaterThan(beforeUndo));

    // A move of NOTHING is not a crossing: no content, no bump.
    final beforeNoop = store.celContentRevision.value;
    store.rekeyFrames([(key(layer: 'empty-1'), key(layer: 'empty-2'))]);
    expect(store.celContentRevision.value, beforeNoop);
  });

  test('adoptSavedFile re-registering a cel that lost every tier is a '
      'crossing; the everyday save of a still-hot cel is not', () {
    final store = BrushFrameStore();
    final k = key();
    const ref = AnicelCelFileRef(
      filePath: 'unused.anicel',
      dataOffset: 0,
      length: 1,
      canvasSize: oneTile,
      tileSize: defaultCelTileSize,
      photoPaths: [],
      showsSomething: true,
    );

    // Everyday save: the cel is hot before and after — no crossing.
    store.storeBakedSurface(k, surfaceWithInk());
    final beforeClean = store.celContentRevision.value;
    store.adoptSavedFile(
      {k: ref},
      dirtyTicksAtSnapshot: store.bakedSnapshotForSave().dirtyTicks,
    );
    expect(store.celContentRevision.value, beforeClean);

    // The cel empties between the save snapshot and the adoption: the ref
    // landing makes it renderable again, and the timeline must hear it.
    store.storeBakedSurface(
      k,
      BitmapSurface(canvasSize: oneTile, tileSize: defaultCelTileSize),
    );
    expect(store.celHasRenderableContent(k), isFalse);
    final beforeAdopt = store.celContentRevision.value;
    store.adoptSavedFile(
      {k: ref},
      dirtyTicksAtSnapshot: store.bakedSnapshotForSave().dirtyTicks,
    );
    expect(store.celHasRenderableContent(k), isTrue);
    expect(
      store.celContentRevision.value,
      greaterThan(beforeAdopt),
      reason:
          'a silent tier move: the ref flipped the content answer and '
          'nothing else tells the timeline to look again',
    );
  });

  group('F-166: every surface the store replaces runs the crossing '
      'detector — the tint hears no other pixel event', () {
    BitmapSurface inkAt(CanvasSize canvas, TileCoord coord) {
      final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4)
        ..fillRange(0, 16, 255);
      return BitmapSurface(
        canvasSize: canvas,
        tileSize: defaultCelTileSize,
      ).putTiles([
        (
          coord: coord,
          tile: BitmapTile(size: defaultCelTileSize, pixels: pixels),
        ),
      ]);
    }

    // A hundred canvases down — past any pasteboard.
    const offThePasteboard = 100.0 * defaultCelTileSize;

    test('an offset that carries the last line off the pasteboard crosses '
        'to empty', () {
      final store = BrushFrameStore();
      final k = key();
      store.storeBakedSurface(k, surfaceWithInk());
      final before = store.celContentRevision.value;

      store.adoptCutCanvasSize(
        cutId: const CutId('c'),
        canvasSize: oneTile,
        dy: offThePasteboard,
      );

      expect(store.celHasRenderableContent(k), isFalse);
      expect(store.celContentRevision.value, greaterThan(before));
    });

    test('a crop that takes the last line crosses to empty', () {
      final store = BrushFrameStore();
      final k = key();
      store.storeBakedSurface(
        k,
        inkAt(
          const CanvasSize(
            width: 4 * defaultCelTileSize,
            height: 4 * defaultCelTileSize,
          ),
          TileCoord(x: 3, y: 3),
        ),
      );
      final before = store.celContentRevision.value;

      store.resizeBakedSurfaces(oneTile, cutId: const CutId('c'));

      expect(store.celHasRenderableContent(k), isFalse);
      expect(store.celContentRevision.value, greaterThan(before));
    });

    test('an anchored-resize undo crosses back, and REMEMBERS it: emptying '
        'the restored cel afterwards is a crossing too', () {
      final store = BrushFrameStore();
      final k = key();
      store.storeBakedSurface(k, surfaceWithInk());
      final snapshot = store.bakedSurfacesForCut(const CutId('c'));
      store.adoptCutCanvasSize(
        cutId: const CutId('c'),
        canvasSize: oneTile,
        dy: offThePasteboard,
      );
      final beforeUndo = store.celContentRevision.value;

      store.restoreBakedForCut(const CutId('c'), snapshot);

      expect(store.celHasRenderableContent(k), isTrue);
      expect(store.celContentRevision.value, greaterThan(beforeUndo));
      final beforeClear = store.celContentRevision.value;
      store.storeBakedSurface(
        k,
        BitmapSurface(
          canvasSize: oneTile,
          tileSize: defaultCelTileSize,
        ).putTiles([
          (
            coord: TileCoord(x: 0, y: 0),
            tile: BitmapTile(
              size: defaultCelTileSize,
              pixels: Uint8List(defaultCelTileSize * defaultCelTileSize * 4),
            ),
          ),
        ]),
      );
      expect(
        store.celContentRevision.value,
        greaterThan(beforeClear),
        reason: 'a cleared cel keeps its transparent tile, so only a '
            'detector that remembered the restore as drawn can see it go',
      );
    });
  });

  test('bakedSnapshotForSave is a reference-cheap copy of the truth', () {
    final store = BrushFrameStore();
    final k = key();
    final surface = surfaceWithInk();
    store.storeBakedSurface(k, surface);

    final snapshot = store.bakedSnapshotForSave();

    expect(identical(snapshot.hot[k], surface), isTrue);
    expect(snapshot.cold, isEmpty);
    snapshot.hot.remove(k);
    expect(store.bakedSurfaceOrNull(k), isNotNull, reason: 'copy, not view');
  });

  test('full-path BrushFrameKey isolates cels sharing the same frame id', () {
    final store = BrushFrameStore();
    final first = key(project: 'p1');
    final second = key(project: 'p2');
    store.storeBakedSurface(first, surfaceWithInk());

    expect(store.celHasRenderableContent(first), isTrue);
    expect(store.celHasRenderableContent(second), isFalse);
  });
}
