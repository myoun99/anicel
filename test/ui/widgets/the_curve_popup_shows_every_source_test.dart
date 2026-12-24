// THE SOURCE AXIS — the three things this round exists to make true.
//
// The .sut importer already builds tilt and speed curves off real Clip Studio
// brushes, and until this round nothing in the app could show one, let alone
// edit it: `BrushShape.withCurve` had zero production callers. So the pins are
// (1) all three sources are reachable, (2) editing one does not disturb the
// others, and (3) an imported ceiling survives being touched.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/theme/disabled_ink.dart';
import 'package:anicel/src/ui/widgets/boolean_dot.dart';
import 'package:anicel/src/ui/widgets/ellipsis_text.dart';
import 'package:anicel/src/ui/widgets/pressure_curve_popup.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

void main() {
  Map<BrushInputSource, BrushPressureCurve?>? committed;

  Future<void> open(
    WidgetTester tester,
    Map<BrushInputSource, BrushPressureCurve?> initial, {
    BrushPressureTarget target = BrushPressureTarget.opacity,
  }) async {
    committed = null;
    // A fresh tree: a popup the last open left standing goes with it.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => ElevatedButton(
                key: const ValueKey<String>('open-curve'),
                onPressed: () => showPressureCurvePopup(
                  context,
                  target: target,
                  initialCurves: initial,
                  onChanged: (bySource) => committed = bySource,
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
  }

  testWidgets('a hand the graph lost when its source went off holds nothing '
      'once the source is back', (tester) async {
    // Ten points, the most a graph takes: a press away from all of them
    // neither grabs one nor adds one.
    await open(tester, {
      BrushInputSource.pressure: BrushPressureCurve([
        for (var i = 0; i < 10; i += 1) BrushCurvePoint(i / 9, 0),
      ]),
    });
    final graph = tester.getRect(
      find.byKey(const ValueKey<String>('pressure-curve-graph-pressure')),
    );
    final name = find.byKey(const ValueKey<String>('curve-source-pressure'));
    final column = graph.left + graph.width * 5 / 9;

    // A hand holds the sixth point while another turns the source off and
    // on: the graph lets the first hand's drag go without its end.
    final hand = await tester.startGesture(Offset(column, graph.bottom - 2));
    await tester.pump();
    await hand.moveBy(const Offset(0, -10));
    await tester.pump();
    await tester.tap(name);
    await tester.pump();
    await tester.tap(name);
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();

    committed = null;
    final next = await tester.startGesture(Offset(column, graph.top + 2));
    await tester.pump();
    await next.moveBy(const Offset(0, 20));
    await tester.pump();
    await next.up();
    await tester.pumpAndSettle();
    expect(committed, isNull, reason: 'the press found nothing to hold');
  });

  testWidgets('🚨every source has its own row, always — none behind a tab', (
    tester,
  ) async {
    // ⛔A segmented selector was the obvious design and it is the wrong one:
    // it would hide an imported tilt curve behind a click, which is the gap
    // this round exists to close.
    await open(tester, const {});

    for (final source in BrushInputSource.values) {
      // 筆圧 and 傾き have a graph; 速度 and ランダム a tick and a 最小値
      // alone — Clip Studio's own window (F-456-Q3).
      const graphed = {BrushInputSource.pressure, BrushInputSource.tilt};
      expect(
        find.byKey(ValueKey<String>('pressure-curve-graph-${source.name}')),
        graphed.contains(source) ? findsOneWidget : findsNothing,
        reason: source.name,
      );
      expect(
        find.byKey(ValueKey<String>('curve-source-${source.name}')),
        findsOneWidget,
        reason: source.name,
      );
      expect(
        find.byKey(ValueKey<String>('curve-minimum-${source.name}')),
        findsOneWidget,
        reason: source.name,
      );
    }
    // ⛔And no master switch above them: one control answering three
    // questions is the thing the rows replaced.
    expect(
      find.byKey(const ValueKey<String>('pressure-curve-enable-switch')),
      findsNothing,
    );
  });

  testWidgets('🚨turning one source off does not resurrect another', (
    tester,
  ) async {
    // THE LOST UPDATE THIS ROUND WAS BUILT TO AVOID. `onChanged` closes over
    // the tool state as it was when the BUTTON was built, so a popup that
    // committed one source at a time would read that stale base once per
    // source: clearing tilt and then touching pressure would put tilt back.
    // Committing the whole target every time is what makes this pass.
    await open(tester, {
      BrushInputSource.pressure: BrushPressureCurve.identity(),
      BrushInputSource.tilt: BrushPressureCurve.linearFrom(0.4),
    });

    await tester.tap(find.byKey(const ValueKey<String>('curve-source-tilt')));
    await tester.pumpAndSettle();

    expect(committed, isNotNull);
    expect(committed![BrushInputSource.tilt], isNull);
    // ...and pressure came along in the same write, unchanged.
    expect(committed![BrushInputSource.pressure], BrushPressureCurve.identity());

    // Now touch PRESSURE. A stale base would hand tilt back here.
    await tester.tap(
      find.byKey(const ValueKey<String>('curve-reset-pressure')),
    );
    await tester.pumpAndSettle();
    expect(
      committed![BrushInputSource.tilt],
      isNull,
      reason: 'the second write read a stale base and undid the first',
    );
  });

  // 🗣️유저 2026-12-24 (the-response-curve-moves-into-the-brush-settings-Q1):
  // 「그림대로 — 꺼진 줄은 안 만져진다」. ↩️Every bar moved and every graph was
  // drawn with its grid, on or off: a user who had them all off dragged them
  // and took the pen's pressure for broken.
  testWidgets('🚨an input that is off says so — its ring empty, its bars and '
      'its graph out — and takes no hand till it is on', (tester) async {
    await open(tester, {
      BrushInputSource.pressure: BrushPressureCurve.identity(),
    }, target: BrushPressureTarget.size);
    FieldSlider bar(String name) => tester.widget<FieldSlider>(
      find.byKey(ValueKey<String>('curve-$name')),
    );
    BooleanDot ringOf(BrushInputSource source) => tester.widget<BooleanDot>(
      find.descendant(
        of: find.byKey(ValueKey<String>('curve-source-${source.name}')),
        matching: find.byType(BooleanDot),
      ),
    );
    PressureCurveGraph graphOf(BrushInputSource source) =>
        tester.widget<PressureCurveGraph>(
          find.byKey(ValueKey<String>('pressure-curve-graph-${source.name}')),
        );

    for (final source in BrushInputSource.values) {
      final on = source == BrushInputSource.pressure;
      expect(ringOf(source).value, on, reason: source.name);
      expect(
        ringOf(source).inPickOneGroup,
        isFalse,
        reason: 'each stands on its own',
      );
      expect(
        bar('minimum-${source.name}').onChanged,
        on ? isNotNull : isNull,
        reason: source.name,
      );
    }
    expect(bar('maximum-tilt').onChanged, isNull);
    expect(graphOf(BrushInputSource.pressure).enabled, isTrue);
    expect(graphOf(BrushInputSource.tilt).enabled, isFalse);

    // A hand on what is off changes nothing.
    for (final key in ['curve-minimum-speed', 'pressure-curve-graph-tilt']) {
      await tester.drag(
        find.byKey(ValueKey<String>(key)),
        const Offset(30, -20),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
    }
    expect(committed, isNull);

    await tester.tap(find.byKey(const ValueKey<String>('curve-source-tilt')));
    await tester.pumpAndSettle();
    expect(ringOf(BrushInputSource.tilt).value, isTrue);
    expect(bar('minimum-tilt').onChanged, isNotNull);
    expect(bar('maximum-tilt').onChanged, isNotNull);
    expect(graphOf(BrushInputSource.tilt).enabled, isTrue);
    expect(bar('minimum-speed').onChanged, isNull);
  });

  testWidgets('an input that is off has its graph empty and its words out',
      (tester) async {
    await open(tester, {
      BrushInputSource.pressure: BrushPressureCurve.identity(),
    });
    Finder graphOf(BrushInputSource source) => find.byKey(
      ValueKey<String>('pressure-curve-graph-${source.name}'),
    );
    Color? titleOf(BrushInputSource source) {
      final column = find
          .ancestor(of: graphOf(source), matching: find.byType(Column))
          .first;
      return tester
          .widget<EllipsisText>(
            find
                .descendant(of: column, matching: find.byType(EllipsisText))
                .first,
          )
          .style
          ?.color;
    }

    RenderObject drawn(BrushInputSource source) => tester.renderObject(
      find.descendant(of: graphOf(source), matching: find.byType(CustomPaint)),
    );
    expect(drawn(BrushInputSource.pressure), paints..line()..path());
    for (final mark in [#drawLine, #drawPath]) {
      expect(
        drawn(BrushInputSource.tilt),
        paintsExactlyCountTimes(mark, 0),
        reason: '$mark',
      );
    }
    expect(titleOf(BrushInputSource.pressure), AppColors.textDim);
    expect(
      titleOf(BrushInputSource.tilt),
      dimmedIfDisabled(AppColors.textDim, enabled: false),
    );
  });

  testWidgets('speed is reachable, and starts from nothing', (tester) async {
    await open(tester, const {});

    await tester.tap(find.byKey(const ValueKey<String>('curve-source-speed')));
    await tester.pumpAndSettle();

    expect(committed![BrushInputSource.speed], BrushPressureCurve.identity());
    // The other two stay absent — ON is per row.
    expect(committed![BrushInputSource.pressure], isNull);
    expect(committed![BrushInputSource.tilt], isNull);
  });

  testWidgets('🚨an imported ceiling survives a reset and a toggle', (
    tester,
  ) async {
    // `maximum` is Clip Studio's 最大値 and the graph physically cannot draw
    // it: the points live in the unit square and `evaluate` multiplies by the
    // ceiling afterwards. The editor used to rebuild the curve as
    // `BrushPressureCurve(points)` and drop it to 1.0 on every commit — a
    // dormant bug while only pressure was editable, because the importer only
    // ever puts a ceiling on TILT.
    await open(tester, {
      BrushInputSource.tilt: BrushPressureCurve(
        const [BrushCurvePoint(0.0, 0.25), BrushCurvePoint(1.0, 1.0)],
        maximum: 4.0,
      ),
    });

    await tester.tap(find.byKey(const ValueKey<String>('curve-reset-tilt')));
    await tester.pumpAndSettle();

    expect(committed![BrushInputSource.tilt]!.maximum, 4.0);
    expect(
      committed![BrushInputSource.tilt]!.points,
      BrushPressureCurve.identity().points,
      reason: 'reset restores the SHAPE, and only the shape',
    );
  });

  testWidgets('🚨a floor survives a reset — it is a slider, not the graph', (
    tester,
  ) async {
    // F-176-Q2: Clip Studio's 最小値 sits beside the graph, so the model
    // keeps it apart from the points; a reset that folded it back into them
    // would move the slider the user set. The line is bent, so the reset
    // has something to put back (F-583: out on a straight line).
    await open(tester, {
      BrushInputSource.pressure: BrushPressureCurve(
        const [
          BrushCurvePoint(0.0, 0.0),
          BrushCurvePoint(0.5, 0.8),
          BrushCurvePoint(1.0, 1.0),
        ],
        minimum: 0.48,
      ),
    });

    await tester.tap(
      find.byKey(const ValueKey<String>('curve-reset-pressure')),
    );
    await tester.pumpAndSettle();

    expect(committed![BrushInputSource.pressure]!.minimum, 0.48);
    expect(
      tester
          .widget<FieldSlider>(
            find.byKey(const ValueKey<String>('curve-minimum-pressure')),
          )
          .value,
      0.48,
    );
  });

  testWidgets('🚨傾き\'s 最大値 is a slider only where a setting can pass its '
      'base', (tester) async {
    const passes = {BrushPressureTarget.size, BrushPressureTarget.spacing};
    for (final target in BrushPressureTarget.values) {
      await open(tester, const {}, target: target);
      expect(
        find.byKey(const ValueKey<String>('curve-maximum-tilt')),
        passes.contains(target) ? findsOneWidget : findsNothing,
        reason: '${target.name}: a size and a spacing grow; an opacity '
            'cannot be 300% — a live control there does nothing',
      );
    }

    await open(tester, {
      BrushInputSource.tilt: BrushPressureCurve.linearFrom(1.0, maximum: 4.0),
    }, target: BrushPressureTarget.size);
    final maximum = find.byKey(const ValueKey<String>('curve-maximum-tilt'));
    expect(tester.widget<FieldSlider>(maximum).value, 4.0);

    tester.widget<FieldSlider>(maximum).onChanged!(5.0);
    await tester.pump();

    expect(committed![BrushInputSource.tilt]!.maximum, 5.0);
    expect(
      committed![BrushInputSource.tilt]!.minimum,
      1.0,
      reason: 'the ceiling moves alone',
    );
  });

  testWidgets('the popup is headed by the setting it drives, as its row '
      'names it', (tester) async {
    final names = {
      BrushPressureTarget.size: AppText.strings.brSize,
      BrushPressureTarget.opacity: AppText.strings.brOpacity,
      BrushPressureTarget.flow: AppText.strings.brFlow,
      BrushPressureTarget.hardness: AppText.strings.brHardness,
      BrushPressureTarget.roundness: AppText.strings.brRoundness,
      BrushPressureTarget.spacing: AppText.strings.brSpacing,
    };
    for (final MapEntry(key: target, value: name) in names.entries) {
      await open(tester, const {}, target: target);
      expect(
        find.text('$name — ${AppText.strings.brushDynamicsTitle}'),
        findsOneWidget,
        reason: target.name,
      );
    }
  });

  testWidgets('a point dragged to the right EDGE is not deleted', (
    tester,
  ) async {
    // 🚨The hit box and the painted box used to be two numbers: `_graphSize`
    // was the old popup width minus its padding, typed in by hand, while the
    // painter took whatever the column gave it. Widening the popup with that
    // arrangement would put the remove-slack boundary INSIDE the drawn strip,
    // so a middle point dragged to the right edge would vanish.
    await open(tester, {
      BrushInputSource.pressure: BrushPressureCurve(const [
        BrushCurvePoint(0.0, 0.0),
        BrushCurvePoint(0.5, 0.5),
        BrushCurvePoint(1.0, 1.0),
      ]),
    });

    final strip = find.byKey(
      const ValueKey<String>('pressure-curve-graph-pressure'),
    );
    final box = tester.getRect(strip);
    // Grab the middle point and drag it to just inside the right edge.
    final from = Offset(box.left + box.width * 0.5, box.top + box.height * 0.5);
    final gesture = await tester.startGesture(from);
    await gesture.moveTo(Offset(box.right - 2, box.center.dy));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      committed![BrushInputSource.pressure]!.points,
      hasLength(3),
      reason: 'the middle point was inside the strip and must survive',
    );
  });
}
