import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/canvas_color_sampler.dart';
import 'package:anicel/src/services/canvas_read_source.dart';

import '../helpers/an_effect_sampled.dart';
import '../helpers/tiles_on_the_engine.dart';

void main() {
  const side = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 8, height: 8);

  /// An 8×8 surface with straight-RGBA [pixels] set at
  /// canvas points.
  BitmapSurface surfaceWithPixels(Map<(int, int), List<int>> pixels) {
    final tiles = <TileCoord, Uint8List>{};
    for (final entry in pixels.entries) {
      final (x, y) = entry.key;
      final coord = TileCoord(x: x ~/ side, y: y ~/ side);
      final buffer = tiles.putIfAbsent(
        coord,
        () => Uint8List(side * side * 4),
      );
      final index = ((y % side) * side + (x % side)) * 4;
      buffer.setAll(index, entry.value);
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: side,
      tiles: {
        for (final entry in tiles.entries)
          entry.key: BitmapTile(size: side, pixels: entry.value),
      },
    );
  }

  Frame frame(String id) =>
      Frame(id: FrameId(id), duration: 1);

  Layer layer(
    String id, {
    double opacity = 1,
    TransformTrack? transformTrack,
    bool clips = false,
  }) => Layer(
    id: LayerId(id),
    name: id,
    frames: [frame('$id-frame')],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-frame'), length: 1)},
    opacity: opacity,
    transformTrack: transformTrack ?? TransformTrack.empty(),
    clipsToBelow: clips,
  );

  Cut cut(List<Layer> layers) => Cut(
    id: const CutId('cut'),
    name: 'Cut',
    layers: layers,
    duration: 24,
    canvasSize: canvasSize,
  );

  group('surfacePixelRgba', () {
    test('reads a pixel through the tile grid', () {
      final surface = surfaceWithPixels({
        (5, 2): [0x11, 0x22, 0x33, 0xFF],
      });
      expect(surfacePixelRgba(surface, 5, 2), 0x112233FF);
    });

    test('missing tiles are transparent; only beyond the PASTEBOARD wall '
        'is null (off-canvas pixels are pickable, Flash-style)', () {
      final surface = surfaceWithPixels({
        (0, 0): [1, 2, 3, 4],
      });
      expect(surfacePixelRgba(surface, 6, 6), 0);
      expect(surfacePixelRgba(surface, -1, 0), 0,
          reason: 'off-canvas but on the pasteboard = transparent, not null');
      expect(surfacePixelRgba(surface, 8, 0), 0);
      // The 8×8 stage's 3×3 pasteboard: x,y ∈ [-8, 16). ⚠️These probes sat
      // at -17 and 24 while the pasteboard was 5×5 — still null after H2,
      // but eight pixels past the wall they were meant to stand on.
      expect(surfacePixelRgba(surface, -8, 0), 0);
      expect(surfacePixelRgba(surface, -9, 0), isNull);
      expect(surfacePixelRgba(surface, 15, 0), 0);
      expect(surfacePixelRgba(surface, 16, 0), isNull);
    });

    test('reads OFF-canvas pixels through negative tiles (floorDiv — the '
        'eyedropper picks pasteboard artwork)', () {
      // Canvas point (-3, 2) lives on tile (-1, 0) at local (side - 3, 2)
      // (Dart % is Euclidean).
      final buffer = Uint8List(side * side * 4);
      buffer.setAll((2 * side + side - 3) * 4, [0xAA, 0xBB, 0xCC, 0xFF]);
      final surface = BitmapSurface(
        canvasSize: canvasSize,
        tileSize: side,
        tiles: {
          TileCoord(x: -1, y: 0): BitmapTile(
            size: side,
            pixels: buffer,
          ),
        },
      );
      expect(surfacePixelRgba(surface, -3, 2), 0xAABBCCFF);
    });

    test('🚨a tile is read back from the engine once, however many picks '
        'land on it — and another tile is read when the pointer gets there',
        () {
      addTearDown(() => EngineTileLedger.debugBeforeRead = null);
      final reads = <int>[];
      EngineTileLedger.debugBeforeRead = (tiles) => reads.add(tiles.length);
      final surface = surfaceOnEngine(
        surfaceWithPixels({
          (1, 1): [1, 2, 3, 255],
          (2, 1): [4, 5, 6, 255],
        }),
      );
      final other = surfaceOnEngine(
        surfaceWithPixels({
          (1, 1): [1, 2, 3, 255],
        }),
      );

      expect(surfacePixelRgba(surface, 1, 1), 0x010203FF);
      expect(surfacePixelRgba(surface, 2, 1), 0x040506FF);
      expect(reads, [1]);

      expect(surfacePixelRgba(other, 1, 1), 0x010203FF);
      expect(reads, [1, 1], reason: 'alike is not the same tile');
    });

    test('a tile no pick has come back to in a long while is let go', () {
      addTearDown(() => EngineTileLedger.debugBeforeRead = null);
      var reads = 0;
      EngineTileLedger.debugBeforeRead = (_) => reads += 1;
      final first = surfaceOnEngine(
        surfaceWithPixels({
          (1, 1): [1, 2, 3, 255],
        }),
      );

      surfacePixelRgba(first, 1, 1);
      for (var at = 0; at < 64; at += 1) {
        surfacePixelRgba(
          surfaceOnEngine(
            surfaceWithPixels({
              (1, 1): [1, 2, 3, 255],
            }),
          ),
          1,
          1,
        );
      }
      expect(reads, 65);

      surfacePixelRgba(first, 1, 1);
      expect(reads, 66);
    });
  });

  group('🚨a pick over many rows waits for the GPU once:', () {
    late List<int> reads;
    setUp(() {
      reads = [];
      EngineTileLedger.debugBeforeRead = (tiles) => reads.add(tiles.length);
      addTearDown(() => EngineTileLedger.debugBeforeRead = null);
    });

    /// A cel of the engine's alone, its pixels of [colour] at (3, 3) and of
    /// another beside it.
    BitmapSurface onTheEngine(List<int> colour) => surfaceOnEngine(
      surfaceWithPixels({
        (3, 3): colour,
        (4, 3): [9, 9, 9, 255],
      }),
    );

    int? pick(
      Map<String, BitmapSurface> cels, {
      double x = 3,
      CanvasReadSource source = CanvasReadSource.display,
      String? row,
      HeldCels? held,
    }) => sampleCompositeColor(
      cut: cut([for (final id in cels.keys) layer(id)]),
      frameIndex: 0,
      surfaceResolver: (layer, _) => cels[layer.id.value],
      point: CanvasPoint(x: x, y: 3),
      source: source,
      activeLayerId: row == null ? null : LayerId(row),
      held: held,
    );

    test('every row\'s tile in one read, and none again on the tile', () {
      final cels = {
        for (var at = 0; at < 12; at += 1)
          'row $at': onTheEngine([at, 100, 200, 255]),
      };
      expect(pick(cels), 0xFF0B64C8, reason: 'the row on top');
      expect(reads, [12]);

      expect(pick(cels, x: 4), 0xFF090909);
      expect(reads, [12]);
    });

    test('more rows than are kept stand all the same till the pointer '
        'leaves their tiles', () {
      final cels = {
        for (var at = 0; at < 70; at += 1)
          'row $at': onTheEngine([at, 100, 200, 255]),
      };
      pick(cels);
      expect(reads, [64, 6], reason: 'a read asks for a batch at most');
      pick(cels, x: 4);
      expect(reads, [64, 6]);
    });

    test('a cel two rows show is read for both', () {
      final one = onTheEngine([1, 2, 3, 255]);
      expect(pick({'a': one, 'b': one}), 0xFF010203);
      expect(reads, [1]);
    });

    test('⛔not a row no one reads, nor one held', () {
      final cels = {
        'a': onTheEngine([1, 2, 3, 255]),
        'b': onTheEngine([4, 5, 6, 255]),
      };
      expect(
        pick(cels, source: CanvasReadSource.layer, row: 'a'),
        0xFF010203,
      );
      expect(reads, [1]);

      expect(
        pick(
          {
            'c': onTheEngine([1, 2, 3, 255]),
            'd': onTheEngine([4, 5, 6, 255]),
          },
          held: (row, _) => row.value != 'd'
              ? null
              : (paper: canvasSize, shows: true, at: (_, _) => 0x070809FF),
        ),
        0xFF070809,
      );
      expect(reads, [1, 1]);
    });
  });

  group('sampleCompositeColor', () {
    // 🗣️I-163-Q6 (유저 2026-11-05): 「지금 합성에서 종이만 뺀다」.
    test('an empty canvas picks nothing — the shown picture has no paper; '
        'the active layer read alone reads the paper', () {
      int? pick(CanvasReadSource source) => sampleCompositeColor(
        cut: cut([layer('a')]),
        frameIndex: 0,
        surfaceResolver: (_, _) => null,
        point: CanvasPoint(x: 3, y: 3),
        source: source,
        activeLayerId: const LayerId('a'),
      );
      expect(pick(CanvasReadSource.display), isNull);
      expect(pick(CanvasReadSource.layer), canvasPaperColor);
    });

    test('an opaque pixel samples exactly', () {
      final surface = surfaceWithPixels({
        (3, 3): [0xFF, 0x00, 0x00, 0xFF],
      });
      final color = sampleCompositeColor(
        cut: cut([layer('a')]),
        frameIndex: 0,
        surfaceResolver: (_, _) => surface,
        point: CanvasPoint(x: 3.4, y: 3.9),
      );
      expect(color, 0xFFFF0000);
    });

    test('a half-shown layer picks its own colour; read alone it blends over '
        'the paper', () {
      final surface = surfaceWithPixels({
        (3, 3): [0xFF, 0x00, 0x00, 0xFF],
      });
      int? pick(CanvasReadSource source) => sampleCompositeColor(
        cut: cut([layer('a', opacity: 0.5)]),
        frameIndex: 0,
        surfaceResolver: (_, _) => surface,
        point: CanvasPoint(x: 3, y: 3),
        source: source,
        activeLayerId: const LayerId('a'),
      );
      expect(pick(CanvasReadSource.display), 0xFFFF0000);
      // R28 #9: the paper is pure white now.
      // r = 255·0.5 + 255·0.5 = 255; g = b = 255·0.5 = 127.5 → 128.
      expect(pick(CanvasReadSource.layer), 0xFFFF8080);
    });

    test('a half-covered pixel picks its own colour; read alone it blends '
        'over the paper', () {
      final surface = surfaceWithPixels({
        (3, 3): [0xFF, 0x00, 0x00, 0x80],
      });
      int? pick(CanvasReadSource source) => sampleCompositeColor(
        cut: cut([layer('a')]),
        frameIndex: 0,
        surfaceResolver: (_, _) => surface,
        point: CanvasPoint(x: 3, y: 3),
        source: source,
        activeLayerId: const LayerId('a'),
      );
      expect(pick(CanvasReadSource.display), 0xFFFF0000);
      // α = 128/255: r = 255·α + 255·(1−α) = 255, g = b = 255·(1−α) ≈ 127.
      expect(pick(CanvasReadSource.layer), 0xFFFF7F7F);
    });

    test('two half-shown inks pick the colour they make together, with '
        'nothing under them', () {
      final red = surfaceWithPixels({
        (3, 3): [0xFF, 0x00, 0x00, 0xFF],
      });
      final blue = surfaceWithPixels({
        (3, 3): [0x00, 0x00, 0xFF, 0xFF],
      });
      final color = sampleCompositeColor(
        cut: cut([
          layer('bottom', opacity: 0.5),
          layer('top', opacity: 0.5),
        ]),
        frameIndex: 0,
        surfaceResolver: (layer, _) => layer.id.value == 'bottom' ? red : blue,
        point: CanvasPoint(x: 3, y: 3),
      );
      // Laid up: r = 255·0.5·0.5 = 63.75, b = 255·0.5 = 127.5, coverage
      // 0.75 — the ink alone is r = 85, b = 170.
      expect(color, 0xFF5500AA);
    });

    test('the top layer wins where opaque', () {
      final red = surfaceWithPixels({
        (3, 3): [0xFF, 0x00, 0x00, 0xFF],
      });
      final blue = surfaceWithPixels({
        (3, 3): [0x00, 0x00, 0xFF, 0xFF],
      });
      final color = sampleCompositeColor(
        cut: cut([layer('bottom'), layer('top')]),
        frameIndex: 0,
        surfaceResolver: (layer, _) => layer.id.value == 'bottom' ? red : blue,
        point: CanvasPoint(x: 3, y: 3),
      );
      expect(color, 0xFF0000FF);
    });

    test('R28 #7: a POSED layer samples through the inverse of its pose — '
        'the pick matches what the screen shows', () {
      final surface = surfaceWithPixels({
        (3, 3): [0x00, 0xFF, 0x00, 0xFF],
      });
      // 2× about the canvas centre (4,4): artwork (3,3) is painted over
      // the canvas square starting at (2,2).
      final posed = cut([
        layer(
          'a',
          transformTrack: TransformTrack.empty().copyWith(
            scale: PropertyTrack<CanvasPoint>.empty().withKey(
              0,
              uniformScale(2.0),
            ),
          ),
        ),
      ]);

      expect(
        sampleCompositeColor(
          cut: posed,
          frameIndex: 0,
          surfaceResolver: (_, _) => surface,
          point: CanvasPoint(x: 2, y: 2),
        ),
        0xFF00FF00,
        reason: 'the posed pixel is pickable where it is DRAWN; the old v1 '
            'skipped posed layers entirely and returned paper',
      );
      // Where the scaled artwork has nothing, there is nothing to pick.
      expect(
        sampleCompositeColor(
          cut: posed,
          frameIndex: 0,
          surfaceResolver: (_, _) => surface,
          point: CanvasPoint(x: 6, y: 6),
        ),
        isNull,
      );
      // With the row's TRANSFORM switch off (R8: the layer's own persisted
      // field) the pose drops out, so the pixel sits at its untransformed
      // home again.
      final unposed = cut([
        for (final candidate in posed.layers)
          candidate.copyWith(transformEnabled: false),
      ]);
      expect(
        sampleCompositeColor(
          cut: unposed,
          frameIndex: 0,
          surfaceResolver: (_, _) => surface,
          point: CanvasPoint(x: 3, y: 3),
        ),
        0xFF00FF00,
      );
      expect(
        sampleCompositeColor(
          cut: unposed,
          frameIndex: 0,
          surfaceResolver: (_, _) => surface,
          point: CanvasPoint(x: 2, y: 2),
        ),
        isNull,
      );
    });

    // A scale of zero on an axis — the frame a flip passes through
    // (F-256-Q1) — is the row shown as nothing: there is no pixel of it
    // under the pointer, and what lies under it is what is picked.
    test('a layer scaled to NOTHING on an axis is not picked: the pick reads '
        'what lies under it', () {
      final red = surfaceWithPixels({
        (3, 3): [0xFF, 0x00, 0x00, 0xFF],
      });
      final blue = surfaceWithPixels({
        for (var y = 0; y < 8; y += 1)
          for (var x = 0; x < 8; x += 1) (x, y): [0x00, 0x00, 0xFF, 0xFF],
      });
      final flipping = cut([
        layer('bottom'),
        layer(
          'top',
          transformTrack: TransformTrack.empty().copyWith(
            scale: PropertyTrack<CanvasPoint>.empty().withKey(
              0,
              CanvasPoint(x: 0, y: 1),
            ),
          ),
        ),
      ]);

      for (final point in [CanvasPoint(x: 3, y: 3), CanvasPoint(x: 4, y: 6)]) {
        expect(
          sampleCompositeColor(
            cut: flipping,
            frameIndex: 0,
            surfaceResolver: (layer, _) =>
                layer.id.value == 'bottom' ? red : blue,
            point: point,
          ),
          point.x == 3 ? 0xFFFF0000 : isNull,
          reason: 'at $point',
        );
      }
    });

    test('R28 #6: the LAYER source reads the active layer alone; DISPLAY '
        'reads the whole stack', () {
      final red = surfaceWithPixels({
        (3, 3): [0xFF, 0x00, 0x00, 0xFF],
      });
      final blue = surfaceWithPixels({
        (3, 3): [0x00, 0x00, 0xFF, 0xFF],
      });
      final stack = cut([layer('bottom'), layer('top')]);
      BitmapSurface? resolve(Layer layer, Object? _) =>
          layer.id.value == 'bottom' ? red : blue;

      // Display: the top layer wins, as it does on screen.
      expect(
        sampleCompositeColor(
          cut: stack,
          frameIndex: 0,
          surfaceResolver: resolve,
          point: CanvasPoint(x: 3, y: 3),
        ),
        0xFF0000FF,
      );
      // Layer: the ACTIVE row's own pixel, even though another layer
      // covers it.
      expect(
        sampleCompositeColor(
          cut: stack,
          frameIndex: 0,
          surfaceResolver: resolve,
          point: CanvasPoint(x: 3, y: 3),
          source: CanvasReadSource.layer,
          activeLayerId: const LayerId('bottom'),
        ),
        0xFFFF0000,
      );
      // A row with nothing drawn there (or nothing drawable at all — an SE
      // row) reads the canvas color, per the user's description.
      expect(
        sampleCompositeColor(
          cut: stack,
          frameIndex: 0,
          surfaceResolver: resolve,
          point: CanvasPoint(x: 1, y: 1),
          source: CanvasReadSource.layer,
          activeLayerId: const LayerId('bottom'),
        ),
        canvasPaperColor,
      );
    });

    test('points outside the canvas pick nothing', () {
      final surface = surfaceWithPixels({
        (0, 0): [0xFF, 0x00, 0x00, 0xFF],
      });
      final color = sampleCompositeColor(
        cut: cut([layer('a')]),
        frameIndex: 0,
        surfaceResolver: (_, _) => surface,
        point: CanvasPoint(x: -2, y: 11),
      );
      expect(color, isNull);
    });

    test('a row clipped to the layer below picks where its base is, and '
        'nothing where it is not (I-92) — read alone, as drawn', () {
      final red = surfaceWithPixels({
        (3, 3): [0xFF, 0x00, 0x00, 0xFF],
      });
      final blue = surfaceWithPixels({
        (3, 3): [0x00, 0x00, 0xFF, 0xFF],
        (5, 5): [0x00, 0x00, 0xFF, 0xFF],
      });
      int? pick(
        int x, {
        CanvasReadSource source = CanvasReadSource.display,
        bool clips = true,
      }) => sampleCompositeColor(
        cut: cut([layer('base'), layer('over', clips: clips)]),
        frameIndex: 0,
        surfaceResolver: (layer, _) => layer.id.value == 'base' ? red : blue,
        point: CanvasPoint(x: x.toDouble(), y: x.toDouble()),
        source: source,
        activeLayerId: const LayerId('over'),
      );

      expect(pick(3), 0xFF0000FF);
      expect(pick(5), isNull);
      expect(pick(5, clips: false), 0xFF0000FF, reason: 'control');
      expect(pick(5, source: CanvasReadSource.layer), 0xFF0000FF);
    });

    test('a row shown through another picks what that one leaves of it — by '
        'alpha or by how bright, or the other side — and read alone, as '
        'drawn', () {
      // Along the diagonal: white whole, black whole, white at half, none.
      final shape = surfaceWithPixels({
        (1, 1): [0xFF, 0xFF, 0xFF, 0xFF],
        (2, 2): [0x00, 0x00, 0x00, 0xFF],
        (3, 3): [0xFF, 0xFF, 0xFF, 0x80],
      });
      final blue = surfaceWithPixels({
        for (var at = 1; at < 5; at += 1) (at, at): [0x00, 0x00, 0xFF, 0xFF],
      });
      final red = surfaceWithPixels({
        for (var at = 1; at < 5; at += 1) (at, at): [0xFF, 0x00, 0x00, 0xFF],
      });
      List<int?> picks({
        bool byLuminance = false,
        bool inverted = false,
        CanvasReadSource source = CanvasReadSource.display,
      }) => [
        for (var at = 1; at < 5; at += 1)
          sampleCompositeColor(
            cut: cut([
              layer('under'),
              layer('over').copyWith(
                matte: TrackMatte(
                  row: const LayerId('shape'),
                  byLuminance: byLuminance,
                  inverted: inverted,
                ),
              ),
              layer('shape').copyWith(isVisible: false),
            ]),
            frameIndex: 0,
            surfaceResolver: (layer, _) => switch (layer.id.value) {
              'under' => red,
              'over' => blue,
              _ => shape,
            },
            point: CanvasPoint(x: at.toDouble(), y: at.toDouble()),
            source: source,
            activeLayerId: const LayerId('over'),
          ),
      ];
      const all = 0xFF0000FF;
      const none = 0xFFFF0000;
      // Half blue over red, give or take the half's own rounding.
      final half = anyOf(0xFF7F0080, 0xFF800080, 0xFF80007F, 0xFF7F007F);

      expect(picks(), [all, all, half, none]);
      expect(picks(byLuminance: true), [all, none, half, none]);
      expect(picks(inverted: true), [none, none, half, all]);
      expect(
        picks(byLuminance: true, inverted: true),
        [none, all, half, all],
      );
      expect(
        picks(source: CanvasReadSource.layer),
        [all, all, all, all],
      );
    });

    test('a matte read by how bright it is weighs its colours by Rec. 709, '
        'as the screen\'s does', () {
      final shape = surfaceWithPixels({
        (1, 1): [0xFF, 0x00, 0x00, 0xFF],
        (2, 2): [0x00, 0xFF, 0x00, 0xFF],
        (3, 3): [0x00, 0x00, 0xFF, 0xFF],
      });
      final white = surfaceWithPixels({
        for (var at = 1; at < 4; at += 1) (at, at): [0xFF, 0xFF, 0xFF, 0xFF],
      });
      final black = surfaceWithPixels({
        for (var at = 1; at < 4; at += 1) (at, at): [0x00, 0x00, 0x00, 0xFF],
      });
      for (final (at, light) in const [(1, 54), (2, 182), (3, 18)]) {
        final picked = sampleCompositeColor(
          cut: cut([
            layer('under'),
            layer('over').copyWith(
              matte: const TrackMatte(row: LayerId('shape'), byLuminance: true),
            ),
            layer('shape').copyWith(isVisible: false),
          ]),
          frameIndex: 0,
          surfaceResolver: (layer, _) => switch (layer.id.value) {
            'under' => black,
            'over' => white,
            _ => shape,
          },
          point: CanvasPoint(x: at.toDouble(), y: at.toDouble()),
        )!;
        expect(picked & 0xFF, closeTo(light, 1), reason: 'at $at');
      }
    });

    test('a folder\'s matte cuts every row in it, and what clips to a cut '
        'row shows where it is left', () {
      final shape = surfaceWithPixels({
        (1, 1): [0xFF, 0xFF, 0xFF, 0xFF],
      });
      final blue = surfaceWithPixels({
        for (var at = 1; at < 3; at += 1) (at, at): [0x00, 0x00, 0xFF, 0xFF],
      });
      int? pick(int at, List<Layer> layers) => sampleCompositeColor(
        cut: cut([...layers, layer('shape').copyWith(isVisible: false)]),
        frameIndex: 0,
        surfaceResolver: (layer, _) =>
            layer.id.value == 'shape' ? shape : blue,
        point: CanvasPoint(x: at.toDouble(), y: at.toDouble()),
      );
      const matte = TrackMatte(row: LayerId('shape'));

      final inFolder = [
        layer('a').copyWith(folderId: const LayerId('f')),
        createFolderLayer(
          id: const LayerId('f'),
          name: 'F',
        ).copyWith(matte: matte),
      ];
      expect(pick(1, inFolder), 0xFF0000FF);
      expect(pick(2, inFolder), isNull);

      final clippedOver = [
        layer('a').copyWith(matte: matte),
        layer('over', clips: true),
      ];
      expect(pick(1, clippedOver), 0xFF0000FF);
      expect(pick(2, clippedOver), isNull);
    });
  });

  group('the V row\'s fx, laid over the cut\'s finished picture', () {
    final red = surfaceWithPixels({
      for (var at = 1; at < 7; at += 1) (at, at): [0xC8, 0x28, 0x0A, 0xFF],
    });
    int? pick(
      List<ResolvedLayerEffect> overTheCut, {
      int at = 2,
      double opacity = 1,
      CanvasReadSource source = CanvasReadSource.display,
    }) => sampleCompositeColor(
      cut: cut([layer('a', opacity: opacity)]),
      frameIndex: 0,
      surfaceResolver: (_, _) => red,
      point: CanvasPoint(x: at.toDouble(), y: at.toDouble()),
      source: source,
      activeLayerId: const LayerId('a'),
      overTheCut: overTheCut,
    );
    final white = fx(EffectKind.brightnessContrast, {'brightness': 100});

    test('turn what is picked where something shows, and nothing where '
        'nothing does — a half-shown picture\'s own colour', () {
      expect(pick(const []), 0xFFC8280A, reason: '⛔premise');
      expect(pick([white]), 0xFFFFFFFF);
      expect(pick([white], opacity: 0.5), 0xFFFFFFFF);
      expect(pick([white], at: 0), isNull);
    });

    test('are no part of a row read alone', () {
      expect(pick([white], source: CanvasReadSource.layer), 0xFFC8280A);
    });

    test('leave nothing to pick where their mask leaves nothing', () {
      // The paper's upper left quarter.
      final quarter = fx(
        EffectKind.mask,
        const {maskWidthId: 4, maskHeightId: 4},
        points: {maskCenterId: CanvasPoint(x: 2, y: 2)},
        drawn: (shape: MaskShape.rect, path: MaskPath.none, laid: null),
      );
      expect(pick([quarter]), 0xFFC8280A);
      expect(pick([quarter], at: 5), isNull);
    });
  });

  // Black at the top of the paper, white at its bottom: which pixel a
  // reader takes is told by the grey it reads.
  group('a gradient is read by where the pixel lies', () {
    final red = surfaceWithPixels({
      for (var at = 1; at < 7; at += 1) (at, at): [0xC8, 0x28, 0x0A, 0xFF],
    });
    final ramp = fx(EffectKind.gradientRamp, const {});
    final worn = LayerEffect.defaults(
      id: const EffectId('ramp'),
      kind: EffectKind.gradientRamp,
    );
    int? pick(
      Cut of,
      CanvasPoint point, [
      List<ResolvedLayerEffect> overTheCut = const [],
    ]) => sampleCompositeColor(
      cut: of,
      frameIndex: 0,
      surfaceResolver: (_, _) => red,
      point: point,
      overTheCut: overTheCut,
    );

    // Two and a half of eight down it, and three and a half.
    test('of its row\'s own paper, before its pose, and as far down as the '
        'pixel\'s middle', () {
      final row = layer('a').copyWith(effects: [worn]);
      expect(pick(cut([row]), CanvasPoint(x: 2.9, y: 2.9)), 0xFF505050);
      final twice = row.copyWith(
        transformTrack: TransformTrack.empty().copyWith(
          scale: PropertyTrack<CanvasPoint>.empty().withKey(
            0,
            uniformScale(2.0),
          ),
        ),
      );
      expect(
        pick(cut([twice]), CanvasPoint(x: 2, y: 2)),
        0xFF707070,
        reason: 'the row\'s own (3, 3) shows there',
      );
    });

    test('of the canvas, on an adjustment row and on the V row', () {
      final adjustment = Layer(
        id: const LayerId('adjusts'),
        name: 'adjusts',
        kind: LayerKind.adjustment,
        frames: const [],
        effects: [worn],
      );
      final under = cut([layer('a'), adjustment]);
      expect(pick(under, CanvasPoint(x: 2, y: 2)), 0xFF505050);
      expect(pick(under, CanvasPoint(x: 6, y: 6)), 0xFFCFCFCF);
      final bare = cut([layer('a')]);
      expect(pick(bare, CanvasPoint(x: 6, y: 6), [ramp]), 0xFFCFCFCF);
    });

    test('and one that is off, or mixed by none, leaves what is under it', () {
      final adjustment = Layer(
        id: const LayerId('adjusts'),
        name: 'adjusts',
        kind: LayerKind.adjustment,
        frames: const [],
        effects: [worn],
      );
      for (final idle in [
        adjustment.copyWith(isVisible: false),
        adjustment.copyWith(opacity: 0),
      ]) {
        expect(
          pick(cut([layer('a'), idle]), CanvasPoint(x: 2, y: 2)),
          0xFFC8280A,
        );
      }
    });
  });

  group('the dropper reads FINISHED pixels', () {
    // 유저 2026-08-27: 「레이어의 완성본 픽셀을 스포이드 찍도록 하고싶어.
    // 그러니 fx가 싫으면 fx끄고 스포이드 찍도록」. The layer mode used to read
    // the ink AS DRAWN, so the dropper could hand back a color that is
    // nowhere on screen.
    LayerEffect deleteBlack() => LayerEffect(
      id: const EffectId('key'),
      kind: EffectKind.colorKey,
      colors: {
        'keyColor': PropertyTrack<int>.empty().withKey(0, 0xFF000000),
      },
    );

    LayerEffect brighten() => LayerEffect(
      id: const EffectId('bc'),
      kind: EffectKind.brightnessContrast,
      parameters: {'brightness': EffectParameter(value: 100)},
    );

    test('layer mode applies the row\'s own color chain', () {
      final surface = surfaceWithPixels({
        (0, 0): [0x40, 0x40, 0x40, 0xFF],
      });
      final row = Layer(
        id: const LayerId('a'),
        name: 'a',
        frames: [frame('a-frame')],
        timeline: {0: const TimelineExposure.drawing(FrameId('a-frame'), length: 1)},
        effects: [brighten()],
      );
      final sampled = sampleCompositeColor(
        cut: cut([row]),
        frameIndex: 0,
        surfaceResolver: (_, _) => surface,
        point: CanvasPoint(x: 0, y: 0),
        source: CanvasReadSource.layer,
        activeLayerId: const LayerId('a'),
      );
      expect(
        sampled,
        isNot(0xFF404040),
        reason: 'reading the ink as drawn would report the unbrightened gray',
      );
    });

    test('a pattern laid by None is picked off a cel held open where that is '
        'clear — but off none that shows nothing', () {
      final row = layer('a').copyWith(
        effects: [
          LayerEffect(
            id: const EffectId('checkers'),
            kind: EffectKind.checkerboard,
            parameters: {
              'patternSizeFrom': EffectParameter(value: 1),
              'patternWidth': EffectParameter(value: 64),
              'patternBlend': EffectParameter(value: 0),
            },
          ),
        ],
      );
      int? held({required bool shows}) => sampleCompositeColor(
        cut: cut([row]),
        frameIndex: 0,
        surfaceResolver: (_, _) => surfaceWithPixels(const {}),
        point: CanvasPoint(x: 2, y: 2),
        held: (_, _) => (paper: canvasSize, shows: shows, at: (_, _) => 0),
      );
      expect(held(shows: true), 0xFFFFFFFF);
      expect(held(shows: false), isNull);
    });

    test('a pixel the color key erased is not pickable in either mode', () {
      final surface = surfaceWithPixels({
        (0, 0): [0x00, 0x00, 0x00, 0xFF],
      });
      final row = Layer(
        id: const LayerId('a'),
        name: 'a',
        frames: [frame('a-frame')],
        timeline: {0: const TimelineExposure.drawing(FrameId('a-frame'), length: 1)},
        effects: [deleteBlack()],
      );
      for (final source in CanvasReadSource.values) {
        expect(
          sampleCompositeColor(
            cut: cut([row]),
            frameIndex: 0,
            surfaceResolver: (_, _) => surface,
            point: CanvasPoint(x: 0, y: 0),
            source: source,
            activeLayerId: const LayerId('a'),
          ),
          source == CanvasReadSource.display ? isNull : canvasPaperColor,
          reason: 'the black was keyed out, so nothing of the row is there',
        );
      }
    });
  });
}
