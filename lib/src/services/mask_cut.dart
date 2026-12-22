import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show immutable;

import '../core/alike_maths.dart';
import '../core/turn_trig.dart';
import '../models/canvas_point.dart';
import '../models/canvas_size.dart';
import '../models/layer_effect.dart';
import '../models/mask_outline.dart';
import 'canvas_selection_shape.dart';
import 'composite_effect_paint.dart' show blurSigmaPerRadius;
import 'guide_geometry.dart' show GuideTransform;
import 'layer_pose_matrix.dart' show LayerPlacement;

/// What one mask of a chain cuts at one frame ([EffectKind.mask]) — the one
/// reading of its sampled values: what lays it on the engine
/// (composite_tree_plan.dart) and the eyedropper ([maskedShareAt]) take it
/// from here.
@immutable
final class MaskCut {
  const MaskCut({
    required this.outline,
    required this.mode,
    required this.inverted,
    required this.feather,
    required this.opacity,
    required this.expansion,
  });

  final MaskOutline outline;
  final MaskMode mode;
  final bool inverted;

  /// How wide its edge fades, in canvas pixels, inside its outline and out
  /// alike — After Effects' Mask Feather ([featherReach]).
  final double feather;

  /// How much of the picture its shape shows, 0…1.
  final double opacity;

  /// How far its outline is moved out, in canvas pixels; in, below 0.
  final double expansion;

  /// How far past its outline its feather reaches, and as far inside it:
  /// the radius of the app's Gaussian that fades it.
  ///
  /// 📏Fitted to After Effects 2027's own (fx-masks-and-mattes, 관제
  /// 2026-12-20: a white side on black, 16 bits): three boxes, each about
  /// 0.74 of the feather and a pixel wide. The app's own Gaussian, its
  /// weights taken at whole pixels, is with a sigma of 0.38 of it and up to
  /// 0.45 of a pixel no more than 3.8 levels of 255 off them for feathers of
  /// 2 to 160 — and 5.3 for one of 1, which After Effects draws as a box —
  /// and goes on into the hard edge of none. ↩️It was half the feather, by
  /// the name alone: a fade not half as wide as the one After Effects draws
  /// of the number the AE export hands it.
  double get featherReach => feather <= 0
      ? 0
      : (0.38 * feather + 0.45 * feather / (feather + 0.1)) /
            blurSigmaPerRadius;
}

/// Where a mask's outline lies: what it is drawn as, and its box — its
/// middle in the pixels of the picture it cuts, its size and how far it is
/// turned. By its value: two masks of one outline have one picture.
typedef MaskOutline = ({
  MaskDrawn drawn,
  CanvasPoint center,
  double width,
  double height,
  double rotation,
});

/// The masks of [effects] in their order — each that is drawn —, their
/// boxes on [paper], which lies where the picture they cut has it.
List<MaskCut> masksOf(
  List<ResolvedLayerEffect> effects, {
  required ui.Rect paper,
}) => [
  for (final effect in effects)
    if (effect.drawn case final drawn?) _cutOf(effect, drawn, paper),
];

MaskCut _cutOf(ResolvedLayerEffect mask, MaskDrawn drawn, ui.Rect paper) {
  final center = effectPointOnPaper(
    mask.points[maskCenterId],
    CanvasSize(width: paper.width.round(), height: paper.height.round()),
  );
  return MaskCut(
    outline: (
      drawn: drawn,
      center: CanvasPoint(x: paper.left + center.x, y: paper.top + center.y),
      width: mask.parameter(maskWidthId),
      height: mask.parameter(maskHeightId),
      rotation: mask.parameter(maskRotationId),
    ),
    mode: MaskMode.values[mask.parameter(maskModeId).round()],
    inverted: mask.flag(maskInvertedId),
    feather: mask.parameter(maskFeatherId),
    opacity: mask.parameter(maskOpacityId) / 100,
    expansion: mask.parameter(maskExpansionId),
  );
}

/// [effects] with each mask laid where [placement] carries the space it is
/// drawn in: a folder's and an adjustment layer's, whose chain runs on the
/// canvas while its masks move with the row ([MaskDrawn.laid]).
List<ResolvedLayerEffect> withMasksLaid(
  List<ResolvedLayerEffect> effects,
  LayerPlacement? placement,
) =>
    placement == null ||
        placement.isIdentity ||
        effects.every((effect) => effect.drawn == null)
    ? effects
    : [for (final effect in effects) effect.maskLaid(_laidBy(placement))];

/// [outline] laid where [placement] carries the space it is drawn in — as
/// it is for none.
MaskOutline maskOutlineLaid(MaskOutline outline, LayerPlacement? placement) =>
    placement == null
    ? outline
    : (
        drawn: (
          shape: outline.drawn.shape,
          path: outline.drawn.path,
          laid: _laidBy(placement),
        ),
        center: outline.center,
        width: outline.width,
        height: outline.height,
        rotation: outline.rotation,
      );

MaskLaid _laidBy(LayerPlacement placement) => (
  a: placement.a,
  b: placement.b,
  c: placement.c,
  d: placement.d,
  tx: placement.tx,
  ty: placement.ty,
);

/// Where [outline]'s box lies: its unit square, (−0.5, −0.5) to (0.5, 0.5)
/// ([MaskPath]), on the picture it cuts.
GuideTransform maskBoxPlacement(MaskOutline outline) {
  final (:drawn, :center, :width, :height, :rotation) = outline;
  final (cos, sin) = (turnCos(rotation), turnSin(rotation));
  final box = GuideTransform(
    cos * width,
    sin * width,
    -sin * height,
    cos * height,
    center.x,
    center.y,
  );
  return switch (drawn.laid) {
    null => box,
    (:final a, :final b, :final c, :final d, :final tx, :final ty) =>
      GuideTransform(a, b, c, d, tx, ty).compose(box),
  };
}

/// The corners of [outline] on the picture it cuts, the last joined to the
/// first — none where its box has no area, or it has no three corners: it
/// covers nothing.
///
/// An ellipse's are as many as keep every side within [_ellipseSag] of the
/// curve: how much of a pixel one covers is out by less than two in 255.
List<CanvasPoint> maskRing(MaskOutline outline) {
  final box = maskBoxPlacement(outline);
  if (box.a * box.d - box.b * box.c == 0) {
    return const [];
  }
  final corners = switch (outline.drawn) {
    (shape: MaskShape.rect, path: _, laid: _) => CanvasSelectionShape.rect(
      left: -0.5,
      top: -0.5,
      right: 0.5,
      bottom: 0.5,
    ).points,
    (shape: MaskShape.ellipse, path: _, laid: _) =>
      CanvasSelectionShape.ellipse(
        left: -0.5,
        top: -0.5,
        right: 0.5,
        bottom: 0.5,
        sag:
            _ellipseSag /
            math.max(
              math.sqrt(box.a * box.a + box.b * box.b),
              math.sqrt(box.c * box.c + box.d * box.d),
            ),
      ).points,
    (shape: _, :final path, laid: _) => path.points,
  };
  return corners.length < 3 ? const [] : [for (final at in corners) box.apply(at)];
}

/// How far a side of an ellipse's outline may stand off its curve, in
/// canvas pixels.
const double _ellipseSag = 1 / 128;

/// [ring] as the engine takes it: x then y.
Float64List maskRingCoordinates(List<CanvasPoint> ring) {
  final coordinates = Float64List(ring.length * 2);
  for (final (at, point) in ring.indexed) {
    coordinates
      ..[at * 2] = point.x
      ..[at * 2 + 1] = point.y;
  }
  return coordinates;
}

/// How much of a picture [masks] leave at [point], 0…1 — each joined to
/// those before it by its mode, as the engine lays them
/// (composite_tree_plan.dart's `_cover`): After Effects' order, the first
/// cutting the picture whole where it does not add.
///
/// The eyedropper's: a feathered edge is read as one straight side's is.
double maskedShareAt(List<MaskCut> masks, CanvasPoint point) {
  if (masks.isEmpty) {
    return 1;
  }
  var share = masks.first.mode == MaskMode.add ? 0.0 : 1.0;
  for (final mask in masks) {
    final covered = _coveredAt(mask, point);
    final by = (mask.inverted ? 1 - covered : covered) * mask.opacity;
    share = switch (mask.mode) {
      MaskMode.add => by + share * (1 - by),
      MaskMode.subtract => share * (1 - by),
      MaskMode.intersect => share * by,
    };
  }
  return share;
}

/// How much of [point] [mask]'s shape covers, 0…1, its outline moved and
/// faded.
double _coveredAt(MaskCut mask, CanvasPoint point) {
  final ring = maskRing(mask.outline);
  if (ring.isEmpty) {
    return 0;
  }
  final deep = _deepIn(ring, point) + mask.expansion;
  if (mask.feather <= 0) {
    return (deep + 0.5).clamp(0.0, 1.0);
  }
  // A straight side under a Gaussian of the feather's sigma: its integral,
  // by Pólya's form (out by no more than 0.003).
  final z = deep / (mask.featherReach * blurSigmaPerRadius);
  final half = math.sqrt(1 - alikeExp(-2 * z * z / math.pi)) / 2;
  return z < 0 ? 0.5 - half : 0.5 + half;
}

/// How far in [ring] [point] lies — out of it, below 0.
double _deepIn(List<CanvasPoint> ring, CanvasPoint point) {
  var nearest = double.infinity;
  var inside = false;
  for (var at = 0; at < ring.length; at += 1) {
    final (a, b) = (ring[at], ring[(at + 1) % ring.length]);
    final (dx, dy) = (b.x - a.x, b.y - a.y);
    final (x, y) = (point.x - a.x, point.y - a.y);
    final long = dx * dx + dy * dy;
    final along = long == 0 ? 0.0 : ((x * dx + y * dy) / long).clamp(0.0, 1.0);
    final (offX, offY) = (x - dx * along, y - dy * along);
    nearest = math.min(nearest, offX * offX + offY * offY);
    if ((a.y > point.y) != (b.y > point.y) && x < dx * y / dy) {
      inside = !inside;
    }
  }
  final far = math.sqrt(nearest);
  return inside ? far : -far;
}
