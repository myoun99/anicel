import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/ui/brush/guide_panels.dart';
import 'package:anicel/src/ui/canvas/guide_overlay.dart';
import 'package:anicel/src/ui/widgets/boolean_dot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3): 「못 불러온 항목만 빨간색/경고 아이콘 — fx 경고 UI 와 법 통일」. A
/// guide of a family this build has no word for keeps its row in the
/// library — its warning lit after its name, its ring turning nothing —
/// and stands on the canvas with no handle to grab.
void main() {
  final fisheye = DrawingGuide.fromJson({
    'id': {'value': 'g-fish'},
    'name': 'Fish-eye 1',
    'shape': {'kind': 'fisheye'},
    'visible': true,
  });
  final symmetry = DrawingGuide(
    id: const GuideId('g-sym'),
    name: 'Symmetry 1',
    shape: SymmetryShape(
      axis: GuideAxis(origin: CanvasPoint(x: 100, y: 100), angleDegrees: 90),
    ),
  );
  final guides = CutGuides(guides: [symmetry, fisheye]);

  Future<void> pumpLibrary(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: GuideLibraryList(
          guides: guides,
          canvasSize: const CanvasSize(width: 1920, height: 1080),
          selectedGuideId: null,
          onGuidesCommitted: (_) {},
          onGuidesPreview: (_) {},
          onGuideSelected: (_) {},
        ),
      ),
    ),
  );

  testWidgets('🎯its row stands in the library with its warning lit — a '
      'known family\'s beside it wears none', (tester) async {
    await pumpLibrary(tester);

    expect(find.byKey(const ValueKey('guide-row-g-fish')), findsOneWidget);
    final warning = tester.widget<Icon>(
      find.byKey(const ValueKey('guide-unread-g-fish')),
    );
    expect(warning.icon, Icons.warning_rounded);
    expect(
      warning.color,
      Theme.of(tester.element(find.byType(GuideLibraryList))).colorScheme.error,
    );
    expect(find.byKey(const ValueKey('guide-unread-g-sym')), findsNothing);
    Color? inkOf(String name) =>
        tester.widget<Text>(find.text(name)).style?.color;
    expect(inkOf('Fish-eye 1')?.a, closeTo(0.35, 0.01), reason: 'greyed');
    expect(inkOf('Symmetry 1'), isNull, reason: 'the list\'s own ink');
  });

  testWidgets('its ring turns nothing: it acts on no stroke', (tester) async {
    await pumpLibrary(tester);

    final ring = tester.widget<BooleanDotButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is BooleanDotButton &&
            widget.keyValue == 'guide-acting-g-fish',
      ),
    );
    expect(ring.onChanged, isNull);
  });

  test('🎯it has no handle on the canvas, and a drag naming it changes '
      'nothing', () {
    expect([
      for (final handle in guideHandles(guides)) handle.guideId,
    ], everyElement(const GuideId('g-sym')));
    expect(
      dragGuideHandle(
        guides,
        GuideHandle(
          guideId: const GuideId('g-fish'),
          kind: GuideHandleKind.origin,
          position: CanvasPoint(x: 0, y: 0),
        ),
        CanvasPoint(x: 5, y: 5),
      ),
      guides,
    );
  });
}
