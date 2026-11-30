import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/ui/widgets/pressure_curve_popup.dart';

/// The curve editor's point insertion, the one law behind a press on the
/// graph and a removed point's return (the audit's clone scan, 2026-09-03).
/// A "no point inserted" mutant survived every test that mentions the
/// curve: none opened the popup and pressed the graph, so this does.
void main() {
  Future<BrushPressureCurve?> Function() openAndPress(WidgetTester tester) {
    BrushPressureCurve? committed;
    return () async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => ElevatedButton(
                  key: const ValueKey<String>('open-curve'),
                  onPressed: () => showPressureCurvePopup(
                    context,
                    target: BrushPressureTarget.size,
                    initialCurves: {
                      BrushInputSource.pressure: BrushPressureCurve.identity(),
                    },
                    onChanged: (bySource) =>
                        committed = bySource[BrushInputSource.pressure],
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('open-curve')));
      await tester.pumpAndSettle();
      final graph = find.byKey(const ValueKey<String>('pressure-curve-graph-pressure'));
      expect(graph, findsOneWidget, reason: '⛔the popup did not open');

      // A press in the middle of the graph is far from both endpoints, so
      // it adds a point there and starts dragging it.
      final gesture = await tester.startGesture(tester.getCenter(graph));
      await gesture.moveBy(const Offset(0, -12));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      return committed;
    };
  }

  // 🗣️유저 2026-11-24 (H79): 「평소엔 작다가(인식박스크기는 동일)
  // 호버되있거나 조작중에 인식박스크기만큼 커지도록 … 싹다적용」.
  testWidgets('🎯a point a mouse is over is drawn as big as it is taken, and '
      'off it, small again', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              height: 150,
              child: PressureCurveGraph(
                points: BrushPressureCurve.identity().points,
                enabled: true,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    final graph = find.byType(PressureCurveGraph);
    final paint = find.descendant(
      of: graph,
      matching: find.byType(CustomPaint),
    );
    // The last point, (1, 1), stands on the graph's top right.
    final corner = Offset(tester.getSize(graph).width, 0);
    final grown = _drawsRect(
      Rect.fromCenter(center: corner, width: 15, height: 15),
    );
    final origin = tester.getTopLeft(graph);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(graph));
    addTearDown(mouse.removePointer);
    await tester.pump();
    expect(paint, isNot(grown), reason: 'at rest');
    await mouse.moveTo(origin + corner + const Offset(-6, 6));
    await tester.pump();
    expect(paint, grown);
    await mouse.moveTo(tester.getCenter(graph));
    await tester.pump();
    expect(paint, isNot(grown));
  });

  testWidgets('a press on the graph between the endpoints ADDS a point', (
    tester,
  ) async {
    final committed = await openAndPress(tester)();
    expect(committed, isNotNull, reason: 'the editor commits on every edit');
    expect(
      committed!.points.length,
      3,
      reason: 'the identity curve has two endpoints; the press adds one',
    );
    expect(committed.points[1].x, closeTo(0.5, 0.1));
  });

  // A source that is off draws its curve dimmed and edits nothing: its graph
  // holds the press (it landed on a control) and offers it no drag. ↩️The
  // graph's detector was handed no recogniser while its source was off, and
  // no test said so until its grip became one box (2026-10-25).
  testWidgets('a press on the graph of a source that is OFF adds nothing', (
    tester,
  ) async {
    final commits = <Map<BrushInputSource, BrushPressureCurve?>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => ElevatedButton(
                key: const ValueKey<String>('open-curve'),
                onPressed: () => showPressureCurvePopup(
                  context,
                  target: BrushPressureTarget.size,
                  initialCurves: {
                    BrushInputSource.pressure: BrushPressureCurve.identity(),
                  },
                  onChanged: commits.add,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('open-curve')));
    await tester.pumpAndSettle();
    final graph = find.byKey(const ValueKey<String>('pressure-curve-graph-tilt'));
    expect(graph, findsOneWidget, reason: '⛔the popup shows no tilt graph');
    await tester.ensureVisible(graph);
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(tester.getCenter(graph));
    await gesture.moveBy(const Offset(0, -12));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(commits, isEmpty, reason: 'tilt is off: the press edits nothing');

    // Turned on, it is the curve it was — two endpoints, nothing added.
    await tester.tap(find.byKey(const ValueKey<String>('curve-source-tilt')));
    await tester.pumpAndSettle();
    expect(commits.last[BrushInputSource.tilt]?.points, hasLength(2));
  });
}

/// What paints a rect of [rect] among the rest — `paints..rect` reads only
/// the next rect drawn, and the mark the hand is on is not the first.
PaintPattern _drawsRect(Rect rect) => paints
  ..something(
    (method, arguments) => method == #drawRect && arguments.first == rect,
  );
