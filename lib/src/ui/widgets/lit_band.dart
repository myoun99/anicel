import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../theme/app_theme.dart' show AppColors;
import 'live_sheet.dart';

/// What a hand does with a grip, told to the bands that show it
/// ([LitBand]): the grip's hover under a pointer, the accent while it is
/// dragged, nothing at rest.
class GripLight extends ChangeNotifier {
  bool _hovered = false;
  bool get hovered => _hovered;
  set hovered(bool value) {
    if (value != _hovered) {
      _hovered = value;
      notifyListeners();
    }
  }

  bool _dragging = false;
  bool get dragging => _dragging;
  set dragging(bool value) {
    if (value != _dragging) {
      _dragging = value;
      notifyListeners();
    }
  }

  Color? get ink => _dragging
      ? AppColors.accent
      : _hovered
      ? AppColors.gripHover
      : null;
}

/// THE BAND A GRIP LIGHTS over all of its box ([GripLight]). Where a sheet
/// is ([LiveSheet]) it is laid over what stands on it, so a pointer onto an
/// edge inside a dock leaves the dock's image be; where none is, it is
/// painted in place.
///
/// 🚨THE BAND HEARS THE HAND, no widget is built for it: a rebuild under a
/// [LayoutBuilder] lays that builder out again, and it paints all it holds —
/// the timeline's whole grid, for the edge inside it.
///
/// ↩️A [ColoredBox] its grip built again, clear at rest: 🔬a pointer that
/// crossed the edge between the timeline's names and its frames took the
/// whole dock's image twice, and the frames between were drawn without one
/// (`a_pointer_over_any_control_takes_no_image_test`, 2027-01-02).
class LitBand extends LeafRenderObjectWidget {
  const LitBand({super.key, required this.light});

  final GripLight light;

  @override
  RenderLitBand createRenderObject(BuildContext context) =>
      RenderLitBand(light)..wear(LiveSheet.overOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderLitBand renderObject) {
    renderObject
      ..light = light
      ..wear(LiveSheet.overOf(context));
  }
}

/// The box of a [LitBand].
class RenderLitBand extends RenderBox {
  RenderLitBand(this._light);

  GripLight _light;
  GripLight get light => _light;
  set light(GripLight value) {
    if (identical(value, _light)) {
      return;
    }
    if (attached) {
      _light.removeListener(_laid.turned);
      value.addListener(_laid.turned);
    }
    _light = value;
    _laid.turned();
  }

  late final LaidLook<Color> _laid = LaidLook<Color>(
    this,
    () => _light.ink,
    (canvas, offset, lit) =>
        canvas.drawRect(offset & size, Paint()..color = lit),
  );

  void wear(LiveLooks? looks) => _laid.wear(looks);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _light.addListener(_laid.turned);
    _laid.attached();
  }

  @override
  void detach() {
    _light.removeListener(_laid.turned);
    _laid.detached();
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) =>
      _laid.paint(context.canvas, offset);
}
