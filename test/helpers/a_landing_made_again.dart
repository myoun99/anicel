import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import 'tiles_on_the_engine.dart';

/// A landing that lays, over each tile asked, a tile of [add] more than the
/// byte under it — on [on]'s ledger, asked at each making: the one of the
/// engine that stands then — and keeps what it was asked to make again.
final class LandingThatAdds implements LandsAgain {
  LandingThatAdds(this.add, this.on);

  final int add;
  final EngineTileLedger Function() on;
  final List<List<TileAsk>> asked = [];

  /// Every tile made again, kept: its slot stays while the test counts.
  final List<BitmapTile> made = [];

  @override
  List<LandedTile> again(List<TileAsk> asks) {
    asked.add(asks);
    final tiles = [
      for (final ask in asks)
        landedOn(on(), [
          ask.under,
        ], (ask.under?.pixels.first ?? 0) + add).single,
    ];
    made.addAll(tiles);
    return [for (final tile in tiles) (change: GpuChange.inked, tile: tile)];
  }
}

/// A landing made again on an engine whose device is gone in its turn:
/// refused, each time it is asked.
final class LandingRefused implements LandsAgain {
  int asked = 0;

  @override
  List<LandedTile> again(List<TileAsk> asks) {
    asked += 1;
    throw GpuRefused('the device is gone');
  }
}
