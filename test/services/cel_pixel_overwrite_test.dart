import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuCelRecipe, GpuCelRuns;

import 'package:anicel/src/models/placed_tile.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pixel_verb_settings.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/canvas_selection.dart'
    show CanvasSelectionShape, SelectionMaskOptions;
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart';
import 'package:anicel/src/services/selection_clip.dart';

void main() {
  const canvas = CanvasSize(width: 512, height: 512);
  final origin = TileCoord(x: 0, y: 0);
  final neighbour = TileCoord(x: 1, y: 0);

  /// A tile carrying [pixels] at the given tile-local coordinates,
  /// everything else fully transparent.
  PlacedTile tileWith(TileCoord coord, Map<(int, int), List<int>> pixels) {
    final bytes = Uint8List(256 * 256 * 4);
    for (final entry in pixels.entries) {
      final offset = ((entry.key.$2 * 256) + entry.key.$1) * 4;
      bytes.setRange(offset, offset + 4, entry.value);
    }
    return (coord: coord, tile: BitmapTile(size: 256, pixels: bytes));
  }

  BitmapSurface surfaceOf(Iterable<PlacedTile> tiles) => BitmapSurface(
    canvasSize: canvas,
    tileSize: 256,
    tiles: {for (final t in tiles) t.coord: t.tile},
  );

  List<int> pixelAt(BitmapSurface surface, TileCoord coord, int x, int y) {
    final tile = surface.tileAt(coord)!;
    final offset = ((y * 256) + x) * 4;
    return tile.readPixels(
      (_, view) => List<int>.from(view.sublist(offset, offset + 4)),
    );
  }

  /// The wall every surface here stands in.
  final wall = surfaceOf(const []).pasteboard;

  CanvasSelectionRegion rect(int left, int top, int right, int bottom) =>
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(
          left: left.toDouble(),
          top: top.toDouble(),
          right: right.toDouble(),
          bottom: bottom.toDouble(),
        ),
      );

  /// A lasso over the first [count] pixels of the origin tile, row by row:
  /// the whole rows and the start of the next, concave where it stops.
  CanvasSelectionRegion firstPixels(int count) {
    final rows = count ~/ 256;
    final rest = count % 256;
    if (rows == 0 || rest == 0) {
      return rows == 0 ? rect(0, 0, rest, 1) : rect(0, 0, 256, rows);
    }
    return CanvasSelectionRegion.shape(
      CanvasSelectionShape([
        for (final (x, y) in [
          (0, 0),
          (256, 0),
          (256, rows),
          (rest, rows),
          (rest, rows + 1),
          (0, rows + 1),
        ])
          CanvasPoint(x: x.toDouble(), y: y.toDouble()),
      ]),
    );
  }

  /// A feather wide enough that the pixels along an edge are each a part.
  const feathered = SelectionMaskOptions(featherPx: 4);

  /// [tiles], in that order, under [region] read as a selection at
  /// [options] — every pixel of them with no [region].
  CelPixelWalk walk(
    List<TileCoord> tiles, [
    CanvasSelectionRegion? region,
    SelectionMaskOptions options = SelectionMaskOptions.none,
  ]) => (
    tiles: tiles,
    clip: region == null
        ? null
        : SelectionClip.of(region, wall: wall, options: options),
  );

  /// How much of the pixel at ([x], [y]) [steps]' selection takes.
  int coverageAt(CelPixelWalk steps, int x, int y) =>
      steps.clip!.maskFor(left: x, top: y, width: 1, height: 1).single;

  group('colour channel (색 변환)', () {
    test('replaces RGB and leaves alpha exactly as it was', () {
      final surface = surfaceOf([
        tileWith(origin, {
          (0, 0): [0, 0, 0, 255],
          (1, 0): [0, 0, 0, 90],
        }),
      ]);

      final result = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], rect(0, 0, 2, 1)),
        value: Uint8List.fromList([255, 0, 0]),
      );

      expect(pixelAt(result.surface, origin, 0, 0), [255, 0, 0, 255]);
      // The anti-aliased edge pixel keeps its coverage — that is the
      // drawing's shape, and this verb never touches shape.
      expect(pixelAt(result.surface, origin, 1, 0), [255, 0, 0, 90]);
    });

    test('skips fully transparent pixels', () {
      final surface = surfaceOf([
        tileWith(origin, {
          (0, 0): [0, 0, 0, 0],
        }),
      ]);

      final result = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], rect(0, 0, 1, 1)),
        value: Uint8List.fromList([255, 0, 0]),
      );

      // Nothing participated, so nothing was rebuilt at all.
      expect(result.restore, isNull);
      expect(identical(result.surface, surface), isTrue);
    });

    test('a whole-tile pass with no mask touches only the ink', () {
      final surface = surfaceOf([
        tileWith(origin, {
          (7, 3): [17, 17, 17, 255],
          (8, 3): [17, 17, 17, 128],
        }),
      ]);

      final result = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        // null mask = 범위는 전체.
        walk: walk([origin]),
        value: Uint8List.fromList([200, 30, 30]),
      );

      expect(pixelAt(result.surface, origin, 7, 3), [200, 30, 30, 255]);
      expect(pixelAt(result.surface, origin, 8, 3), [200, 30, 30, 128]);
      // The other 65534 transparent pixels stayed out of the recipe.
      final restore = result.restore! as UniformCelPixelRestore;
      expect(restore.value, [17, 17, 17]);
      expect(restore.estimatedRetainedBytes, 3);
    });

    test('flat line art yields a three-byte recipe', () {
      final surface = surfaceOf([
        tileWith(origin, {
          for (var x = 0; x < 40; x += 1) (x, 0): [17, 17, 17, 255],
        }),
      ]);

      final result = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], rect(0, 0, 40, 1)),
        value: Uint8List.fromList([200, 30, 30]),
      );

      final restore = result.restore;
      expect(restore, isA<UniformCelPixelRestore>());
      expect((restore! as UniformCelPixelRestore).value, [17, 17, 17]);
      expect(restore.estimatedRetainedBytes, 3);
    });

    test('undo restores the original bytes exactly', () {
      final before = surfaceOf([
        tileWith(origin, {
          (0, 0): [10, 20, 30, 255],
          (1, 0): [40, 50, 60, 128],
          (2, 0): [10, 20, 30, 7],
        }),
      ]);
      final steps = walk([origin], rect(0, 0, 3, 1));

      final forward = overwriteCelPixels(
        surface: before,
        channel: CelPixelChannel.colour,
        walk: steps,
        value: Uint8List.fromList([1, 2, 3]),
      );
      final undone = overwriteCelPixels(
        surface: forward.surface,
        channel: CelPixelChannel.colour,
        walk: steps,
        restore: forward.restore,
      );

      for (var x = 0; x < 3; x += 1) {
        expect(
          pixelAt(undone.surface, origin, x, 0),
          pixelAt(before, origin, x, 0),
          reason: 'pixel $x must come back byte for byte',
        );
      }
    });

    test('a few colours become a palette of index bytes', () {
      // ⚠️SIX pixels, not four, and the number is load-bearing: a palette
      // has to carry its table, so it only becomes the smallest answer once
      // there are more pixels than the table costs (9 bytes of table + n
      // index bytes against 3n raw bytes ⇒ n ≥ 5). At four pixels the raw
      // channels are literally one byte smaller, and the recipe shape is
      // whichever is smallest — see `_RestoreBuilder.build`.
      final art = <(int, int), List<int>>{
        (0, 0): [10, 10, 10, 255],
        (1, 0): [20, 20, 20, 255],
        (2, 0): [10, 10, 10, 255],
        (3, 0): [30, 30, 30, 255],
        (4, 0): [20, 20, 20, 255],
        (5, 0): [30, 30, 30, 255],
      };
      final surface = surfaceOf([tileWith(origin, art)]);

      final result = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], firstPixels(art.length)),
        value: Uint8List.fromList([0, 0, 255]),
      );

      final restore = result.restore! as PalettedCelPixelRestore;
      expect(restore.palette, [10, 10, 10, 20, 20, 20, 30, 30, 30]);
      expect(restore.indices, [0, 1, 0, 2, 1, 2]);
      expect(restore.estimatedRetainedBytes, 15);
    });

    test('more than 256 colours falls back to raw channels', () {
      final pixels = <(int, int), List<int>>{};
      final covered = <(int, int)>[];
      for (var index = 0; index < 300; index += 1) {
        final x = index % 256;
        final y = index ~/ 256;
        pixels[(x, y)] = [index & 0xFF, (index >> 4) & 0xFF, index % 251, 255];
        covered.add((x, y));
      }
      final surface = surfaceOf([tileWith(origin, pixels)]);
      final steps = walk([origin], firstPixels(covered.length));

      final result = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: steps,
        value: Uint8List.fromList([0, 0, 0]),
      );

      final restore = result.restore! as RawCelPixelRestore;
      expect(restore.values.length, 300 * 3);

      final undone = overwriteCelPixels(
        surface: result.surface,
        channel: CelPixelChannel.colour,
        walk: steps,
        restore: restore,
      );
      expect(
        pixelAt(undone.surface, origin, 5, 0),
        pixelAt(surface, origin, 5, 0),
      );
      expect(
        pixelAt(undone.surface, origin, 43, 1),
        pixelAt(surface, origin, 43, 1),
      );
    });
  });

  group('soft mask', () {
    test('blends the colour and never the alpha', () {
      final surface = surfaceOf([
        tileWith(origin, {
          (0, 0): [0, 0, 0, 200],
        }),
      ]);

      final steps = walk([origin], rect(0, 0, 8, 8), feathered);
      final coverage = coverageAt(steps, 0, 0);
      expect(
        coverage,
        inExclusiveRange(0, 255),
        reason: '⛔premise: the feather takes a part of the pixel',
      );

      final result = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: steps,
        value: Uint8List.fromList([255, 255, 255]),
      );

      final pixel = pixelAt(result.surface, origin, 0, 0);
      // A part of the pixel lands that part of the way between the two
      // colours...
      expect(pixel[0], closeTo(coverage, 1));
      // ...and the shape is untouched. A stamp composited back through
      // src-over would have thickened it.
      expect(pixel[3], 200);
    });

    test('undo of a feathered pass is exact', () {
      final before = surfaceOf([
        tileWith(origin, {
          (0, 0): [10, 20, 30, 255],
          (1, 0): [10, 20, 30, 255],
          (2, 0): [10, 20, 30, 255],
        }),
      ]);
      final steps = walk([origin], rect(0, 0, 8, 8), feathered);
      expect(
        [for (var x = 0; x < 3; x += 1) coverageAt(steps, x, 0)],
        everyElement(inExclusiveRange(0, 255)),
        reason: '⛔premise: every one of them a part',
      );

      final forward = overwriteCelPixels(
        surface: before,
        channel: CelPixelChannel.colour,
        walk: steps,
        value: Uint8List.fromList([250, 240, 230]),
      );
      final undone = overwriteCelPixels(
        surface: forward.surface,
        channel: CelPixelChannel.colour,
        walk: steps,
        restore: forward.restore,
      );

      // The recipe holds the ORIGINAL colour, so restoring it is a write —
      // not a second lerp, which would only ever converge toward the
      // original and never reach it.
      for (var x = 0; x < 3; x += 1) {
        expect(pixelAt(undone.surface, origin, x, 0), [10, 20, 30, 255]);
      }
    });
  });

  group('alpha channel (픽셀 비우기)', () {
    test('empties alpha, keeps the colour bytes, and undoes exactly', () {
      final before = surfaceOf([
        tileWith(origin, {
          (0, 0): [10, 20, 30, 255],
          (1, 0): [40, 50, 60, 128],
        }),
      ]);
      final steps = walk([origin], rect(0, 0, 2, 1));

      final forward = overwriteCelPixels(
        surface: before,
        channel: CelPixelChannel.alpha,
        walk: steps,
        value: Uint8List.fromList([0]),
      );

      expect(pixelAt(forward.surface, origin, 0, 0), [10, 20, 30, 0]);
      expect(pixelAt(forward.surface, origin, 1, 0), [40, 50, 60, 0]);

      final undone = overwriteCelPixels(
        surface: forward.surface,
        channel: CelPixelChannel.alpha,
        walk: steps,
        restore: forward.restore,
      );
      expect(pixelAt(undone.surface, origin, 0, 0), [10, 20, 30, 255]);
      expect(pixelAt(undone.surface, origin, 1, 0), [40, 50, 60, 128]);
    });

    test('records already-empty pixels so undo can tell them apart', () {
      final before = surfaceOf([
        tileWith(origin, {
          (0, 0): [0, 0, 0, 255],
          (1, 0): [0, 0, 0, 0],
          (2, 0): [0, 0, 0, 255],
        }),
      ]);
      final steps = walk([origin], rect(0, 0, 3, 1));

      final forward = overwriteCelPixels(
        surface: before,
        channel: CelPixelChannel.alpha,
        walk: steps,
        value: Uint8List.fromList([0]),
      );
      // All three took part — skipping the empty one would shift every
      // later value by one on the way back.
      //
      // ⚠️Asked of the RECIPE, not of its shape: which shape is smallest
      // for three bytes is an accounting detail (raw wins here), while
      // "position 1 remembers the pixel that was already empty" is the law.
      final recorded = <int>[];
      for (var index = 0; index < 3; index += 1) {
        final into = Uint8List(1);
        forward.restore!.readInto(into, index);
        recorded.add(into.first);
      }
      expect(recorded, [255, 0, 255]);

      final undone = overwriteCelPixels(
        surface: forward.surface,
        channel: CelPixelChannel.alpha,
        walk: steps,
        restore: forward.restore,
      );
      expect(pixelAt(undone.surface, origin, 0, 0)[3], 255);
      expect(pixelAt(undone.surface, origin, 1, 0)[3], 0);
      expect(pixelAt(undone.surface, origin, 2, 0)[3], 255);
    });
  });

  /// 🗣️I-13 — 2치화 (유저 2026-09-11: 「50% 밑은 색을 없앤다는거맞지?」): the
  /// alpha channel with a cut, opaque at or over it and empty under it.
  group('the cut (2치화)', () {
    final opaque = Uint8List.fromList([255]);

    test('at or over the cut goes opaque, under it empty — and the colour '
        'is left as it was', () {
      final before = surfaceOf([
        tileWith(origin, {
          (0, 0): [10, 20, 30, 127],
          (1, 0): [10, 20, 30, 128],
          (2, 0): [40, 50, 60, 200],
          (3, 0): [70, 80, 90, 1],
          (4, 0): [5, 5, 5, 255],
        }),
      ]);

      final after = overwriteCelPixels(
        surface: before,
        channel: CelPixelChannel.alpha,
        walk: walk([origin]),
        value: opaque,
        threshold: 128,
      ).surface;

      expect(pixelAt(after, origin, 0, 0), [10, 20, 30, 0]);
      expect(pixelAt(after, origin, 1, 0), [10, 20, 30, 255]);
      expect(pixelAt(after, origin, 2, 0), [40, 50, 60, 255]);
      expect(pixelAt(after, origin, 3, 0), [70, 80, 90, 0]);
      expect(pixelAt(after, origin, 4, 0), [5, 5, 5, 255]);
    });

    test('⛔an empty pixel stays empty at the lowest cut — the paper never '
        'turns into drawing', () {
      final before = surfaceOf([
        tileWith(origin, {
          (1, 0): [0, 0, 0, 1],
        }),
      ]);

      final after = overwriteCelPixels(
        surface: before,
        channel: CelPixelChannel.alpha,
        walk: walk([origin]),
        value: opaque,
        threshold: PixelVerbSettings.lowestBinarizeThreshold,
      ).surface;

      expect(pixelAt(after, origin, 0, 0)[3], 0, reason: 'never drawn on');
      expect(pixelAt(after, origin, 1, 0)[3], 255);
    });

    test('undo puts every alpha back — the cut decided what each pixel '
        'became, never which pixels took part', () {
      final before = surfaceOf([
        tileWith(origin, {
          (0, 0): [10, 20, 30, 127],
          (1, 0): [10, 20, 30, 128],
          (3, 0): [70, 80, 90, 1],
        }),
      ]);
      final steps = walk([origin]);

      final forward = overwriteCelPixels(
        surface: before,
        channel: CelPixelChannel.alpha,
        walk: steps,
        value: opaque,
        threshold: 128,
      );
      final undone = overwriteCelPixels(
        surface: forward.surface,
        channel: CelPixelChannel.alpha,
        walk: steps,
        restore: forward.restore,
      ).surface;

      for (final (x, y) in [(0, 0), (1, 0), (2, 0), (3, 0)]) {
        expect(
          pixelAt(undone, origin, x, y),
          pixelAt(before, origin, x, y),
          reason: '($x, $y)',
        );
      }
    });

    test('under a soft mask a pixel goes PART of the way to its side', () {
      final before = surfaceOf([
        tileWith(origin, {
          (0, 0): [10, 20, 30, 200],
          (1, 0): [10, 20, 30, 100],
        }),
      ]);

      final steps = walk([origin], rect(0, 0, 8, 8), feathered);
      final over = coverageAt(steps, 0, 0);
      final under = coverageAt(steps, 1, 0);
      expect(
        [over, under],
        everyElement(inExclusiveRange(0, 255)),
        reason: '⛔premise: the feather takes a part of each',
      );

      final after = overwriteCelPixels(
        surface: before,
        channel: CelPixelChannel.alpha,
        walk: steps,
        value: opaque,
        threshold: 128,
      ).surface;

      // That part of the way to 255 and to 0 — the blend every feathered
      // edge of the pass takes (its bytes are the kernel's
      // `a_mask_blends_the_value_by_its_coverage`, which the Dart pass is
      // held to in `a_colour_verb_runs_on_the_engine_test`).
      expect(pixelAt(after, origin, 0, 0)[3], closeTo(200 + 55 * over / 255, 1));
      expect(pixelAt(after, origin, 1, 0)[3], closeTo(100 - 100 * under / 255, 1));
      expect(pixelAt(after, origin, 1, 0).sublist(0, 3), [10, 20, 30]);
    });
  });

  group('tile economy', () {
    test('a tile the walk crosses without writing stays the same object', () {
      final untouched = tileWith(neighbour, {
        (0, 0): [9, 9, 9, 255],
      });
      final surface = surfaceOf([
        tileWith(origin, {
          (0, 0): [0, 0, 0, 255],
        }),
        untouched,
      ]);

      final result = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: walk(
          [origin, neighbour],
          // Crossed at (5, 5) of the neighbour, but transparent there —
          // nothing to recolour.
          CanvasSelectionRegion.unionOf([
            rect(0, 0, 1, 1),
            rect(256 + 5, 5, 256 + 6, 6),
          ]),
        ),
        value: Uint8List.fromList([1, 1, 1]),
      );

      expect(
        identical(result.surface.tileAt(neighbour), untouched.tile),
        isTrue,
        reason: 'an untouched tile must stay shared with the old surface',
      );
      expect(
        identical(result.surface.tileAt(origin), surface.tileAt(origin)),
        isFalse,
      );
    });

    test('an absent tile is never materialized', () {
      final surface = surfaceOf([
        tileWith(origin, {
          (0, 0): [0, 0, 0, 255],
        }),
      ]);

      final result = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin, neighbour]),
        value: Uint8List.fromList([2, 2, 2]),
      );

      expect(result.surface.tileAt(neighbour), isNull);
    });
  });

  /// 🚨THE TIER THE LADDER COULD NOT REACH. A palette index is one byte PER
  /// PIXEL however few colours there are, and beyond 256 colours the recipe
  /// used to be the whole channel per pixel — so a pass over an ordinary
  /// shaded drawing paid megabytes to say the same value over and over.
  ///
  /// Every case here is paired with the mutation that must turn it red.
  group('a repeating pre-image is said once per run', () {
    /// [runs] stretches of [runLength] pixels each, laid along row 0 and
    /// wrapping, every stretch a different colour.
    ({BitmapSurface surface, List<(int, int)> covered}) banded({
      required int runs,
      required int runLength,
      required int Function(int band) colour,
    }) {
      final pixels = <(int, int), List<int>>{};
      final covered = <(int, int)>[];
      for (var index = 0; index < runs * runLength; index += 1) {
        final at = (index % 256, index ~/ 256);
        final value = colour(index ~/ runLength);
        pixels[at] = [value & 0xFF, (value >> 8) & 0xFF, (value >> 16) & 0xFF, 255];
        covered.add(at);
      }
      return (surface: surfaceOf([tileWith(origin, pixels)]), covered: covered);
    }

    test('long stretches beat one index per pixel — and by a lot', () {
      final art = banded(runs: 8, runLength: 200, colour: (band) => band * 4919);

      final result = overwriteCelPixels(
        surface: art.surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], firstPixels(art.covered.length)),
        value: Uint8List.fromList([0, 0, 255]),
      );

      final restore = result.restore! as RunLengthCelPixelRestore;
      expect(restore.lengths, List<int>.filled(8, 200));
      // ⛔The number is the point, not the type: 8 runs × (3 value + 4
      // length) against 1,600 index bytes plus a palette.
      expect(restore.estimatedRetainedBytes, 56);
      expect(art.covered.length, 1600);
    });

    test('🚨and it rescues the case that used to cost four bytes a pixel — '
        'more than 256 colours, in stretches', () {
      // The palette overflows at 256, so the old ladder had no answer left
      // but the channels themselves.
      final art = banded(runs: 300, runLength: 20, colour: (band) => band * 7919);

      final result = overwriteCelPixels(
        surface: art.surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], firstPixels(art.covered.length)),
        value: Uint8List.fromList([0, 0, 255]),
      );

      final restore = result.restore! as RunLengthCelPixelRestore;
      expect(restore.estimatedRetainedBytes, 300 * 7);
      expect(
        restore.estimatedRetainedBytes,
        lessThan(art.covered.length * 3),
        reason: 'raw would have been three bytes for every one of 6,000 pixels',
      );
    });

    test('🚨on the engine an undo is handed its runs as they are — laid out '
        'by none', () {
      // 🔬Why: `Incoming::Runs` (rust/src/kernels/cel_pixel/mod.rs). What
      // the pass gives back cannot tell runs from their laying out.
      final runs = RunLengthCelPixelRestore(
        values: Uint8List.fromList([1, 2, 3, 4, 5, 6]),
        lengths: Uint32List.fromList([7, 9]),
      );
      final given = celPassIncomingOf(null, runs, 3);
      expect(given, isA<GpuCelRuns>());
      given as GpuCelRuns;
      expect(identical(given.values, runs.values), isTrue);
      expect(identical(given.lengths, runs.lengths), isTrue);
      final uniform = UniformCelPixelRestore(
        Uint8List.fromList([1, 2, 3]),
        touchedPixelCount: 16,
      );
      expect(
        celPassIncomingOf(null, uniform, 3),
        isA<GpuCelRecipe>()
            .having((recipe) => recipe.step, 'step', 0)
            .having((recipe) => recipe.count, 'count', 16),
      );
    });

    test('undo through a run recipe restores the original bytes exactly', () {
      final art = banded(runs: 5, runLength: 50, colour: (band) => band * 4919);
      final before = [
        for (final at in art.covered)
          pixelAt(art.surface, origin, at.$1, at.$2),
      ];

      final forward = overwriteCelPixels(
        surface: art.surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], firstPixels(art.covered.length)),
        value: Uint8List.fromList([0, 0, 255]),
      );
      expect(forward.restore, isA<RunLengthCelPixelRestore>());

      final undone = overwriteCelPixels(
        surface: forward.surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], firstPixels(art.covered.length)),
        restore: forward.restore,
      );

      for (var i = 0; i < art.covered.length; i += 1) {
        final at = art.covered[i];
        expect(
          pixelAt(undone.surface, origin, at.$1, at.$2),
          before[i],
          reason: 'pixel $at came back through run ${i ~/ 50}',
        );
      }

      // 🚨AND AGAIN, on the same recipe object. A run recipe reads through a
      // CURSOR, so a second pass starts at index 0 with the cursor parked at
      // the end of the last one — it has to notice and walk back. Undo, redo
      // and undo again is an ordinary thing to do.
      final second = overwriteCelPixels(
        surface: forward.surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], firstPixels(art.covered.length)),
        restore: forward.restore,
      );
      for (var i = 0; i < art.covered.length; i += 1) {
        final at = art.covered[i];
        expect(pixelAt(second.surface, origin, at.$1, at.$2), before[i]);
      }
    });

    test('⛔interleaved values keep the palette — a run that is one pixel '
        'long costs more than the value it stands for', () {
      final art = banded(runs: 300, runLength: 1, colour: (band) => band % 3);

      final result = overwriteCelPixels(
        surface: art.surface,
        channel: CelPixelChannel.colour,
        walk: walk([origin], firstPixels(art.covered.length)),
        value: Uint8List.fromList([0, 0, 255]),
      );

      expect(result.restore, isA<PalettedCelPixelRestore>());
    });
  });
}
