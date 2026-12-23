/// A LAW THAT READS EACH PIXEL FROM ANOTHER PLACE ROUND A CENTRE — fx Twirl,
/// Spherize and Bulge —, as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/blur/moved.wgsl): how far a pixel lies from the
/// centre says how far from it, and how much turned round it, the one it is
/// read from lies.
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

import 'alike_maths.dart';
import 'turn_trig.dart';

/// How far from the centre a pixel is read, of how far it lies itself, and
/// how many degrees clockwise of it.
typedef _Read = ({double far, double turned});

final class MovedAbout {
  /// The pixels nearer [centre] than [across] and [down] each [read] from
  /// where it says by how far out they lie, 0…1 — none [farthest] times
  /// those away or more.
  MovedAbout._(
    (double, double) centre, {
    required this.across,
    required this.down,
    required _Read Function(double out) read,
    double farthest = 1,
  }) : centre = (_held(centre.$1), _held(centre.$2)),
       _read = read,
       _farthest = farthest;

  /// fx Twirl: turned by [degrees] at the centre, clockwise, and less and
  /// less out to [radius].
  ///
  /// 🔬To 0.09 of a pixel at the rms over a quarter turn, a whole one and an
  /// eighth — 0.2 at the most.
  MovedAbout.twirl(
    (double, double) centre, {
    required double degrees,
    required double radius,
  }) : this._(
         centre,
         across: radius,
         down: radius,
         read: (out) => (far: 1, turned: -degrees * _fallen(out)),
       );

  /// fx Spherize: as a ball of [radius] shows what is laid round it.
  ///
  /// 🔬To 0.01 of a pixel.
  MovedAbout.spherize((double, double) centre, {required double radius})
    : this._(
        centre,
        across: radius,
        down: radius,
        read: (out) => (far: _ball(out), turned: 0),
      );

  /// fx Bulge: a ball's, as wide and as tall as [across] and [down] —
  /// [height] times over, drawn in where it is less than none, and let go of
  /// over the last [taper] of the way out, a share of it.
  ///
  /// 🔬To 0.05 of a pixel, and 0.3 where its height is 4 or −1.
  MovedAbout.bulge(
    (double, double) centre, {
    required double across,
    required double down,
    required double height,
    double taper = 0,
  }) : this._(
         centre,
         across: across,
         down: down,
         read: (out) {
           final let = taper <= 0 ? 0.0 : (out - 1) / taper + 1;
           final drawn = height * (1 - _ball(out)) * (1 - _letGo(let));
           return (far: 1 - drawn, turned: 0);
         },
         farthest: _pushedOut(height),
       );

  /// The centre, in the pixels the picture lies in: a pixel lies at its top
  /// left corner. One keyed farther off than the kernel counts a pixel is
  /// held where it still is, half a million of them away, whence it moves
  /// none of a picture's.
  final (double, double) centre;

  static double _held(double at) => at.clamp(-_farOff, _farOff);
  static const double _farOff = 524288;

  /// How far out it moves pixels, across and down.
  final double across;
  final double down;

  final _Read Function(double out) _read;
  final double _farthest;

  /// Fewer than this many pixels out no pixel but one at the centre moves.
  static const double leastReach = 0.5;

  /// The steps the table goes out by, and what the kernel counts a pixel, a
  /// step and once as.
  static const int _steps = 2048;
  static const int _parts = 1024;
  static const int _step = 65536;
  static const int _once = 1 << 24;

  /// How much of a turn is left so far out.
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

  /// How much of a bulge is let go of by [share] of its taper: none till it
  /// begins, all at its end.
  static double _letGo(double share) {
    if (share <= 0 || share >= 1) {
      return share <= 0 ? 0 : 1;
    }
    final bent =
        -0.4616 + share * (-0.1121 + share * (2.7688 - share * 1.1951));
    return share + share * (1 - share) * bent;
  }

  /// The pixels it moves: their left, top, right and bottom.
  late final (int, int, int, int) moves = (
    (centre.$1 - across).ceil(),
    (centre.$2 - down).ceil(),
    (centre.$1 + across).floor() + 1,
    (centre.$2 + down).floor() + 1,
  );

  /// How far past those a pixel it moves is read from: a pixel at the least,
  /// for one read from between two.
  int get past => ((_farthest - 1) * math.max(across, down)).ceil() + 1;

  /// It as its kernel reads it (the kernel's head has the layout).
  ///
  /// 🚨MADE WHERE THEY ARE FIRST READ, as `ChannelTables.words` are: a frame
  /// asks a chain how far it reaches many times over, and lays it once.
  late final Uint32List words = _laid();

  Uint32List _laid() {
    final (left, top, right, bottom) = moves;
    final table = Int32List(2 * (_steps + 1));
    for (var at = 0; at <= _steps; at += 1) {
      final (:far, :turned) = _read(at / _steps);
      final way = PlaneTurn(turned);
      table[2 * at] = (far * way.cos * _once).round();
      table[2 * at + 1] = (far * way.sin * _once).round();
    }
    return Uint32List.fromList([
      (centre.$1 * _parts).round(),
      (centre.$2 * _parts).round(),
      (_steps * _step / across).round(),
      (_steps * _step / down).round(),
      left,
      top,
      right,
      bottom,
      past,
      ...table,
    ]);
  }
}
