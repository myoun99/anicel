import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/brush/brush_bar_place.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';

/// Stands the brush's bar on the top strip, as a hand that carries it there
/// does — by default it stands on the canvas's left edge (I-34). For the
/// tests about the strip's own bars.
Future<void> standBrushValuesOnStrip(
  WidgetTester tester, {
  BrushBarPlace place = const BrushBarPlace.strip(),
}) async {
  tester
      .widget<EditorTopStrip>(find.byType(EditorTopStrip))
      .panelsMenu
      .brushBar
      .stand(place: place);
  await tester.pumpAndSettle();
}
