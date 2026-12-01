// The first lift compiles the kernels and the pool's: tens of seconds on a
// machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuSampling;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_selection_masks.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/services/selection_lift.dart';

import '../helpers/poll_until.dart';
import '../helpers/window_of_the_whole.dart';

/// 🎯WHAT A BOX MOVES IS LIFTED OVER THE INK UNDER ITS SELECTION, NOT OVER
/// ITS WHOLE BOX (H108, card a-transform-drag-reads-the-whole-selection-box,
/// 브러시/렌더링 2026-12-01 14:05 — 「들기가 선택 전체 상자가 아니라 잉크가
/// 있는 상자의 창을 읽게」): a press's lift and a box at rest's, told, stand
/// over the ink of the tiles under the selection as far as a warp of it
/// reads — the tiles' road's box — and hold the whole box's pixels there,
/// and nothing lies past it. 🔬A box at rest over S5_BA cut 352 cut 1,053.4
/// MB of pictures ahead, each a selection's whole box over an eye or two.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const side = 128;
  const canvas = CanvasSize(width: 512, height: 512);
  const options = SelectionMaskOptions.none;
  final reach = GpuSampling.values
      .map((sampling) => sampling.reach)
      .reduce(math.max);

  /// A tile inked only over `[20, 91)` each way.
  BitmapTile inkedInside() {
    final bytes = Uint8List(side * side * 4);
    for (var y = 20; y < 91; y += 1) {
      for (var x = 20; x < 91; x += 1) {
        final o = (y * side + x) * 4;
        bytes
          ..[o] = (x * 3) % 256
          ..[o + 1] = (y * 5) % 256
          ..[o + 2] = 200
          ..[o + 3] = (x + y) % 2 == 0 ? 255 : 128;
      }
    }
    return BitmapTile(size: side, pixels: bytes);
  }

  /// The cel: ink over `[276, 347)` each way on the canvas — tile (2, 2) —
  /// and tile (3, 3) [beside] it, with no ink unless one is handed; every
  /// tile knowing its ink but those [unknown], as the box's own ink scan
  /// leaves them (`EngineTileLedger.rememberInk`).
  BitmapSurface artwork({
    BitmapTile? beside,
    Set<TileCoord> unknown = const {},
  }) {
    final surface = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        TileCoord(x: 2, y: 2): inkedInside(),
        TileCoord(x: 3, y: 3):
            beside ??
            BitmapTile(size: side, pixels: Uint8List(side * side * 4)),
      },
    );
    for (final MapEntry(key: at, value: tile) in surface.tiles.entries) {
      if (!unknown.contains(at)) {
        tile.inkBounds;
      }
    }
    return surface;
  }

  /// An ellipse over `[290, 420)` each way: its edge crosses the ink.
  final crossing = CanvasSelectionRegion.shape(
    CanvasSelectionShape.ellipse(left: 290, top: 290, right: 420, bottom: 420),
  );

  ({int left, int top, int width, int height}) boxOf(
    CanvasSelectionRegion region,
    BitmapSurface surface,
  ) => SelectionClip.of(
    region,
    wall: surface.pasteboard,
    options: options,
  ).box!;

  test('a press\'s lift stands over the ink under its selection as far as '
      'a warp reads, and holds the whole box\'s pixels there — none past '
      'it; its erase is the selection\'s own', () {
    final surface = artwork();
    final box = boxOf(crossing, surface);
    final whole = liftSelectionPixels(
      region: crossing,
      surface: surface,
      options: options,
      stampId: 'whole',
    )!;
    final press = buildSelectionLiftDabs(
      region: crossing,
      surface: surface,
      liftId: 'press',
      options: options,
    )!;

    expect(whole.box, box, reason: 'a cut piece keeps the selection\'s box');
    final stamp = press.stampDab.stamp!;
    expect(
      (stamp.width, stamp.height),
      (347 + reach - box.left, 347 + reach - box.top),
      reason: 'from the box\'s corner to the ink\'s far edge grown by '
          'the farthest a warp reads',
    );
    final (:within, :differing, :pastIt) = windowOfTheWhole(
      selectionStampDab(whole),
      press.stampDab,
    );
    expect(within, isTrue);
    expect(differing, 0);
    expect(pastIt, 0);
    expect(
      press.eraseDab.center,
      CanvasPoint(x: box.left + box.width / 2, y: box.top + box.height / 2),
      reason: 'the erase is the selection\'s whole box',
    );
  });

  test('a box at rest lifts ahead what the press lifts — the same window, '
      'the same bytes', () async {
    final surface = artwork();
    final press = buildSelectionLiftDabs(
      region: crossing,
      surface: surface,
      liftId: 'press',
      options: options,
    )!;
    final ahead = (await patiently(
      buildSelectionLiftDabsOnceTold(
        region: crossing,
        surface: surface,
        liftId: 'ahead',
        options: options,
      ),
    ))!;

    expect(ahead.stampDab.center, press.stampDab.center);
    expect(ahead.stampDab.size, press.stampDab.size);
    expect(ahead.stampDab.stamp!.rgba, press.stampDab.stamp!.rgba);
    expect(ahead.eraseDab.center, press.eraseDab.center);
  });

  test('where a tile under the selection does not know its ink, the lift '
      'stands over the selection\'s whole box — none of its ink left '
      'out', () {
    // Tile (3, 3) inked over [404, 475) each way, under the ellipse's box
    // too — and not known, beside one that is.
    final surface = artwork(
      beside: inkedInside(),
      unknown: {TileCoord(x: 3, y: 3)},
    );
    final press = buildSelectionLiftDabs(
      region: crossing,
      surface: surface,
      liftId: 'press',
      options: options,
    )!;

    final box = boxOf(crossing, surface);
    final stamp = press.stampDab.stamp!;
    expect((stamp.width, stamp.height), (box.width, box.height));
  });

  test('a selection over a tile\'s clear part, its ink beside it, takes '
      'nothing', () {
    final surface = artwork();
    // Inside tile (2, 2), right of its ink past the farthest a warp of it
    // reads: [365, 383) × [280, 300).
    final clear = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 365, top: 280, right: 383, bottom: 300),
    );

    expect(
      buildSelectionLiftDabs(
        region: clear,
        surface: surface,
        liftId: 'press',
        options: options,
      ),
      isNull,
    );
  });

  test('a window of a selection is its mask\'s bytes there, made on the '
      'engine as a mask of its own', () {
    final surface = artwork();
    // A selection of its own: none made of it before this.
    final clip = SelectionClip.of(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.ellipse(
          left: 290,
          top: 290,
          right: 420,
          bottom: 420,
        ),
      ),
      wall: surface.pasteboard,
      options: options,
    );
    const part = (left: 300, top: 310, width: 50, height: 40);
    final made = EngineSelectionMasks.debugMade;

    final window = SelectionClip.window(clip, part);
    final bytes = window.maskOnEngine().read();

    expect(window.box, part);
    expect(
      bytes,
      clip.maskFor(left: 300, top: 310, width: 50, height: 40),
    );
    expect(bytes.any((byte) => byte == 0), isTrue, reason: '⛔premise');
    expect(bytes.any((byte) => byte == 255), isTrue, reason: '⛔premise');
    expect(
      EngineSelectionMasks.debugMade,
      made + 2,
      reason: 'the selection\'s, and its window',
    );
  });
}
