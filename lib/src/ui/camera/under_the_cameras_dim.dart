import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// What the app draws over the canvas's picture under the camera's frame —
/// the guides, the gaps' marks, the paths — stands under the camera view's
/// dim where that is laid under it, in the picture (`cameraDim`): each of its
/// painters is [SeenThroughTheDim], so what of it lies past the camera's frame
/// is as dark as the picture there.
///
/// 🗣️관제 2026-12-31 (card the-tablets-have-a-screen-beneath-too): 「지금의
/// 모습을 지켜 주세요」 — with the dim in the picture they lay over it at their
/// whole light, and the frames' numbers were lost in the grey (검증/서피스's
/// photos).
class UnderTheCamerasDim extends InheritedWidget {
  const UnderTheCamerasDim({
    super.key,
    required this.frame,
    required this.opacity,
    required super.child,
  });

  /// The camera's frame by its corners on the screen
  /// (`cameraFrameCornersInViewport`).
  final List<Offset> frame;

  /// 0 = no dim, 1 = black past the camera's frame.
  final double opacity;

  @override
  bool updateShouldNotify(UnderTheCamerasDim oldWidget) =>
      opacity != oldWidget.opacity || !listEquals(frame, oldWidget.frame);
}

/// [child] painted in the frame it stands under ([UnderTheCamerasDim]) as it
/// is, and past it with black at the dim's opacity over each of its colours —
/// which over the dimmed picture is the dim over the two. Itself where there
/// is no dim.
///
/// ⛔[child] paints on the canvas it is handed and nowhere else: it is painted
/// twice, and a layer of its own cannot stand in two places.
///
/// 🚨EACH BY ITSELF, NOT A LAYER ROUND THEM ALL: a layer is as large as what
/// is drawn in it, and the dim drawn in one made it the whole canvas, though a
/// few lines were in it — 🔬0.7 s of the GPU in a camera's frame dragged for
/// 6 s (Surface Pro 11, 검증/서피스 2026-12-31).
class SeenThroughTheDim extends SingleChildRenderObjectWidget {
  const SeenThroughTheDim({super.key, required super.child});

  @override
  RenderSeenThroughTheDim createRenderObject(BuildContext context) =>
      RenderSeenThroughTheDim(_dimOver(context));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSeenThroughTheDim renderObject,
  ) => renderObject.dim = _dimOver(context);

  static UnderTheCamerasDim? _dimOver(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UnderTheCamerasDim>();
}

/// [SeenThroughTheDim]'s painting.
class RenderSeenThroughTheDim extends RenderProxyBox {
  RenderSeenThroughTheDim(this._dim);

  /// The dim it is seen through, or none.
  UnderTheCamerasDim? get dim => _dim;
  UnderTheCamerasDim? _dim;

  set dim(UnderTheCamerasDim? dim) {
    final was = _dim;
    _dim = dim;
    if (dim == null || was == null
        ? dim != was
        : dim.updateShouldNotify(was)) {
      markNeedsPaint();
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final dim = _dim;
    if (dim == null || dim.opacity <= 0) {
      super.paint(context, offset);
      return;
    }
    assert(!needsCompositing, 'painted twice, it can have no layer');
    final inFrame = Path()
      ..addPolygon([for (final corner in dim.frame) corner + offset], true);
    final past = Path.combine(
      PathOperation.difference,
      Path()..addRect(offset & size),
      inFrame,
    );
    // Each pixel is the one's or the other's: softened, what crosses the
    // frame's edge was sheer along it.
    final canvas = context.canvas
      ..save()
      ..clipPath(inFrame, doAntiAlias: false);
    super.paint(context, offset);
    canvas
      ..restore()
      ..save()
      ..clipPath(past, doAntiAlias: false)
      ..saveLayer(
        null,
        Paint()
          ..colorFilter = ColorFilter.mode(
            Colors.black.withValues(alpha: dim.opacity),
            BlendMode.srcATop,
          ),
      );
    super.paint(context, offset);
    canvas
      ..restore()
      ..restore();
  }
}
