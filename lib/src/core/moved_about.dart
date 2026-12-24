/// A LAW THAT READS EACH PIXEL FROM ANOTHER PLACE — fx Twirl, Spherize,
/// Bulge, Ripple, Wave Warp and Optics Compensation —, as the numbers the
/// engine's kernel takes (rust/src/kernels/effects/blur/moved.wgsl): how far
/// out from a centre a pixel lies, or how far along a line, says where the
/// one it is read from does.
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, on
/// what-moves-the-pixels-joins-the-fx-list): places by a picture whose
/// colours say where they came from, each law beside its own number.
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
/// [first] on or up to [last], whole after [over] pixels — or, by the middle,
/// that, whole as far from it —, and how [ease] has the lesser of the ways
/// across and down.
typedef _LetGo = ({
  int sides,
  (double, double) first,
  (double, double) last,
  (double, double) over,
  double Function(double share)? ease,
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

  /// fx Twirl: turned by [degrees] at the centre, clockwise, and less and
  /// less out to [radius].
  ///
  /// 🔬To 0.2 of a pixel at the rms over an eighth of a turn to a whole one,
  /// on papers square and twice as wide as high.
  factory MovedAbout.twirl(
    (double, double) centre, {
    required double degrees,
    required double radius,
  }) => MovedAbout._out(
    _held(centre),
    across: radius,
    down: radius,
    told: (out) {
      final way = PlaneTurn(-degrees * _fallen(out));
      return (way.cos, way.sin);
    },
    // How far out times how much is left of a turn is 0.262 at the most.
    away: math.min(2, 0.27 * degrees.abs() * math.pi / 180) * radius,
  );

  /// fx Spherize: as a ball of [radius] shows what is laid round it.
  ///
  /// 🔬To 0.01 of a pixel.
  factory MovedAbout.spherize(
    (double, double) centre, {
    required double radius,
  }) => MovedAbout._out(
    _held(centre),
    across: radius,
    down: radius,
    told: (out) => (_ball(out), 0),
    away: _ballDraws * radius,
  );

  /// fx Bulge: a ball's, as wide and as tall as [across] and [down] —
  /// [height] times over, drawn in where it is less than none, and let go of
  /// over the last [taper] of the way out, a share of it, and towards the
  /// edges of [pinnedTo], where that is told.
  ///
  /// 🔬To 0.05 of a pixel, and 0.3 where its height is 4 or −1; pinned to
  /// 0.02.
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
      final drawn = height * (1 - _ball(out)) * (1 - _eased(let));
      return (1 - drawn, 0);
    },
    beyond: ((_pushedOut(height) - 1) * math.max(across, down)).ceil() + 1,
    away: _ballDraws * height.abs() * math.max(across, down),
    letGo: pinnedTo == null
        ? null
        : _towards(pinnedTo, WavePins.allEdges, ease: _eased),
  );

  /// fx Ripple: rings [width] from crest to trough round a centre and
  /// [height] from one to the other's double, less and less out to [radius]
  /// — each pixel pushed [outward], or as far across as down; [phase]
  /// degrees on.
  ///
  /// 🔬To 0.04 of a pixel at the rms.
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
      final on = turnCos(180 * out * radius / width + phase);
      final by = height / 4 * _fallen(out) * on;
      return (by, by);
    },
    beyond: (height / 4).ceil() + 1,
    away: height / 4,
  );

  /// fx Wave Warp over [paper]: waves of a [shape], [width] a half turn of
  /// one, that go [degrees] clockwise of up, each pixel read from [height] of
  /// it to the side; [phase] of its phase on, held still at its [pins].
  ///
  /// 🔬To After Effects' own rounding, a quarter of a pixel, over fourteen
  /// directions and three papers; pinned as well. ⚠️Its phase is told on a
  /// dial of degrees and is none: 2048 of it are a turn (ten phases from −90
  /// to 1440, each to 0.6 of a degree — 검증/메인PC 12-24).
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
    final each = _steps / (2 * width);
    return MovedAbout._(
      // A pixel is as far along as its middle.
      start: (paper.left - 0.5, paper.top - 0.5),
      each: (each * way.sin, -each * way.cos),
      moves: _everywhere,
      beyond: 0,
      away: height.abs(),
      along: way,
      how: _line | _pixels,
      unit: _pixel,
      on: phase / 2048,
      told: (on) {
        final by = -height * shape.at(on);
        return (by * way.cos, by * way.sin);
      },
      letGo: _towards(paper, pins),
    );
  }

  /// fx Optics Compensation over [paper]: as a lens that sees [field] degrees
  /// of [side] pixels bends what lies round a centre — or, [reversed], as
  /// that is made straight again. Nothing lies past what a lens sees.
  ///
  /// 🔬To 0.12 of a pixel at the rms.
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
    final off = math.max(side / 2 * turnCos(field / 2) / turnSin(field / 2), 1);
    final radius = reversed ? corner : math.min(off, corner);
    double times(double out) {
      final bent = out * radius / off * (out * radius / off);
      return reversed
          ? 1 / math.sqrt(1 + bent)
          : 1 / math.sqrt(math.max(1 - bent, _mostTimes));
    }

    return MovedAbout._(
      start: (x, y),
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

  /// The centre, or where the line begins, in the pixels the picture lies in:
  /// a pixel lies at its top left corner.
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

  /// A centre keyed farther off than the kernel counts a pixel is held where
  /// it still is, half a million of them away, whence it moves none of a
  /// picture's.
  static (double, double) _held((double, double) at) =>
      (at.$1.clamp(-_farOff, _farOff), at.$2.clamp(-_farOff, _farOff));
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

  /// How much of a turn, or of a ripple, is left so far out.
  static double _fallen(double out) {
    const steep = 2.37;
    final rim = alikeExp(-steep);
    return (alikeExp(-steep * out * out) - rim) / (1 - rim);
  }

  /// How far from the middle of a ball what shows so far out lies, of that.
  static double _ball(double out) {
    final up = 1 - out * out;
    const whole = math.pi / 2 - 1.5 - 1 / 15;
    return 1 / (1 + up / 2 + up * up / 15 + whole * up * up * up);
  }

  /// How far a ball draws a pixel at the most, of how wide it is: 0.1553.
  static const double _ballDraws = 0.156;

  /// As near none of a lens' bend as is read: 7.9 times as far out.
  static const double _mostTimes = 1 / (7.9 * 7.9);

  /// No pixel of a bulge of [height] is read as far out as this: past its
  /// rim only where it draws in by more than its ball — which moves a pixel
  /// so far out by no more than (1 − out²) / 2 of that.
  static double _pushedOut(double height) {
    if (height >= -1) {
      return 1;
    }
    final out = math.sqrt((1 - 2 / height) / 3);
    return out * (1 - height * (1 - out * out) / 2);
  }

  /// After Effects' way from none to all by [share]: a bulge's as it is let
  /// go of, and as it takes hold away from an edge it is pinned to.
  static double _eased(double share) {
    if (share <= 0 || share >= 1) {
      return share <= 0 ? 0 : 1;
    }
    final bent =
        -0.4616 + share * (-0.1121 + share * (2.7688 - share * 1.1951));
    return share + share * (1 - share) * bent;
  }

  /// What is let go of towards the [pins] of [paper]: over a quarter of its
  /// sides, and round its middle over a quarter of its width.
  static _LetGo? _towards(
    Rect paper,
    WavePins pins, {
    double Function(double share)? ease,
  }) {
    final (across, down) = (paper.width / 4, paper.height / 4);
    return switch (pins) {
      WavePins.none => null,
      WavePins.center => (
        sides: 512,
        first: (paper.center.dx, paper.center.dy),
        last: (0, 0),
        over: (across, across),
        ease: null,
      ),
      _ => (
        sides:
            (pins.left ? 16 : 0) |
            (pins.top ? 32 : 0) |
            (pins.right ? 64 : 0) |
            (pins.bottom ? 128 : 0) |
            (ease == null ? 0 : 256),
        first: (paper.left, paper.top),
        last: (paper.right, paper.bottom),
        over: (across, down),
        ease: ease,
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
      for (var at = 0; at <= _eases; at += 1)
        ((let?.ease?.call(at / _eases) ?? 0) * _step).round(),
    ]);
  }

  /// The steps an ease goes by.
  static const int _eases = 128;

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
