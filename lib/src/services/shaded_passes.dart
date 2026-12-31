import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart' show EdgeInsets;

import '../core/alike_maths.dart';

import '../core/color_matrix.dart' show luminanceB, luminanceG, luminanceR;
import '../core/turn_trig.dart' show PlaneTurn;
import '../models/layer_effect.dart' show BlurEdge;

/// One raster of a step a fragment shader draws ([ShadedEffect]): the whole
/// raster at the identity, over the picture the raster before it made
/// (the engine's chain, composite_tree_plan.dart). A kind is drawn in these
/// when it reads past the pixel and no `ui.ImageFilter` carries it.
@immutable
sealed class ShadedPass {
  const ShadedPass();

  /// Where of what it makes a pixel of the picture it reads within [drawn]
  /// is read: nothing past the picture read again — or, past [paper], its
  /// edge, where one is given.
  ui.Rect past(ui.Rect drawn, {ui.Rect? paper});
}

/// One raster of a blur along a way through every pixel: each the average
/// of [taps] samples along it, centred on it (the engine's line.wgsl) — a
/// line's, [stepX], [stepY] raster pixels apart (a directional blur),
/// or, about ([centerX], [centerY]) in raster pixels, a circle's [turn]
/// radians apart (a spin) or a ray's [grow] apart in the log of the way out
/// (a zoom).
///
/// ⛔ONE KIND OF PASS: a line, a circle and a ray are each a way a tap
/// steps by the same map — a shift, a turn, a scale about the centre — so
/// one shader walks all three, and one plan (`lineBoxPlan`) lays their
/// passes.
final class LineBoxPass extends ShadedPass {
  const LineBoxPass({
    this.stepX = 0,
    this.stepY = 0,
    this.turn = 0,
    this.grow = 0,
    this.centerX = 0,
    this.centerY = 0,
    required this.taps,
  });

  final double stepX;
  final double stepY;
  final double turn;
  final double grow;
  final double centerX;
  final double centerY;
  final int taps;

  /// Each tap reads the pixels about where it lands, so a pixel lies up to
  /// one from it: half of it is the pixel's own, half that of what reads it.
  ///
  /// An edge read again lies off the arc or the ray that meets it, if no
  /// farther than its taps go from what reads it: as far as they go anywhere
  /// on the paper, every way.
  @override
  ui.Rect past(ui.Rect drawn, {ui.Rect? paper}) {
    final outermost = (taps - 1) / 2;
    if (paper != null && (turn != 0 || grow != 0)) {
      return drawn.inflate(_straysOver(paper, outermost) + 1);
    }
    return _cornersOf(
          EdgeInsets.symmetric(
            horizontal: 0.5 + (stepX * outermost).abs(),
            vertical: 0.5 + (stepY * outermost).abs(),
          ).inflateRect(drawn),
        )
        .map((corner) => _swept(corner, outermost))
        .reduce((all, each) => all.expandToInclude(each))
        .translate(centerX, centerY)
        .inflate(0.5);
  }

  /// [rect]'s corners, from the centre.
  Iterable<ui.Offset> _cornersOf(ui.Rect rect) => [
    rect.topLeft,
    rect.topRight,
    rect.bottomLeft,
    rect.bottomRight,
  ].map((corner) => corner.translate(-centerX, -centerY));

  /// How far from a pixel of [paper] the farthest of [taps] taps either way
  /// lands: the chord of the arc of its corner farthest off, or that
  /// corner's ray out.
  double _straysOver(ui.Rect paper, double taps) {
    final far = _cornersOf(
      paper,
    ).map((corner) => corner.distance).reduce(math.max);
    final angle = math.min((turn * taps).abs(), math.pi);
    return far *
        (2 * alikeSin(angle / 2) + alikeExp((grow * taps).abs()) - 1);
  }

  /// All that lies where [corner], from the centre, comes to in as much of
  /// the turn or the scale as [taps] taps take, either way: the ends of its
  /// arc, and as far out as it lies wherever the arc crosses an axis; or its
  /// ray, from as far in to as far out.
  ui.Rect _swept(ui.Offset corner, double taps) {
    final (scale, angle) = ((grow * taps).abs(), (turn * taps).abs());
    final (inward, at) = (corner * alikeExp(-scale), corner * alikeExp(scale));
    final far = at.distance;
    if (angle >= math.pi) {
      return ui.Rect.fromCircle(center: ui.Offset.zero, radius: far);
    }
    final turned = PlaneTurn(angle * 180 / math.pi);
    ui.Offset endBy(PlaneTurn turn) {
      final (:x, :y) = turn.apply(at.dx, at.dy);
      return ui.Offset(x, y);
    }

    final ends = ui.Rect.fromPoints(endBy(turned), endBy(turned.back));
    final crossing = far * turned.cos;
    return ui.Rect.fromLTRB(
      -at.dx >= crossing ? -far : ends.left,
      -at.dy >= crossing ? -far : ends.top,
      at.dx >= crossing ? far : ends.right,
      at.dy >= crossing ? far : ends.bottom,
    ).expandToInclude(ui.Rect.fromPoints(inward, inward));
  }

  /// The first tap's turn and scale about the centre: the map of the
  /// (taps − 1)/2 taps it lies back from the middle one. With [eachMap],
  /// what the engine's line blur (line.rs's `first` and `each`) is handed.
  List<double> get firstMap => _mapOf(-(taps - 1) / 2);

  /// The turn and scale each next tap takes from the one before.
  List<double> get eachMap => _mapOf(1);

  /// [taps] taps of [turn] and [grow], as the columns of their 2×2 map —
  /// where x goes, then where y goes — the identity on a line, whose taps
  /// turn and grow by nothing.
  List<double> _mapOf(double taps) {
    final scale = alikeExp(grow * taps);
    final angle = turn * taps;
    final (cos, sin) = (alikeCos(angle) * scale, alikeSin(angle) * scale);
    return [cos, sin, -sin, cos];
  }

  @override
  bool operator ==(Object other) =>
      other is LineBoxPass &&
      other.stepX == stepX &&
      other.stepY == stepY &&
      other.turn == turn &&
      other.grow == grow &&
      other.centerX == centerX &&
      other.centerY == centerY &&
      other.taps == taps;

  @override
  int get hashCode =>
      Object.hash(stepX, stepY, turn, grow, centerX, centerY, taps);

  @override
  String toString() =>
      'LineBoxPass($stepX, $stepY, turn: $turn, grow: $grow, '
      'about: ($centerX, $centerY), $taps)';
}

/// How a camera lens blur reads the light it spreads (the engine's
/// light.wgsl): in [linear] light or as the picture is stored, and every
/// pixel brighter than [threshold] (0…1) boosted by [gain] times how far
/// past it it is, the boost [saturation] (0…1) its own colour and the rest
/// white — and what comes out brighter than white [preserves] (0…1) of its
/// colour, the rest of it white.
typedef LensLight = ({
  double gain,
  double threshold,
  double saturation,
  bool linear,
  double preserves,
});

/// A camera lens blur's Iris Properties, as Adobe's help names them (read
/// 2026-10-28): its Shape's [sides], its [roundness] (0…1), its [aspect] —
/// how wide it is to how tall — its [rotation], clockwise in radians, and
/// its Diffraction [fringe] (0…500). And two of the app's own: how soft its
/// edge is ([softness], 0…1), and how big each colour's circle is of its own
/// ([colours], [irisColoursOf]).
typedef IrisProperties = ({
  int sides,
  double roundness,
  double aspect,
  double rotation,
  double fringe,
  double softness,
  (double, double, double) colours,
});

/// What of a blur map's pixel a camera lens blur reads — AE's Channel:
/// its luma, or one of its channels, as the weights [r], [g], [b] and [a]
/// of its premultiplied red, green, blue and alpha.
enum IrisMapChannel {
  luminance(luminanceR, luminanceG, luminanceB, 0),
  red(1, 0, 0, 0),
  green(0, 1, 0, 0),
  blue(0, 0, 1, 0),
  alpha(0, 0, 0, 1);

  const IrisMapChannel(this.r, this.g, this.b, this.a);

  final double r;
  final double g;
  final double b;
  final double a;
}

/// How a camera lens blur reads a blur map: its [channel], and the value
/// of it (0…255) that is in focus — its Blur Focal Distance. Each pixel's
/// radius is the blur's times how far its map's value, or the inverse of
/// it where it [inverts], lies from [focal], over 255.
typedef IrisMap = ({IrisMapChannel channel, double focal, bool inverts});

/// What a camera lens blur's table of its iris's rows is laid of (the
/// engine's iris_table.wgsl), and all it is laid of: its [radius], its iris's
/// shape — [sides], [roundness], [aspect], [rotation] — and where it reads
/// a blur map its [levels]: the map's focal distance and whether it
/// inverts. Its fringe, softness, colours, paper, light and the map's
/// channel are the gather's.
typedef IrisRows = ({
  double radius,
  int sides,
  double roundness,
  double aspect,
  double rotation,
  ({double focal, bool inverts})? levels,
});

/// The turns an iris of [sides] at [rotation] is laid by — its rotation's,
/// half a side's and a whole side's, each as its cosine and sine — worked
/// out here, in doubles: a GPU's sin and cos miss by too much (↩️the
/// Flutter shader's uniforms, `iris_table.frag`, said how much, till the
/// Flutter chain went — the-flutter-fx-chain-is-a-second-chain). What the
/// engine's lens blur (lens.rs's `Iris`) is handed.
({
  (double, double) rotation,
  (double, double) halfSide,
  (double, double) side,
})
irisTurnsOf({required int sides, required double rotation}) {
  (double, double) turn(double radians) =>
      (alikeCos(radians), alikeSin(radians));
  final halfSide = math.pi / sides;
  return (
    rotation: turn(rotation),
    halfSide: turn(halfSide),
    side: turn(2 * halfSide),
  );
}

/// How big red's, green's and blue's circles are, of an iris that parts them
/// by [aberration] (0…1) for an edge of [edge], a colour's word: as large as
/// it what the colour has the most of, and at all of it three tenths smaller
/// what it has none of. White, a grey and black are an edge of no colour.
///
/// 📐A lens bends each colour as its glass does, so a point out of focus is
/// a circle of another size in each: longitudinal chromatic aberration, a
/// rim of the colour whose circle is the largest (Hecht, Optics, §6.3.2).
/// None is larger than the blur's radius, so what a lens reads is what it
/// read.
///
/// ↩️Red's was the largest past 0 and blue's below it, and no lens had a
/// green one (till 2026-12-31).
(double, double, double) irisColoursOf({
  required double aberration,
  required int edge,
}) {
  final parts = [edge >> 16 & 0xFF, edge >> 8 & 0xFF, edge & 0xFF];
  final most = parts.reduce(math.max);
  double big(int part) =>
      most == 0 ? 1 : 1 - aberration * _mostApart * (1 - part / most);
  return (big(parts[0]), big(parts[1]), big(parts[2]));
}

/// How much smaller than the largest a colour's circle is at the most.
const double _mostApart = 0.3;

/// The paper a blur keeps to, on whole pixels, and what it reads past it —
/// any [BlurEdge] but Black, which keeps to none.
typedef BlurPaper = ({ui.Rect rect, BlurEdge edge});

/// A camera lens blur's iris gathered out of its row sums (the engine's
/// sums.wgsl, then gather.wgsl): every pixel the mean of the pixels the
/// iris covers about it — the ones of each row two reads of its sums. Its
/// rows are laid by the GPU (iris_table.wgsl): the iris [radius] raster
/// pixels out, as its [iris] shapes it, at one level, or — where it reads
/// a blur [map] — at each of the map's 256.
///
/// [paper] is the paper on whole pixels where the iris reads past it as
/// its edge has it — read where it reads past the paper, and cut to it —
/// and null where past the raster there is nothing to read.
///
/// [light] is how its sums read the light: the edge pixels it reads are
/// read so too, and what it draws is put back as a
/// picture is stored. Null where the sums are of the picture as it is.
final class IrisGatherPass extends ShadedPass {
  const IrisGatherPass({
    required this.radius,
    required this.iris,
    required this.paper,
    required this.light,
    this.map,
  });

  final double radius;
  final IrisProperties iris;
  final BlurPaper? paper;
  final LensLight? light;
  final IrisMap? map;

  /// Its iris covers the pixel centres within its [radius].
  @override
  ui.Rect past(ui.Rect drawn, {ui.Rect? paper}) => drawn.inflate(radius);

  /// What its table of rows is laid of ([IrisRows]).
  IrisRows get rows => (
    radius: radius,
    sides: iris.sides,
    roundness: iris.roundness,
    aspect: iris.aspect,
    rotation: iris.rotation,
    levels: switch (map) {
      final map? => (focal: map.focal, inverts: map.inverts),
      null => null,
    },
  );

  /// This pass reading no blur map: every pixel at the whole [radius] —
  /// where the row it reads is none to what draws it.
  IrisGatherPass get unmapped => map == null
      ? this
      : IrisGatherPass(radius: radius, iris: iris, paper: paper, light: light);

  @override
  bool operator ==(Object other) =>
      other is IrisGatherPass &&
      other.radius == radius &&
      other.iris == iris &&
      other.paper == paper &&
      other.light == light &&
      other.map == map;

  @override
  int get hashCode => Object.hash(radius, iris, paper, light, map);

  @override
  String toString() =>
      'IrisGatherPass(radius: $radius, iris: $iris, paper: $paper, '
      'light: $light, map: $map)';
}
