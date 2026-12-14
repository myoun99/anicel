import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';

/// The pixel [overlay] shows at ([x], [y]) on the row it draws, as
/// `0xRRGGBBAA` — 0 where it shows nothing: what a shape being dragged, or
/// a gradient being dragged across a range, is shown as before it lands.
Future<int> shownRgbaAt(
  WidgetTester tester,
  ActiveStrokeOverlayModel overlay,
  int x,
  int y,
) async {
  final side = overlay.tileSize;
  final picture = overlay.tileImages[TileCoord(x: x ~/ side, y: y ~/ side)];
  if (picture == null) {
    return 0;
  }
  final data = await tester.runAsync(
    () => picture.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  return data!.getUint32(((y % side) * side + x % side) * 4);
}

/// The alpha [overlay] shows at ([x], [y]) — 0 where it shows nothing.
Future<int> shownAlphaAt(
  WidgetTester tester,
  ActiveStrokeOverlayModel overlay,
  int x,
  int y,
) async => await shownRgbaAt(tester, overlay, x, y) & 0xFF;
