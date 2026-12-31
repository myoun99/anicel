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

import '../../helpers/a_finger_a_phone_tells.dart';
import '../../helpers/a_pen_on_the_canvas.dart';
import '../brush_canvas_test_helpers.dart';

/// 🔬F-611 (iPhone): the first 33 ms or so of what UIKit gives of a finger are
/// its LANDING and not the hand's way — nothing at all for 21–29 ms (builds
/// 1093 · 1105), samples in a straight run (1109), a hook 10 px deep (1114).
/// The line goes from the press along one arc ([openingArc]) to where the
/// hand's way is known, and past that every sample is taken as it is.
/// 🗣️F-611-Q1 (유저 2026-12-03) 「첫 토막만 곡선으로 메운다」 · F-611-Q2
/// 「아이폰·아이패드 손가락만」 · 12-23 「획 첫부분 직선 아직도있음」 · 12-28
/// 「안고쳐졋어」 — the play the phone tells a finger with ([MadeFinger]).
void main() {
  // The line straight from a sample to the next, as the way is asked of each
  // below: a quick stroke's curve goes by them ([StrokeCurve]).
  setUp(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline.copyWith(
      curvesFastStrokes: false,
    );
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
    CanvasSize canvas = MadeFinger.canvas,
  }) => drawWithPen(
    tester,
    hand,
    stabilization: null,
    kind: PointerDeviceKind.touch,
    times: times ?? [for (var at = 0; at < hand.length; at += 1) _sample(at)],
    canvas: canvas,
  );

  group('a finger told with the phone\'s play', () {
    for (final (name, finger) in [
      for (final from in [15.0, 105.0, 195.0, 285.0])
        (
          'pressed at $from°',
          MadeFinger(from: from, radius: 110, pace: 9, inside: 10),
        ),
      // An axis stands still where the arc has been carried its four samples.
      ('that turns back as it lands', _turnsBack),
      // Told at 58 ms: its first samples catch up with it.
      ('told late', _toldLate),
      // Told at 50 ms, past the hand and back: no corner of the hand's.
      ('told late and past the hand', _toldPast),
      // An axis stands still to the twelfth sample past the landing.
      (
        'that turns back slowly',
        const MadeFinger(from: 240, radius: 70, pace: 6),
      ),
    ]) {
      testWidgets(
        '$name: opens round, and every sample past its arc is on the line',
        (tester) async {
          final (:hand, :times) = (hand: finger.hand, times: finger.times);
          final drawn = await fingerAlong(tester, hand, times: times);

          final line = _centres(drawn.committed);
          expect(openingShape(line).bend, lessThan(14));
          final carried = times[_landedAt(times)] + _mostCarried;
          for (final (at, where) in hand.indexed) {
            if (at == 0 || times[at] > carried) {
              expect(
                _offTheLine(_canvas(where), line),
                lessThan(0.3),
                reason: 'sample $at',
              );
            }
          }
          // ⛔premise: an arc to the landing's end comes in along an axis
          // that stands still, and leaves a corner.
          final landed = _landedAt(times);
          final short = [
            _canvas(hand.first),
            ...laidBezier(
              openingArc(
                press: _canvas(hand.first),
                past: _canvas(hand[landed]),
                next: _canvas(hand[landed + 1]),
              )!,
            ),
            ...hand.skip(landed + 1).map(_canvas),
          ];
          expect(openingShape(short).bend, greaterThan(24));
        },
        variant: ios,
      );
    }
  });

  testWidgets(
    'a landing opens as round with quick strokes curved past it',
    (tester) async {
      AppInput.settings.value = AppInputSettings.testCorpusBaseline;
      for (final from in [15.0, 105.0, 195.0, 285.0]) {
        final finger = MadeFinger(from: from, radius: 110, pace: 9, inside: 10);
        final drawn = await fingerAlong(
          tester,
          finger.hand,
          times: finger.times,
        );
        final line = _centres(drawn.committed);
        expect(openingShape(line).bend, lessThan(14), reason: '$from°');
        expect(
          line.last.distanceTo(_canvas(finger.hand.last)),
          lessThan(1),
          reason: '$from°',
        );
      }
    },
    variant: ios,
  );

  // ⛔WHAT IS LEFT OF F-611, and no law of a curve's takes it away: the press
  // of a fast stroke that stands far outside the turn the hand goes on in
  // stands on the way it came to the arc's end, and every smooth line from
  // there is straight to within 2 px. Only moving the press would bend it: the
  // dot would then wait too, and the stroke begin some px from where the
  // finger touched. ↩️17 px outside a circle of 250 did it while the arc ended
  // where the landing does (a sweep, 12-23); carried on, 35 px outside opens
  // 42 px straight, and it takes twice that.
  testWidgets(
    'a fast finger whose press stands far outside its own turn opens straight, '
    'as only moving the press could help — and says so',
    (tester) async {
      InputInspector.visible.value = true;
      final (:hand, :times) = _roundPressed(-80);
      final drawn = await fingerAlong(tester, hand, times: times);

      expect(
        openingShape(_centres(drawn.committed)).straight,
        greaterThan(70),
      );
      final said = _openingSaid();
      expect(said.straight, greaterThan(70));
      expect(said.inside, closeTo(-80, 6));
    },
    variant: ios,
  );

  testWidgets(
    'one whose press stands on its turn, inside it or a little outside opens '
    'round, and says so',
    (tester) async {
      InputInspector.visible.value = true;
      for (final inside in [-10.0, 0.0, 17.0]) {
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
    },
    variant: ios,
  );

  testWidgets(
    'the line waits four samples past the landing and one more — eight past '
    'the first the phone gave, if that was late, and thirteen where an axis '
    'stands still — and is then at the finger with every sample',
    (tester) async {
      for (final (hand, times, waits) in [
        (_quarter.hand, _quarter.times, 5),
        // Told at 58 ms, and both axes going on.
        (
          [
            for (var at = 0; at <= 30; at += 1)
              Offset(20 + 5.0 * at, 20 + 4.0 * at),
          ],
          [Duration.zero, for (var at = 14; at < 44; at += 1) _sample(at)],
          9,
        ),
        // Level: the other axis stands still for good.
        (
          [for (var at = 0; at <= 30; at += 1) Offset(20 + 5.0 * at, 20)],
          [for (var at = 0; at <= 30; at += 1) _sample(at)],
          14,
        ),
      ]) {
        final landed = _landedAt(times);
        for (var given = landed; given <= landed + waits + 4; given += 1) {
          final drawn = await fingerAlong(
            tester,
            hand.take(given + 1).toList(),
            times: times.take(given + 1).toList(),
          );
          final at = given < landed + waits ? 0 : given;
          expect(
            drawn.beforeLift.last.center.distanceTo(_canvas(hand[at])),
            lessThan(1),
            reason: 'sample $given came, $landed the first past the landing',
          );
        }
      }
    },
    variant: ios,
  );

  testWidgets(
    'an axis is the screen\'s, however the canvas is turned',
    (tester) async {
      Future<List<CanvasPoint>> along(double turned) async => _centres(
        (await drawWithPen(
          tester,
          _turnsBack.hand,
          stabilization: null,
          kind: PointerDeviceKind.touch,
          times: _turnsBack.times,
          canvas: MadeFinger.canvas,
          turned: turned,
        )).committed,
      );
      final straight = await along(0);
      final turned = await along(30);
      expect(
        openingShape(turned).bend,
        closeTo(openingShape(straight).bend, 2),
      );
    },
    variant: ios,
  );

  testWidgets(
    'a corner the hand makes is where the hand made it, however soon after '
    'the landing — an ㄱ, a V, and a stroke that comes straight back',
    (tester) async {
      for (final turn in [90.0, 130.0, 180.0]) {
        for (final side in [8, 9, 10, 11, 12, 16, 24]) {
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
      final (:hand, :times) = (hand: _turnsBack.hand, times: _turnsBack.times);
      final landed = _landedAt(times);
      final drawn = await fingerAlong(
        tester,
        hand.take(landed + 1).toList(),
        times: times.take(landed + 1).toList(),
      );

      expect(drawn.committed.length, greaterThan(10));
      expect(
        _centres(drawn.committed).map(
          (point) => point.distanceToSegment(
            _canvas(hand.first),
            _canvas(hand[landed]),
          ),
        ),
        everyElement(lessThan(1e-6)),
      );
    },
    variant: ios,
  );

  testWidgets(
    'a finger that lifts before its arc\'s end is known goes to where the '
    'phone had caught up with it, not to where it was told past it',
    (tester) async {
      final (:hand, :times) = (hand: _toldPast.hand, times: _toldPast.times);
      // The press, two that catch up, the one past the hand, and it is back.
      final past = _canvas(hand[3]);
      // Told at 50 ms, and lifted 29 and 33 after: caught up, and the arc's
      // end not known yet. One lifted sooner is drawn as it was told.
      for (final (given, asTold) in [
        (6, true),
        (8, true),
        (9, false),
        (10, false),
      ]) {
        final drawn = await fingerAlong(
          tester,
          hand.take(given).toList(),
          times: times.take(given).toList(),
        );
        expect(
          _offTheLine(past, _centres(drawn.committed)),
          asTold ? lessThan(0.5) : greaterThan(2),
          reason: '$given samples',
        );
      }
    },
    variant: ios,
  );

  testWidgets(
    'a hand told late that turns back where the arc was carried on to has it '
    'end where the phone had caught up, not among what it told first',
    (tester) async {
      const carriedTo = Offset(92, 92);
      final hand = [
        const Offset(40, 40),
        for (var at = 8.0; at >= 0; at -= 1) carriedTo - const Offset(4, 4) * at,
        for (var at = 1.0; at <= 12; at += 1)
          carriedTo + const Offset(-5, 1) * at,
      ];
      hand[4] += const Offset(6, -6);
      final drawn = await fingerAlong(
        tester,
        hand,
        times: [
          Duration.zero,
          for (var at = 0; at < hand.length - 1; at += 1)
            const Duration(milliseconds: 50) + _sample(at),
        ],
      );
      final line = _centres(drawn.committed);

      // Told among the first, off the hand's way: let go.
      expect(_offTheLine(_canvas(hand[4]), line), greaterThan(2));
      // From where the phone had caught up, 29 ms on, each is where it was.
      for (final where in hand.skip(8)) {
        expect(_offTheLine(_canvas(where), line), lessThan(0.3));
      }
    },
    variant: ios,
  );

  // 🗣️F-611-Q5 (유저 2026-12-31): 「둥글게 잇기」 — of a stroke a few
  // millimetres across, what the phone hides is the whole first turn.
  testWidgets(
    'a small stroke whose first turn the phone hid opens round it — a long '
    'one keeps its corner, and so does one that comes back',
    (tester) async {
      // Told at 100 ms, level as far as [across] and there till 129, a pixel
      // back, and then on by [on] a sample.
      Future<List<BrushDab>> drawn(double across, Offset on) async {
        const press = Offset(100, 100);
        final hand = [
          press,
          press + Offset(across * 0.6, 0),
          for (var at = 0; at < 7; at += 1) press + Offset(across, 0),
          for (var at = 0; at < 12; at += 1)
            press + Offset(across - 1, 0) + on * at.toDouble(),
        ];
        final drawn = await fingerAlong(
          tester,
          hand,
          times: [
            Duration.zero,
            for (var at = 0; at < hand.length - 1; at += 1)
              const Duration(milliseconds: 100) + _sample(at),
          ],
        );
        return drawn.committed;
      }

      double offTheLevel(List<BrushDab> dabs) => dabs
          .takeWhile((dab) => dab.center.y <= 100)
          .map((dab) => 100 - dab.center.y)
          .reduce(math.max);

      const down = Offset(0, 3);
      final small = await drawn(18, down);
      expect(offTheLevel(small), greaterThan(8));
      expect(openingShape(_centres(small)).bend, lessThan(50));

      final long = await drawn(24, down);
      expect(offTheLevel(long), lessThan(1e-6));
      expect(openingShape(_centres(long)).bend, greaterThan(80));

      final back = await drawn(18, const Offset(-3, 1));
      expect(offTheLevel(back), lessThan(1e-6));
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

  testWidgets('a pen, another platform\'s finger and one whose start is not '
      'to be curved keep the straight line the device\'s samples make', (
    tester,
  ) async {
    for (final (platform, kind, chosen) in [
      (TargetPlatform.iOS, PointerDeviceKind.stylus, null),
      (TargetPlatform.iOS, PointerDeviceKind.stylus, true),
      (TargetPlatform.iOS, PointerDeviceKind.touch, false),
      (TargetPlatform.android, PointerDeviceKind.touch, null),
      (TargetPlatform.windows, PointerDeviceKind.touch, null),
      (TargetPlatform.windows, PointerDeviceKind.mouse, true),
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      AppInput.settings.value = AppInputSettings.testCorpusBaseline.copyWith(
        curvesFingerStarts: chosen,
      );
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
        reason: '$platform $kind, chosen: $chosen',
      );
    }
    debugDefaultTargetPlatformOverride = null;
  });

  // 🗣️유저 2026-12-31: 「끔이면 이런 보정코드 없이 클린하게 되는게 목표」.
  testWidgets('an iPhone\'s finger whose start is not to be curved draws as '
      'an Android\'s does, dab for dab — and an Android\'s that is, as an '
      'iPhone\'s', (tester) async {
    Future<List<BrushDab>> drawnOn(
      TargetPlatform platform, {
      required bool curved,
    }) async {
      debugDefaultTargetPlatformOverride = platform;
      AppInput.settings.value = AppInputSettings.testCorpusBaseline.copyWith(
        curvesFingerStarts: curved,
      );
      final drawn = await fingerAlong(
        tester,
        _toldPast.hand,
        times: _toldPast.times,
      );
      return drawn.committed;
    }

    for (final curved in [true, false]) {
      final iPhone = await drawnOn(TargetPlatform.iOS, curved: curved);
      final android = await drawnOn(TargetPlatform.android, curved: curved);
      expect(iPhone, isNotEmpty);
      expect(_centres(iPhone), _centres(android), reason: 'curved: $curved');
      expect(
        openingShape(_centres(iPhone)).bend,
        curved ? lessThan(14) : greaterThan(40),
      );
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a stroke keeps the start it was pressed with, whatever is '
      'chosen while it is drawn', (tester) async {
    final asPressed = await fingerAlong(
      tester,
      _turnsBack.hand,
      times: _turnsBack.times,
    );
    void turnOff() => AppInput.settings.value = AppInput.settings.value
        .copyWith(curvesFingerStarts: false);
    final turned = await drawWithPen(
      tester,
      _turnsBack.hand,
      stabilization: null,
      kind: PointerDeviceKind.touch,
      times: _turnsBack.times,
      canvas: MadeFinger.canvas,
      onceDown: turnOff,
    );
    expect(AppInput.settings.value.fingerStartsAreCurved, isFalse);
    expect(_centres(turned.committed), _centres(asPressed.committed));
  }, variant: ios);

  testWidgets(
    'a finger and a Pencil draw as the hand goes, whether the brush reads '
    'pressure or not — the line is on screen before the lift',
    (tester) async {
      // 🗣️유저 2026-12-11 (build 1108, iPhone): 「손가락묘화할때 … 처음
      // 펜다운한곳만 점 찍히고 그릴때 스트로크 안보여. 펜업해야 생겨」 — a
      // brush that reads pressure, a finger's press painted as it came, and
      // its first move waiting for the next with no sample of the opening.
      final (:hand, :times) = (hand: _turnsBack.hand, times: _turnsBack.times);
      for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
        for (final curve in [null, BrushPressureCurve.identity()]) {
          final drawn = await drawWithPen(
            tester,
            hand,
            stabilization: null,
            kind: kind,
            times: times,
            pressures: [
              for (var at = 0; at < hand.length; at += 1)
                0.3 + 0.4 * at / hand.length,
            ],
            sizePressureCurve: curve,
            canvas: MadeFinger.canvas,
          );

          // At the finger, well before it lifts.
          expect(
            drawn.beforeLift.last.center.distanceTo(_canvas(hand.last)),
            lessThan(1),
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
        // Seven of the landing's own, and the thirteen the arc is carried over
        // from the first past it on.
        final path = await pathOf(tester, [
          for (var at = 0; at <= 30; at += 1) Offset(20 + 5.0 * at, 20),
        ], [for (var at = 0; at <= 30; at += 1) _sample(at)]);
        expect(path, contains(' arc=filled/0.0px let=20/88ms '));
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
        final within = await pathOf(
          tester,
          _hand.take(2).toList(),
          _times.take(2).toList(),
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
        expect(path, endsWith(' arc=filled/0.0px let=20/88ms straight=115px'));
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

/// Which of a finger's samples taken at [times] is the first past its landing.
int _landedAt(List<Duration> times) => times.indexWhere((at) => at >= _landed);

/// The longest the arc is carried on past that.
final Duration _mostCarried = _sample(13);

/// A finger that turns back along an axis as it lands: the axis stands still
/// four samples past the landing, and goes on four later.
const MadeFinger _turnsBack = MadeFinger(from: 40, radius: 110, pace: 8);

/// One that rests before it sets off, so the phone first speaks at 58 ms.
const MadeFinger _toldLate = MadeFinger(
  from: 25,
  radius: 90,
  pace: 6,
  rests: 10,
);

/// One the phone tells past the hand as it catches up with it, and back.
const MadeFinger _toldPast = MadeFinger(
  from: 55,
  radius: 70,
  pace: 6,
  rests: 8,
  passes: 0.3,
);

/// One whose axes both go on when its arc has been carried far enough.
const MadeFinger _quarter = MadeFinger(
  from: 15,
  radius: 110,
  pace: 9,
  inside: 10,
);

/// A hand that goes [side] samples straight, turns by [turn] degrees and goes
/// fourteen more: 5 px a sample.
List<Offset> _cornered(double turn, {required int side}) {
  const start = Offset(20, 60);
  final corner = start + Offset(5.0 * side, 0);
  final on = turn * math.pi / 180;
  return [
    for (var at = 0; at <= side; at += 1) start + Offset(5.0 * at, 0),
    for (var at = 1; at <= 14; at += 1)
      corner + Offset(math.cos(on), math.sin(on)) * (5.0 * at),
  ];
}

/// A finger going round a circle of 250 px at 3 px a millisecond past its
/// landing, its press [inside] the circle, or below nought outside it — and
/// off somewhere else once its opening is long over.
({List<Offset> hand, List<Duration> times}) _roundPressed(double inside) {
  const radius = 250.0;
  const centre = Offset(255, 120 + radius);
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
