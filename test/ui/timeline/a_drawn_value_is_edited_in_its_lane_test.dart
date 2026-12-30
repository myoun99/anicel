import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/color_strip.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/drawn_value.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/tone_curve.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/ui/timeline/drawn_value_text.dart';
import 'package:anicel/src/ui/timeline/effect_lane_editing.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart';
import 'package:anicel/src/ui/widgets/color_strip_popup.dart';
import 'package:anicel/src/ui/widgets/pressure_curve_popup.dart';

/// A curve and a strip of colours as lanes: read and written as text, keyed
/// as any other value is, and drawn in the window their cell opens.
void main() {
  const id = EffectId('fx');
  final bent = ToneCurve(const [
    BrushCurvePoint(0, 0),
    BrushCurvePoint(0.25, 0.125),
    BrushCurvePoint(1, 1),
  ]);
  const strip = ColorStrip([
    (at: 0, color: 0xFF000000),
    (at: 0.5, color: 0xFFFF8000),
    (at: 1, color: 0xFFFFFFFF),
  ]);
  final curves = LayerEffect.defaults(id: id, kind: EffectKind.curves);
  final map = LayerEffect.defaults(id: id, kind: EffectKind.gradientMap);
  final onCurve = effectLaneId(id, 'redCurve');
  final onStrip = effectLaneId(id, 'mapGradient');

  group('as text', () {
    final curveSpec = curves.specOf('redCurve')!;
    final stripSpec = map.specOf('mapGradient')!;

    test('it is read back as it was written', () {
      expect(drawnValueText(bent), '0 0, 25 12.5, 100 100');
      expect(drawnValueOf(curveSpec, drawnValueText(bent)), bent);
      expect(drawnValueText(strip), '0 #000000, 50 #FF8000, 100 #FFFFFF');
      expect(drawnValueOf(stripSpec, drawnValueText(strip)), strip);
    });

    test('and tells a place to a hundred thousandth', () {
      expect(
        drawnValueText(
          ToneCurve(const [
            BrushCurvePoint(0, 0),
            BrushCurvePoint(1 / 3, 0.12344),
            BrushCurvePoint(1, 1),
          ]),
        ),
        '0 0, 33.333 12.344, 100 100',
      );
    });

    test('⛔what is no curve and no strip is none', () {
      for (final typed in const [
        '',
        '0 0',
        '0 0, 100',
        '0 0, 50 x, 100 100',
        '0 0, 100 101',
        '10 0, 100 100',
        '0 0, 60 10, 40 20, 100 100',
      ]) {
        expect(drawnValueOf(curveSpec, typed), isNull, reason: typed);
      }
      for (final typed in const [
        '0 #000000',
        '0 #000000, 50',
        '0 #000000, 50 red',
        '0 #000000, 120 #FFFFFF',
        '60 #000000, 50 #FFFFFF',
      ]) {
        expect(drawnValueOf(stripSpec, typed), isNull, reason: typed);
      }
    });
  });

  DrawnValue held(List<LayerEffect> chain, String laneId, int frame) {
    final lane = parseEffectLaneId(laneId)!.parameterId!;
    return drawnAt(
      chain.single,
      chain.single.specOf(lane)!,
      frame.toDouble(),
    );
  }

  test('🚨beside a row that goes by an expression: the number typed there is '
      'the number shown, and what is drawn is keyed as it is drawn', () {
    final howMuch = curves.parameterOf(effectOpacitySpec.id);
    final repository = ProjectRepository(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'p',
        createdAt: DateTime.utc(2026, 12, 30),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 't',
            cuts: [
              Cut(
                id: const CutId('c'),
                name: 'c',
                duration: 24,
                canvasSize: const CanvasSize(width: 200, height: 100),
                layers: [
                  Layer(
                    id: const LayerId('a'),
                    name: 'a',
                    frames: const [],
                    effects: [
                      curves.withParameter(
                        effectOpacitySpec.id,
                        howMuch.copyWith(
                          track: howMuch.track.withExpression(
                            ValueExpression('value / 2 + 10'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    final chain =
        repository.requireProject().tracks.first.cuts.first.layers.first
            .effects;
    List<LayerEffect> typed(
      List<LayerEffect> effects,
      String laneId,
      String input,
    ) => effectsWithLaneValueEdited(
      effects,
      laneId: laneId,
      frameIndex: 3,
      input: input,
      scaleLinked: true,
    )!;
    final both = typed(
      typed(chain, effectLaneId(id, effectOpacitySpec.id), '40'),
      onCurve,
      drawnValueText(bent),
    );
    final number = both.single.parameterOf(effectOpacitySpec.id);
    expect(number.track.keyAt(3)!.value, closeTo(60, 1e-9));
    expect(
      number.resolveAt(3, space: effectOpacitySpec.keySpace),
      closeTo(40, 1e-9),
    );
    expect(held(both, onCurve, 3), bent);
    // And the letter that says how a row goes on stands on numbers alone.
    final lanes = {
      for (final lane in effectPropertyLanes(both, isExpanded: (_) => true))
        lane.laneId: lane,
    };
    expect(
      lanes[effectLaneId(id, effectOpacitySpec.id)]!.motion?.expression?.text,
      'value / 2 + 10',
    );
    expect(lanes[onCurve]!.motion, isNull);
  });

  test('a key takes what shows there, a typed value is one, and a reset puts '
      'back the first', () {
    for (final (effect, lane, typed) in [
      (curves, onCurve, bent as DrawnValue),
      (map, onStrip, strip),
    ]) {
      final rests = held([effect], lane, 0);
      final keyed = effectsWithLaneKeyToggled(
        [effect],
        laneId: lane,
        frameIndex: 4,
      )!;
      expect(effectLaneKeyFrames(keyed, lane), {4});
      expect(held(keyed, lane, 4), rests);
      final set = effectsWithLaneValueEdited(
        keyed,
        laneId: lane,
        frameIndex: 8,
        input: drawnValueText(typed),
        scaleLinked: true,
      )!;
      expect(effectLaneKeyFrames(set, lane), {4, 8});
      expect(held(set, lane, 8), typed);
      expect(held(set, lane, 6), rests.towards(typed, 0.5));
      expect(
        effectsWithLaneValueEdited(
          set,
          laneId: lane,
          frameIndex: 8,
          input: 'nothing drawn',
          scaleLinked: true,
        ),
        isNull,
      );
      expect(
        effectLaneKeyFrames(
          effectsWithLaneKeyToggled(set, laneId: lane, frameIndex: 4)!,
          lane,
        ),
        {8},
      );
    }
  });

  group('in its window', () {
    final layer = Layer(id: const LayerId('a'), name: 'A', frames: const []);
    late List<String> shown;
    late List<String> written;

    Future<void> pump(
      WidgetTester tester,
      LayerEffect effect,
      String laneId,
    ) async {
      (shown, written) = ([], []);
      final lane = effectPropertyLanes(
        [effect],
        isExpanded: (_) => true,
      ).firstWhere((lane) => lane.laneId == laneId);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 40,
              child: TimelineLaneControlsRow(
                layer: layer,
                lane: lane,
                metrics: TimelineGridMetrics.defaults,
                laneEdit: PropertyLaneEditCallbacks(
                  onToggleKeyAt: (_, _, _) {},
                  onPreviewValue: (_, _, _, value) => shown.add(value),
                  onSetValue: (_, _, _, value) => written.add(value),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(
        find.byKey(ValueKey<String>('timeline-lane-drawn-a-$laneId')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a curve is pulled by a point through which it goes, shown as '
        'it is and written once', (tester) async {
      await pump(tester, curves, onCurve);
      final graph = find.byKey(const ValueKey<String>('tone-curve-graph'));
      expect(tester.widget<PressureCurveGraph>(graph).points, hasLength(2));
      final box = tester.getRect(graph);
      final hand = await tester.startGesture(
        box.topLeft + Offset(box.width / 4, box.height * 3 / 4),
      );
      await tester.pump();
      await hand.moveBy(Offset(0, -box.height / 4));
      await tester.pump();
      expect(written, isEmpty, reason: 'the hand is on it');
      final curveSpec = curves.specOf('redCurve')!;
      final last = drawnValueOf(curveSpec, shown.last)! as ToneCurve;
      expect(last.points, hasLength(3));
      expect(last.points[1].x, closeTo(0.25, 0.02));
      expect(last.points[1].y, closeTo(0.5, 0.03));
      await hand.up();
      await tester.pumpAndSettle();
      expect(written, [shown.last]);

      await tester.tap(find.byKey(const ValueKey<String>('tone-curve-reset')));
      await tester.pumpAndSettle();
      expect(written, hasLength(2));
      expect(drawnValueOf(curveSpec, written.last), ToneCurve.straight);
    });

    ColorStrip read(String text) =>
        drawnValueOf(map.specOf('mapGradient')!, text)! as ColorStrip;

    testWidgets('a strip takes a stop where it is pressed, moves it and lets '
        'it go off it', (tester) async {
      await pump(tester, map, onStrip);
      final bar = tester.getRect(
        find.byKey(const ValueKey<String>('color-strip-bar')),
      );
      Offset at(double along) =>
          Offset(bar.left + 8 + along * (bar.width - 16), bar.top + 8);

      final hand = await tester.startGesture(at(0.5));
      await tester.pump();
      await hand.moveBy(const Offset(1, 0));
      await tester.pump();
      expect(read(shown.last).stops, hasLength(3));
      final laid = read(shown.last).stops[1];
      expect(laid.at, closeTo(0.5, 0.01));
      expect(laid.color & 255, closeTo(128, 2), reason: 'the colour there');
      await hand.moveTo(at(0.75));
      await tester.pump();
      expect(read(shown.last).stops[1].at, closeTo(0.75, 0.01));
      expect(read(shown.last).stops[1].color, laid.color);
      expect(written, isEmpty);
      await hand.moveTo(at(0.75) + const Offset(0, 120));
      await tester.pump();
      expect(read(shown.last).stops, hasLength(2), reason: 'off it');
      await hand.moveTo(at(0.25));
      await tester.pump();
      expect(read(shown.last).stops[1].at, closeTo(0.25, 0.01));
      expect(read(shown.last).stops[1].color, laid.color, reason: 'and back');
      await hand.up();
      await tester.pumpAndSettle();
      expect(written, [shown.last]);
    });

    testWidgets('⛔the last two stops stay, each short of the other', (
      tester,
    ) async {
      await pump(tester, map, onStrip);
      final bar = tester.getRect(
        find.byKey(const ValueKey<String>('color-strip-bar')),
      );
      final marks = bar.bottom - 10;
      final hand = await tester.startGesture(Offset(bar.left + 8, marks));
      await tester.pump();
      await hand.moveTo(Offset(bar.right + 40, marks));
      await tester.pump();
      expect(read(shown.last).stops, const [
        (at: 1.0, color: 0xFF000000),
        (at: 1.0, color: 0xFFFFFFFF),
      ]);
      await hand.moveTo(Offset(bar.left + 8, marks + 200));
      await tester.pump();
      expect(read(shown.last).stops, hasLength(2));
      await hand.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a stop goes no farther than the ones beside it, and of two '
        'at one place the one after is taken', (tester) async {
      LayerEffect holding(ColorStrip strip) => effectsWithLaneValueEdited(
        [map],
        laneId: onStrip,
        frameIndex: 0,
        input: drawnValueText(strip),
        scaleLinked: true,
      )!.single;
      Future<ColorStrip> dragged(ColorStrip strip, double to) async {
        await pump(tester, holding(strip), onStrip);
        final bar = tester.getRect(
          find.byKey(const ValueKey<String>('color-strip-bar')),
        );
        Offset at(double along) =>
            Offset(bar.left + 8 + along * (bar.width - 16), bar.bottom - 10);
        final hand = await tester.startGesture(at(0.5));
        await tester.pump();
        await hand.moveTo(at(to));
        await tester.pump();
        await hand.up();
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(590, 590));
        await tester.pumpAndSettle();
        return read(written.last);
      }

      const four = ColorStrip([
        (at: 0, color: 0xFF000000),
        (at: 0.3, color: 0xFFFF0000),
        (at: 0.5, color: 0xFF00FF00),
        (at: 0.8, color: 0xFFFFFFFF),
      ]);
      expect((await dragged(four, 0.95)).stops[2].at, closeTo(0.8, 1e-5));
      expect((await dragged(four, 0.1)).stops[2].at, closeTo(0.3, 1e-5));
      const edged = ColorStrip([
        (at: 0, color: 0xFF000000),
        (at: 0.5, color: 0xFFFF0000),
        (at: 0.5, color: 0xFF00FF00),
        (at: 1, color: 0xFFFFFFFF),
      ]);
      final apart = (await dragged(edged, 0.7)).stops;
      expect(apart[1], (at: 0.5, color: 0xFFFF0000));
      expect(apart[2].at, closeTo(0.7, 0.01));
    });

    testWidgets('the stop stood on is given a place, and the reset the first '
        'strip', (tester) async {
      await pump(
        tester,
        effectsWithLaneValueEdited(
          [map],
          laneId: onStrip,
          frameIndex: 0,
          input: drawnValueText(strip),
          scaleLinked: true,
        )!.single,
        onStrip,
      );
      final reset = find.byKey(const ValueKey<String>('color-strip-reset'));
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(written.map(read), [map.specOf('mapGradient')!.restsDrawn]);
      expect(tester.widget<ShapeReset>(_shapeReset).onReset, isNull);
    });

    testWidgets('the cell wears what it holds', (tester) async {
      await pump(tester, map, onStrip);
      expect(
        tester.widget<ColorStripButton>(find.byType(ColorStripButton)).strip,
        map.specOf('mapGradient')!.restsDrawn,
      );
    });
  });
}

final _shapeReset = find.byType(ShapeReset);
