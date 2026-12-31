import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_correction.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/brush_stroke_dabs.dart';
import 'package:anicel/src/services/input/pen_readings.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/stroke_goes_on.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A stroke that runs on into another cel lays its dabs there as it goes
/// (F-756): each cel's brush steps by its own pixels, so another's can be
/// due where the cel under the hand has none.
void main() {
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    debugStrokeDabsLaid = null;
  });

  /// A pen down on a canvas whose stroke runs on into [other], by a brush that
  /// lays a dab every 20 pixels, moved on by the first 2; and every dab laid.
  Future<({TestGesture pen, List<BrushDab> laid})> drawsInto(
    WidgetTester tester,
    _Other other,
  ) async {
    final cel = BitmapSurface(
      canvasSize: const CanvasSize(width: 200, height: 40),
    );
    final laid = debugStrokeDabsLaid = <BrushDab>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: InteractiveBrushEditCanvasView(
              celNow: () => cel,
              layerId: const LayerId('layer'),
              pictureId: const PictureId.first(FrameId('frame')),
              inputSettings: () =>
                  BrushEditCanvasInputSettings(
                    size: 4,
                    spacing: 5,
                    correction: BrushCorrection.none,
                  ),
              goesOn: other,
              onSourceStrokeCommitted: (_) {},
            ),
          ),
        ),
      ),
    );
    final origin = tester.getTopLeft(
      find.byType(InteractiveBrushEditCanvasView),
    );
    final pen = await tester.startGesture(
      origin + const Offset(40, 20),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    await pen.moveBy(const Offset(2, 0));
    await tester.pump();
    await tester.pump();
    return (pen: pen, laid: laid);
  }

  testWidgets('🎯what waits on another cel is laid at the next frame, though '
      'the cel under the hand has nothing to lay', (tester) async {
    final other = _Other();
    final (:pen, :laid) = await drawsInto(tester, other);
    final (steps, dabs) = (other.steps, laid.length);
    expect(dabs, isPositive, reason: '⛔premise: the press is laid');

    other.waits = true;
    await pen.moveBy(const Offset(2, 0));
    await tester.pump();
    expect(laid, hasLength(dabs), reason: '⛔premise: none of its own');
    expect(other.steps, steps + 1);
    await pen.up();
    await tester.pumpAndSettle();
  });

  testWidgets('🎯a line shown further is shown at the next frame, though no '
      'dab of it is laid — and on every cel it runs on into', (tester) async {
    AppInput.settings.value = AppInput.settings.value.copyWith(
      curvesFastStrokes: true,
    );
    final other = _Other();
    final (:pen, :laid) = await drawsInto(tester, other);
    final (steps, dabs) = (other.steps, laid.length);
    final shownTo = other.shownTo!.position;

    await pen.moveBy(const Offset(2, 0));
    await tester.pump();
    expect(laid, hasLength(dabs), reason: '⛔premise: none of its own');
    expect(other.steps, steps + 1);
    expect(other.shownTo!.position.x, closeTo(shownTo.x + 2, 1e-6));
    await pen.up();
    await tester.pumpAndSettle();
  });
}

/// Another cel of the stroke's, told what waits on it.
final class _Other implements StrokeGoesOn {
  @override
  bool waits = false;

  /// How many steps laid what waited.
  int steps = 0;

  @override
  void lays() {
    steps += 1;
    waits = false;
  }

  @override
  void begins(BrushEditCanvasInputSettings stroke, StrokeOpening from) {}
  @override
  void presses(PenReadings readings, {double? directionDegrees}) {}
  @override
  void goesTo(PenPoint to) {}
  /// Where the line was last shown to.
  PenPoint? shownTo;

  @override
  void looksAhead(PenPoint? to) => shownTo = to;
  @override
  void lands() {}
  @override
  void ends() {}
}
