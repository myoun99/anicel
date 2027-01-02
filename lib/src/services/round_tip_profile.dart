import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/bounded_memo.dart';
import '../core/neighbour_pairs.dart';
import '../core/on_a_worker.dart';
import '../models/brush_anti_alias.dart';
import '../models/brush_tip_falloff.dart';

/// How far past its rim a round tip reaches: the half of a pixel its
/// square covers beyond the point it is measured at.
const double roundTipReachPastRim = 0.5;

/// 🚨★★★A ROUND TIP IS TWO RAMPS AND A PIXEL'S SQUARE, READ ALONG ITS RADIUS
/// (board a-one-pixel-dab-drops-out-by-where-it-lies Q4, 유저 2026-10-25
/// 「AA 가장자리는 쌓이지 않는다」).
///
/// Its hardness ramp falls from `radius × hardness` to the rim; its
/// anti-alias step's edge ([BrushAntiAlias.edge]) falls over the step's
/// width to a rim a little inside; at a point it is the lower of the two.
/// What a pixel lays is what its square — a pixel across, along the radius —
/// covers of that ([coverage]); what of it PILES where dabs overlap is the
/// hardness alone, as the nearest of the square reads it ([pile]). The rest
/// is edge, and sets how high a stroke may come there instead
/// (dab.wgsl `dab_source`) — so a line's cross-section is one dab's, as
/// Clip Studio's is.
///
/// 🚨THE TABLES ARE THE LAW, not a cache of it: the engine's kernel reads
/// them (dab.wgsl `dab_entry`), and the closed form below only fills
/// them — so every dab agrees to the byte. ↩️The Dart and C kernels read
/// them too, and the CPU walk of a dab (`forEachBrushPixelCoverage`) and
/// the CPU's own reads (`readAt` · `readSquareAt`, which `tipCoverageAt`
/// and `tipPileAt` made) till 2026-12-17, when only tests read them; the
/// tests read the entries themselves now.
/// 🔬Read off a 2D stamp instead (the stamp cache's mask, a texel a pixel,
/// sampled bilinearly) the profile blurred a second time: the 1px line came
/// out 15% under the law and the 10px edge half as wide again (2026-10-25,
/// measured through the stroke path). A circle is the same along every
/// radius, so one row of it is all there is to keep.
///
/// ↩️I-50 (2026-09-30): ONE ramp, from the nearer of the two radii to the
/// rim, sampled at the pixel's centre and baked into a 2D stamp — the edge
/// ended at the rim and piled with every dab, and a 1px dab between pixel
/// centres drew nothing.
///
/// 🚨★★A SMALL CIRCLE IS READ BY ITS SQUARE'S WHOLE AREA (board
/// a-one-pixel-dab-drops-out-by-where-it-lies Q6, 유저 2026-10-25 「클튜 점
/// 표본을 보고 정한다」 → b 「작은 붓은 픽셀 면적을 정확히」): up to a radius of
/// [squareReadRadius], a circle's tables are SQUARE ([rowLength]) — what a
/// pixel's square covers of the profile, the square's whole area, read at
/// its centre's (|dx|, |dy|) — so a dot lays the same ink
/// wherever its centre falls. 📏Clip Studio's G펜 taps do (1px: 22 dots
/// 0.526±0.024, centred 0.515 · off by over 0.3 px 0.530; 0.7 · 1.5 · 2px
/// alike); read along the radius a 1px dot laid 0.48 at a pixel's centre
/// and 0.31 at its corner. Its EDGE is re-solved for the read
/// ([_RampPair.readByArea]): its rim kept, how hard it is chosen so a
/// level line's column lays the radial read's ink — the fit's (Q4 · Q5) —
/// since the same edge read by area laid a 1px line half of it.
/// ⛔The edge does not widen past the nib to make that ink: the dab's dirty
/// region is its radius box, and Clip Studio's small dots are compact (a
/// 2px dot centred in a pixel lays it 245/255).
/// A bigger circle and every ellipse stay radial: past a few pixels the
/// two reads part by less than a hundredth of a pixel of a line's ink, and
/// a square table grows with the square of the radius.
/// ⛔So does a circle under 없음, whose cut is half coverage at the pixel's
/// centre along the radius (`onItsPixel`, 2026-10-24 「AA 없음은 중심이 든
/// 픽셀 하나」): read by area, a 1.5px hard dot on a pixel's corner covered
/// each of the four pixels round it under half and laid none, and a 1px
/// dot at hardness 0.5 laid none anywhere (measured).
class RoundTipProfile {
  RoundTipProfile._({
    required this.coverage,
    required this.pile,
    required this.scale,
    required this.reach,
    required this.inner,
    required this.holdsAnEdge,
    this.rowLength = 0,
  });

  /// What a pixel at `entry / scale` from the centre lays, entry by entry —
  /// two entries past [reach], so a read never runs off the end. A square
  /// table ([rowLength]) holds a pixel at (`column / scale`, `row / scale`)
  /// row by row, two entries past [reach] each way.
  final Float64List coverage;

  /// What of [coverage] piles, entry by entry.
  final Float64List pile;

  /// Entries a row of [coverage] and [pile] holds where they are SQUARE —
  /// a small circle's, read at (|dx|, |dy|) — or 0 where they run along
  /// the radius.
  final int rowLength;

  /// Entries per canvas pixel.
  final double scale;

  /// Nothing at or past this distance — along each axis, where the tables
  /// are square.
  final double reach;

  /// At or within this distance a pixel's square lies inside both ramps'
  /// tops: it lays 1, and all of it piles. Negative where none does, and
  /// for square tables, which hold their 1s themselves.
  final double inner;

  /// Whether what of [coverage] does not pile is an edge ([pile]): none where
  /// it softens by a curve ([BrushTipFalloff.soft]).
  final bool holdsAnEdge;

  /// The profile of a round tip of [radius] at [hardness] under [edge] —
  /// built once per such tip; an [antiAliasedCircle] (roundness 1, not
  /// 없음) up to [squareReadRadius] is read by area.
  static RoundTipProfile of({
    required double radius,
    required double hardness,
    required BrushTipEdge edge,
    required bool antiAliasedCircle,
    BrushTipFalloff falloff = BrushTipFalloff.ramp,
  }) {
    final square = antiAliasedCircle && radius <= squareReadRadius;
    final key = (
      radius: radius,
      hardness: hardness,
      falloff: falloff,
      edge: edge,
      square: square,
    );
    return _memoOf(key).resolve(key, () {
      debugMadeHere += 1;
      return _made(key);
    });
  }

  /// How many profiles [of] has made on this isolate, and [madeAhead] has
  /// handed a worker to make — so a test can say where one was made.
  @visibleForTesting
  static int debugMadeHere = 0;
  @visibleForTesting
  static int debugMadeAway = 0;

  /// [ask]'s profile made afresh here, kept nowhere.
  @visibleForTesting
  static RoundTipProfile debugMadeAfresh(RoundTipAsk ask) =>
      _made(_keyOf(ask));

  /// The profiles of [asks] that none has asked [of] for yet, made on a
  /// worker isolate and kept here as [of] keeps its own — so a stroke that
  /// asks for one finds it made. Done once they are kept; one [of] built
  /// meanwhile stays (the same bytes: the same code made both).
  ///
  /// 🚨WHY (card push-every-hot-path-to-the-gpus-limit, 유저 「성능빠른게
  /// 제일중요」): a small circle's square tables take 0.2–1 ms each to make
  /// (the main PC, under test) and a pen's pressure reaches every size the
  /// stamp cache resolves to — 🔬2026-12-17, the first pressure stroke of
  /// Brush Pen made 17 of them, 8.8 ms, on the UI's thread over its first
  /// frames, and Hard Round's 26.8 (the first ever, the JIT cold); the same
  /// stroke again made none. Made ahead (`penTipsMadeAhead`), the stroke
  /// makes none at all.
  static Future<void> madeAhead(List<RoundTipAsk> asks) async {
    final unmade = {
      for (final ask in asks)
        if (_keyOf(ask) case final key
            when !_memoOf(key).holds(key) && !_onTheirWay.contains(key))
          key,
    }.toList();
    if (unmade.isEmpty) {
      return;
    }
    _onTheirWay.addAll(unmade);
    debugMadeAway += unmade.length;
    try {
      final made = await onAnIsolateOfItsOwn(
        () => [for (final key in unmade) _made(key)],
        debugName: 'round tips made ahead',
      );
      for (final (index, key) in unmade.indexed) {
        _memoOf(key).resolve(key, () => made[index]);
      }
    } finally {
      _onTheirWay.removeAll(unmade);
    }
  }

}

/// The largest radius a circle is read by its square's whole area at
/// ([RoundTipProfile]) — a 5px nib.
const double squareReadRadius = 2.5;

/// Entries per canvas pixel, and the most a table holds — past a reach of
/// 256 the entries spread so a 1000px brush keeps 4096 of them.
const double _entriesPerPixel = 16.0;
const double _mostEntries = 4096.0;

/// What [RoundTipProfile.of] is asked for: a round tip of [radius] at
/// [hardness] under [edge], and whether it is an anti-aliased circle (one
/// up to [squareReadRadius] is read by area).
typedef RoundTipAsk = ({
  double radius,
  double hardness,
  BrushTipFalloff falloff,
  BrushTipEdge edge,
  bool antiAliasedCircle,
});

typedef _ProfileKey = ({
  double radius,
  double hardness,
  BrushTipFalloff falloff,
  BrushTipEdge edge,
  bool square,
});

_ProfileKey _keyOf(RoundTipAsk ask) => (
  radius: ask.radius,
  hardness: ask.hardness,
  falloff: ask.falloff,
  edge: ask.edge,
  square: ask.antiAliasedCircle && ask.radius <= squareReadRadius,
);

RoundTipProfile _made(_ProfileKey key) {
  final along = key.falloff == BrushTipFalloff.soft
      ? _SoftRim(key.radius, key.hardness, edge: key.edge.piling)
      : _RampPair(key.radius, key.hardness, key.edge);
  return key.square ? _buildSquare(along) : _build(along);
}

BoundedMemo<_ProfileKey, RoundTipProfile> _memoOf(_ProfileKey key) =>
    key.square ? _squares : _radials;

/// A stroke at a few sizes builds a few profiles; a pressure sweep through
/// the stamp cache's size steps builds one per step.
///
/// ⛔TWO MEMOS, the small circles' apart: a big brush's pressure sweep makes
/// a radial table at every size it steps through (4 µs each), and in one
/// memo they started it over and let the square tables go (0.2–1 ms each,
/// made ahead — [RoundTipProfile.madeAhead]).
///
/// The radial ones hold a big brush's whole sweep up to 64 px, and the small
/// circles those of seven pens (at most 40 KB each: 10 MB for the most of
/// them there can be).
final BoundedMemo<_ProfileKey, RoundTipProfile> _radials = BoundedMemo(1024);
final BoundedMemo<_ProfileKey, RoundTipProfile> _squares = BoundedMemo(512);

/// The profiles a worker is making ([RoundTipProfile.madeAhead]): asked
/// again before it is done — a slider dragged through a brush's sizes asks
/// at every move — none is made twice.
final Set<_ProfileKey> _onTheirWay = {};

RoundTipProfile _build(_AlongTheRadius shape) {
  final reach = shape.radius + roundTipReachPastRim;
  final scale = math.min(_entriesPerPixel, _mostEntries / reach);
  final count = (reach * scale).ceil() + 2;
  final coverage = Float64List(count);
  final pile = Float64List(count);
  final inner = shape.whole - 0.5;
  for (var entry = 0; entry < count; entry += 1) {
    final distance = entry / scale;
    if (distance >= reach) {
      continue;
    }
    if (distance <= inner) {
      coverage[entry] = 1.0;
      pile[entry] = 1.0;
      continue;
    }
    coverage[entry] = shape.coverageAt(distance);
    pile[entry] = shape.pileAt(distance);
  }
  return RoundTipProfile._(
    coverage: coverage,
    pile: pile,
    scale: scale,
    reach: reach,
    inner: inner,
    holdsAnEdge: shape.holdsAnEdge,
  );
}

/// A small circle's SQUARE tables ([RoundTipProfile.rowLength]): what each
/// pixel's whole square covers of [radial]'s profile, its edge re-solved
/// for the read ([_RampPair.readByArea]), and what of it piles — the
/// hardness at the square's nearest point.
RoundTipProfile _buildSquare(_AlongTheRadius radial) {
  final shape = radial.readByArea();
  final pieces = shape.pieces();
  final reach = shape.rim + roundTipReachPastRim;
  const scale = _entriesPerPixel;
  final count = (reach * scale).ceil() + 2;
  // Half a pixel in entries: a square's sides lie on the grid.
  const half = 8;
  // The profile over [0, a / scale] × [0, b / scale], grid point by grid
  // point — a square's area is four of them.
  final n = count + half;
  final quarter = Float64List(n * n);
  // Column by column, each row's running sum carried across: a cell's
  // columns are set once and read to every row's top ([_Cell]).
  final running = Float64List(n);
  final cell = _Cell(pieces);
  for (var a = 1; a < n; a += 1) {
    cell.over((a - 1) / scale, a / scale);
    for (var b = 1; b < n; b += 1) {
      running[b] += cell.areaTo(b / scale);
      quarter[b * n + a] = running[b];
    }
  }
  // The profile is even along both axes, so a corner across one is the
  // mirror's, signed.
  double corner(int a, int b) =>
      (a.sign * b.sign) * quarter[b.abs() * n + a.abs()];
  final coverage = Float64List(count * count);
  final pile = Float64List(count * count);
  for (var j = 0; j < count; j += 1) {
    final nearestDown = math.max(0.0, j / scale - 0.5);
    for (var i = 0; i < count; i += 1) {
      final covered =
          corner(i + half, j + half) -
          corner(i - half, j + half) -
          corner(i + half, j - half) +
          corner(i - half, j - half);
      coverage[j * count + i] = covered <= 0.0
          ? 0.0
          : (covered >= 1.0 ? 1.0 : covered);
      final nearestAcross = math.max(0.0, i / scale - 0.5);
      pile[j * count + i] = shape.hardnessAt(
        math.sqrt(nearestAcross * nearestAcross + nearestDown * nearestDown),
      );
    }
  }
  return RoundTipProfile._(
    coverage: coverage,
    pile: pile,
    scale: scale,
    reach: reach,
    inner: -1.0,
    holdsAnEdge: shape.holdsAnEdge,
    rowLength: count,
  );
}

/// A stretch of a round tip's profile along its radius: `a + b·ρ` from
/// [from] to [to].
typedef _Piece = ({double from, double to, double a, double b});

/// Gauss–Legendre's four nodes on [-1, 1] and their weights.
const _nodes = [
  -0.8611363115940526,
  -0.3399810435848563,
  0.3399810435848563,
  0.8611363115940526,
];
const _weights = [
  0.3478548451374538,
  0.6521451548625461,
  0.6521451548625461,
  0.3478548451374538,
];

/// What the profile [_pieces] lay over a cell `[x0, x1] × [0, yTop]`
/// ([over], then [areaTo]) — Gauss along x, closed form along y.
///
/// 🔢A cell is read to many tops and only its top moves
/// ([_buildSquare]'s rows): each column's ends of each piece, and the
/// roots there, stay — so they are worked once, as the cell is set, and a
/// top costs one root more. The sums run as they ran when each top worked
/// them all again, so the tables are the same to the byte. 🔬Main PC (test
/// VM), 2026-12-17: a small circle's tables took 0.2–1 ms to build, nine
/// in ten of it these roots.
final class _Cell {
  _Cell(this._pieces)
    : _from = Float64List(_nodes.length * _pieces.length),
      _to = Float64List(_nodes.length * _pieces.length),
      _rootFrom = Float64List(_nodes.length * _pieces.length),
      _rootTo = Float64List(_nodes.length * _pieces.length);

  final List<_Piece> _pieces;

  /// Each column's x ([_nodes]) and the cell's half width.
  final Float64List _x = Float64List(_nodes.length);
  double _halfWidth = 0;

  /// Where along y each piece starts and ends in each column, and
  /// `∫₀ʸ √(x² + t²) dt` ([_root]) there — column by column, piece by
  /// piece; a piece the column lies past starts where it ends.
  final Float64List _from;
  final Float64List _to;
  final Float64List _rootFrom;
  final Float64List _rootTo;

  /// The cell over [x0, x1].
  void over(double x0, double x1) {
    final middle = (x0 + x1) / 2;
    _halfWidth = (x1 - x0) / 2;
    for (var k = 0; k < _nodes.length; k += 1) {
      final x = middle + _halfWidth * _nodes[k];
      _x[k] = x;
      final xx = x * x;
      for (var p = 0; p < _pieces.length; p += 1) {
        final piece = _pieces[p];
        final at = k * _pieces.length + p;
        if (piece.to <= x) {
          _from[at] = double.infinity;
          _to[at] = double.infinity;
          continue;
        }
        final y0 = piece.from <= x
            ? 0.0
            : math.sqrt(piece.from * piece.from - xx);
        final y1 = math.sqrt(piece.to * piece.to - xx);
        _from[at] = y0;
        _to[at] = y1;
        _rootFrom[at] = _root(x, y0);
        _rootTo[at] = _root(x, y1);
      }
    }
  }

  /// The cell to [yTop].
  double areaTo(double yTop) {
    var sum = 0.0;
    for (var k = 0; k < _nodes.length; k += 1) {
      sum += _weights[k] * _columnTo(k, yTop);
    }
    return sum * _halfWidth;
  }

  /// `∫₀^yTop` of the profile at `√(x² + y²)` along y, in column [k].
  double _columnTo(int k, double yTop) {
    final x = _x[k];
    double? rootTop;
    var sum = 0.0;
    for (var p = 0; p < _pieces.length; p += 1) {
      final at = k * _pieces.length + p;
      final y0 = _from[at];
      final end = _to[at];
      final y1 = math.min(yTop, end);
      if (y1 <= y0) {
        continue;
      }
      final root1 = y1 < end ? (rootTop ??= _root(x, yTop)) : _rootTo[at];
      final piece = _pieces[p];
      sum += piece.a * (y1 - y0) + piece.b * (root1 - _rootFrom[at]);
    }
    return sum;
  }
}

/// `∫₀ʸ √(x² + t²) dt`.
double _root(double x, double y) {
  if (x == 0.0) {
    return y * y * 0.5;
  }
  final r = math.sqrt(x * x + y * y);
  return 0.5 * (y * r + x * x * math.log((y + r) / x.abs()));
}

/// What a level line's pixel column holds of the profile [pieces] read by
/// AREA: the strip |x| < ½ of it, whole.
double _stripArea(List<_Piece> pieces) {
  final cell = _Cell(pieces);
  var sum = 0.0;
  for (var column = 0; column < 8; column += 1) {
    cell.over(column / 16, (column + 1) / 16);
    sum += cell.areaTo(double.infinity);
  }
  return 4 * sum;
}

/// What a round tip is along its radius: what its tables are filled from.
abstract class _AlongTheRadius {
  /// As far as the tip lays anything, and as far as it does read by area.
  double get radius;
  double get rim;

  /// How far from the middle it is whole: under 0 where it nowhere is.
  double get whole;

  bool get holdsAnEdge;

  /// It, for a read by area.
  _AlongTheRadius readByArea();

  /// It, stretch by stretch, each straight.
  List<_Piece> pieces();

  /// Its hardness at [distance]: what of it piles.
  double hardnessAt(double distance);

  /// `∫₀ˣ` of it.
  double _integral(double x);

  /// What a pixel at [distance] lays: the profile across its square.
  double coverageAt(double distance) {
    final covered = distance >= 0.5
        ? _integral(distance + 0.5) - _integral(distance - 0.5)
        : _integral(distance + 0.5) + _integral(0.5 - distance);
    return covered <= 0.0 ? 0.0 : (covered >= 1.0 ? 1.0 : covered);
  }

  /// What of it piles: the hardness, as the nearest of the square reads it.
  double pileAt(double distance) => hardnessAt(distance - 0.5);
}

/// A tip that softens by Clip Studio's curve under its anti-alias step's
/// ramp, the one times the other ([BrushTipFalloff.soft]): it goes on past
/// the size where it is not hard, and all of it piles ([holdsAnEdge]).
class _SoftRim extends _AlongTheRadius {
  /// Of a nib of [size]'s radius at [hardness], its ramp [edge] in from
  /// where it ends — no further than the nib is wide.
  _SoftRim(double size, double hardness, {required double edge})
    : _from = size * BrushTipFalloff.curveAt(hardness).from,
      _edge = math.min(edge, size),
      radius = size * BrushTipFalloff.curveAt(hardness).to;

  final double _from;
  final double _edge;

  @override
  final double radius;

  @override
  double get rim => radius;

  @override
  double get whole => math.min(_from, radius - _edge);

  @override
  bool get holdsAnEdge => false;

  @override
  _SoftRim readByArea() => this;

  /// How many straight stretches stand for it past where it is [whole]:
  /// within a thousandth of it.
  static const int _stretches = 32;

  @override
  List<_Piece> pieces() => _pieces;

  late final List<_Piece> _pieces = () {
    final start = math.max(0.0, whole);
    final corners = [
      start,
      for (final corner in [_from, radius - _edge])
        if (corner > start && corner < radius) corner,
      for (var k = 1; k <= _stretches; k += 1)
        start + (radius - start) * k / _stretches,
    ]..sort();
    return [
      if (start > 0.0) (from: 0.0, to: start, a: 1.0, b: 0.0),
      for (final (from, to) in neighbourPairs(corners))
        if (to - from > 1e-9)
          if ((hardnessAt(to) - hardnessAt(from)) / (to - from) case final b)
            (from: from, to: to, a: hardnessAt(from) - b * from, b: b),
    ];
  }();

  /// `∫` of it to the start of each of [_pieces].
  late final List<double> _before = () {
    var sum = 0.0;
    return [
      for (final piece in _pieces)
        if ((sum, sum += _within(piece, piece.to)) case (final before, _))
          before,
    ];
  }();

  static double _within(_Piece piece, double x) =>
      piece.a * (x - piece.from) +
      piece.b * (x * x - piece.from * piece.from) / 2.0;

  @override
  double hardnessAt(double distance) {
    if (distance >= radius) {
      return 0.0;
    }
    final ramp = _edge > 0.0
        ? math.min(1.0, (radius - distance) / _edge)
        : 1.0;
    if (distance <= _from) {
      return ramp;
    }
    final t = (distance - _from) / (radius - _from);
    return ramp *
        (t < 0.5 ? 1.0 - 2.0 * t * t : 2.0 * (1.0 - t) * (1.0 - t));
  }

  @override
  double _integral(double x) {
    final at = math.min(x, radius);
    final piece = _pieces.lastIndexWhere((piece) => piece.from <= at);
    return _before[piece] + _within(_pieces[piece], at);
  }
}

/// The two ramps of a round tip, and the closed form of what a pixel's
/// square covers of the lower of them.
class _RampPair extends _AlongTheRadius {
  _RampPair(this.radius, double hardness, BrushTipEdge edge)
    : hardRadius = radius * hardness,
      edgeRim = radius - edge.inset * math.min(1.0, radius / edge.insetReach) {
    edgeHard = math.max(0.0, edgeRim - brushTipEdgeWidth(edge, radius));
    turn = _turn();
  }

  /// [radius]'s hardness ramp under an edge hard to [edgeHard] and gone at
  /// [edgeRim] ([readByArea]).
  _RampPair._edged(this.radius, this.hardRadius, this.edgeRim, double hard) {
    edgeHard = hard;
    turn = _turn();
  }

  /// This pair with its EDGE re-solved for a read by area (Q6 b): its rim
  /// kept and its hard part chosen so a level line's column lays what the
  /// radial read lays it — `∫` of the profile across the line, the fit's
  /// ink. A cone to the rim never over-inks — a column across a profile
  /// that falls from its centre holds at most that profile's line ink, and
  /// the cone's is the least of any hard part — so the solve starts there;
  /// where even a hard disc to the rim under-inks, the rim goes out, as far
  /// as the radius (the solve's bound).
  @override
  _RampPair readByArea() {
    final want = 2.0 * _integral(radius);
    double strip(double hard, double rim) =>
        _stripArea(_RampPair._edged(radius, hardRadius, rim, hard).pieces());
    double solve(double Function(double) inkAt, double low, double high) {
      var lo = low;
      var hi = high;
      for (var i = 0; i < 30; i += 1) {
        final mid = (lo + hi) / 2;
        if (inkAt(mid) < want) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      return (lo + hi) / 2;
    }

    if (strip(edgeRim, edgeRim) < want) {
      final rim = solve((rim) => strip(rim, rim), edgeRim, radius);
      return _RampPair._edged(radius, hardRadius, rim, rim);
    }
    final hard = solve((hard) => strip(hard, edgeRim), 0.0, edgeRim);
    return _RampPair._edged(radius, hardRadius, edgeRim, hard);
  }

  /// The profile along the radius, stretch by stretch — each straight
  /// between two of the ramps' corners (and their crossing, [turn]), and
  /// nothing past the edge's rim, which lies within the radius.
  @override
  List<_Piece> pieces() {
    final corners = <double>{
      0.0,
      for (final corner in [hardRadius, radius, edgeHard, turn])
        if (corner > 0.0 && corner < edgeRim) corner,
      if (edgeRim > 0.0) edgeRim,
    }.toList()..sort();
    return [
      for (var k = 1; k < corners.length; k += 1)
        _pieceOver(corners[k - 1], corners[k]),
    ];
  }

  _Piece _pieceOver(double from, double to) {
    // Read inside the stretch, clear of a step at either end.
    final near = from + (to - from) / 3;
    final far = from + 2 * (to - from) / 3;
    final atNear = _profileAt(near);
    final b = (_profileAt(far) - atNear) / (far - near);
    return (from: from, to: to, a: atNear - b * near, b: b);
  }

  /// The lower of the two ramps at [distance].
  double _profileAt(double distance) =>
      math.min(hardnessAt(distance), _ramp(distance, edgeHard, edgeRim));

  /// The hardness ramp at [distance].
  @override
  double hardnessAt(double distance) => _ramp(distance, hardRadius, radius);

  static double _ramp(double distance, double from, double to) {
    if (distance <= from) {
      return 1.0;
    }
    if (distance >= to) {
      return 0.0;
    }
    return (to - distance) / (to - from);
  }

  @override
  final double radius;
  final double hardRadius;
  final double edgeRim;
  late final double edgeHard;

  @override
  double get rim => edgeRim;

  @override
  double get whole => math.min(hardRadius, edgeHard);

  @override
  bool get holdsAnEdge => true;

  /// Where the lower of the two passes from the hardness ramp to the
  /// edge's: the edge ends first (its rim lies inside), so past their
  /// crossing it is the edge's — and from the centre on when the edge
  /// starts falling first.
  late final double turn;

  double _turn() {
    if (hardRadius >= edgeHard) {
      return 0.0;
    }
    // (radius − t) / (radius − hardRadius) = (edgeRim − t) / (edgeRim −
    // edgeHard), between edgeHard and edgeRim.
    final hardSpan = radius - hardRadius;
    final edgeSpan = edgeRim - edgeHard;
    return (edgeRim * hardSpan - radius * edgeSpan) / (hardSpan - edgeSpan);
  }

  /// `∫₀ˣ` of the profile — the hardness ramp up to [turn], the edge's
  /// past it.
  @override
  double _integral(double x) {
    if (x <= turn) {
      return _rampIntegral(x, hardRadius, radius);
    }
    return _rampIntegral(turn, hardRadius, radius) +
        _rampIntegral(x, edgeHard, edgeRim) -
        _rampIntegral(turn, edgeHard, edgeRim);
  }
}

/// `∫₀ˣ ramp(t)` for a ramp at 1 up to [from] and 0 from [to] on.
double _rampIntegral(double x, double from, double to) {
  if (x <= from) {
    return x;
  }
  if (x >= to) {
    return (from + to) * 0.5;
  }
  final span = to - from;
  final left = to - x;
  return from + (span - left * left / span) * 0.5;
}
