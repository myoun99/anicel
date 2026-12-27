/// A LAW THAT READS EACH PIXEL FROM ANOTHER PLACE — fx Twirl, Spherize,
/// Bulge, Ripple, Wave Warp and Optics Compensation —, as the numbers the
/// engine's kernel takes (rust/src/kernels/effects/blur/moved.wgsl): how far
/// out from a centre a pixel lies, or how far along a line, says where the
/// one it is read from does.
///
/// A pixel is told by where its middle lies, so a picture that is its own
/// mirror image stays so; a wave's height is from its trough to its crest and
/// its width from one crest to the next, in rings and in lines alike.
///
/// ↩️Each by places After Effects 2027 was read to take its pixels from
/// (2026-12-23), a pixel told by its top left corner, till 2026-12-26 (유저:
/// our own, on published formulas — card effects-made-our-own-way): each has
/// its own source beside it.
///
/// ⛔Nothing here moves a pixel: the eyedropper reads one, which cannot
/// reach another.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'alike_maths.dart';
import 'place_law.dart';
import 'point_bounds.dart';
import 'turn_trig.dart';
import 'wave_shape.dart';

/// Two numbers a step of the table says: of a turn how many times its own way
/// from the centre a pixel is read from, along it and along it a quarter
/// turned; of a push how many pixels from itself, across and down, or outward
/// alone.
typedef _Told = (double, double);

/// How the kernel goes by the table, its bits.
const int _line = 1;
const int _pixels = 2;
const int _outward = 4;
const int _nothingPast = 8;

/// What a move is let go of towards: the [sides] the kernel names, from
/// [first] on or up to [last], whole [over] pixels from the nearest of them —
/// or, by the middle, that, whole as far from it.
typedef _LetGo = ({
  int sides,
  (double, double) first,
  (double, double) last,
  (double, double) over,
});

final class MovedAbout implements PlaceLaw {
  /// The pixels [moves] holds, read as [how] goes by a table that begins at
  /// [start] and goes [each] of its steps a pixel, across and down — [on]
  /// of it on already —, what it [told] said [unit] to the one.
  MovedAbout._({
    required this.start,
    required (double, double) each,
    required this.moves,
    required this.beyond,
    required double away,
    required int unit,
    required _Told Function(double on) told,
    int how = 0,
    double on = 0,
    PlaneTurn? along,
    _LetGo? letGo,
  }) : away = away.ceil() + 1,
       strays = along == null
           ? (away.ceil() + 1, away.ceil() + 1)
           : (
               (away * along.cos.abs()).ceil() + 1,
               (away * along.sin.abs()).ceil() + 1,
             ),
       _each = each,
       _how = how,
       _unit = unit,
       _on = on,
       _told = told,
       _letGo = letGo;

  /// Those nearer [start] than [across] and [down], as the table says how
  /// far out they lie, 0…1.
  MovedAbout._out(
    (double, double) start, {
    required double across,
    required double down,
    required _Told Function(double out) told,
    required double away,
    int beyond = 1,
    int how = 0,
    int unit = _once,
    _LetGo? letGo,
  }) : this._(
         start: start,
         each: (_steps / across, _steps / down),
         moves: (
           (start.$1 - across).ceil(),
           (start.$2 - down).ceil(),
           (start.$1 + across).floor() + 1,
           (start.$2 + down).floor() + 1,
         ),
         beyond: beyond,
         away: away,
         how: how,
         unit: unit,
         told: told,
         letGo: letGo,
       );

  /// fx Twirl: turned by [degrees] at the centre, clockwise, and out to
  /// [radius] by the square of what is left of the way there, so it ends
  /// without a crease — the swirl of glfx.js (Wallace, 2011).
  factory MovedAbout.twirl(
    (double, double) centre, {
    required double degrees,
    required double radius,
  }) => MovedAbout._out(
    _held(centre),
    across: radius,
    down: radius,
    told: (out) {
      final way = PlaneTurn(-degrees * (1 - out) * (1 - out));
      return (way.cos, way.sin);
    },
    // How far out times how much is left of a turn is 4 of 27 at the most.
    away: math.min(2, 0.1482 * degrees.abs() * math.pi / 180) * radius,
  );

  /// fx Spherize: as a drop of glass of [radius] laid on it shows a picture
  /// ([_drop]).
  factory MovedAbout.spherize(
    (double, double) centre, {
    required double radius,
  }) => MovedAbout._out(
    _held(centre),
    across: radius,
    down: radius,
    told: (out) => (_drop(out), 0),
    away: _dropDraws * radius,
  );

  /// fx Bulge: as a drop of glass as wide and as tall as [across] and [down]
  /// shows it, [height] times as far from where it lies — drawn in where that
  /// is less than none —, and let go of over the last [taper] of the way out,
  /// a share of it, and towards the edges of [pinnedTo], where that is told.
  factory MovedAbout.bulge(
    (double, double) centre, {
    required double across,
    required double down,
    required double height,
    double taper = 0,
    Rect? pinnedTo,
  }) => MovedAbout._out(
    _held(centre),
    across: across,
    down: down,
    told: (out) {
      final let = taper <= 0 ? 0.0 : (out - 1) / taper + 1;
      final drawn = height * (1 - _drop(out)) * (1 - _eased(let));
      return (1 - drawn, 0);
    },
    // None is read from past the rim till a height of −5.
    beyond: height < -5 ? (_dropDraws * -height * math.max(across, down)).ceil() : 1,
    away: _dropDraws * height.abs() * math.max(across, down),
    letGo: pinnedTo == null
        ? null
        : _towards(pinnedTo, WavePins.allEdges, over: (across, down)),
  );

  /// fx Ripple: rings [width] from crest to crest round a centre and [height]
  /// from trough to crest there, less and less out to [radius] ([_damped]) —
  /// each pixel pushed [outward], or down to the right as far; [phase]
  /// degrees on.
  factory MovedAbout.ripple(
    (double, double) centre, {
    required double radius,
    required double width,
    required double height,
    required double phase,
    required bool outward,
  }) => MovedAbout._out(
    _held(centre),
    across: radius,
    down: radius,
    how: outward ? _outward : _pixels,
    unit: _pixel,
    told: (out) {
      final on = turnCos(360 * out * radius / width + phase);
      final by = height / 2 * _damped(out) * on;
      return outward ? (by, 0) : (by * math.sqrt1_2, by * math.sqrt1_2);
    },
    beyond: (height / 2).ceil() + 1,
    away: height / 2,
  );

  /// fx Wave Warp over [paper]: waves of a [shape], [width] from crest to
  /// crest and [height] from trough to crest, that go [degrees] clockwise of
  /// up and draw each pixel to the side; [phase] degrees on, held still at
  /// its [pins] and whole a wave from there.
  factory MovedAbout.wave(
    Rect paper, {
    required WaveShape shape,
    required double height,
    required double width,
    required double degrees,
    required double phase,
    WavePins pins = WavePins.none,
  }) {
    final way = PlaneTurn(degrees);
    final each = _steps / width;
    return MovedAbout._(
      start: (paper.left - 0.5, paper.top - 0.5),
      each: (each * way.sin, -each * way.cos),
      moves: _everywhere,
      beyond: 0,
      away: height.abs() / 2,
      along: way,
      how: _line | _pixels,
      unit: _pixel,
      on: phase / 360,
      told: (on) {
        final by = -height / 2 * shape.at(on);
        return (by * way.cos, by * way.sin);
      },
      letGo: _towards(paper, pins, over: (width, width)),
    );
  }

  /// fx Optics Compensation over [paper]: as a fisheye that sees [field]
  /// degrees across [side] pixels bends what lies round a centre — what lies
  /// an angle off its middle shown as far out as that is wide, where a pinhole
  /// shows it by its tangent: the equidistant one (Miyamoto, "Fish eye lens",
  /// 1964), which such lenses are made to and calibrated by (Kannala and
  /// Brandt, "A generic camera model and calibration method for conventional,
  /// wide-angle, and fish-eye lenses", 2006) — or, [reversed], as what such a
  /// one took is made straight again. Nothing lies past a quarter turn off
  /// its middle, which no pinhole sees: a field of 180 fills the side with all
  /// there is before it.
  ///
  /// ↩️An orthographic one till 2026-12-28, by the angle's sine, its field told
  /// of the picture it is handed. Till the 26th it said here: 「🔬To 0.12 of a
  /// pixel at the rms」 of what After Effects 2027 bends (2026-12-23) — the
  /// source had it beside others, and it was the one that came to what was
  /// read (🗣️유저 12-28, card effects-made-our-own-way-Q1: each such spot anew).
  factory MovedAbout.lens(
    (double, double) centre, {
    required Rect paper,
    required double field,
    required double side,
    required bool reversed,
  }) {
    final seen = widestPasteboardOf(paper);
    final (x, y) = (
      centre.$1.clamp(seen.right - _farthest, seen.left + _farthest),
      centre.$2.clamp(seen.bottom - _farthest, seen.top + _farthest),
    );
    final (across, down) = (
      math.max(x - seen.left, seen.right - x),
      math.max(y - seen.top, seen.bottom - y),
    );
    final corner = math.sqrt(across * across + down * down);
    // The pixels it shows a radian in.
    final off = math.max(side / (field * math.pi / 180), 1);
    final radius = reversed ? corner : math.min(off * math.pi / 2, corner);
    double times(double out) {
      final angle = out * radius / off;
      if (angle == 0) {
        return 1;
      }
      if (reversed) {
        return alikeAtan(angle) / angle;
      }
      final (up, on) = (alikeSin(angle), alikeCos(angle) * angle);
      return up < _mostTimes * on ? up / on : _mostTimes;
    }

    return MovedAbout._(
      start: (x - 0.5, y - 0.5),
      each: (_steps / radius, _steps / radius),
      moves: (
        seen.left.floor(),
        seen.top.floor(),
        seen.right.ceil(),
        seen.bottom.ceil(),
      ),
      beyond: _farOff.toInt(),
      away: (times(1) - 1).abs() * radius,
      how: reversed ? 0 : _nothingPast,
      unit: _once,
      told: (out) => (times(out), 0),
    );
  }

  /// The centre, or where the line begins, from the first pixel's middle.
  final (double, double) start;

  /// The pixels it moves: their left, top, right and bottom.
  final (int, int, int, int) moves;

  /// How far past those a pixel it moves is read from: a pixel at the least,
  /// for one read from between two.
  final int beyond;

  /// And how far from itself one is read, across or down, at the most.
  final int away;

  /// Each of those alone: a wave pushes its pixels along one way, so one of
  /// waves that go level is read from straight above and below.
  final (int across, int down) strays;

  @override
  PlaceLawKind get kind => PlaceLawKind.moved;

  /// A pixel changed may change those that move no farther from it than one
  /// is read from.
  ///
  /// ↩️All those that move, wherever it lay near them, till the waves came
  /// (캔버스 베이스 2026-12-24): a dab under a bulge as wide as the paper drew
  /// the paper again, and a wave moves every pixel there is.
  @override
  Rect past(Rect drawn) =>
      boxRound(drawn, _round(drawn).intersect(_moved));

  /// One that moves is read from as near, wherever that lies.
  @override
  Rect takes(Rect shows) {
    final moved = shows.intersect(_moved);
    return moved.isEmpty ? shows : boxRound(shows, _round(moved));
  }

  /// As far round [rect] as a pixel strays.
  Rect _round(Rect rect) => Rect.fromLTRB(
    rect.left - strays.$1,
    rect.top - strays.$2,
    rect.right + strays.$1,
    rect.bottom + strays.$2,
  );

  /// The pixels that move.
  Rect get _moved => Rect.fromLTRB(
    moves.$1.toDouble(),
    moves.$2.toDouble(),
    moves.$3.toDouble(),
    moves.$4.toDouble(),
  );

  final (double, double) _each;
  final int _how;
  final int _unit;
  final double _on;
  final _Told Function(double on) _told;
  final _LetGo? _letGo;

  /// Where [start] is, for one keyed `at`: farther off than the kernel counts
  /// a pixel it is held where it still is, half a million of them away,
  /// whence it moves none of a picture's.
  static (double, double) _held((double, double) at) => (
    at.$1.clamp(-_farOff, _farOff) - 0.5,
    at.$2.clamp(-_farOff, _farOff) - 0.5,
  );
  static const double _farOff = 524288;
  static const _everywhere = (-524288, -524288, 524288, 524288);

  /// And as far from the farthest a lens bends as one still counts.
  static const double _farthest = 60000;

  /// Fewer than this many pixels out no pixel but one at the centre moves.
  static const double leastReach = 0.5;

  /// The steps the table goes by, and what the kernel counts a pixel, a
  /// step, once and a pixel pushed as.
  static const int _steps = 2048;
  static const int _parts = 1024;
  static const int _step = 65536;
  static const int _once = 1 << 24;
  static const int _pixel = 1 << 14;

  /// How much of a ripple is left so far out: it dies as a damped wave does,
  /// by a power of e, to a twentieth — three of its time constants — and that
  /// twentieth taken off it, so it ends in none.
  static double _damped(double out) {
    final rim = alikeExp(-3);
    return (alikeExp(-3 * out) - rim) / (1 - rim);
  }

  /// How far from the middle what a drop of glass shows so far out lies, of
  /// that: a line of sight straight down on it is bent at its face by Snell's
  /// law, 1.5 times as slow in glass, and goes on through it to the picture.
  /// The drop stands as the square of 1 − [out]² — no edge where it meets the
  /// paper, so what is drawn there does not crease —, as high in its middle
  /// as shows that twice as large.
  static double _drop(double out) {
    if (out == 0) {
      return 0.5;
    }
    final high = _dropHigh * (1 - out * out) * (1 - out * out);
    final steep = 4 * _dropHigh * (1 - out * out) * out;
    final sine = steep / math.sqrt(1 + steep * steep) / 1.5;
    final bent = sine / math.sqrt(1 - sine * sine);
    return 1 - high * (steep - bent) / (1 + steep * bent) / out;
  }

  /// Of how far out it reaches: 1 − 4 / 3 of its square is a half.
  static final double _dropHigh = math.sqrt(3 / 8);

  /// How far a drop draws a pixel at the most, of how wide it is: 0.1119.
  static const double _dropDraws = 0.113;

  /// As near none of a lens' bend as is read: 7.9 times as far out — the
  /// kernel counts no eight.
  static const double _mostTimes = 7.9;

  /// The way from none to all by [share], with no crease at either: 3p² − 2p³
  /// (wide.wgsl's `wide_eased`).
  static double _eased(double share) {
    final part = share.clamp(0.0, 1.0);
    return part * part * (3 - 2 * part);
  }

  /// What is let go of towards the [pins] of [paper]: whole again [over]
  /// pixels from them, across and down, or half the paper where that is less.
  static _LetGo? _towards(
    Rect paper,
    WavePins pins, {
    required (double, double) over,
  }) {
    final (across, down) = (
      math.min(over.$1, paper.width / 2),
      math.min(over.$2, paper.height / 2),
    );
    return switch (pins) {
      WavePins.none => null,
      WavePins.center => (
        sides: 256,
        first: (paper.center.dx - 0.5, paper.center.dy - 0.5),
        last: (0, 0),
        over: (math.min(across, down), math.min(across, down)),
      ),
      _ => (
        sides:
            (pins.left ? 16 : 0) |
            (pins.top ? 32 : 0) |
            (pins.right ? 64 : 0) |
            (pins.bottom ? 128 : 0),
        first: (paper.left - 0.5, paper.top - 0.5),
        last: (paper.right - 0.5, paper.bottom - 0.5),
        over: (across, down),
      ),
    };
  }

  /// 🚨MADE WHERE THEY ARE FIRST READ, as `ChannelTables.words` are: a frame
  /// asks a chain how far it reaches many times over, and lays it once.
  @override
  late final Uint32List words = _laid();

  Uint32List _laid() {
    int parts(double pixels) => (pixels * _parts).round();
    final (left, top, right, bottom) = moves;
    final let = _letGo;
    final turned = _on - _on.floorToDouble();
    return Uint32List.fromList([
      parts(start.$1),
      parts(start.$2),
      (_each.$1 * _step).round(),
      (_each.$2 * _step).round(),
      left,
      top,
      right,
      bottom,
      beyond,
      away,
      _how | (let?.sides ?? 0),
      (turned * _steps * _step).round(),
      if (let == null)
        ...List.filled(6, 0)
      else ...[
        parts(let.first.$1),
        parts(let.first.$2),
        parts(let.last.$1),
        parts(let.last.$2),
        (_once / let.over.$1).round(),
        (_once / let.over.$2).round(),
      ],
      ..._table(),
    ]);
  }

  Int32List _table() {
    final table = Int32List(2 * (_steps + 1));
    for (var at = 0; at <= _steps; at += 1) {
      final (first, second) = _told(at / _steps);
      table[2 * at] = (first * _unit).round();
      table[2 * at + 1] = (second * _unit).round();
    }
    return table;
  }
}
