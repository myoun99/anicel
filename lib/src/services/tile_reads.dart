import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/bitmap_tile.dart';
import '../models/brush_frame_key.dart';
import '../native/engine_tile_ledger.dart';

/// The tiles [readEachOnce] reads back between two of its asks to give
/// way: 🔢16 — a quarter of a read's batch (`EngineTileLedger.readBatch`),
/// a million pixels at 256² — my pick, to measure.
const int tileReadSlice = 16;

/// Test seam: the tiles [readEachOnce] has read back — how a test sees a
/// tile read once for all its life.
@visibleForTesting
int debugTilesRead = 0;

/// What [of] makes of each of [tiles] that [made] holds nothing of yet,
/// put there: a tile never changes — a cel drawn on is new tiles beside
/// the ones it kept —, so what is made of one is made for all its life,
/// and a stroke costs the next read the tiles it laid and no others.
///
/// Read back [tileReadSlice] at a time, this isolate waiting for no GPU
/// ([EngineTileLedger.readEachOnceTold]), and [giveWay] asked before each
/// slice: what reads them is a panel's, and the hand goes on as it reads.
Future<void> readEachOnce<T extends Object>(
  Iterable<BitmapTile> tiles,
  Expando<T> made, {
  required T Function(BitmapTile tile, Uint8List rgba) of,
  required Future<void> Function() giveWay,
}) async {
  // By the object: a tile's `==` reads every byte, and two tiles of one
  // picture are two tiles to read.
  final toRead = (Set<BitmapTile>.identity()..addAll([
    for (final tile in tiles)
      if (made[tile] == null) tile,
  ])).toList();
  for (final slice in toRead.slices(tileReadSlice)) {
    await giveWay();
    debugTilesRead += slice.length;
    var at = 0;
    await EngineTileLedger.instance.readEachOnceTold(
      BrushFrameKey.noCel,
      slice,
      (rgba) {
        final tile = slice[at];
        made[tile] = of(tile, rgba);
        at += 1;
      },
    );
  }
}
