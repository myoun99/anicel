import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/ground_ink_writing.dart';

/// H38 again (유저 2026-09-11): 「뒤 색에 따라 하양/검정 바꾸는거 … 그거대로
/// 하자 … 슬라이더 공용 텍스트ui 그대로 재사용」 — the one writing whose ink
/// follows the ground under it.
void main() {
  const white = Color(0xFFFFFFFF);
  const black = Color(0xFF000000);

  group('runs', () {
    test('a bar with a fill: track, fill, track', () {
      expect(
        groundInkRunsForFill(
          near: 0.25,
          far: 0.5,
          onFill: black,
          onTrack: white,
        ),
        [(end: 0.25, ink: white), (end: 0.5, ink: black), (end: 1.0, ink: white)],
      );
    });

    test('a fill from the start has no track before it, and a full one none '
        'after it', () {
      expect(
        groundInkRunsForFill(near: 0, far: 1, onFill: black, onTrack: white),
        [(end: 1.0, ink: black)],
      );
    });

    test('🚨an EMPTY bar is all track — 「뒤가 비어있으면」', () {
      expect(
        groundInkRunsForFill(near: 0, far: 0, onFill: black, onTrack: white),
        [(end: 1.0, ink: white)],
      );
    });
  });

  // 🔬Glyphs in a shader part between a still region's image and the same
  // writing live, on the Surface (card a-live-dock-frame-costs-a-whole-draw,
  // 2026-12-19); a plain colour agrees. The VM's own engine draws both alike,
  // so what is held here is that no writing is handed a shader.
  for (final (ground, runs, inks)
      in <(String, List<GroundInkRun>, List<Color>)>[
    ('one ink', [(end: 1.0, ink: white)], [white]),
    (
      'two',
      [(end: 0.5, ink: white), (end: 1.0, ink: black)],
      [white, black],
    ),
    (
      'a fill in the middle',
      [(end: 0.2, ink: white), (end: 0.6, ink: black), (end: 1.0, ink: white)],
      [white, black, white],
    ),
    (
      'two levels of one ink side by side',
      [(end: 0.2, ink: white), (end: 0.6, ink: white), (end: 1.0, ink: black)],
      [white, black],
    ),
  ]) {
    testWidgets('the writing is set in plain colours, once for each stretch '
        'the ink changes over — $ground', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: GroundInkWriting(
            runs: runs,
            builder: (context, ink) => Text('word', style: ink),
          ),
        ),
      );

      final styles = [
        for (final text in tester.widgetList<Text>(
          find.text('word', skipOffstage: false),
        ))
          text.style!,
      ];
      expect([for (final style in styles) style.foreground], everyElement(isNull));
      expect([for (final style in styles) style.color], inks);
    });
  }

  testWidgets('whatever the inks, the writing is read and found once', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GroundInkWriting(
          runs: const [
            (end: 0.2, ink: white),
            (end: 0.6, ink: black),
            (end: 1.0, ink: white),
          ],
          builder: (context, ink) => Text('word', style: ink),
        ),
      ),
    );

    expect(find.text('word'), findsOneWidget);
    expect(find.bySemanticsLabel('word'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('🚨the ink changes PART WAY THROUGH the writing, where the '
      'ground changes — measured in pixels, off the layer\'s origin', (
    tester,
  ) async {
    // The writing sits 50 px into its layer on purpose: a boundary read in
    // the LAYER's coordinates would split the ink at 100 of the layer —
    // 50 into the writing — instead of halfway through it.
    final boundary = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: boundary,
            child: ColoredBox(
              color: const Color(0xFF808080),
              child: Padding(
                padding: const EdgeInsets.only(left: 50),
                child: SizedBox(
                  width: 200,
                  height: 20,
                  child: GroundInkWriting(
                    runs: const [(end: 0.5, ink: white), (end: 1.0, ink: black)],
                    builder: (context, ink) => Text(
                      'XXXXXXXXXX',
                      style: const TextStyle(fontSize: 20, height: 1).merge(ink),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = (await tester.runAsync(() async {
      final image = await render.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final width = image.width;
      image.dispose();
      return (data!, width);
    }))!;
    int redAt(int x, int y) => bytes.$1.getUint8((y * bytes.$2 + x) * 4);

    expect(redAt(50 + 75, 10), greaterThan(200), reason: 'the left half: white');
    expect(redAt(50 + 125, 10), lessThan(50), reason: 'the right half: black');
  });

  group('a change of shape stays inside the writing (2026-09-26)', () {
    // A bar whose fill crossed into or out of its words sets its writing
    // once more or once less — children that come and go, which used to be
    // laid out again all the way up to the row's first relayout boundary (on
    // a brush pick: the whole tool settings column, and its semantics).
    testWidgets('a ground that starts or stops changing lays out nothing '
        'above the writing', (tester) async {
      var layouts = 0;
      // The bar's shape: a fixed-height box under a row whose height is not
      // fixed — so nothing between the counter and the writing is a
      // relayout boundary but the writing's own box.
      Widget bar(List<GroundInkRun> runs) => Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: _LayoutCounter(
              onLayout: () => layouts += 1,
              child: SizedBox(
                height: 20,
                child: GroundInkWriting(
                  runs: runs,
                  builder: (context, ink) => Text('word', style: ink),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(bar(const [(end: 1.0, ink: white)]));
      final before = layouts;

      await tester.pumpWidget(
        bar(const [(end: 0.5, ink: white), (end: 1.0, ink: black)]),
      );
      expect(
        find.text('word', skipOffstage: false),
        findsNWidgets(2),
        reason: 'fixture: the ground now changes under the writing',
      );
      await tester.pumpWidget(bar(const [(end: 1.0, ink: black)]));
      expect(tester.widget<Text>(find.text('word')).style?.color, black);

      expect(layouts, before);
    });

    testWidgets('a rebuild that changes nothing repaints nothing — a dock '
        'keeps its still image', (tester) async {
      var paints = 0;
      Widget bar() => Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            child: _PaintCounter(
              onPaint: () => paints += 1,
              child: SizedBox(
                width: 200,
                height: 20,
                child: GroundInkWriting(
                  runs: const [(end: 1.0, ink: white)],
                  builder: (context, ink) => Text('word', style: ink),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(bar());
      final before = paints;

      await tester.pumpWidget(bar());

      expect(
        paints,
        before,
        reason: 'the same ink over the same words is the same picture',
      );
    });

    testWidgets('a ground that only moves under the writing lays out '
        'nothing, and is painted where it moved to', (tester) async {
      var layouts = 0;
      final boundary = GlobalKey();
      Widget bar(double end) => Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: 200,
              height: 20,
              child: GroundInkWriting(
                runs: [(end: end, ink: white), (end: 1.0, ink: black)],
                builder: (context, ink) => _LayoutCounter(
                  onLayout: () => layouts += 1,
                  child: Text(
                    'XXXXXXXXXX',
                    style: const TextStyle(fontSize: 20, height: 1).merge(ink),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Future<int> redAt(int x) async => (await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(boundary))
            .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final width = image.width;
        image.dispose();
        return data!.getUint8((10 * width + x) * 4);
      }))!;
      await tester.pumpWidget(bar(0.25));
      expect(await redAt(75), lessThan(50), reason: '⛔premise');
      final before = layouts;

      await tester.pumpWidget(bar(0.75));

      expect(layouts, before);
      expect(await redAt(75), greaterThan(200));
      expect(await redAt(175), lessThan(50));

      // Nor the box the writing stands in: last, for a frame stopped here is
      // a frame not drawn.
      await tester.pumpWidget(bar(0.5), phase: EnginePhase.build);
      final box = tester.renderObject(find.byType(GroundInkWriting));
      expect(box.debugNeedsPaint, isTrue, reason: '⛔premise: it moved');
      expect(box.debugNeedsLayout, isFalse);
    });
  });
}

/// Counts the layouts of what sits between its parent and the writing.
class _LayoutCounter extends SingleChildRenderObjectWidget {
  const _LayoutCounter({required this.onLayout, required super.child});

  final VoidCallback onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLayoutCounter(onLayout);
}

class _RenderLayoutCounter extends RenderProxyBox {
  _RenderLayoutCounter(this.onLayout);

  final VoidCallback onLayout;

  @override
  void performLayout() {
    onLayout();
    super.performLayout();
  }
}

/// Counts the paints of what sits between the boundary and the writing.
class _PaintCounter extends SingleChildRenderObjectWidget {
  const _PaintCounter({required this.onPaint, required super.child});

  final VoidCallback onPaint;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaintCounter(onPaint);
}

class _RenderPaintCounter extends RenderProxyBox {
  _RenderPaintCounter(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    onPaint();
    super.paint(context, offset);
  }
}
