/// A WHOLE PICTURE LAID ELSEWHERE BY ONE MAP — fx Offset, Mirror, Corner Pin
/// and Magnify —, as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/blur/placed.wgsl).
///
/// 🔬Read off After Effects 2027 (검증 2026-12-24, on
/// what-moves-the-pixels-joins-the-fx-list), each to a rounding of its own
/// where it shows the picture as large or larger: an offset, a mirror and a
/// pin read a pixel by where its corner lies, a lens by its middle.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'place_law.dart';
import 'plane_map.dart';
import 'point_bounds.dart';
import 'turn_trig.dart';

/// What of the picture a magnifier takes: how far [reach] from its middle —
/// or, where that has an [inner] square, from it — nothing is left, over
/// how [wide] an edge; and how much of it is laid, 0…1.
typedef _Lens = ({double inner, double reach, double wide, double share});

final class PlacedPicture implements PlaceLaw {
  PlacedPicture._({
    required this.paper,
    required int how,
    required Rect lays,
    required PlaneMap back,
    required PlaneMap forth,
    (double, double) point = (0, 0),
    (double, double) way = (1, 0),
    _Lens lens = (inner: 0, reach: 1, wide: 1, share: 1),
  }) : lays = somethingOf(lays, paper),
       _how = how,
       _back = back,
       _forth = forth,
       _point = point,
       _way = way,
       _lens = lens;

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
    final held = _held(centre);
    final far = 2 * ((held.$1 + 0.5) * across + (held.$2 + 0.5) * down);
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
      point: held,
      way: (across, down),
    );
  }

  /// fx Corner Pin: [paper]'s picture laid between four corners — [forth]
  /// takes a point of it from [paper]'s corner there, from [first] on, where
  /// its first lies; [back] is the other way.
  factory PlacedPicture.pin(
    Rect paper, {
    required (double, double) first,
    required List<double> forth,
    required List<double> back,
  }) {
    // A pixel by where its corner lies: half a pixel off, there and back.
    final from = PlaneMap.move(-paper.left - 0.5, -paper.top - 0.5);
    final to = PlaneMap.move(paper.left + 0.5, paper.top + 0.5);
    final there = PlaneMap.move(
      first.$1 + 0.5,
      first.$2 + 0.5,
    ).after(PlaneMap(forth)).after(from);
    final all = widestPasteboardOf(paper);
    return PlacedPicture._(
      paper: paper,
      how: _paperAlone,
      lays: switch (there.landing(paper.inflate(1))) {
        final landed? => wholePixelsOver(landed).intersect(all),
        null => all,
      },
      back: to
          .after(PlaneMap(back))
          .after(PlaneMap.move(-first.$1 - 0.5, -first.$2 - 0.5)),
      forth: there,
    );
  }

  /// fx Magnify: what lies round [centre] [times] as large, within [size]
  /// of it — a disc, or, [square], as far across and down —, its edge
  /// softened [feather] pixels either way, and [share] of it laid.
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
    final wide = math.min(feather, _farthest) + 0.75;
    final reach = far + wide;
    return PlacedPicture._(
      paper: paper,
      how: _lensed,
      lays: wholePixelsOver(
        Rect.fromLTRB(x - reach, y - reach, x + reach, y + reach),
      ).intersect(widestPasteboardOf(paper)),
      back: PlaneMap([
        1 / times, 0, x - x / times, //
        0, 1 / times, y - y / times, //
        0, 0, 1,
      ]),
      forth: PlaneMap([
        times, 0, x - x * times, //
        0, times, y - y * times, //
        0, 0, 1,
      ]),
      point: (x, y),
      lens: (
        inner: square ? far - wide : 0,
        reach: square ? 2 * wide : reach,
        wide: 2 * wide,
        share: share,
      ),
    );
  }

  /// How the kernel goes, its bits.
  static const int _wraps = 1;
  static const int _paperAlone = 2;
  static const int _past = 4;
  static const int _lensed = 8;

  /// What the kernel counts a pixel, one way out of a line and once as.
  static const int _parts = 1024;
  static const int _whole = 65536;
  static const int _once = 1 << 24;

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
      parts(_lens.inner),
      parts(_lens.reach),
      (_once / _lens.wide).round(),
      (_lens.share * (_whole - 1)).round(),
      _over,
      for (final entry in own.entries) ...[
        (doubles..setFloat64(0, entry, Endian.little)).getUint32(
          0,
          Endian.little,
        ),
        doubles.getUint32(4, Endian.little),
      ],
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
  /// lies on the horizon.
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
      _ => landed.intersect(widestPasteboardOf(paper)),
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
