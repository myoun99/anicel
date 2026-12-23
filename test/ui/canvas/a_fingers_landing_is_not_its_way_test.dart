import 'dart:math' as math;

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_tip_rotation_mode.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/services/bezier_laying.dart';
import 'package:anicel/src/services/brush_stroke_dynamics.dart';
import 'package:anicel/src/services/stroke_opening_arc.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_pen_on_the_canvas.dart';
import '../../helpers/iphone_finger_openings.dart';
import '../brush_canvas_test_helpers.dart';

/// 🔬F-611 (iPhone): the first 33 ms or so of what UIKit gives of a finger are
/// its LANDING and not the hand's way — nothing at all for 21–29 ms (builds
/// 1093 · 1105), samples in a straight run (1109), a hook 10 px deep (1114).
/// The line goes from the press to the first sample past them along one arc
/// ([openingArc]), and past that every sample is taken as it is.
/// 🗣️F-611-Q1 (유저 2026-12-03) 「첫 토막만 곡선으로 메운다」 · F-611-Q2
/// 「아이폰·아이패드 손가락만」 · 12-23 「획 첫부분 직선 아직도있음」.
void main() {
  setUp(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });
  tearDown(() {
    InputInspector.reset();
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    debugDefaultTargetPlatformOverride = null;
  });

  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  /// What an iPhone's finger going along [hand] leaves, a sample every 240th
  /// of a second where [times] say no other.
  Future<({List<BrushDab> beforeLift, List<BrushDab> committed})> fingerAlong(
    WidgetTester tester,
    List<Offset> hand, {
    List<Duration>? times,
    CanvasSize canvas = IphoneOpening.canvas,
  }) => drawWithPen(
    tester,
    hand,
    stabilization: null,
    kind: PointerDeviceKind.touch,
    times: times ?? [for (var at = 0; at < hand.length; at += 1) _sample(at)],
    canvas: canvas,
  );

  group('the strokes the user photographed', () {
    for (final opening in IphoneOpening.all) {
      testWidgets(
        '${opening.build}: opens round, and every sample past the landing is '
        'on it',
        (tester) async {
          final drawn = await fingerAlong(
            tester,
            opening.hand,
            times: opening.times,
          );

          final line = _centres(drawn.committed);
          // No straighter and no sharper than a hand's line past its landing,
          // whose samples stand on whole pixels.
          final shape = openingShape(line);
          expect(shape.straight, lessThan(41));
          expect(shape.bend, lessThan(12));
          for (final (at, where) in opening.hand.indexed) {
            if (at == 0 || opening.times[at] >= _landed) {
              expect(
                _offTheLine(_canvas(where), line),
                lessThan(0.3),
                reason: 'sample $at',
              );
            }
          }
        },
        variant: ios,
      );
    }

    test('as the phone gave them, they open straight or with a hook', () {
      final [hole, run, hook, _] = [
        for (final opening in IphoneOpening.all)
          openingShape([for (final at in opening.hand) _canvas(at)]),
      ];
      expect(hole.straight, greaterThan(70));
      expect(run.straight, greaterThan(70));
      expect(hook.bend, greaterThan(70));
    });
  });

  // ⛔WHAT IS LEFT OF F-611, and no law of a curve's takes it away (a sweep of
  // circles, 60–600 px at 0.5–4.5 px a millisecond, 12-23): the press of a fast
  // stroke that stands outside the turn the hand goes on in stands on the way
  // it came to the landing's end, and every smooth line from there is straight
  // to within 2 px. Only moving the press would bend it: the dot would then
  // wait too, and the stroke begin some px from where the finger touched.
  // None of the eight strokes on the user's photos did it.
  testWidgets(
    'a fast finger whose press stands outside its own turn opens straight, as '
    'only moving the press could help — and says so',
    (tester) async {
      InputInspector.visible.value = true;
      final (:hand, :times) = _roundPressed(-17);
      final drawn = await fingerAlong(tester, hand, times: times);

      expect(
        openingShape(_centres(drawn.committed)).straight,
        greaterThan(70),
      );
      final said = _openingSaid();
      expect(said.straight, greaterThan(70));
      expect(said.inside, closeTo(-17, 4));
    },
    variant: ios,
  );

  testWidgets(
    'one whose press stands on its turn or inside it opens round, and says so',
    (tester) async {
      InputInspector.visible.value = true;
      for (final inside in [0.0, 17.0]) {
        final (:hand, :times) = _roundPressed(inside);
        final drawn = await fingerAlong(tester, hand, times: times);

        expect(
          openingShape(_centres(drawn.committed)).straight,
          lessThan(41),
          reason: '$inside px inside',
        );
        final said = _openingSaid();
        expect(said.straight, lessThan(41), reason: '$inside px inside');
        expect(said.inside, closeTo(inside, 4));
      }
      // The user's own fast strokes: inside, all three.
      for (final opening in IphoneOpening.all.skip(1)) {
        await fingerAlong(tester, opening.hand, times: opening.times);
        expect(_openingSaid().inside, greaterThan(4), reason: opening.build);
      }
    },
    variant: ios,
  );

  testWidgets(
    'past its landing the line is at the finger with every sample — none '
    'waits, and none is let go',
    (tester) async {
      final opening = IphoneOpening.all.last;
      final landed = opening.times.indexWhere((at) => at >= _landed);
      for (var given = 1; given <= opening.hand.length; given += 1) {
        final drawn = await fingerAlong(
          tester,
          opening.hand.take(given).toList(),
          times: opening.times.take(given).toList(),
        );
        // The sample past the landing waits for the one after, which says the
        // way it is come to.
        final at = given - 1 > landed ? given - 1 : 0;
        expect(
          drawn.beforeLift.last.center.distanceTo(_canvas(opening.hand[at])),
          lessThan(1),
          reason: 'sample ${given - 1} came',
        );
      }
    },
    variant: ios,
  );

  testWidgets(
    'a corner the hand makes is where the hand made it, however soon after '
    'the landing — an ㄱ, a V, and a stroke that comes straight back',
    (tester) async {
      for (final turn in [90.0, 130.0, 180.0]) {
        for (final side in [9, 10, 12, 16, 24]) {
          final hand = _cornered(turn, side: side);
          final drawn = await fingerAlong(tester, hand);

          final line = _centres(drawn.committed);
          for (final (at, where) in hand.indexed) {
            if (at == 0 || _sample(at) >= _landed) {
              expect(
                _offTheLine(_canvas(where), line),
                lessThan(0.3),
                reason: 'sample $at of $turn° after $side samples',
              );
            }
          }
          // And comes into it straight, as the hand did.
          final corner = _canvas(hand[side]);
          for (final point in line) {
            expect(
              math.min(
                point.distanceToSegment(_canvas(hand.first), corner),
                point.distanceToSegment(corner, _canvas(hand.last)),
              ),
              lessThan(1e-6),
              reason: '$turn° after $side samples',
            );
          }
        }
      }
    },
    variant: ios,
  );

  testWidgets(
    'a tap leaves its dot, and a flick that lifts within its landing what the '
    'device reported of it',
    (tester) async {
      final tap = await fingerAlong(tester, const [Offset(40, 40)]);
      expect(_centres(tap.committed).toSet(), {_canvas(const Offset(40, 40))});

      const flick = [
        Offset(40, 40),
        Offset(46, 44),
        Offset(54, 42),
        Offset(60, 52),
      ];
      final line = _centres((await fingerAlong(tester, flick)).committed);
      for (final where in flick) {
        expect(_offTheLine(_canvas(where), line), lessThan(0.3));
      }
    },
    variant: ios,
  );

  testWidgets(
    'a landing ends with its stroke: a Pencil after a finger\'s tap draws as '
    'it goes',
    (tester) async {
      await fingerAlong(tester, const [Offset(40, 40)]);
      final laid = debugStrokeDabsLaid = <BrushDab>[];
      const from = Offset(60, 60);
      PointerEvent pencil(int at, {required bool down}) {
        final position = canvasGlobalOffset(tester, from + Offset(5.0 * at, 0));
        final stamp = const Duration(seconds: 2) + _sample(at);
        const kind = PointerDeviceKind.stylus;
        return down
            ? PointerDownEvent(
                pointer: 9,
                kind: kind,
                position: position,
                timeStamp: stamp,
              )
            : PointerMoveEvent(
                pointer: 9,
                kind: kind,
                position: position,
                timeStamp: stamp,
              );
      }

      for (var at = 0; at <= 3; at += 1) {
        tester.binding.handlePointerEvent(pencil(at, down: at == 0));
        await tester.pump();
        expect(laid.last.center.x, closeTo(from.dx + 5.0 * at, 1));
      }
      tester.binding.handlePointerEvent(
        PointerUpEvent(
          pointer: 9,
          kind: PointerDeviceKind.stylus,
          position: canvasGlobalOffset(tester, from + const Offset(15, 0)),
          timeStamp: const Duration(seconds: 2) + _sample(4),
        ),
      );
      await tester.pump();
    },
    variant: ios,
  );

  testWidgets(
    'a finger that lifts right past its landing goes straight there from the '
    'press — the landing says nothing of the way then either',
    (tester) async {
      final hook = IphoneOpening.all[2];
      final landed = hook.times.indexWhere((at) => at >= _landed);
      final drawn = await fingerAlong(
        tester,
        hook.hand.take(landed + 1).toList(),
      );

      expect(drawn.committed.length, greaterThan(10));
      expect(
        _centres(drawn.committed).map(
          (point) => point.distanceToSegment(
            _canvas(hook.hand.first),
            _canvas(hook.hand[landed]),
          ),
        ),
        everyElement(lessThan(1e-6)),
      );
    },
    variant: ios,
  );

  testWidgets(
    'an iPhone finger going round a circle has its landing laid along the '
    'circle, not across the hole',
    (tester) async {
      final drawn = await drawWithPen(
        tester,
        _hand,
        stabilization: null,
        kind: PointerDeviceKind.touch,
        times: _times,
      );

      final segment = _upTo(drawn.committed, _hand[2].dx);
      expect(segment, isNotEmpty);
      expect(
        segment.map((dab) => _offTheCircle(dab.center)),
        everyElement(lessThan(1.5)),
      );
      expect(
        segment
            .map(
              (dab) => dab.center.distanceToSegment(
                _canvas(_hand[0]),
                _canvas(_hand[2]),
              ),
            )
            .reduce(math.max),
        greaterThan(7),
        reason: 'the chord of the landing strays 8.6 px off the circle',
      );
      // What the pen read goes from the press's to the first sample past the
      // landing's, step by step along it — halfway at its middle, not all at
      // its end.
      final speeds = [for (final dab in segment) dab.speed];
      for (var i = 1; i < speeds.length; i += 1) {
        expect(speeds[i], greaterThanOrEqualTo(speeds[i - 1]));
      }
      final rise = speeds.last - speeds.first;
      expect(rise, greaterThan(0));
      expect(
        speeds[speeds.length ~/ 2] - speeds.first,
        inInclusiveRange(rise / 4, rise * 3 / 4),
      );
    },
    variant: ios,
  );

  testWidgets('a pen, and another platform\'s finger, keep the straight line '
      'the device\'s samples make — their samples come from the press on', (
    tester,
  ) async {
    for (final (platform, kind) in [
      (TargetPlatform.iOS, PointerDeviceKind.stylus),
      (TargetPlatform.android, PointerDeviceKind.touch),
      (TargetPlatform.windows, PointerDeviceKind.touch),
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      final drawn = await drawWithPen(
        tester,
        _hand,
        stabilization: null,
        kind: kind,
        times: _times,
      );

      final segment = _firstSegment(drawn.committed);
      expect(segment, isNotEmpty);
      expect(
        segment.map((dab) => _offTheChord(dab.center)),
        everyElement(lessThan(1e-9)),
        reason: '$platform $kind',
      );
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'a finger and a Pencil draw as the hand goes, whether the brush reads '
    'pressure or not — the line is on screen before the lift',
    (tester) async {
      // 🗣️유저 2026-12-11 (build 1108, iPhone): 「손가락묘화할때 … 처음
      // 펜다운한곳만 점 찍히고 그릴때 스트로크 안보여. 펜업해야 생겨」 — a
      // brush that reads pressure, a finger's press painted as it came, and
      // its first move waiting for the next with no sample of the opening.
      for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
        for (final curve in [null, BrushPressureCurve.identity()]) {
          final drawn = await drawWithPen(
            tester,
            _hand,
            stabilization: null,
            kind: kind,
            times: _times,
            pressures: _pressures,
            sizePressureCurve: curve,
          );

          // Past the first sample out of the landing and the next — what a
          // finger's holds.
          expect(
            drawn.beforeLift.map((dab) => dab.center.x).reduce(math.max),
            greaterThan(_hand[3].dx),
            reason: '$kind, ${curve == null ? 'no' : 'a'} pressure curve',
          );
        }
      }
    },
    variant: ios,
  );

  testWidgets(
    'the press alone is on screen while a finger lands — and one that lifts '
    'then lands what the device reported',
    (tester) async {
      final drawn = await drawWithPen(
        tester,
        _hand.take(2).toList(),
        stabilization: null,
        kind: PointerDeviceKind.touch,
        times: _times.take(2).toList(),
      );

      expect(
        drawn.beforeLift.map((dab) => (dab.center.x, dab.center.y)).toSet(),
        {(_hand.first.dx, _hand.first.dy)},
        reason: 'the press alone is on screen until the way is known',
      );
      final segment = _firstSegment(drawn.committed);
      expect(segment.length, greaterThan(1));
      expect(
        segment.map((dab) => _offTheChord(dab.center)),
        everyElement(lessThan(1e-9)),
      );
    },
    variant: ios,
  );

  testWidgets(
    'a finger that turns a corner right past its landing comes into it '
    'straight',
    (tester) async {
      const corner = [Offset(40, 10), Offset(100, 30), Offset(90, 12)];
      final drawn = await drawWithPen(
        tester,
        corner,
        stabilization: null,
        kind: PointerDeviceKind.touch,
        times: _pastTheLanding.take(3).toList(),
      );

      final segment = _upTo(drawn.committed, corner[1].dx);
      expect(segment.length, greaterThan(1));
      for (final dab in segment) {
        expect(
          dab.center.distanceToSegment(
            _canvas(corner[0]),
            _canvas(corner[1]),
          ),
          lessThan(1e-9),
        );
      }
    },
    variant: ios,
  );

  testWidgets(
    'a tip that follows the stroke is laid at the press the way the arc '
    'leaves it',
    (tester) async {
      final arc = _firstArc();
      final leaves = strokeDirectionDegrees(from: arc[0], to: arc[1])!;
      final chord = strokeDirectionDegrees(from: arc[0], to: arc[3])!;
      expect((leaves - chord).abs(), greaterThan(10));
      // With a sample within the landing, and with none.
      for (final (hand, times) in [
        (_hand, _times),
        ([_hand.first, ..._hand.skip(2)], _pastTheLanding),
      ]) {
        final drawn = await drawWithPen(
          tester,
          hand,
          stabilization: null,
          kind: PointerDeviceKind.touch,
          times: times,
          rotationMode: BrushTipRotationMode.direction,
          roundness: 0.5,
        );

        final press = drawn.committed.first;
        expect((press.center.x, press.center.y), (_hand[0].dx, _hand[0].dy));
        expect(_whole(press.angleDegrees), _whole(leaves));
      }
    },
    variant: ios,
  );

  testWidgets(
    'the hole is filled as if the device had given its points — the line a '
    'finger whose samples were there draws, steadied too',
    (tester) async {
      final hand = _hand.take(4).toList();
      final times = _times.take(4).toList();
      final filled = await drawWithPen(
        tester,
        hand,
        stabilization: 40,
        kind: PointerDeviceKind.touch,
        times: times,
      );

      final laid = laidBezier(_firstArc());
      final steps = laid.length;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final given = await drawWithPen(
        tester,
        [
          hand.first,
          for (var step = 1; step < steps; step += 1)
            Offset(laid[step - 1].x, laid[step - 1].y),
          ...hand.skip(2),
        ],
        stabilization: 40,
        kind: PointerDeviceKind.touch,
        times: [
          times.first,
          for (var step = 1; step < steps; step += 1)
            times[2] * (step / steps),
          ...times.skip(2),
        ],
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      expect(steps, greaterThan(10));
      expect(
        filled.committed.map((dab) => dab.center).toList(),
        given.committed.map((dab) => dab.center).toList(),
      );
    },
    variant: ios,
  );

  // 🗣️F-611 again (유저 2026-12-13, build 1109: 「첫 스트로크 직선 아직도
  // 안고쳐져있네」): the phone says on the inspector's `path` line what came
  // of each finger stroke's arc — what a screenshot settles.
  group('the path line says what came of the arc', () {
    Future<String?> pathOf(
      WidgetTester tester,
      List<Offset> hand,
      List<Duration> times, {
      PointerDeviceKind kind = PointerDeviceKind.touch,
    }) async {
      InputInspector.visible.value = true;
      await drawWithPen(
        tester,
        hand,
        stabilization: null,
        kind: kind,
        times: times,
      );
      return InputInspector.notes['path'];
    }

    testWidgets(
      'laid, and how far it bent off the chord',
      (tester) async {
        final path = await pathOf(tester, _hand, _times);
        final bend = RegExp(
          r' arc=filled/([\d.]+)px let=1/33ms ',
        ).firstMatch(path!);
        expect(bend, isNotNull, reason: path);
        // The chord of the landing strays 8.6 px off the circle, and the arc
        // lies within 1.5 px of it.
        expect(double.parse(bend!.group(1)!), inInclusiveRange(7.1, 10.1));
      },
      variant: ios,
    );

    testWidgets(
      'how many samples of the landing it let go, and how long it was',
      (tester) async {
        final hook = IphoneOpening.all[2];
        final path = await pathOf(tester, hook.hand, hook.times);
        expect(path, matches(RegExp(r' arc=filled/[\d.]+px let=7/33ms ')));
      },
      variant: ios,
    );

    testWidgets(
      'straight at a corner and at a lift right past the landing, and laid as '
      'reported by a lift within it',
      (tester) async {
        // A move after the corner, so the arc is asked of it: the last
        // point is where the finger lifted.
        const corner = [
          Offset(40, 10),
          Offset(100, 30),
          Offset(90, 12),
          Offset(80, 0),
        ];
        final cornered = await pathOf(
          tester,
          corner,
          _pastTheLanding,
        );
        expect(cornered, contains(' arc=straight let=0/33ms straight='));
        final past = await pathOf(
          tester,
          _hand.take(3).toList(),
          _times.take(3).toList(),
        );
        expect(past, endsWith(' arc=straight let=1/33ms straight=81px'));
        final hook = IphoneOpening.all[2];
        final within = await pathOf(
          tester,
          hook.hand.take(4).toList(),
          hook.times.take(4).toList(),
        );
        expect(within, endsWith(' arc=lift'));
      },
      variant: ios,
    );

    testWidgets(
      'how far a hand that goes straight goes on past its landing, and no side '
      'of a turn it does not make',
      (tester) async {
        final times = [for (var at = 0; at <= 30; at += 1) _sample(at)];
        final path = await pathOf(tester, [
          for (var at = 0; at <= 30; at += 1) Offset(20 + 5.0 * at, 20),
        ], times);
        // Told till three landings after the press: the 23rd sample.
        expect(path, endsWith(' arc=filled/0.0px let=7/33ms straight=115px'));
      },
      variant: ios,
    );

    testWidgets(
      'laid along its arc by a finger that rests right past it, however long',
      (tester) async {
        const rested = Duration(milliseconds: 400);
        final path = await pathOf(tester, _hand, [
          ..._times.take(3),
          for (final at in _times.skip(3)) at + rested,
        ]);
        expect(path, contains(' arc=filled/'));
      },
      variant: ios,
    );

    testWidgets(
      'and nothing of an arc where none is laid',
      (tester) async {
        final pencil = await pathOf(
          tester,
          _hand,
          _times,
          kind: PointerDeviceKind.stylus,
        );
        expect(pencil, isNot(contains('arc=')));
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final android = await pathOf(tester, _hand, _times);
        expect(android, isNotNull);
        expect(android, isNot(contains('arc=')));
      },
      variant: ios,
    );
  });
}

/// A finger going round a circle of 100 px four times a second (centre above
/// the canvas, so its bottom runs along it), pressed at 110° — and, as UIKit
/// gave it, nothing for 29 ms, then a sample every 240th of a second.
final List<Duration> _times = [
  for (final us in const [0, 29000, 33167, 37333, 41500])
    Duration(microseconds: us),
];

final List<Offset> _hand = [for (final at in _times) _onTheCircle(at)];

/// A press, and then nothing till the landing is over.
final List<Duration> _pastTheLanding = [_times.first, ..._times.skip(2)];

/// What a Pencil reads along [_hand]: a press, then forces past it — on
/// iOS the press's force repeated is its stand-in.
const List<double> _pressures = [0.3, 0.4, 0.5, 0.6, 0.7];

/// The arc the landing along [_hand] is laid by: the first sample past it is
/// the one at 33 ms.
List<CanvasPoint> _firstArc() => openingArc(
  press: _canvas(_hand[0]),
  past: _canvas(_hand[2]),
  next: _canvas(_hand[3]),
)!;

/// When an iPhone's [at]-th sample after the press is taken.
Duration _sample(int at) => Duration(microseconds: (at * 1e6 / 240).round());

/// The first sample past a finger's landing.
final Duration _landed = _sample(8);

/// A hand that goes [side] samples straight, turns by [turn] degrees and goes
/// eight more: 5 px a sample.
List<Offset> _cornered(double turn, {required int side}) {
  const start = Offset(20, 60);
  final corner = start + Offset(5.0 * side, 0);
  final on = turn * math.pi / 180;
  return [
    for (var at = 0; at <= side; at += 1) start + Offset(5.0 * at, 0),
    for (var at = 1; at <= 8; at += 1)
      corner + Offset(math.cos(on), math.sin(on)) * (5.0 * at),
  ];
}

/// A finger going round a circle of 250 px at 3 px a millisecond past its
/// landing, its press [inside] the circle, or below nought outside it — and
/// off somewhere else once its opening is long over.
({List<Offset> hand, List<Duration> times}) _roundPressed(double inside) {
  const radius = 250.0;
  const centre = Offset(255, 20 + radius);
  Offset round(double along, {double off = 0}) {
    final turn = -math.pi / 2 - along / radius;
    return centre + Offset(math.cos(turn), math.sin(turn)) * (radius - off);
  }

  return (
    hand: [
      round(0, off: inside),
      for (var at = 8; at <= 24; at += 1) round(79 + 12.5 * (at - 8)),
      for (var at = 1; at <= 12; at += 1) round(279) + Offset(12.0 * at, 0),
    ],
    times: [Duration.zero, for (var at = 8; at <= 36; at += 1) _sample(at)],
  );
}

/// What the inspector says of how the last finger's stroke opened: how far it
/// went straight from the press, and how far inside its turn that lies.
({double straight, double inside}) _openingSaid() {
  final path = InputInspector.notes['path']!;
  final said = RegExp(
    r' straight=(\d+)px press=(in|out)/(\d+)px$',
  ).firstMatch(path);
  expect(said, isNotNull, reason: path);
  final off = double.parse(said!.group(3)!);
  return (
    straight: double.parse(said.group(1)!),
    inside: said.group(2) == 'in' ? off : -off,
  );
}

List<CanvasPoint> _centres(List<BrushDab> dabs) => [
  for (final dab in dabs) dab.center,
];

/// How far [point] lies from [line].
double _offTheLine(CanvasPoint point, List<CanvasPoint> line) {
  var off = point.distanceTo(line.first);
  for (var at = 1; at < line.length; at += 1) {
    off = math.min(off, point.distanceToSegment(line[at - 1], line[at]));
  }
  return off;
}

const Offset _centre = Offset(100, -70);
const double _radius = 100;

Offset _onTheCircle(Duration at) {
  final degrees = 110 - 1440 * at.inMicroseconds / 1e6;
  final turn = degrees * math.pi / 180;
  return _centre + Offset(math.cos(turn), math.sin(turn)) * _radius;
}

double _offTheCircle(CanvasPoint point) =>
    ((Offset(point.x, point.y) - _centre).distance - _radius).abs();

double _offTheChord(CanvasPoint point) =>
    point.distanceToSegment(_canvas(_hand[0]), _canvas(_hand[1]));

CanvasPoint _canvas(Offset at) => CanvasPoint(x: at.dx, y: at.dy);

/// The dabs laid from the press up to short of the first move.
List<BrushDab> _firstSegment(List<BrushDab> dabs) =>
    _upTo(dabs, _hand[1].dx);

/// The dabs laid before the first that reaches [x].
List<BrushDab> _upTo(List<BrushDab> dabs, double x) =>
    dabs.takeWhile((dab) => dab.center.x < x - 0.5).toList();

/// [degrees] in whole degrees round the circle — as a dab is laid turned.
int _whole(double degrees) => ((degrees.round() % 360) + 360) % 360;
