import 'dart:ui' show ClipOp;

import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/canvas/flip_hud_controller.dart';
import 'package:anicel/src/ui/canvas/flip_hud_model.dart';
import 'package:anicel/src/ui/canvas/flip_hud_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-769-Q3 (유저 2027-01-01): 「플립화면 ui 아주 맘에드는데 … 같은 텍스트는
/// 중복안되게 … 최대한 기존 ui에 가까운게 좋을지도?」 — the frames' strip and
/// the rows' stack laid across each other where you stand; the one the flip
/// goes along stays where it was.
void main() {
  FlipHudRow row(String name) => FlipHudRow(
    name: name,
    kind: LayerKind.animation,
    runs: [
      for (var cel = 0; cel < 5; cel += 1)
        FlipHudRun(startIndex: cel * 2, length: 2, label: '${cel + 1}'),
    ],
  );
  final snapshot = FlipHudSnapshot(
    rows: [for (final name in ['A', 'B', 'C', 'D', 'E']) row(name)],
    rowIndex: 2,
    frameIndex: 5,
    frameCount: 10,
  );

  FlipHudPainter painter(
    FlipHudAxis axis, {
    bool standing = false,
    bool fine = false,
    FlipHudStack? inside,
  }) =>
      FlipHudPainter(
        snapshot: snapshot.withInside(inside),
        axis: axis,
        fine: fine,
        colorScheme: const ColorScheme.dark(),
        baseTextStyle: const TextStyle(fontSize: 11),
        standing: standing,
      );

  /// Where each block's body stands, as painted: the box, and whether the
  /// strip along the frames has cut it out of the rows'.
  List<Rect> bodies(
    FlipHudAxis axis, {
    bool fine = false,
    FlipHudStack? inside,
  }) {
    final canvas = TestRecordingCanvas();
    painter(
      axis,
      fine: fine,
      inside: inside,
    ).paint(canvas, FlipHudMetrics.size);
    return [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawRRect)
          (call.invocation.positionalArguments[0] as RRect).outerRect,
    ];
  }

  int cutOut(FlipHudAxis axis) {
    final canvas = TestRecordingCanvas();
    painter(axis).paint(canvas, FlipHudMetrics.size);
    return [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #clipRect &&
            call.invocation.namedArguments[#clipOp] == ClipOp.difference)
          call,
    ].length;
  }

  test('🎯each strip stands in the cross where it stands alone', () {
    final cross = bodies(FlipHudAxis.either);
    final along = bodies(FlipHudAxis.frame);
    final down = bodies(FlipHudAxis.row);
    expect(along, hasLength(5));
    expect(down, hasLength(5));
    expect(cross, [...down, ...along]);

    final here = Rect.fromCenter(
      center: FlipHudMetrics.middle,
      width: FlipHudMetrics.blockSlotWidth,
      height: FlipHudMetrics.rowExtent,
    );
    for (final strip in [along, down]) {
      expect(strip.where(here.overlaps), hasLength(1), reason: 'met there');
    }
  });

  // 🗣️F-769 (유저 2027-01-01): 「위아래도 추가로 이너레이어이동만」.
  test('🎯with a finger more the layers inside the cel are down the rows\' '
      'strip, the one stood on where you stand — the row alone, where there '
      'are none', () {
    final rows = bodies(FlipHudAxis.row);
    final inside = (rows: [row('Layer 2'), row('Layer 1')], rowIndex: 1);
    expect(bodies(FlipHudAxis.row, inside: inside), rows);

    final middle = FlipHudMetrics.middle.dy;
    List<double> down(FlipHudStack? stack) => [
      for (final body in bodies(FlipHudAxis.row, fine: true, inside: stack))
        ((body.center.dy - middle) / FlipHudMetrics.rowExtent).roundToDouble(),
    ];
    expect(down(inside), [-1, 0]);
    expect(down(null), [0]);
  });

  test('where they cross, the frames\' strip alone is drawn: nothing — a '
      'name, a wash — is laid twice', () {
    expect(cutOut(FlipHudAxis.either), 1);
    expect(cutOut(FlipHudAxis.frame), 0);
    expect(cutOut(FlipHudAxis.row), 0);
  });

  test('an arrow stands at each end the flip can go to', () {
    for (final (axis, ends) in [
      (FlipHudAxis.either, 4),
      (FlipHudAxis.frame, 2),
      (FlipHudAxis.row, 2),
    ]) {
      final canvas = TestRecordingCanvas();
      painter(axis).paint(canvas, FlipHudMetrics.size);
      final arrows = [
        for (final call in canvas.invocations)
          if (call.invocation.memberName == #drawCircle)
            call.invocation.positionalArguments[0] as Offset,
      ];
      expect(arrows, hasLength(ends), reason: '$axis');
      const box = FlipHudMetrics.size;
      for (final at in arrows) {
        expect((Offset.zero & box).deflate(4).contains(at), isTrue);
        final strip = at.dy == FlipHudMetrics.middle.dy
            ? FlipHudMetrics.frameStrip
            : FlipHudMetrics.rowStrip;
        expect(strip.contains(at), isFalse, reason: 'past the last cell');
      }
    }
  });

  testWidgets('a flip that takes its way slides on from the cross', (
    tester,
  ) async {
    var frame = 5;
    final hud =
        FlipHudController(hapticTick: () {}, hapticsEnabled: () => false)
          ..bind(
            'the test',
            (_) => FlipHudSnapshot(
              rows: snapshot.rows,
              rowIndex: 2,
              frameIndex: frame,
              frameCount: 10,
            ),
          );
    addTearDown(hud.dispose);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: FlipHudOverlay(controller: hud))),
    );
    double shown() =>
        (tester
                    .widget<CustomPaint>(
                      find.descendant(
                        of: find.byKey(const ValueKey<String>('flip-hud')),
                        matching: find.byType(CustomPaint),
                      ),
                    )
                    .painter!
                as FlipHudPainter)
            .scrollCentre!
            .dx;
    void takes(FlipHudAxis axis) => hud.begin(
      axis: axis,
      anchor: const Offset(300, 400),
      fine: false,
    );
    takes(FlipHudAxis.either);
    await tester.pump();
    final from = shown();

    takes(FlipHudAxis.frame);
    frame = 7;
    hud.refresh();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(shown(), greaterThan(from));
    expect(shown(), lessThan(from + FlipHudMetrics.blockSlotWidth));
    await tester.pump(FlipHudMetrics.slide);
    expect(shown(), closeTo(from + FlipHudMetrics.blockSlotWidth, 1e-6));
    hud.end();
    await tester.pump(FlipHudController.holdAfterRelease);
    await tester.pump(FlipHudController.fadeOut);
  });

  group('pinned', () {
    const anchors = [
      Offset(30, 300),
      Offset(500, 400),
      Offset(700, 20),
      Offset(990, 690),
    ];
    for (final standing in [false, true]) {
      test('inside the panel, ${standing ? 'standing' : 'laid out'}', () {
        const bounds = Size(1000, 700);
        final box = standing
            ? FlipHudMetrics.size.flipped
            : FlipHudMetrics.size;
        for (final anchor in anchors) {
          final at = FlipHudMetrics.placementFor(
            anchor: anchor,
            standing: standing,
            bounds: bounds,
          );
          expect(
            (Offset.zero & bounds).contains(at) &&
                (Offset.zero & bounds).contains(
                  at + box.bottomRight(Offset.zero),
                ),
            isTrue,
            reason: '$anchor',
          );
        }
      });
    }

    for (final (how, standing, middle) in [
      ('laid out', false, FlipHudMetrics.middle),
      // As the sheet's stands: a quarter turned.
      (
        'standing',
        true,
        Offset(
          FlipHudMetrics.size.height - FlipHudMetrics.middle.dy,
          FlipHudMetrics.middle.dx,
        ),
      ),
    ]) {
      test('$how, its middle beside the hand and above it', () {
        for (final anchor in const [Offset(300, 600), Offset(700, 600)]) {
          final here =
              FlipHudMetrics.placementFor(
                anchor: anchor,
                standing: standing,
                bounds: const Size(1000, 700),
              ) +
              middle;
          expect(
            (here.dx - anchor.dx) * (anchor.dx > 500 ? -1 : 1),
            greaterThanOrEqualTo(FlipHudMetrics.sideOffset),
            reason: 'away from the nearer wall',
          );
          expect(
            here.dy + FlipHudMetrics.rowExtent / 2,
            closeTo(anchor.dy - FlipHudMetrics.lift, 1e-9),
          );
        }
      });
    }

    test('in a panel too narrow to have it beside the hand, above it', () {
      const anchor = Offset(230, 600);
      final at = FlipHudMetrics.placementFor(
        anchor: anchor,
        standing: false,
        bounds: const Size(420, 800),
      );
      expect(
        at.dy + FlipHudMetrics.size.height,
        lessThanOrEqualTo(anchor.dy - FlipHudMetrics.lift),
      );
    });
  });
}
