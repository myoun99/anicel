import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/superellipse_clip.dart';

/// What this clip has to keep is not how it looks — it is that a pointer
/// in a corner the shape CUT AWAY misses whatever is behind it.
///
/// That is the documented reason `AppShapes` bans the stock
/// `ClipRSuperellipse` widget, whose `hitTest` asks only
/// `outerRect.contains`: a floating panel drawn with it swallows strokes
/// in a square of empty canvas at each corner. Swapping `ClipPath` for
/// the engine's superellipse op is only allowed because this asks
/// `RSuperellipse.contains` instead, and these tests are what says so.
///
/// [SuperellipseHit] is the same shape to a pointer, clipping nothing —
/// what a still region holds is not clipped (Q10).
void main() {
  const radius = 24.0;
  const size = Size(200, 200);

  for (final (name, stand) in [
    (
      'SuperellipseClip',
      (Widget child) =>
          SuperellipseClip(shape: AppShapes.container(radius), child: child),
    ),
    (
      'SuperellipseHit',
      (Widget child) =>
          SuperellipseHit(shape: AppShapes.container(radius), child: child),
    ),
  ]) {
    Future<bool> tapLands(WidgetTester tester, Offset at) async {
      var landed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: stand(
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => landed = true,
                  child: const ColoredBox(color: Color(0xFF224466)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tapAt(at);
      await tester.pump();
      return landed;
    }

    group(name, () {
      testWidgets('the middle is hittable', (tester) async {
        expect(await tapLands(tester, const Offset(100, 100)), isTrue);
      });

      testWidgets('a cut corner is NOT hittable', (tester) async {
        // The extreme corner of the bounding box. A 24px superellipse
        // corner is well inside it, so this point is outside the
        // silhouette — and the stock ClipRSuperellipse widget would have
        // swallowed the tap here, which is exactly the bug this app banned
        // it for.
        expect(
          await tapLands(tester, const Offset(1, 1)),
          isFalse,
          reason: 'the corner it visibly cut away must not eat pointers',
        );
        expect(await tapLands(tester, const Offset(199, 1)), isFalse);
        expect(await tapLands(tester, const Offset(1, 199)), isFalse);
        expect(await tapLands(tester, const Offset(199, 199)), isFalse);
      });

      testWidgets('a point just inside the silhouette still hits', (
        tester,
      ) async {
        // Along the flat of an edge, clear of the corner run.
        expect(await tapLands(tester, const Offset(100, 2)), isTrue);
        expect(await tapLands(tester, const Offset(2, 100)), isTrue);
      });
    });
  }

  // dart:ui's RSuperellipse.contains says "out" for every point of this
  // box under the bottom dock's shape (two 14px corners on top) — an
  // iPhone's dock at 70% (12-03), where the timeline then took no pointer.
  testWidgets('a box the engine misjudges is still hittable in its middle', (
    tester,
  ) async {
    const dock = Size(533.33333333333337, 616.95238095238074);
    final shape = AppShapes.containerRadius(
      // The corner the dock wore then: which boxes the engine misjudges
      // depends on it.
      const BorderRadius.vertical(top: Radius.circular(14)),
    );
    expect(
      shape.borderRadius
          .resolve(TextDirection.ltr)
          .toRSuperellipse(Offset.zero & dock)
          .contains(const Offset(317, 77.5)),
      isFalse,
      reason: 'the premise: the engine misjudges this box',
    );
    tester.view
      ..physicalSize = const Size(800, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Offset? landed;
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: dock,
            child: SuperellipseClip(
              shape: shape,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) => landed = details.localPosition,
                child: const ColoredBox(color: Color(0xFF224466)),
              ),
            ),
          ),
        ),
      ),
    );
    Future<Offset?> tap(Offset at) async {
      landed = null;
      await tester.tapAt(at);
      await tester.pump();
      return landed;
    }

    // Where the timeline's eyes stood, its middle, and a square corner.
    for (final at in const [
      Offset(317, 77.5),
      Offset(266, 308),
      Offset(5, 612),
    ]) {
      expect(await tap(at), at, reason: 'a tap at $at lands');
    }
    expect(
      await tap(const Offset(1, 1)),
      isNull,
      reason: 'its cut corner still takes none',
    );
  });

  // 서피스 캔버스 베이스 (12-04): 「the box, away from the corners」 took a
  // pen on a grip's edge — a corner's run reaches further than a guess.
  testWidgets('where the engine judges a box, its answer stands — even on '
      'an edge ten from a 4.5 corner', (tester) async {
    const grip = Size(16, 80);
    final shape = AppShapes.container(4.5);
    final engine = shape.borderRadius
        .resolve(TextDirection.ltr)
        .toRSuperellipse(Offset.zero & grip);
    expect(
      engine.contains(const Offset(0, 70)),
      isFalse,
      reason: 'the premise: the engine says out there',
    );
    expect(
      engine.contains(grip.center(Offset.zero)),
      isTrue,
      reason: 'and it judges this box',
    );
    Offset? landed;
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: grip,
            child: SuperellipseClip(
              shape: shape,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) => landed = details.localPosition,
                child: const ColoredBox(color: Color(0xFF224466)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(0, 70));
    await tester.pump();
    expect(landed, isNull, reason: 'out where the engine says out');
    await tester.tapAt(const Offset(8, 40));
    await tester.pump();
    expect(landed, const Offset(8, 40), reason: 'its middle still takes it');
  });

  testWidgets('a SuperellipseHit clips nothing — what it holds paints as it '
      'lies', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: SuperellipseHit(
              shape: AppShapes.container(radius),
              child: const ColoredBox(color: Color(0xFF224466)),
            ),
          ),
        ),
      ),
    );
    final hit = tester.renderObject(find.byType(SuperellipseHit));
    expect(hit, paintsExactlyCountTimes(#clipRSuperellipse, 0));
    expect(hit, paintsExactlyCountTimes(#clipPath, 0));
    expect(hit, paints..rect(rect: Offset.zero & size));
    expect(
      tester.layers.whereType<ClipRSuperellipseLayer>(),
      isEmpty,
      reason: 'nor as a layer',
    );
  });

  testWidgets('a SuperellipseClip clips what it holds to its shape', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: SuperellipseClip(
              shape: AppShapes.container(radius),
              child: const ColoredBox(color: Color(0xFF224466)),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.renderObject(find.byType(SuperellipseClip)),
      paintsExactlyCountTimes(#clipRSuperellipse, 1),
    );
  });

  testWidgets('it paints, and survives a resize and a radius change', (
    tester,
  ) async {
    Widget at(double extent, double r) => MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: extent,
          height: extent,
          child: SuperellipseClip(
            shape: AppShapes.container(r),
            child: const ColoredBox(color: Color(0xFF224466)),
          ),
        ),
      ),
    );

    await tester.pumpWidget(at(200, 24));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(at(320, 24));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(at(320, 8));
    final render = tester.renderObject<RenderSuperellipseClip>(
      find.byType(SuperellipseClip),
    );
    expect(render.borderRadius, BorderRadius.circular(8));
  });
}
