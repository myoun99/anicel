import 'canvas_point.dart';
import 'canvas_size.dart';

/// A camera placement over a cut's canvas.
///
/// All three are the FRAME's, as it stands on the canvas: [center] where its
/// middle is, in canvas coordinates; [scale] how large it is — at 1.0 it
/// covers its own size, one output (camera) pixel to a canvas pixel, at 2.0
/// twice that span per axis, so that what it sees comes out half as large;
/// [rotationDegrees] how far it is turned, clockwise around [center]; values
/// are interpolated as-is (no wrap-around), so keyframing 0 → 360 produces a
/// full turn.
///
/// 🗣️THE SCALE IS THE FRAME'S SIZE (유저 2026-12-23, card the-cameras-percent-
/// grows-as-its-frame-shrinks: 「다른 프로 애니메이션툴에 맞게 바꾸자」).
/// ↩️It was a `zoom`, the picture's: 2.0 was the frame at half its size, a
/// reading of mine from the first camera (2026-07-06) that no one gave — the
/// centre and the turn were the frame's beside it, a frame drawn smaller read
/// a larger percent, and TVPaint, CLIP STUDIO and the Toei's sheet, which all
/// three write the frame's size, were each turned over on the way in and out.
/// ⛔So nothing turns it over but what lays the PICTURE: the projection
/// (`cameraProjectionMatrix`), and After Effects' layer, whose scale is the
/// picture's (`aeCameraSampleOf`).
class CameraPose {
  CameraPose({
    required this.center,
    this.scale = 1.0,
    this.rotationDegrees = 0.0,
  }) {
    if (!scale.isFinite || scale <= 0) {
      throw ArgumentError.value(
        scale,
        'scale',
        'CameraPose.scale must be finite and greater than 0.',
      );
    }
    if (!rotationDegrees.isFinite) {
      throw ArgumentError.value(
        rotationDegrees,
        'rotationDegrees',
        'CameraPose.rotationDegrees must be finite.',
      );
    }
  }

  /// The smallest a camera's frame is: a hundredth of its own size, what it
  /// sees a hundred times as large. Where a hand's corner stops, and where a
  /// scale read between its keys does ([TransformPose.toCameraPose]).
  static const double leastScale = 0.01;

  final CanvasPoint center;
  final double scale;
  final double rotationDegrees;

  CameraPose copyWith({
    CanvasPoint? center,
    double? scale,
    double? rotationDegrees,
  }) {
    return CameraPose(
      center: center ?? this.center,
      scale: scale ?? this.scale,
      rotationDegrees: rotationDegrees ?? this.rotationDegrees,
    );
  }

  Map<String, dynamic> toJson() => {
    'center': center.toJson(),
    'scale': scale,
    'rotationDegrees': rotationDegrees,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CameraPose &&
          other.center == center &&
          other.scale == scale &&
          other.rotationDegrees == rotationDegrees;

  @override
  int get hashCode => Object.hash(center, scale, rotationDegrees);

  @override
  String toString() =>
      'CameraPose(center: $center, scale: $scale, '
      'rotationDegrees: $rotationDegrees)';
}

/// The camera pose used when a cut has no keyframes: centered on the canvas,
/// at its own size, no rotation. A model's own fact — a canvas resize keys an unkeyed
/// camera where this put it (`carryCutCamera`), and models may not
/// import the resolver that reads it.
CameraPose defaultCameraPoseFor(CanvasSize canvasSize) {
  return CameraPose(
    center: CanvasPoint(x: canvasSize.width / 2, y: canvasSize.height / 2),
  );
}
