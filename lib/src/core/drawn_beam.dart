/// A SOFT LINE OF TWO COLOURS, BY HOW FAR FROM IT A PIXEL LIES — fx Beam, and
/// fx Ellipse, the outline of one —, as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/beam.wgsl).
///
/// 📐A line is what a disc covers that goes along it, as large at each place
/// as the line is thick there: how far a pixel lies in it is told by the disc
/// it lies the deepest in, which where the line widens is so much farther on
/// than the place of it nearest the pixel. An ellipse's outline is a quarter
/// of it in sixty-four straight lines, for the other three quarters mirror
/// that. A pixel is as much of it as of it lies there, the edge softened by
/// the app's one softness ([SoftEdge]) by so much of how thick the line is.
///
/// A line that goes away from the eye is as much thinner at its end as it is
/// farther off there; what lies halfway along it in space lies nearer that
/// end on the picture (Blinn, "Hyperbolic interpolation", 1992).
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH `beam.wgsl`: the engine runs it over
/// a picture and [DrawnBeam.shownAt] over the eyedropper's one pixel, from
/// the same words.
library;

import 'dart:math' as math;

import 'argb_channels.dart';
import 'pixel_law.dart' show WidePixel;
import 'soft_edge.dart';
import 'turn_trig.dart';
import 'whole_root.dart';

/// A place on a beam: where it lies, and half how thick it is there.
typedef BeamEnd = ({double x, double y, double half});

final class DrawnBeam {
  DrawnBeam._(
    (double, double) place,
    List<(double, double)> outline, {
    required (double, double) half,
    required bool mirrored,
    required ({int inside, int outside}) colours,
    required double soft,
  }) : _colours = [argbAsRgbWord(colours.inside), argbAsRgbWord(colours.outside)],
       _place = [_parted(place.$1), _parted(place.$2)],
       _lines = outline.length - 1 + (mirrored ? _mirrored : 0),
       _goes = _Goes.of(outline, half: half, soft: soft),
       _edge = EdgeTable.straight(soft * math.max(half.$1, half.$2)),
       _outline = [
         for (var at = 1; at < outline.length; at += 1)
           ..._lineOf(outline[at - 1], outline[at]),
       ];

  /// One shot from [from] to [end], [length] of the way long: at a [time] of
  /// 0 still behind its start, at 1 all past its end — of the way as far as
  /// it is in space, where it goes [away] from the eye or comes from there.
  /// Its edges are as [soft] as so much of half its thickness.
  factory DrawnBeam.shot(
    BeamEnd from,
    BeamEnd end, {
    required double length,
    required double time,
    required bool away,
    required ({int inside, int outside}) colours,
    required double soft,
  }) {
    final front = time * (1 + length);
    final shows = time > 0 && time < 1;
    // No thinner than a pixel tells how far off it is.
    final (near, far) = away
        ? (math.max(from.half, 0.5), math.max(end.half, 0.5))
        : (1.0, 1.0);
    BeamEnd at(double share) {
      final along = share.clamp(0.0, 1.0);
      final on = along * near / (far + along * (near - far));
      return (
        x: (end.x - from.x) * on,
        y: (end.y - from.y) * on,
        half: shows ? from.half + (end.half - from.half) * on : 0,
      );
    }

    final (tail, head) = (at(front - length), at(front));
    final long = _farFrom((tail.x, tail.y), (head.x, head.y));
    // One whose thicker end all but holds the thinner is a disc.
    final swallowed = (head.half - tail.half).abs() > long * _steepest;
    final thicker = head.half > tail.half ? head : tail;
    final (first, last) = swallowed ? (thicker, thicker) : (tail, head);
    return DrawnBeam._(
      (from.x, from.y),
      [(first.x, first.y), (last.x, last.y)],
      half: (first.half, last.half),
      mirrored: false,
      colours: colours,
      soft: soft,
    );
  }

  /// The outline of an ellipse about [centre], [across] and [down] from it,
  /// all of it half as thick as [half].
  factory DrawnBeam.round(
    (double, double) centre, {
    required double across,
    required double down,
    required double half,
    required ({int inside, int outside}) colours,
    required double soft,
  }) {
    const turn = math.pi / 2 / _mostLines;
    // Its lines lie as far inside it in their middles as out of it at their
    // ends: a twenty-seventh of a pixel, of one two thousand across.
    const out = 1 + turn * turn / 16;
    return DrawnBeam._(
      centre,
      [
        for (var at = 0; at <= _mostLines; at += 1)
          (
            across * out * turnCos(at * 90 / _mostLines),
            down * out * turnSin(at * 90 / _mostLines),
          ),
      ],
      half: (half, half),
      mirrored: true,
      colours: colours,
      soft: soft,
    );
  }

  // What beam.wgsl's head says of its words.
  static const int _parts = 1024;
  static const int _one = 65535;
  static const int _wayParts = 1 << 30;
  static const int _mirrored = 256;
  static const int _mostLines = 64;
  static const int _lineWords = 5;

  /// How much a line may thicken by the way it goes: past it one end is all
  /// but in the other, and the engine's sums do not hold how it leans.
  static const double _steepest = 0.98;

  final List<int> _colours;
  final List<int> _place;
  final int _lines;
  final _Goes _goes;

  /// What of a pixel lies in from an edge where it is the thickest.
  final EdgeTable _edge;
  final List<int> _outline;

  /// [pixels] as the kernel counts them, no farther than its sums hold.
  static int _parted(double pixels) =>
      (pixels * _parts).round().clamp(1 - (1 << 26), (1 << 26) - 1);

  static double _farFrom((double, double) from, (double, double) to) {
    final (wayX, wayY) = (to.$1 - from.$1, to.$2 - from.$2);
    return math.sqrt(wayX * wayX + wayY * wayY);
  }

  static List<int> _lineOf((double, double) from, (double, double) to) {
    final long = _farFrom(from, to);
    int way(double by) => (by / long * _wayParts).round();
    return [
      _parted(from.$1),
      _parted(from.$2),
      // One that goes nowhere goes any way.
      ...long == 0
          ? const [_wayParts, 0]
          : [way(to.$1 - from.$1), way(to.$2 - from.$2)],
      math.min((long * _parts).round(), (1 << 27) - 1),
    ];
  }

  /// It as its kernel reads it, on [paper], laid by the engine's [blend].
  List<int> words({required int blend, required List<int> paper}) => [
    blend,
    ..._colours,
    _lines,
    ...paper,
    ..._place,
    _goes.half,
    _goes.thickens,
    _goes.leans,
    _goes.edge,
    _goes.widens,
    _goes.widest,
    _edge.begins,
    _edge.each,
    ..._edge.taken,
    ..._outline,
    for (var at = _outline.length; at < _mostLines * _lineWords; at += 1) 0,
  ];

  /// The straight pixel of it at ([x], [y]).
  WidePixel shownAt(int x, int y) {
    const middle = _parts ~/ 2;
    var (across, down) = (
      x * _parts + middle - _place[0],
      y * _parts + middle - _place[1],
    );
    if (_lines >= _mirrored) {
      (across, down) = (across.abs(), down.abs());
    }
    final (far, place) = _nearest(across, down);
    final half = _goes.half + _rounded(place * _goes.thickens, 20);
    final wide = _goes.edge + _rounded(place * _goes.widens, 20);
    final times = (_goes.widest << 10) ~/ wide;
    final out = _out(far, half);
    int channel(int shift) {
      final [inside, outside] = [
        for (final colour in _colours) (colour >> shift & 0xff) * 257,
      ];
      final by = ((outside - inside).abs() * out + _one ~/ 2) ~/ _one;
      return outside < inside ? inside - by : inside + by;
    }

    return (
      red: channel(0),
      green: channel(8),
      blue: channel(16),
      alpha: _past(half - far, times) - _past(-half - far, times),
    );
  }

  /// How far the middle of the disc it goes by lies, and how far along its
  /// line that is.
  (int, int) _nearest(int x, int y) {
    List<int> line(int at) =>
        _outline.sublist(_lineWords * at, _lineWords * (at + 1));
    var own = 0;
    for (var step = _lines % _mirrored ~/ 2; step > 0; step ~/= 2) {
      final [fromX, fromY, wayX, wayY, _] = line(own + step);
      if ((x - fromX) * wayX + (y - fromY) * wayY >= 0) {
        own += step;
      }
    }
    final [fromX, fromY, wayX, wayY, long] = line(own);
    final (pastX, pastY) = (x - fromX, y - fromY);
    final on = _rounded(pastX * wayX + pastY * wayY, 30);
    final out = _rounded(pastY * wayX - pastX * wayY, 30).abs();
    final place = (on + _rounded(out * _goes.leans, 20)).clamp(0, long);
    return (wholeRootOf((on - place) * (on - place) + out * out), place);
  }

  /// How much of a pixel lies in from an edge [far] past it, which is
  /// [times] of 1024 as narrow as the table's.
  int _past(int far, int times) =>
      _edge.at(far.sign * ((far.abs() * times) >> 10));

  /// How far on the way from its colour inside to the one outside, of 65535.
  static int _out(int far, int half) {
    const pixel = _parts ~/ 2;
    final from = (far - pixel).clamp(-half, half);
    final to = math.min(far + pixel, half);
    final mean = from >= 0
        ? (from + to) >> 1
        : (from * from + to * to) ~/ (2 * (to - from));
    return math.min((mean * (0xffffffff ~/ math.max(half, 1))) >> 16, _one);
  }

  static int _rounded(int parts, int bits) =>
      (parts + (1 << (bits - 1))) >> bits;
}

/// How thick a line is where it begins and how wide its edge there, and how
/// much more of either it is after as much of the way, as beam.wgsl's head
/// says of those words.
final class _Goes {
  const _Goes._({
    required this.half,
    required this.thickens,
    required this.leans,
    required this.edge,
    required this.widens,
    required this.widest,
  });

  factory _Goes.of(
    List<(double, double)> outline, {
    required (double, double) half,
    required double soft,
  }) {
    // How wide an edge is: a pixel's own and its softness's, their squares
    // together, for the one lies over the other.
    int edge(double half) {
      final sigma = soft * half * blurSigmaPerRadius;
      return (math.sqrt(1 / 12 + sigma * sigma) * 4096).round();
    }

    int parts(double pixels) => (pixels * 1024).round();
    final (from, to) = (parts(half.$1), parts(half.$2));
    final (first, last) = (edge(half.$1), edge(half.$2));
    final long = parts(DrawnBeam._farFrom(outline.first, outline.last));
    // No more there than where it ends.
    int by(int more) => from == to ? 0 : (more << 20) ~/ long;
    final steep = by(to - from) / (1 << 20);
    return _Goes._(
      half: from,
      thickens: by(to - from),
      leans: (steep / math.sqrt(1 - steep * steep) * (1 << 20)).round(),
      edge: first,
      widens: by(last - first),
      widest: math.max(first, last),
    );
  }

  final int half;
  final int thickens;
  final int leans;
  final int edge;
  final int widens;
  final int widest;
}
