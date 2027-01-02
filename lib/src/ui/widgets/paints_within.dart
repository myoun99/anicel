import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../effective_device_pixel_ratio.dart';

/// A LAYER THAT REACHES [box] AND NO MORE, round a child laid over more than
/// it paints — a page of a book, laid over the whole panel it is shown in.
///
/// 🚨A still region holds of a layer all that the layer may reach
/// (`_Strata._lay`): a picture tells no one where in its box it drew. Laid
/// over the whole panel, every page of a book lay over every other, and over
/// the other's live layers — so each page shown was the whole panel once
/// more in the dock's image (card a-docks-image-grows-with-every-conte-page-
/// it-shows, 2027-01-02: 🔬two pages on screen 3.10 panels, three 4.13).
/// Reaching its own paper alone, a page is drawn in the one part with the
/// rest.
///
/// It cuts what is painted, never a press: what stands past [box] is heard
/// as before — the barrier under a page's open field.
class PaintsWithin extends SingleChildRenderObjectWidget {
  const PaintsWithin({super.key, required this.box, required super.child});

  /// What the child paints in, in its own space. The device pixels its edges
  /// run through are painted whole.
  final Rect box;

  @override
  RenderPaintsWithin createRenderObject(BuildContext context) =>
      RenderPaintsWithin(box, EffectiveDevicePixelRatio.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPaintsWithin renderObject,
  ) => renderObject
    ..box = box
    ..devicePixelRatio = EffectiveDevicePixelRatio.of(context);
}

class RenderPaintsWithin extends RenderProxyBox {
  RenderPaintsWithin(this._box, this._devicePixelRatio);

  Rect get box => _box;
  Rect _box;
  set box(Rect box) {
    if (box != _box) {
      _box = box;
      markNeedsPaint();
    }
  }

  double get devicePixelRatio => _devicePixelRatio;
  double _devicePixelRatio;
  set devicePixelRatio(double ratio) {
    if (ratio != _devicePixelRatio) {
      _devicePixelRatio = ratio;
      markNeedsPaint();
    }
  }

  @override
  bool get isRepaintBoundary => true;

  final LayerHandle<ClipRectLayer> _clip = LayerHandle<ClipRectLayer>();

  Rect get _within =>
      _box.inflate(1 / _devicePixelRatio).intersect(Offset.zero & size);

  /// What is asked of a place past it — whether a page's ink may be seen
  /// beneath the window there — has the answer: nothing of it.
  @override
  Rect? describeApproximatePaintClip(RenderObject child) => _within;

  @override
  void paint(PaintingContext context, Offset offset) {
    final within = _within;
    _clip.layer = within.isEmpty
        ? null
        : context.pushClipRect(
            needsCompositing,
            offset,
            within,
            super.paint,
            oldLayer: _clip.layer,
          );
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}
