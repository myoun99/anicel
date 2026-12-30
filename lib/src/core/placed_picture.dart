/// A WHOLE PICTURE LAID ELSEWHERE BY ONE MAP — fx Offset, Mirror, Corner Pin
/// and Magnify, and what a Radial Shadow throws —, as the numbers the
/// engine's kernel takes (rust/src/kernels/effects/blur/placed.wgsl).
///
/// Each reads a pixel by where its middle lies, so a picture mirrored about
/// its paper's middle is itself turned over, and one pinned at the paper's
/// own corners itself.
///
/// ↩️An offset, a mirror and a pin by where its corner lies, as After Effects
/// 2027 was read to (2026-12-24), till 2026-12-26 (card
/// effects-made-our-own-way).
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'place_law.dart';
import 'plane_map.dart';
import 'point_bounds.dart';
import 'soft_edge.dart';
import 'turn_trig.dart';

/// What of the picture a magnifier takes, by how far from its middle a pixel
/// lies — or, [square], how far across and how far down —, and how much of it
/// is laid, 0…1.
typedef _Lens = ({EdgeTable taken, bool square, double share});

final class PlacedPicture implements PlaceLaw {
  PlacedPicture._({
    required this.paper,
    required int how,
    required Rect lays,
    required PlaneMap back,
    required PlaneMap forth,
    (double, double) point = (0, 0),
    (double, double) way = (1, 0),
    _Lens? lens,
  }) : lays = somethingOf(lays, paper),
       _how = how,
       _back = back,
       _forth = forth,
       _point = point,
       _way = way,
       _lens = lens ?? (taken: EdgeTable.none, square: false, share: 1);

  /// fx Offset: [paper]'s picture moved by [shift], what leaves it on one
  /// side back on the other.
  factory PlacedPicture.offset(Rect paper, (double, double) shift) {
    final (across, down) = shift;
    final (x, y) = (
      _within(across, paper.width),
      _within(down, paper.height),
    );
    return PlacedPicture._(
      paper: paper,
      how: _wraps,
      lays: paper,
      back: PlaneMap.move(-x, -y),
      forth: PlaneMap.move(x, y),
    );
  }

  /// Whether [shift] moves nothing of [paper]'s: by none of it, or by all.
  static bool staysPut(Rect paper, (double, double) shift) =>
      _within(shift.$1, paper.width) == 0 &&
      _within(shift.$2, paper.height) == 0;

  /// fx Mirror: past a line through [centre] what lies as far before it,
  /// the line across the way [degrees] turns, clockwise from the right.
  factory PlacedPicture.mirror(
    Rect paper,
    (double, double) centre, {
    required double degrees,
  }) {
    final turn = PlaneTurn(degrees);
    final (across, down) = (turn.cos, turn.sin);
    final (x, y) = _held(centre);
    final far = 2 * (x * across + y * down);
    final over = PlaneMap([
      1 - 2 * across * across, -2 * across * down, far * across, //
      -2 * across * down, 1 - 2 * down * down, far * down, //
      0, 0, 1,
    ]);
    return PlacedPicture._(
      paper: paper,
      how: _past,
      lays: widestPasteboardOf(paper),
      back: over,
      forth: over,
      point: (x - 0.5, y - 0.5),
      way: (across, down),
    );
  }

  /// fx Corner Pin: [paper]'s picture laid between four corners, as a plane
  /// is seen through them (Heckbert, "Fundamentals of Texture Mapping",
  /// 1989) — [forth] takes a point of it from [paper]'s corner there, from
  /// [first] on, where its first lies; [back] is the other way.
  factory PlacedPicture.pin(
    Rect paper, {
    required (double, double) first,
    required List<double> forth,
    required List<double> back,
  }) {
    final there = PlaneMap.move(
      first.$1,
      first.$2,
    ).after(PlaneMap(forth)).after(PlaneMap.move(-paper.left, -paper.top));
    final all = widestPasteboardOf(paper);
    return PlacedPicture._(
      paper: paper,
      how: _paperAlone,
      lays: switch (there.landing(paper.inflate(1))) {
        final landed? => wholePixelsOver(landed).intersect(all),
        null => all,
      },
      back: PlaneMap.move(paper.left, paper.top)
          .after(PlaneMap(back))
          .after(PlaneMap.move(-first.$1, -first.$2)),
      forth: there,
    );
  }

  /// fx Magnify: what lies round [centre] [times] as large, within [size]
  /// of it — a disc, or, [square], as far across and down —, its edge under
  /// a softness of [feather], and [share] of it laid.
  factory PlacedPicture.lens(
    Rect paper,
    (double, double) centre, {
    required double times,
    required bool square,
    required double size,
    required double feather,
    required double share,
  }) {
    final (x, y) = _held(centre);
    final far = math.min(size, _farthest);
    final reach = far + SoftEdge(feather).reach;
    return PlacedPicture._(
      paper: paper,
      how: _lensed,
      lays: wholePixelsOver(
        Rect.fromLTRB(x - reach, y - reach, x + reach, y + reach),
      ).intersect(widestPasteboardOf(paper)),
      back: _nearer((x, y), 1 / times),
      forth: _nearer((x, y), times),
      point: (x, y),
      lens: (
        taken: square
            ? EdgeTable.bars(2 * far, softness: feather)
            : EdgeTable.disc(far, softness: feather),
        square: square,
        share: share,
      ),
    );
  }

  /// fx Radial Shadow: what is cast thrown from [light], as large as it is
  /// [far] on the way from there to where it falls, 0…1 — at all of it, what
  /// lies at the light alone, everywhere.
  ///
  /// 📐A picture that stands even with what it throws on throws itself as
  /// many times as large as that is farther from the light: a planar
  /// projected shadow (Blinn, "Me and my (fake) shadow", 1988).
  ///
  /// ↩️A draft of it, never landed, was held to After Effects 2027's
  /// (2026-12-26, card warps-edges-and-light-join-the-fx-list), blurred before
  /// it was thrown. It is softened where it lies, as a Drop Shadow is, since
  /// (card effects-made-our-own-way).
  factory PlacedPicture.thrown(
    Rect paper,
    (double, double) light, {
    required double far,
  }) {
    final from = _held(light);
    final near = math.max(1 - far, 1 / _whole);
    return PlacedPicture._(
      paper: paper,
      how: 0,
      lays: widestPasteboardOf(paper),
      back: _nearer(from, near),
      forth: _nearer(from, 1 / near),
    );
  }

  /// fx Transform: what lies at [anchor] set down at [position], and all
  /// about it [scale] as far off across and down, then turned [degrees]
  /// clockwise, then skewed: each pixel along a line, the tangent of [skew]
  /// as far as it lies from the line across that through [anchor] — the way
  /// [skewAxis] turns, against the clock from straight down.
  ///
  /// 📐SVG's scale, rotate and skewY (SVG 1.1 §7.6), the skew along an axis
  /// turned.
  factory PlacedPicture.transformed(
    Rect paper, {
    required (double, double) anchor,
    required (double, double) position,
    required (double, double) scale,
    required double skew,
    required double skewAxis,
    required double degrees,
  }) {
    // One of no width lands as none, thinner than the kernel's map tells.
    double held(double times) =>
        times.abs() * _whole < 1 ? 1 / _whole : times;
    final (across, down) = (held(scale.$1), held(scale.$2));
    final turn = PlaneTurn(degrees);
    final axis = PlaneTurn(skewAxis);
    final slant = turnSin(skew) / turnCos(skew);
    PlaneMap skewed(double by) => PlaneMap([
      1 + by * axis.sin * axis.cos, -by * axis.sin * axis.sin, 0, //
      by * axis.cos * axis.cos, 1 - by * axis.cos * axis.sin, 0, //
      0, 0, 1,
    ]);
    PlaneMap turned(PlaneTurn by) =>
        PlaneMap([by.cos, -by.sin, 0, by.sin, by.cos, 0, 0, 0, 1]);
    PlaneMap scaled(double across, double down) =>
        PlaneMap([across, 0, 0, 0, down, 0, 0, 0, 1]);
    final (from, to) = (_held(anchor), _held(position));
    return PlacedPicture._(
      paper: paper,
      how: 0,
      lays: widestPasteboardOf(paper),
      back: PlaneMap.move(from.$1, from.$2)
          .after(scaled(1 / across, 1 / down))
          .after(turned(turn.back))
          .after(skewed(-slant))
          .after(PlaneMap.move(-to.$1, -to.$2)),
      forth: PlaneMap.move(to.$1, to.$2)
          .after(skewed(slant))
          .after(turned(turn))
          .after(scaled(across, down))
          .after(PlaneMap.move(-from.$1, -from.$2)),
    );
  }

  /// A place [times] as far from a point as it lies.
  static PlaneMap _nearer((double, double) point, double times) => PlaneMap([
    times, 0, point.$1 * (1 - times), //
    0, times, point.$2 * (1 - times), //
    0, 0, 1,
  ]);

  /// How the kernel goes, its bits.
  static const int _wraps = 1;
  static const int _paperAlone = 2;
  static const int _past = 4;
  static const int _lensed = 8;

  /// What the kernel counts a pixel and one way out of a line as.
  static const int _parts = 1024;
  static const int _whole = 65536;

  /// Where among the words it says what it is laid by, and what lays it over
  /// what lies there as it is (`blend.wgsl`'s BLEND_NORMAL).
  static const int _blendAt = 17;
  static const int _over = 28;

  /// The farthest out a lens is told, in pixels: past any paper's corner.
  static const double _farthest = 100000;

  /// The paper, on whole pixels.
  final Rect paper;

  /// The pixels it lays, whole ones; every other is as it was, or nothing.
  final Rect lays;

  final int _how;
  final PlaneMap _back;
  final PlaneMap _forth;
  final (double, double) _point;
  final (double, double) _way;
  final _Lens _lens;

  static double _within(double shift, double size) =>
      shift - size * (shift / size).roundToDouble();

  /// A place keyed farther off than the kernel counts a pixel, held where it
  /// still is.
  static (double, double) _held((double, double) at) => (
    at.$1.clamp(-_farthest, _farthest),
    at.$2.clamp(-_farthest, _farthest),
  );

  @override
  PlaceLawKind get kind => PlaceLawKind.placed;

  @override
  late final Uint32List words = _laid();

  /// Its [words], what it lays laid by the engine's [blend].
  Uint32List laidBy(int blend) =>
      Uint32List.fromList(words)..[_blendAt] = blend;

  Uint32List _laid() {
    int parts(double pixels) => (pixels * _parts).round();
    // From the first pixel it lays, where the engine begins.
    final own = _back.after(PlaneMap.move(lays.left, lays.top));
    final doubles = ByteData(8);
    return Uint32List.fromList([
      ...sidesOf(paper),
      _how,
      ...sidesOf(lays),
      parts(_point.$1),
      parts(_point.$2),
      (_way.$1 * _whole).round(),
      (_way.$2 * _whole).round(),
      _lens.taken.begins,
      _lens.taken.each,
      if (_lens.square) 1 else 0,
      (_lens.share * (_whole - 1)).round(),
      _over,
      for (final entry in own.entries) ...[
        (doubles..setFloat64(0, entry, Endian.little)).getUint32(
          0,
          Endian.little,
        ),
        doubles.getUint32(4, Endian.little),
      ],
      ..._lens.taken.taken,
    ]);
  }

  @override
  Rect past(Rect drawn) {
    final read = _how & (_wraps | _paperAlone) == 0
        ? drawn
        : drawn.intersect(paper);
    if (read.isEmpty) {
      return drawn;
    }
    final landed = _landed(read);
    return boxRound(
      drawn,
      _how == _wraps ? _comesBackIn(landed) : landed.intersect(lays),
    );
  }

  /// Where the map lands what of [shows] it lays: a pixel more than any of
  /// the places read for one lies from it here, and one there — a picture
  /// far smaller is read by places the kernel counts on evenly from one,
  /// which no test tells from the map's own — or all there is, where that
  /// lies on the horizon. Past the widest pasteboard too, what a wave before
  /// it moved out of that, but no farther than [_farthest]: one that lands
  /// all there is within a pixel says as good as everywhere.
  @override
  Rect takes(Rect shows) {
    final laid = shows.intersect(lays);
    if (laid.isEmpty) {
      return shows;
    }
    final landed = switch (_back.landing(laid.inflate(1))) {
      final read? => wholePixelsOver(read.inflate(2)),
      null => widestPasteboardOf(paper),
    };
    return boxRound(shows, switch (_how) {
      _wraps => _comesBackIn(landed),
      _paperAlone => landed.intersect(paper),
      _ => landed.intersect(
        const Rect.fromLTRB(-_farthest, -_farthest, _farthest, _farthest),
      ),
    });
  }

  /// [rect] with what of it leaves the paper on one side back on the other.
  Rect _comesBackIn(Rect rect) {
    final (left, right) = _wrapped(
      rect.left,
      rect.right,
      paper.left,
      paper.right,
    );
    final (top, bottom) = _wrapped(
      rect.top,
      rect.bottom,
      paper.top,
      paper.bottom,
    );
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// Where [read] may show: a pixel more than any of the places read for one
  /// lies from it — or all it lays, where the picture grows by an eighth
  /// from one pixel to the next, and that is no bound.
  Rect _landed(Rect read) {
    final landed = _forth.landing(read.inflate(2));
    if (landed == null) {
      return lays;
    }
    final steep = 8 * (_back.entries[6].abs() + _back.entries[7].abs());
    final flat = [
      for (final x in [landed.left, landed.right])
        for (final y in [landed.top, landed.bottom]) _back.depthAt(x, y),
    ].every((depth) => depth > steep);
    return flat ? wholePixelsOver(landed) : lays;
  }

  /// [from] to [end] where it comes back in between [first] and [last], all
  /// between them where it runs over one.
  static (double, double) _wrapped(
    double from,
    double end,
    double first,
    double last,
  ) {
    final size = last - first;
    final own = first + (from - first) % size;
    return own + (end - from) <= last
        ? (own, own + (end - from))
        : (first, last);
  }
}
