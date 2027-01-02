import 'package:anicel/src/ui/widgets/face_well.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/press_face.dart';
import 'package:anicel/src/ui/widgets/row_plate.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// What [box] paints over a sheet beyond it — an opaque ground of its own —
/// or takes off what is laid there, an opacity: a look laid on the sheet
/// keeps none its box is painted under. Null for neither.
String? coverOf(RenderObject box) => switch (box) {
  RenderPhysicalModel(:final color) when color.a == 1 => 'a physical model',
  RenderPhysicalShape(:final color) when color.a == 1 => 'a physical shape',
  RenderRowPlate(:final decoration?) when (decoration.color?.a ?? 0) == 1 =>
    'a row plate',
  RenderDecoratedBox(
    position: DecorationPosition.background,
    :final decoration,
  )
      when switch (decoration) {
        BoxDecoration(:final color?) => color.a == 1,
        ShapeDecoration(:final color?) => color.a == 1,
        _ => false,
      } =>
    'a decorated box',
  RenderOpacity() || RenderAnimatedOpacity() => 'an opacity',
  _ when box.runtimeType.toString() == '_RenderColoredBox' => 'a coloured box',
  _ => null,
};

/// The looks on the page that something covers ([coverOf]), and what does: of
/// every face on a sheet and every box that laid a look on one — a well
/// (`FaceWell`), a strip of them — none, by the sheet's law ([LiveSheet]).
///
/// 🔬Card a-timeline-rows-hover-is-hidden-under-its-plate (master 11-26):
/// every face in the timeline's rows laid its hover on the dock's sheet,
/// under its row's plate and the timeline's ground; and an outlined face
/// laid there whole (Q3 of card a-hover-in-a-capsule-or-a-dock-takes-the-
/// regions-image-again) vanished, edge and all.
Map<RenderBox, List<String>> hiddenLooks() {
  final laid = Set<RenderBox>.identity();
  for (final element in find.byWidgetPredicate((_) => true).evaluate()) {
    if (element.renderObject case final RenderBox face
        when face is PressFace && face.attached && face.debugLaysOnSheet) {
      laid.add(face);
    }
    if (element.widget is FaceWell || element.widget is SharedFace) {
      laid.addAll(LiveSheet.underOf(element)?.debugBoxes ?? const []);
    }
  }
  final hidden = <RenderBox, List<String>>{};
  for (final face in laid) {
    final covers = <String>[];
    var above = face.parent;
    while (above != null && above.runtimeType.toString() != '_RenderHost') {
      if (coverOf(above) case final what?) {
        covers.add(what);
      }
      above = above.parent;
    }
    if (above != null && covers.isNotEmpty) {
      hidden[face] = covers;
    }
  }
  return hidden;
}
