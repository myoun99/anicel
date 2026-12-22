import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../core/lru.dart';
import '../models/bitmap_tile.dart';
import '../models/tile_coord.dart';
import '../services/mask_cut.dart';
import 'app_gpu_engine.dart';
import 'engine_selection_masks.dart';
import 'engine_tile_ledger.dart';

/// Where a picture's tiles lie on the grid: its first tile's column and
/// row, and how many columns and rows it spans.
typedef TileBox = ({int x0, int y0, int columns, int rows});

/// THE PICTURES OF THE MASKS DRAWN ON ROWS (rust/src/kernels/mask/
/// plate.rs): each a surface of tiles, white where its outline holds the
/// pixel — its alpha how much of it —, its outline moved as Mask Expansion
/// has it. What cuts by them is the plan's (composite_tree_plan.dart).
///
/// A plate is kept by what it shows ([MaskOutline]), so a mask that stands
/// still is made once, however many frames and rows it cuts; only the tiles
/// its outline passes through are made, and every one all in the shape is
/// the one white tile ([GpuMaskTile]).
abstract final class EngineMaskPlates {
  /// How many bytes of plates are kept, as the letters' are bounded
  /// (`letterPlateBytesKept`): the outline of a mask round a 4K paper
  /// passes some 130 tiles, 8 MiB.
  static const int bytesKept = 64 << 20;

  static final _kept =
      KeptOnTheAppsEngine<Lru<_PlateKey, Map<TileCoord, BitmapTile>>>();

  static Lru<_PlateKey, Map<TileCoord, BitmapTile>> get _plates => _kept.of(
    () => Lru(
      limit: () => bytesKept,
      costOf: (tiles) =>
          tiles.values.where((tile) => !identical(tile, _white)).length *
          gpuTileBytes,
    ),
  );

  /// The tile of every place all in a shape.
  static final BitmapTile _white = BitmapTile.ofOneColour(
    size: gpuTileSide,
    word: 0xFFFFFFFF,
  );

  /// Test seam: how many plates have been made.
  @visibleForTesting
  static int debugMade = 0;

  /// The tiles [mask]'s shape covers any of, of those [within] — none where
  /// it covers none —, made the first time they are asked for and kept.
  static Map<TileCoord, BitmapTile> of(MaskCut mask, {required TileBox within}) {
    final key = (
      outline: mask.outline,
      expansion: (mask.expansion * 256).round(),
      within: within,
    );
    return _plates.resolve(key, () => _made(key));
  }

  static Map<TileCoord, BitmapTile> _made(_PlateKey key) {
    debugMade += 1;
    final plate = GpuMaskPlate.laid(
      maskRingCoordinates(maskRing(key.outline)),
      expansion: key.expansion,
      within: key.within,
    );
    if (plate == null) {
      return const {};
    }
    try {
      final (:x0, :y0, :columns, rows: _) = plate.rect;
      TileCoord at(int index) =>
          TileCoord(x: x0 + index % columns, y: y0 + index ~/ columns);
      List<TileCoord> those(GpuMaskTile kind) => [
        for (final (index, held) in plate.kinds.indexed)
          if (held == kind) at(index),
      ];
      final parts = those(GpuMaskTile.part);
      return {
        for (final whole in those(GpuMaskTile.whole)) whole: _white,
        if (parts.isNotEmpty)
          ...EngineTileLedger.instance.landMade(
            parts,
            by: (pool, cel, asked) => EngineSelectionMasks.kernels.land(
              plate,
              pool,
              cel,
              asked.sublist(0, math.min(asked.length, _landedAtOnce)),
              unput: () => _plates.take(key),
            ),
          ),
      };
    } finally {
      plate.free();
    }
  }

  /// The tiles one landing draws: 64 MiB of pixels, inside what a device
  /// binds at once (WebGPU's least is 128).
  static const int _landedAtOnce = 1024;
}

typedef _PlateKey = ({MaskOutline outline, int expansion, TileBox within});
