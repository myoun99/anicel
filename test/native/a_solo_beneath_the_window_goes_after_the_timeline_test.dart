import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/an_app_on_the_glass.dart';

/// 🚨★★★A CANVAS SEEN BENEATH THE WINDOW HANDS A SOLO'S PICTURE OVER AFTER
/// THE TIMELINE'S TOO, and stays beneath it — the app whole.
///
/// 🔬검증/서피스 2026-12-31 (card a-solos-composite-takes-the-most-of-it),
/// seen beneath the window: the rows up in their frame at none of 40 solos
/// on a heavy picture, at 40 of 40 on a light one.
void main() {
  opensTheEnginesScreens();

  testWidgets('🎯an eye shut and opened: put beneath once each, after the '
      'scene of the frame that shows the button', (tester) async {
    final app = await AppOnTheGlass.open(tester, beneath: true);
    await app.frames(12);
    expect(app.seesThrough, isTrue, reason: '⛔premise');
    final row = app.session.activeLayerId!;
    for (final said in ['shut', 'opened']) {
      final had = app.putBeneath;
      late int asTheSceneWasBuilt;
      app.session.layerSwitches.toggleLayerVisibility(row);
      // The first call after the frame: before the canvas's own.
      tester.binding.addPostFrameCallback(
        (_) => asTheSceneWasBuilt = app.putBeneath - had,
      );
      await app.frames(1);
      expect(
        (before: asTheSceneWasBuilt, all: app.putBeneath - had),
        (before: 0, all: 1),
        reason: said,
      );
      expect(app.seesThrough, isTrue, reason: said);
      await app.frames(4);
      expect(app.putBeneath - had, 1, reason: '$said, and at rest');
      expect(app.seesThrough, isTrue, reason: said);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('🚨on a canvas that has not gone beneath yet, a solo\'s picture '
      'the GPU is slow with is drawn once till it is up', (tester) async {
    final app = await AppOnTheGlass.open(tester, beneath: true);
    app.session.selectFrameIndex(1);
    await tester.pumpAndSettle();
    app.session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    await app.frames(12);
    app.session.selectFrameIndex(0);
    await app.frames(2);
    expect(app.seesThrough, isFalse, reason: '⛔premise');

    final through = Completer<void>();
    AppOnTheGlass.throughWithIt = through.future;
    AppOnTheGlass.framesDrawn = 0;
    app.session.layerSwitches.toggleLayerVisibility(
      app.session.activeLayerId!,
    );
    await app.frames(12);
    // The timeline's rows, and the canvas's picture.
    expect(AppOnTheGlass.framesDrawn, 1 + 1);

    AppOnTheGlass.throughWithIt = null;
    through.complete();
    await app.frames(12);
    expect(app.seesThrough, isTrue);
    expect(AppOnTheGlass.framesDrawn, 1 + 1 + 1, reason: 'and beneath');
    await tester.pumpAndSettle();
  });
}
