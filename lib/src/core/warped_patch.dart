/// A PICTURE BENT AS A NET OF BICUBIC PATCHES — fx Warp's one, fx Mesh Warp's
/// as many as its mesh has cells —, as the numbers the engine takes
/// (rust/src/kernels/effects/blur/warped.rs): the places its paper is drawn
/// by, whichever shape has them (`warp_style.dart`, `mesh_surface.dart`).
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'place_law.dart';
import 'point_bounds.dart';
import 'warp_style.dart';

final class WarpedPatch implements PlaceLaw {
  /// [paper]'s picture drawn to [_net], from the paper's corner: one patch, or
  /// as many as [across] and [down] say, from 0 to 1, each ends and the next
  /// begins — four places a patch each way, the last of one the first of the
  /// next.
  WarpedPatch(
    this.paper,
    this._net, {
    List<double> across = _whole,
    List<double> down = _whole,
  }) : _across = across,
       _down = down;

  static const List<double> _whole = [0, 1];

  /// The paper, on whole pixels.
  final Rect paper;

  final WarpNet _net;
  final List<double> _across;
  final List<double> _down;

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

    double wide(List<double> ends, int place) =>
        ends[place ~/ 3 + 1] - ends[place ~/ 3];

    final row = 3 * _across.length - 2;
    return [
      for (var at = 0; at < _net.length; at += 1) ...[
        if (at % row < row - 1)
          way(at, at + 1, paper.width * wide(_across, at % row)),
        if (at + row < _net.length)
          way(at, at + row, paper.height * wide(_down, at ~/ row)),
      ],
    ].reduce(math.max);
  }

  @override
  PlaceLawKind get kind => PlaceLawKind.warped;

  @override
  late final Uint32List words = Uint32List.fromList([
    ...sidesOf(paper),
    ...sidesOf(_lays),
    _across.length - 1,
    _down.length - 1,
    ...Uint32List.sublistView(
      Float64List.fromList([
        for (final ends in [_across, _down]) ...ends.sublist(1, ends.length - 1),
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
