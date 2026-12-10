import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/brush_frame_key.dart';
import '../native/engine_tile_ledger.dart';

/// How many pixels of each colour a picture holds (🗣️I-213 ⑤, 「쓰인 색
/// 목록」): its straight red, green and blue as 0xRRGGBB — a colour as a
/// colour key names one, which reads no alpha (`CelColorKey`), so a colour
/// listed is one a key picks —, the whole pixels (alpha 255) and the faint
/// ones (1 to 254) apart. An empty pixel is no colour's.
final class ColourCensus {
  ColourCensus._(this.whole, this.faint);

  /// None counted.
  ColourCensus.none() : this._(const {}, const {});

  /// [censuses] together.
  factory ColourCensus.of(Iterable<ColourCensus> censuses) {
    final whole = <int, int>{};
    final faint = <int, int>{};
    for (final census in censuses) {
      _addInto(whole, census.whole);
      _addInto(faint, census.faint);
    }
    return ColourCensus._(whole, faint);
  }

  /// The pixels of [rgba] — straight, red first, as a surface keeps them.
  /// Walked a pixel at a time as one word, and a run of one word counted
  /// once: a drawing is mostly runs of one colour, or of none.
  factory ColourCensus.ofPixels(Uint8List rgba) {
    assert(Endian.host == Endian.little, 'a word reads red in its low byte');
    final whole = <int, int>{};
    final faint = <int, int>{};
    var word = 0;
    var run = 0;
    for (final next in Uint32List.sublistView(rgba)) {
      if (next == word) {
        run += 1;
        continue;
      }
      _tell(word, run, whole: whole, faint: faint);
      word = next;
      run = 1;
    }
    _tell(word, run, whole: whole, faint: faint);
    return ColourCensus._(whole, faint);
  }

  /// The whole pixels of each colour.
  final Map<int, int> whole;

  /// The faint pixels of each colour.
  final Map<int, int> faint;

  static void _addInto(Map<int, int> into, Map<int, int> counts) {
    for (final MapEntry(key: colour, value: count) in counts.entries) {
      into[colour] = (into[colour] ?? 0) + count;
    }
  }

  /// [run] pixels of [word] — little-endian red, green, blue, alpha —
  /// counted where they are any colour's.
  static void _tell(
    int word,
    int run, {
    required Map<int, int> whole,
    required Map<int, int> faint,
  }) {
    final alpha = word >>> 24;
    if (alpha == 0 || run == 0) {
      return;
    }
    final colour =
        (word & 0xFF) << 16 | (word & 0xFF00) | (word >>> 16 & 0xFF);
    final counts = alpha == 0xFF ? whole : faint;
    counts[colour] = (counts[colour] ?? 0) + run;
  }
}

/// Each tile's census, counted once for all its life: a tile never changes
/// — a cel drawn on is new tiles beside the ones it kept —, so a stroke
/// costs the next census the tiles it laid and no others.
final Expando<ColourCensus> _tilesCounted = Expando('colour census');

/// The tiles a census reads back between two of its [censusOf]'s asks to
/// give way: 🔢16 — a quarter of a read's batch (`EngineTileLedger
/// .readBatch`), a million pixels at 256² — my pick, to measure.
const int censusSlice = 16;

/// The colours of [surfaces] together ([ColourCensus]) — a tile two of
/// them hold counted for each. The tiles not counted yet are read back
/// [censusSlice] at a time ([EngineTileLedger.readEach]), and [giveWay] is
/// asked before each slice: a census is the panel's, and the hand goes on
/// as it counts.
Future<ColourCensus> censusOf(
  Iterable<BitmapSurface> surfaces, {
  required Future<void> Function() giveWay,
}) async {
  final tiles = [for (final surface in surfaces) ...surface.tiles.values];
  // By the object: a tile's `==` reads every byte, and two tiles of one
  // picture are two tiles to count.
  final toCount = (Set<BitmapTile>.identity()..addAll([
    for (final tile in tiles)
      if (_tilesCounted[tile] == null) tile,
  ])).toList();
  for (final slice in toCount.slices(censusSlice)) {
    await giveWay();
    _count(slice);
  }
  return ColourCensus.of([for (final tile in tiles) _tilesCounted[tile]!]);
}

/// Test seam: the tiles the censuses have read back — how a test sees a
/// tile counted once for all its life.
@visibleForTesting
int debugCensusTilesRead = 0;

/// [tiles] read back as one and each counted.
void _count(List<BitmapTile> tiles) {
  debugCensusTilesRead += tiles.length;
  var at = 0;
  EngineTileLedger.instance.readEach(BrushFrameKey.noCel, tiles, (bytes) {
    _tilesCounted[tiles[at]] = ColourCensus.ofPixels(bytes);
    at += 1;
  });
}
