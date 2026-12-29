/// A PICTURE BENT AS ONE BICUBIC PATCH — fx Warp —, as the numbers the
/// engine takes (rust/src/kernels/effects/blur/warped.rs): the sixteen places
/// its paper is drawn to, whichever shape has them (`warp_style.dart`).
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'place_law.dart';
import 'point_bounds.dart';
import 'warp_style.dart';

final class WarpedPatch implements PlaceLaw {
  /// [paper]'s picture drawn to [_net], from the paper's corner.
  WarpedPatch(this.paper, this._net);

  /// The paper, on whole pixels.
  final Rect paper;

  final WarpNet _net;

  /// The whole pixels it lays: none past the net's own hull, its edge as soft
  /// as a pixel of the paper is drawn large there, at the most.
  late final Rect _lays = somethingOf(
    wholePixelsOver(
      _hull.inflate(_largest),
    ).intersect(widestPasteboardOf(paper)),
    paper,
  );

  Rect get _hull {
    final across = [for (final (x, _) in _net) x];
    final down = [for (final (_, y) in _net) y];
    return Rect.fromLTRB(
      across.reduce(math.min),
      down.reduce(math.min),
      across.reduce(math.max),
      down.reduce(math.max),
    ).shift(paper.topLeft);
  }

  /// No pixel of the paper is drawn longer than that: a cubic goes no faster
  /// than three times the longest way between two of its places.
  double get _largest {
    double way(int from, int to, double over) {
      final ((x, y), (left, top)) = (_net[to], _net[from]);
      return math.max((x - left).abs(), (y - top).abs()) * 3 / over;
    }

    return [
      for (var at = 0; at < 16; at += 1) ...[
        if (at % 4 < 3) way(at, at + 1, paper.width),
        if (at < 12) way(at, at + 4, paper.height),
      ],
    ].reduce(math.max);
  }

  @override
  PlaceLawKind get kind => PlaceLawKind.warped;

  @override
  late final Uint32List words = Uint32List.fromList([
    ...sidesOf(paper),
    ...sidesOf(_lays),
    ...Uint32List.sublistView(
      Float64List.fromList([
        for (final (x, y) in _net) ...[x, y],
      ]),
    ),
  ]);

  /// A pixel of the paper may show anywhere on it.
  @override
  Rect past(Rect drawn) =>
      drawn.overlaps(paper) ? boxRound(drawn, _lays) : drawn;

  /// And one there be read from anywhere on the paper.
  @override
  Rect takes(Rect shows) =>
      shows.overlaps(_lays) ? boxRound(shows, paper) : shows;
}
