/// A PICTURE BENT ROUND ITS MIDDLE, or one so bent rolled out again — fx
/// Polar Coordinates —, as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/blur/polar.wgsl).
///
/// The paper's across is once round the largest circle that fits it, from
/// straight up and against the clock — what is drawn stands with its foot
/// out and reads as it did —, and its down is out from the middle to that.
/// Each way is the other's own: bent and rolled out again, or rolled out and
/// bent, a picture is what it was, but for what lay past the circle.
///
/// ↩️By the places After Effects 2027 was read to take (2026-12-24) till
/// 2026-12-26 (card effects-made-our-own-way): a turn was 6.28 round and a
/// pixel short of the paper's width, which left a seam where it closes, and
/// one rolled out went by the paper's corners, so it was not one bent.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'alike_maths.dart';
import 'place_law.dart';
import 'point_bounds.dart';

final class PolarTurn implements PlaceLaw {
  /// Every pixel of [paper] read [goes] of the way, 0…1, from where it lies
  /// to where the picture has it: across by the way it lies from the middle
  /// and down by how far out — or, [back], the other way about.
  PolarTurn(this.paper, {required bool back, required double goes})
    : words = Uint32List.fromList([
        ...sidesOf(paper),
        if (back) 0 else _unrolls,
        (goes * _whole).round(),
        ((paper.width - 1) / 2 * _parts).round(),
        ((paper.height - 1) / 2 * _parts).round(),
        if (back)
          (_round / 2 / paper.width).round()
        else
          (paper.width * _parts).round(),
        if (back)
          (_farOf(paper) / paper.height * _whole).round()
        else
          math.min(paper.height / _farOf(paper) * _whole, _round - 1).round(),
        ..._table,
      ]);

  /// The kernel's bit, and what it counts all the way, a pixel, once round
  /// and a sine of one as.
  static const int _unrolls = 1;
  static const int _whole = 65536;
  static const int _parts = 1024;
  static const double _round = 4294967296;
  static const int _one = 1 << 30;

  /// The steps each of its table's two halves goes by.
  static const int _steps = 1024;

  /// How far out the circle lies.
  static double _farOf(Rect paper) => paper.shortestSide / 2;

  /// The arctangent of each step up to one, how much of once round it is,
  /// and the sine of each of a quarter round: the same whatever the turn.
  static final Uint32List _table = Uint32List.fromList([
    ..._arctangents(),
    for (var at = 0; at <= _steps; at += 1)
      (alikeSin(at / _steps * math.pi / 2) * _one).round(),
  ]);

  /// Each the one before and the little between the two, whose own is its
  /// tangent but for a sliver: IEEE's operations alone, no device's own.
  static Iterable<int> _arctangents() sync* {
    var all = 0.0;
    yield 0;
    for (var at = 1; at <= _steps; at += 1) {
      final (here, before) = (at / _steps, (at - 1) / _steps);
      final by = (here - before) / (1 + here * before);
      all += by - by * by * by / 3 + by * by * by * by * by / 5;
      yield (all / (2 * math.pi) * _round).round();
    }
  }

  /// The paper, on whole pixels.
  final Rect paper;

  @override
  PlaceLawKind get kind => PlaceLawKind.polar;

  @override
  final Uint32List words;

  /// A pixel of the paper may show anywhere on it.
  @override
  Rect past(Rect drawn) =>
      drawn.overlaps(paper) ? boxRound(drawn, paper) : drawn;

  /// And be read from anywhere on it: what it takes is what it shows on.
  @override
  Rect takes(Rect shows) => past(shows);
}
