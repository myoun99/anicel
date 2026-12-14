import 'dart:math' as math;

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_tip_rotation_mode.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/bezier_laying.dart';
import 'package:anicel/src/services/brush_stroke_dynamics.dart';
import 'package:anicel/src/services/stroke_opening_arc.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_pen_on_the_canvas.dart';

/// 🔬F-611 (iPhone, builds 1093 · 1105): UIKit makes no sample of a finger
/// for the first 21–29 ms after its press, and one every ~4.1 ms after —
/// so a circle drawn with a finger began with the straight chord of that
/// hole. 🗣️F-611-Q1 (유저 2026-12-03) 「첫 토막만 곡선으로 메운다」 ·
/// F-611-Q2 「아이폰·아이패드 손가락만」. 🔬Build 1109 (12-13): the hole drawn
/// in, as straight runs between points UIKit measured ([runsStraight]).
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

  testWidgets(
    'an iPhone finger going round a circle has its first segment laid along '
    'the circle, not across the hole',
    (tester) async {
      final drawn = await drawWithPen(
        tester,
        _hand,
        stabilization: null,
        kind: PointerDeviceKind.touch,
        times: _times,
      );

      final segment = _firstSegment(drawn.committed);
      expect(segment, isNotEmpty);
      expect(
        segment.map((dab) => _offTheCircle(dab.center)),
        everyElement(lessThan(1.5)),
      );
      expect(
        segment.map((dab) => _offTheChord(dab.center)).reduce(math.max),
        greaterThan(5),
        reason: 'the chord of the hole strays 6.6 px off the circle',
      );
      // What the pen read goes from the press's to the first move's, step by
      // step along the fill — halfway at its middle, not all at its end.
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

          // Past the first move and the next — what a finger's opening
          // holds while it may be a run of the device's.
          expect(
            drawn.beforeLift.map((dab) => dab.center.x).reduce(math.max),
            greaterThan(_hand[2].dx),
            reason: '$kind, ${curve == null ? 'no' : 'a'} pressure curve',
          );
        }
      }
    },
    variant: ios,
  );

  testWidgets(
    'the first segment waits for the move after it — and a finger that lifts '
    'before one lands it straight, as the device reported it',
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
    'a finger whose first move is a corner comes into it straight',
    (tester) async {
      const corner = [Offset(40, 10), Offset(100, 30), Offset(90, 12)];
      final drawn = await drawWithPen(
        tester,
        corner,
        stabilization: null,
        kind: PointerDeviceKind.touch,
        times: _times.take(3).toList(),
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
      final drawn = await drawWithPen(
        tester,
        _hand,
        stabilization: null,
        kind: PointerDeviceKind.touch,
        times: _times,
        rotationMode: BrushTipRotationMode.direction,
        roundness: 0.5,
      );

      final arc = _firstArc();
      final leaves = strokeDirectionDegrees(from: arc[0], to: arc[1])!;
      final chord = strokeDirectionDegrees(from: arc[0], to: arc[3])!;
      expect((leaves - chord).abs(), greaterThan(10));
      final press = drawn.committed.first;
      expect((press.center.x, press.center.y), (_hand[0].dx, _hand[0].dy));
      expect(_whole(press.angleDegrees), _whole(leaves));
    },
    variant: ios,
  );

  testWidgets(
    'the hole is filled as if the device had given its points — the line a '
    'finger whose samples were there draws, steadied too',
    (tester) async {
      // The samples past the first move a sample apart, none of them a run:
      // the next after it is where the finger lifted.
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
          ...hand.skip(1),
        ],
        stabilization: 40,
        kind: PointerDeviceKind.touch,
        times: [
          times.first,
          for (var step = 1; step < steps; step += 1)
            times[1] * (step / steps),
          ...times.skip(1),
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

  testWidgets(
    'an iPhone finger whose opening UIKit drew in straight runs goes round '
    'the circle the runs\' ends are on',
    (tester) async {
      // 🗣️F-611 again (유저 2026-12-13, build 1109: 「어느 획이든 몇번
      // 긋던 시작구간이 직선이야」).
      final drawn = await drawWithPen(
        tester,
        [for (final at in _runTimes) _drawnInRuns(at)],
        stabilization: null,
        kind: PointerDeviceKind.touch,
        times: _runTimes,
      );

      final opening = drawn.committed
          .where((dab) => _sweptBy(dab.center) <= _runsSweep)
          .toList();
      expect(opening.length, greaterThan(10));
      expect(
        opening.map((dab) => _offTheCircle(dab.center)),
        everyElement(lessThan(0.45)),
      );
      expect(
        [for (final at in _runTimes) _drawnInRuns(at)]
            .map((at) => _offTheCircle(_canvas(at)))
            .reduce(math.max),
        greaterThan(1.3),
        reason: 'the runs as UIKit drew them',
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
        final bend = RegExp(r' arc=filled/([\d.]+)px ').firstMatch(path!);
        expect(bend, isNotNull, reason: path);
        // The chord of the hole strays 6.6 px off the circle, and the arc
        // lies within 1.5 px of it.
        expect(double.parse(bend!.group(1)!), inInclusiveRange(5.1, 8.1));
      },
      variant: ios,
    );

    testWidgets(
      'a hand\'s straight line is held no more than ten samples a run',
      (tester) async {
        // A line at a steady pace, every sample of it one run's, lifted
        // within the opening's patience: on screen before the lift up to
        // the tenth sample, not the press alone.
        final times = [
          for (var at = 0; at <= 22; at += 1)
            Duration(microseconds: (at * 1e6 / 240).round()),
        ];
        final hand = [
          for (var at = 0; at <= 22; at += 1) Offset(20 + 3.0 * at, 40),
        ];
        InputInspector.visible.value = true;
        final drawn = await drawWithPen(
          tester,
          hand,
          stabilization: null,
          kind: PointerDeviceKind.touch,
          times: times,
        );
        expect(
          drawn.beforeLift.map((dab) => dab.center.x).reduce(math.max),
          greaterThanOrEqualTo(hand[10].dx - 1e-9),
        );
        expect(
          InputInspector.notes['path'],
          endsWith(' runs=2/41ms'),
        );
      },
      variant: ios,
    );

    testWidgets(
      'how many of the gaps were runs, and the longest',
      (tester) async {
        final path = await pathOf(
          tester,
          [for (final at in _runTimes) _drawnInRuns(at)],
          _runTimes,
        );
        final runs = RegExp(r' runs=(\d+)/(\d+)ms$').firstMatch(path!);
        expect(runs, isNotNull, reason: path);
        expect(int.parse(runs!.group(1)!), greaterThanOrEqualTo(2));
        expect(int.parse(runs.group(2)!), greaterThanOrEqualTo(16));
      },
      variant: ios,
    );

    testWidgets(
      'straight at a corner, and laid as reported by a lift before a next '
      'move',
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
          _times.take(4).toList(),
        );
        expect(cornered, endsWith(' arc=straight'));
        final lifted = await pathOf(
          tester,
          _hand.take(2).toList(),
          _times.take(2).toList(),
        );
        expect(lifted, endsWith(' arc=lift'));
      },
      variant: ios,
    );

    testWidgets(
      'late where the first move came past the wait',
      (tester) async {
        final times = [
          for (final us in const [0, 150000, 154167, 158333])
            Duration(microseconds: us),
        ];
        final path = await pathOf(
          tester,
          [for (final at in times) _onTheCircle(at)],
          times,
        );
        expect(path, endsWith(' arc=late'));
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

/// What a Pencil reads along [_hand]: a press, then forces past it — on
/// iOS the press's force repeated is its stand-in.
const List<double> _pressures = [0.3, 0.4, 0.5, 0.6, 0.7];

/// The first segment's arc along [_hand]: from the press, with no way of
/// its own.
List<CanvasPoint> _firstArc() =>
    gapCurve(
      from: _canvas(_hand[0]),
      to: _canvas(_hand[1]),
      next: _canvas(_hand[2]),
      leaving: null,
    )!.arc;

/// 🔬Build 1109's circle: a sample every 240th of a second from the press,
/// the first two sixtieths of it UIKit's straight runs between points it
/// measured on the hand's way ([_drawnInRuns]) — 0.02 radians a
/// millisecond round [_radius], the runs' chords 1.4 px off it.
final List<Duration> _runTimes = [
  for (var at = 0; at <= 24; at += 1)
    Duration(microseconds: (at * 1e6 / 240).round()),
];

const double _runsTurnPerMs = 0.02;
const double _runsMeasuredEvery = 4 * 1000 / 240;

/// How far round the circle the runs go — the opening they fill.
const double _runsSweep = 2 * _runsMeasuredEvery * _runsTurnPerMs;

Offset _onTheRunsCircle(double ms) {
  final turn = 1.9 - _runsTurnPerMs * ms;
  return _centre + Offset(math.cos(turn), math.sin(turn)) * _radius;
}

/// Where the finger's sample [at] after the press is: on the straight run
/// between the two points UIKit measured around it for the opening's first
/// two runs, on the hand's circle after.
Offset _drawnInRuns(Duration at) {
  final ms = at.inMicroseconds / 1000;
  if (ms >= 2 * _runsMeasuredEvery - 1e-6) {
    return _onTheRunsCircle(ms);
  }
  final run = (ms / _runsMeasuredEvery + 1e-9).floor();
  final from = _onTheRunsCircle(run * _runsMeasuredEvery);
  final to = _onTheRunsCircle((run + 1) * _runsMeasuredEvery);
  return Offset.lerp(from, to, ms / _runsMeasuredEvery - run)!;
}

/// How far round from the press the circle's point nearest [point] is.
double _sweptBy(CanvasPoint point) {
  final turn = math.atan2(point.y - _centre.dy, point.x - _centre.dx);
  return 1.9 - turn;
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
