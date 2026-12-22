import 'dart:ui' as ui show EngineLayer, OffsetEngineLayer, SceneBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../listenable_rebind.dart';
import 'frame_on_canvas.dart';

/// 🚨★★★WHAT FLUTTER LAYS OVER THE CANVAS BY THE FRAME STOOD ON IS SHOWN AS
/// IT WAS LAID FOR THE FRAME WHOSE PICTURE IS UP — one code for all of it
/// (D7-2-Q4, 유저 2026-12-19, `FrameOnCanvas`): the guides and their
/// perspective lines, the camera's frame and its path, a row's box.
///
/// [child] is built, laid out, painted and pressed for the frame the
/// playhead stands on; the screen shows what it was as each frame's picture
/// comes up ([StandShown]). ⛔Not asked of each painter — which frame of
/// which cut to draw meanwhile: each hears channels of its own (the
/// session, the cursor, a drag's preview), and the one nobody asked came a
/// frame early, as the perspective lines did (12-15).
///
/// 🗣️F-728 (유저 2026-12-20): 「fx에 서있는채로 스크럽할때 변형등의 사각형
/// ui가 바로바로 안따라옴. 그림은 오히려 바로 바뀌는데 사각형 ui가 안맞음」.
/// ↩️It kept the one layer shown last for as long as any picture was still
/// to come: under a hand that never stops there always is one, and the box
/// stood where the scrub began while the pictures went on under it.
///
/// 🚨A PICTURE COMING UP BUILDS AND PAINTS NOTHING: one does at every frame
/// a scrub goes to, and is the scene's alone ([_LayersByStand]). ⛔Not heard
/// by a builder: the canvas stands under a `LayoutBuilder`, which a rebuild
/// lays out again — the canvas's whole panel was painted for it, twice a
/// move (`TickLayer` has why).
class ShownWithThePicture extends SingleChildRenderObjectWidget {
  const ShownWithThePicture({super.key, required this.shown, super.child});

  /// Where the playhead stands, and for which of its stands the canvas's
  /// picture is up (`PlayheadCursors.shown`).
  final ValueListenable<StandShown> shown;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderShownWithThePicture(shown);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as RenderShownWithThePicture).shown = shown;
}

@visibleForTesting
class RenderShownWithThePicture extends RenderProxyBox {
  RenderShownWithThePicture(this._shown);

  ValueListenable<StandShown> get shown => _shown;
  ValueListenable<StandShown> _shown;
  set shown(ValueListenable<StandShown> shown) {
    final heard = attached ? _shown : null;
    _shown = shown;
    if (heard != null && rebindListener(heard, shown, _moved)) {
      _moved();
    }
  }

  /// Tells the layer, in a frame of the app's.
  void _moved() {
    (layer as _LayersByStand?)?.shown = _shown.value;
    owner?.requestVisualUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _shown.addListener(_moved);
  }

  @override
  void detach() {
    _shown.removeListener(_moved);
    super.detach();
  }

  /// How many stands it is kept as it was laid for.
  @visibleForTesting
  int get debugKept => (layer as _LayersByStand?)?._laid.length ?? 0;

  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({required OffsetLayer? oldLayer}) =>
      (oldLayer as _LayersByStand? ?? _LayersByStand(_shown.value))
        ..shown = _shown.value;
}

/// A layer laid afresh for each stand of the playhead's, and shown as it was
/// laid for the one whose picture is up ([StandShown.up]) — as it was shown
/// last where it was laid for none of it, and not at all before it was laid
/// for a frame that is up: what comes while a picture is on its way (the
/// row's box, as a run ends) comes with it.
class _LayersByStand extends OffsetLayer {
  _LayersByStand(this._shown);

  StandShown get shown => _shown;
  StandShown _shown;
  set shown(StandShown shown) {
    if (shown != _shown) {
      _shown = shown;
      markNeedsAddToScene();
    }
  }

  /// As it was laid for each stand that may still be shown, oldest first.
  final Map<Object, ui.OffsetEngineLayer> _laid = Map.identity();

  /// The stand it is shown for — null while it is shown for none.
  Object? _showing;

  @override
  void addToScene(ui.SceneBuilder builder) {
    final (:stands, :up) = _shown;
    if (identical(stands, up) || _laid.containsKey(up)) {
      _showing = up;
    }
    // One around them all, kept while nothing under it changes.
    engineLayer = builder.pushOffset(
      offset.dx,
      offset.dy,
      oldLayer: engineLayer as ui.OffsetEngineLayer?,
    );
    if (identical(_showing, stands)) {
      _lay(builder, stands);
    } else {
      // Laid where nothing of it is seen, for when its picture is up.
      builder.pushClipRect(Rect.zero);
      _lay(builder, stands);
      builder.pop();
      if (_laid[_showing] case final showing?) {
        builder.addRetained(showing);
      }
    }
    builder.pop();
    if (_showing != null) {
      while (!identical(_laid.keys.first, _showing)) {
        _laid.remove(_laid.keys.first)!.dispose();
      }
    }
  }

  void _lay(ui.SceneBuilder builder, Object stand) {
    final before = _laid[stand];
    if (before == null && _laid.isNotEmpty) {
      _partFromWhatIsLaid(this);
    }
    _laid[stand] = builder.pushOffset(0, 0, oldLayer: before);
    addChildrenToScene(builder);
    builder.pop();
    before?.dispose();
  }

  /// Has every layer under [layer] laid anew: one laid for a stand before
  /// is that stand's, in the same scene.
  static void _partFromWhatIsLaid(ContainerLayer layer) {
    for (var child = layer.firstChild; child != null;) {
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      child.engineLayer = null;
      if (child is ContainerLayer) {
        _partFromWhatIsLaid(child);
      }
      child = child.nextSibling;
    }
  }

  @override
  void dispose() {
    for (final ui.EngineLayer laid in _laid.values) {
      laid.dispose();
    }
    _laid.clear();
    super.dispose();
  }
}
