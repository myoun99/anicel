import 'dart:ui' as ui show SceneBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../listenable_rebind.dart';

/// 🚨★★★WHAT FLUTTER LAYS OVER THE CANVAS BY THE FRAME STOOD ON SHOWS WHAT
/// IT SHOWED LAST TILL THE PICTURE OF THAT FRAME IS UP — one code for all
/// of it (D7-2-Q4, 유저 2026-12-19, `FrameOnCanvas`): the guides and their
/// perspective lines, the camera's frame and its path, a row's box.
///
/// While the canvas [waits], [child] is built, laid out, painted and
/// pressed as it stands, and the screen keeps the layer it was shown on
/// last. ⛔Not asked of each painter — which frame of which cut to draw
/// meanwhile: each hears channels of its own (the session, the cursor, a
/// drag's preview), and the one nobody asked came a frame early, as the
/// perspective lines did (12-15).
///
/// 🚨A WAIT BUILDS AND PAINTS NOTHING: it begins and ends at every frame a
/// scrub goes to, and is the scene's alone ([_LayerAsShown]). ⛔Not heard
/// by a builder: the canvas stands under a `LayoutBuilder`, which a rebuild
/// lays out again — the canvas's whole panel was painted for it, twice a
/// move (`TickLayer` has why).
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
    final heard = attached ? _waits : null;
    _waits = waits;
    if (heard != null && rebindListener(heard, waits, _hold)) {
      _hold();
    }
  }

  /// Tells the layer whether the canvas waits, in a frame of the app's.
  void _hold() {
    (layer as _LayerAsShown?)?.held = _waits.value;
    owner?.requestVisualUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _waits.addListener(_hold);
  }

  @override
  void detach() {
    _waits.removeListener(_hold);
    super.detach();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant _LayerAsShown? oldLayer,
  }) => (oldLayer ?? _LayerAsShown())..held = _waits.value;
}

/// A layer that is added to the scene as the scene held it last for as long
/// as it is [held], whatever has been painted on it or under it since.
class _LayerAsShown extends OffsetLayer {
  bool get held => _held;
  bool _held = false;
  set held(bool held) {
    if (held != _held) {
      _held = held;
      markNeedsAddToScene();
    }
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (engineLayer case final shown? when _held) {
      builder.addRetained(shown);
    } else {
      super.addToScene(builder);
    }
  }
}
