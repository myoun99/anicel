import 'dart:ui' as ui show SceneBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 🚨★★★WHAT FLUTTER LAYS OVER THE CANVAS BY THE FRAME STOOD ON SHOWS WHAT
/// IT SHOWED LAST TILL THE PICTURE OF THAT FRAME IS UP — one code for all
/// of it (D7-2-Q4, 유저 2026-12-19, `FrameOnCanvas`): the guides and their
/// perspective lines, the camera's frame and its path, a row's box.
///
/// While the canvas [waits], [child] is built, laid out and pressed as it
/// stands, and the screen keeps the layer it was last painted on. ⛔Not
/// asked of each painter — which frame of which cut to draw meanwhile:
/// each hears channels of its own (the session, the cursor, a drag's
/// preview), and the one nobody asked came a frame early, as the
/// perspective lines did (12-15).
class ShownWithThePicture extends SingleChildRenderObjectWidget {
  const ShownWithThePicture({super.key, required this.waits, super.child});

  /// Whether the picture of the frame stood on is on its way up still
  /// (`PlayheadCursors.waitsForThePicture`).
  final ValueListenable<bool> waits;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderShownWithThePicture(waits);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderShownWithThePicture).waits = waits;
}

class _RenderShownWithThePicture extends RenderProxyBox {
  _RenderShownWithThePicture(this._waits);

  ValueListenable<bool> get waits => _waits;
  ValueListenable<bool> _waits;

  set waits(ValueListenable<bool> waits) {
    if (identical(waits, _waits)) {
      return;
    }
    if (attached) {
      _waits.removeListener(markNeedsPaint);
      waits.addListener(markNeedsPaint);
    }
    _waits = waits;
    markNeedsPaint();
  }

  /// The layer the child is painted on: off the tree while what it showed
  /// last stands for it ([_AsItWasShown]), so nothing under it is painted
  /// either.
  final LayerHandle<_PaintedOn> _paintedOn = LayerHandle<_PaintedOn>();

  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _waits.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _waits.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _paintedOn.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final layer = _paintedOn.layer ??= _PaintedOn();
    if (_waits.value && layer.wasShown) {
      context.addLayer(_AsItWasShown(layer));
      return;
    }
    context.pushLayer(layer, super.paint, offset);
  }
}

/// A layer that can be shown again as a scene last held it, whatever has
/// been painted on it or under it since.
class _PaintedOn extends OffsetLayer {
  bool get wasShown => engineLayer != null;

  void showAsItWas(ui.SceneBuilder builder) =>
      builder.addRetained(engineLayer!);
}

/// What [_on] showed last.
class _AsItWasShown extends Layer {
  _AsItWasShown(this._on);

  final _PaintedOn _on;

  @override
  void addToScene(ui.SceneBuilder builder) => _on.showAsItWas(builder);
}
