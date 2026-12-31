import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/landing_preview.dart';
import 'package:anicel/src/ui/canvas/text/cel_text_float.dart';

/// What is lifted off one box of a sheet floats over every box the hand
/// carries it across: each window's painter takes the floats beside its own
/// landing ([BitmapSurfacePainter.floats]).
void main() {
  LandingPreview standing(int left, int top) => CelTextLanding.standing(
    DirtyRegion(
      left: left,
      top: top,
      rightExclusive: left + 10,
      bottomExclusive: top + 4,
    ),
    const {},
    () => Uint8List(0),
  );

  final surface = BitmapSurface(
    canvasSize: const CanvasSize(width: 64, height: 64),
    tileSize: 64,
  );

  test('a float is drawn where its matrix puts it on the row', () {
    final preview = standing(20, 8);
    expect(
      floatRectOnTheRow((preview: preview, canvasToRow: null)),
      preview.drawnWorldRect,
    );
    expect(
      floatRectOnTheRow((
        preview: preview,
        canvasToRow: Matrix4.translationValues(-5, 3, 0)
          ..scaleByDouble(2, 2, 1, 1),
      )),
      const Rect.fromLTWH(35, 19, 20, 8),
    );
  });

  test('what floats beside is drawn over its own landing, in the order '
      'given, and a hand carrying it asks for a paint', () {
    final landing = ValueNotifier<LandingPreview?>(standing(0, 0));
    final floats = ValueNotifier<List<RowFloat>>(const []);
    addTearDown(landing.dispose);
    addTearDown(floats.dispose);
    final painter = BitmapSurfacePainter(
      surface: surface,
      landingPreview: landing,
      floats: floats,
    );
    var asked = 0;
    void ask() => asked += 1;
    painter.addListener(ask);
    addTearDown(() => painter.removeListener(ask));

    final (a, b) = (standing(10, 10), standing(30, 30));
    floats.value = [
      (preview: a, canvasToRow: null),
      (preview: b, canvasToRow: null),
    ];
    expect(asked, 1);
    expect(
      [for (final float in painter.floatsOver(null)) float.preview],
      [same(landing.value), same(a), same(b)],
    );
    floats.value = const [];
    expect(asked, 2);
    expect(painter.floatsOver(null), hasLength(1));
  });
}
