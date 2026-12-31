/// THE PIXELS WITHIN SO FAR OF ONE, by which a picture grows and shrinks —
/// fx Simple Choker, and the edge of fx Luma Key —, as the discs the engine
/// lays one after another (rust/src/kernels/effects/blur/disc.wgsl).
///
/// 📐A picture grown by a disc, and that by another, is the picture grown by
/// both at once (Serra, "Image Analysis and Mathematical Morphology", 1982;
/// Adams, "Radial decomposition of disks and spheres", 1993). So a far one
/// is laid as a near one whole, and then ones of few pixels — themselves far
/// from each other, but no farther than what is laid already fills.
///
/// A level edge or an upright one goes just as far as it is told, and one
/// that slants within a quarter of a pixel of it up to 13, and a twentieth
/// of the way past.
///
/// ↩️Simple Choker was the picture blurred and cut between two levels, 「🔬Read
/// off After Effects 2027 (관제 2026-12-23, on levels-shadow-and-choker-join-
/// the-fx-list): twenty-five chokes from -100 to 100」, till 2026-12-26 (유저:
/// our own, on published formulas — card effects-made-our-own-way): a number
/// of 5 took off 2.3 pixels. A Luma Key was thinned by a square.
library;

import 'dart:math' as math;

/// A pixel of a disc: how far to the right and down it lies, and how much of
/// it is the most — or the least — as far as itself, of [discParts].
typedef DiscPlace = ({int across, int down, int part});

/// All the parts of a disc.
const int discParts = 65536;

/// The discs that go [radius] about a pixel, one after another; none for one
/// of nothing.
List<List<DiscPlace>> discsOf(double radius) {
  if (radius <= 0) {
    return const [];
  }
  // What the far ones leave: enough to fill what lies between their pixels.
  final far = math.max(0, (radius - _Ring.five.fills) ~/ _Ring.five.goes);
  final near = radius - far * _Ring.five.goes;
  final isInTwo = near >= _Ring.three.fills + _Ring.three.goes;
  final discs = [
    _whole(isInTwo ? near - _Ring.three.goes : near),
    if (isInTwo) _Ring.three.times(1),
  ];
  var filled = near;
  for (var left = far; left > 0;) {
    final times = math.min(left, math.max(1, filled ~/ _Ring.five.fills));
    discs.add(_Ring.five.times(times));
    filled += times * _Ring.five.goes;
    left -= times;
  }
  return discs;
}

/// How far a picture goes under [disc] at the least, level and upright: as
/// far as those lie that every part of it takes in.
int surelyBy(List<DiscPlace> disc) => disc
    .take(disc.indexWhere((place) => place.part > 0) + 1)
    .map((place) => place.across)
    .reduce(math.max);

/// Every pixel within [radius] and one more, each with what lies between it
/// and the next farther out of that one: the mean of the discs of every
/// radius there.
List<DiscPlace> _whole(double radius) {
  final past = radius + 1;
  final reach = past.ceil();
  final places = [
    for (var down = -reach; down <= reach; down += 1)
      for (var across = -reach; across <= reach; across += 1)
        if (across * across + down * down < past * past) (across, down),
  ]..sort(_nearer);
  int upTo(int at) => at == places.length
      ? discParts
      : ((math.sqrt(_square(places[at])) - radius).clamp(0, 1) * discParts)
            .round();
  return [
    for (final (at, (across, down)) in places.indexed)
      (across: across, down: down, part: upTo(at + 1) - upTo(at)),
  ];
}

int _square((int, int) place) => place.$1 * place.$1 + place.$2 * place.$2;

/// The nearer first; of two as near the upper, and of those the left.
int _nearer((int, int) one, (int, int) other) => switch ((
  _square(one).compareTo(_square(other)),
  one.$2.compareTo(other.$2),
)) {
  (0, 0) => one.$1.compareTo(other.$1),
  (0, final lower) => lower,
  (final farther, _) => farther,
};

/// A disc of few pixels: a ring about its middle, and what lies between.
enum _Ring {
  /// Eight, 3 away.
  three([(2, 2), (3, 0)], goes: 3, fills: 1.6),

  /// Twelve just 5 away, by 3 and 4, and eight between.
  five([(3, 1), (4, 3), (5, 0)], goes: 5, fills: 1.77);

  const _Ring(this._corners, {required this.goes, required this.fills});

  /// One of each of its pixels that lie alike, turned and mirrored.
  final List<(int, int)> _corners;

  /// How far it goes, level and upright.
  final int goes;

  /// How far what is grown by it goes already, for no hole to be left
  /// between its pixels.
  final double fills;

  /// It [times] as large.
  List<DiscPlace> times(int times) {
    final places = {
      (0, 0),
      for (final (long, short) in _corners)
        for (final (across, down) in [(long, short), (short, long)])
          for (final right in const [1, -1])
            for (final lower in const [1, -1]) (across * right, down * lower),
    }.toList()..sort(_nearer);
    return [
      for (final (at, (across, down)) in places.indexed)
        (
          across: across * times,
          down: down * times,
          part: at + 1 == places.length ? discParts : 0,
        ),
    ];
  }
}
