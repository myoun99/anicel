import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/stroke_in_flight.dart';
import '../../helpers/blank_cel.dart';

/// 🗣️유저 2026-12-12 (the-first-touch-strokes-after-turning-on-touch-
/// drawing-vanish-midway-on-the-ipad-Q1): 「남긴다 — 거둬 간 자리까지 그린
/// 획을 그대로 착지」.
///
/// The OS takes a touch back — a palm, a pen come near, a system gesture —
/// and the line drawn so far lands where it got to, as a lift lands it. A
/// finger's dot still inside its commit slop may be the first half of a
/// pinch, and lands nothing, as for a second finger.
void main() {
  final strokeLive = <bool>[];
  var commits = 0;

  setUp(() {
    strokeLive.clear();
    commits = 0;
  });

  Widget view() => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: InteractiveBrushEditCanvasView(
          celNow: blankCel(
            const CanvasSize(width: 64, height: 64),
            tileSize: 128,
          ),
          layerId: const LayerId('layer-a'),
          pictureId: const PictureId.first(FrameId('frame-a')),
          inputSettings: () => BrushEditCanvasInputSettings.defaults,
          onActiveStrokeChanged: (stroke) =>
              strokeLive.add(stroke != StrokeInFlight.none),
          onSourceStrokeCommitted: (_) => commits += 1,
        ),
      ),
    ),
  );

  const slop = InteractiveBrushEditCanvasView.kTouchStrokeCommitSlop;

  void fingersDraw() {
    final input = AppInput.settings.value;
    addTearDown(() => AppInput.settings.value = input);
    AppInput.settings.value = input.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.draw,
    );
  }

  /// A press of [kind] on the canvas, drawn [by] — still down.
  Future<TestGesture> drawn(
    WidgetTester tester,
    PointerDeviceKind kind,
    Offset by,
  ) async {
    final gesture = await tester.startGesture(
      tester.getTopLeft(find.byType(InteractiveBrushEditCanvasView)) +
          const Offset(8, 8),
      kind: kind,
    );
    await tester.pump();
    await gesture.moveBy(by);
    await tester.pump();
    expect(strokeLive, [true], reason: '⛔premise: the stroke is in flight');
    return gesture;
  }

  testWidgets('a pen\'s line the OS takes back lands, and the next press '
      'draws', (tester) async {
    await tester.pumpWidget(view());
    final pen = await drawn(
      tester,
      PointerDeviceKind.stylus,
      const Offset(30, 20),
    );

    await pen.cancel();
    await tester.pump();

    expect(strokeLive, [true, false]);
    expect(commits, 1, reason: 'the line lands where it got to');

    strokeLive.clear();
    final next = await drawn(
      tester,
      PointerDeviceKind.stylus,
      const Offset(20, 0),
    );
    await next.up();
    await tester.pump();
    expect(commits, 2, reason: 'the view let go of the pointer');
  });

  testWidgets('a finger\'s committed line the OS takes back lands, and the '
      'finger leaves the census', (tester) async {
    fingersDraw();
    await tester.pumpWidget(view());
    final finger = await drawn(
      tester,
      PointerDeviceKind.touch,
      const Offset(slop + 12, 0),
    );

    await finger.cancel();
    await tester.pump();

    expect(strokeLive, [true, false]);
    expect(commits, 1, reason: 'past its slop the line is the user\'s');
    expect(CanvasTouchContacts.count, 0);
  });

  testWidgets('⛔a finger\'s dot inside its slop the OS takes back lands '
      'nothing', (tester) async {
    fingersDraw();
    await tester.pumpWidget(view());
    final finger = await drawn(
      tester,
      PointerDeviceKind.touch,
      const Offset(6, 0),
    );

    await finger.cancel();
    await tester.pump();

    expect(strokeLive, [true, false], reason: 'it ends all the same');
    expect(commits, 0, reason: 'the first half of a pinch draws nothing');
    expect(CanvasTouchContacts.count, 0);
  });
}
