import 'dart:math' show max;

import 'camera_pose.dart';
import 'canvas_point.dart';
import 'canvas_size.dart';

/// ONE scale along both axes, as the Scale lane keys it — a camera's frame,
/// or a layer scaled evenly.
CanvasPoint uniformScale(double scale) => CanvasPoint(x: scale, y: scale);

/// A LAYER's transform at one frame, as After Effects holds one: where its
/// anchor lands ([center] — Position), how it is scaled along each of its
/// own axes ([scaleX] · [scaleY] — Scale), and how it is turned
/// ([rotationDegrees], clockwise — Rotation).
///
/// 🗣️F-256-Q1 (유저 2026-10-06): 「**가른다 — AE 처럼 Scale X · Y(마이너스 =
/// 반전)**」. The transform TOOL's values had the two scales since F-256 ·
/// F-265 (`TransformValues`); this is the layer's own fx catching up, so
/// that a flip and a one-axis stretch are things a layer can keep without
/// its pixels being rewritten.
///
/// ↩️It was `CameraPose` by another name — `typedef TransformPose =
/// CameraPose` — one zoom, greater than zero. The camera keeps that shape
/// (the chosen option's own terms: 「카메라는 줌 하나 그대로」); a transform
/// track resolves to THIS and the camera reads its own out of it
/// ([toCameraPose]).
///
/// The VALUE has two scales, and where a row LIES is one affine — its pose
/// under its folders', folded as their product (`LayerPlacement`) — so the
/// painter, the pick, the fill, a region and a stamp each take a
/// stretched, a flipped or a sheared row as it is; so does everything a
/// guide measures, which is measured on the canvas and read through the
/// placement (`GuideSpace`), and a conte picture's pen, laid through it as
/// the main canvas's is. The two scales are ENTERED on the row's Scale
/// lane (`TwoScales`) and by the middles of its box's edges
/// (`RowBoxTwoScales`).
///
/// ↩️The round was staged — the value, the placement, the entry — and
/// until the entry opened, the readers that still worked a row out as a
/// similarity took a `zoom` getter here that asserted the two scales were
/// one. It went with the last of them (the row's box).
class TransformPose {
  TransformPose({
    required this.center,
    this.scaleX = 1.0,
    this.scaleY = 1.0,
    this.rotationDegrees = 0.0,
  }) {
    for (final (name, scale) in [('scaleX', scaleX), ('scaleY', scaleY)]) {
      if (!scale.isFinite) {
        throw ArgumentError.value(
          scale,
          name,
          'A transform scale must be finite.',
        );
      }
    }
    if (!rotationDegrees.isFinite) {
      throw ArgumentError.value(
        rotationDegrees,
        'rotationDegrees',
        'TransformPose.rotationDegrees must be finite.',
      );
    }
  }

  /// The same scale along both axes.
  TransformPose.uniform({
    required CanvasPoint center,
    double zoom = 1.0,
    double rotationDegrees = 0.0,
  }) : this(
         center: center,
         scaleX: zoom,
         scaleY: zoom,
         rotationDegrees: rotationDegrees,
       );

  /// A camera's pose, as the track that keys it holds one.
  TransformPose.ofCamera(CameraPose camera)
    : this.uniform(
        center: camera.center,
        zoom: camera.scale,
        rotationDegrees: camera.rotationDegrees,
      );

  final CanvasPoint center;

  /// The scale along each of the layer's own axes, 1 being the size it has.
  /// A NEGATIVE scale is that axis mirrored (`TransformValues.sx` — a flip
  /// is a number, not a flag beside one).
  ///
  /// ZERO is the layer shown as NOTHING, as After Effects shows one: keyed
  /// from 100 to −100, the frame halfway between is this. A placement made
  /// of it has no way back to the artwork (`canvasToArtwork` — null), and
  /// every reader of a placement answers that the one way: the row is not
  /// there to be drawn, picked from, filled against, selected in or drawn
  /// on.
  /// ↩️Zero was refused here, which held while nothing could key a minus —
  /// and a pose that cannot be zero cannot be resolved on the frame a flip
  /// passes through.
  final double scaleX;
  final double scaleY;

  final double rotationDegrees;

  /// The two scales as the track keys them: one two-number value, like
  /// Position and Anchor Point (x across, y down).
  CanvasPoint get scale => CanvasPoint(x: scaleX, y: scaleY);

  /// The camera's pose out of a track's. A camera's frame has ONE scale, and
  /// its Scale lane keys one number into both (`OneScale`), so the two
  /// are the same here — asserted, because a camera read off a pose with
  /// two would silently drop one.
  ///
  /// 🚨The scale is at least [CameraPose.leastScale]: an ease between two keys
  /// may swing under both of them — a layer's scale past zero, which is its
  /// flip — and no camera looks through a frame of nothing. ↩️It threw, and
  /// the cut was not drawn (card a-camera-ease-pulled-under-zero-breaks-
  /// the-cut, 2026-12-20). ⛔Not the handle that is held: the ease keeps
  /// the shape it was pulled to, and a track's own numbers are untouched.
  CameraPose toCameraPose() {
    assert(
      scaleX == scaleY,
      'A camera was read off a pose with two scales ($scaleX × $scaleY).',
    );
    return CameraPose(
      center: center,
      scale: max(scaleX, CameraPose.leastScale),
      rotationDegrees: rotationDegrees,
    );
  }

  TransformPose copyWith({
    CanvasPoint? center,
    double? scaleX,
    double? scaleY,
    double? rotationDegrees,
  }) {
    return TransformPose(
      center: center ?? this.center,
      scaleX: scaleX ?? this.scaleX,
      scaleY: scaleY ?? this.scaleY,
      rotationDegrees: rotationDegrees ?? this.rotationDegrees,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransformPose &&
          other.center == center &&
          other.scaleX == scaleX &&
          other.scaleY == scaleY &&
          other.rotationDegrees == rotationDegrees;

  @override
  int get hashCode => Object.hash(center, scaleX, scaleY, rotationDegrees);

  @override
  String toString() =>
      'TransformPose(center: $center, scaleX: $scaleX, scaleY: $scaleY, '
      'rotationDegrees: $rotationDegrees)';
}

/// A layer's identity pose: content centered, unscaled, unrotated — the
/// same canvas-centered shape the camera defaults to, so an empty track
/// composites exactly as before.
TransformPose layerIdentityPose(CanvasSize canvasSize) => TransformPose(
  center: CanvasPoint(x: canvasSize.width / 2, y: canvasSize.height / 2),
);
