import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/guide_transform.dart';
import 'package:anicel/src/services/guide_geometry.dart';
import 'package:anicel/src/services/guide_stroke_input.dart';
import 'package:flutter_test/flutter_test.dart';

CanvasPoint _point(double x, double y) => CanvasPoint(x: x, y: y);

void _expectPoint(CanvasPoint actual, double x, double y) {
  expect(actual.x, closeTo(x, 1e-9));
  expect(actual.y, closeTo(y, 1e-9));
}

BrushDab _dab({
  required double x,
  required double y,
  int sequence = 0,
  double angleDegrees = 0,
}) => BrushDab(
  center: _point(x, y),
  color: 0xFF000000,
  size: 10,
  opacity: 1,
  flow: 1,
  hardness: 1,
  tipShape: BrushTipShape.round,
  pressure: 1,
  sequence: sequence,
  angleDegrees: angleDegrees,
);

CutGuides _guidesWith(PerspectiveShape shape) => CutGuides(
  guides: [
    DrawingGuide(
      id: const GuideId('p'),
      name: 'Perspective',
      shape: shape,
    ),
  ],
);

PerspectiveShape _horizontalVanishing({bool snapEnabled = true}) =>
    PerspectiveShape(
      vanishingPoints: [VanishingPointTowards(dx: 1, dy: 0)],
      eyeLevel: GuideAxis(origin: _point(0, 0), angleDegrees: 0),
      snapEnabled: snapEnabled,
    );

void main() {
  group('RayLock', () {
    test('no snapping guide means no session at all', () {
      expect(
        RayLock.ofGuides(
          guides: CutGuides.empty,
          start: _point(0, 0),
          zoom: 1,
        ),
        isNull,
      );
      expect(
        RayLock.ofGuides(
          guides: _guidesWith(_horizontalVanishing(snapEnabled: false)),
          start: _point(0, 0),
          zoom: 1,
        ),
        isNull,
      );
    });

    test('holds early points, then releases them all on the ray', () {
      final session = RayLock.ofGuides(
        guides: _guidesWith(_horizontalVanishing()),
        start: _point(0, 0),
        zoom: 1,
      )!;

      // Under the lock travel: nothing is drawn yet. Drawing these unsnapped
      // and correcting later would put a wrong frame on screen.
      expect(session.follow(_point(2, 1)), isEmpty);
      expect(session.follow(_point(4, 2)), isEmpty);
      expect(session.lockedRay, isNull);

      final released = session.follow(_point(20, 3));

      expect(released.length, 3, reason: 'every held point arrives at once');
      expect(session.lockedRay, isNotNull);
      _expectPoint(released[0], 2, 0);
      _expectPoint(released[1], 4, 0);
      _expectPoint(released[2], 20, 0);
    });

    test('once locked, later points project immediately', () {
      final session = RayLock.ofGuides(
        guides: _guidesWith(_horizontalVanishing()),
        start: _point(0, 0),
        zoom: 1,
      )!;
      session.follow(_point(20, 3));

      final next = session.follow(_point(50, -80));

      expect(next.length, 1);
      _expectPoint(next.single, 50, 0);
    });

    test('the ray never changes once chosen', () {
      // A stroke that curves away must stay on the family it started in
      // rather than hopping to the nearer one.
      final session = RayLock.ofGuides(
        guides: _guidesWith(
          PerspectiveShape(
            vanishingPoints: [
              VanishingPointTowards(dx: 1, dy: 0),
              VanishingPointTowards(dx: 0, dy: 1),
            ],
            eyeLevel: GuideAxis(origin: _point(0, 0), angleDegrees: 0),
          ),
        ),
        start: _point(0, 0),
        zoom: 1,
      )!;

      session.follow(_point(20, 0));
      final locked = session.lockedRay;
      // Now travel hard along the OTHER family.
      final wandered = session.follow(_point(20, 500));

      expect(session.lockedRay, locked);
      _expectPoint(wandered.single, 20, 0);
    });

    test('a short flick still draws — pen-up settles on a best guess', () {
      final session = RayLock.ofGuides(
        guides: _guidesWith(_horizontalVanishing()),
        start: _point(0, 0),
        zoom: 1,
      )!;
      expect(session.follow(_point(3, 1)), isEmpty);

      final released = session.finish();

      expect(released.length, 1);
      _expectPoint(released.single, 3, 0);
    });

    test('finishing an already-locked stroke releases nothing extra', () {
      final session = RayLock.ofGuides(
        guides: _guidesWith(_horizontalVanishing()),
        start: _point(0, 0),
        zoom: 1,
      )!;
      session.follow(_point(30, 4));

      expect(session.finish(), isEmpty);
    });

    test('a stroke that never moves locks onto nothing', () {
      final session = RayLock.ofGuides(
        guides: _guidesWith(_horizontalVanishing()),
        start: _point(5, 5),
        zoom: 1,
      )!;
      session.follow(_point(5, 5));

      expect(session.finish(), isEmpty);
      expect(session.lockedRay, isNull);
    });

    test('the lock travel is screen distance, so zoom does not change feel', () {
      // Zoomed 10x in, the same SCREEN travel is a tenth of the canvas
      // distance — the stroke must lock at the same point under the pen.
      final zoomedIn = RayLock.ofGuides(
        guides: _guidesWith(_horizontalVanishing()),
        start: _point(0, 0),
        zoom: 10,
      )!;

      final released = zoomedIn.follow(
        _point(kRayLockTravel / 10, 0),
      );

      expect(released, isNotEmpty);
    });
  });

  // 🗣️F-256-Q1 (유저 2026-10-06): 「가른다 — AE 처럼 Scale X · Y」. A row can
  // be stretched along one axis, and the guides are the canvas's: the
  // session measures where the user is looking and hands the stroke back
  // its own points.
  group('RayLock in a placed row', () {
    /// A row twice as wide and half as tall: its (x, y) shows at (2x, y/2).
    const stretched = GuideSpace(
      toCanvas: GuideTransform(2, 0, 0, 0.5, 0, 0),
      toStroke: GuideTransform(0.5, 0, 0, 2, 0, 0),
    );

    PerspectiveShape towards(List<(double, double)> directions) =>
        PerspectiveShape(
          vanishingPoints: [
            for (final (dx, dy) in directions)
              VanishingPointTowards(dx: dx, dy: dy),
          ],
          eyeLevel: GuideAxis(origin: _point(0, 0), angleDegrees: 0),
        );

    test('a point lands where the ray comes nearest the pen ON THE CANVAS', () {
      final session = RayLock.ofGuides(
        guides: _guidesWith(towards([(1, 1)])),
        // Shown at (20, 20).
        start: _point(10, 40),
        zoom: 1,
        space: stretched,
      )!;

      // Shown at (60, 35): the canvas's diagonal through (20, 20) comes
      // nearest it at (47.5, 47.5).
      final released = session.follow(_point(30, 70));

      final shown = stretched.toCanvas.apply(released.last);
      _expectPoint(shown, 47.5, 47.5);
      // …which the row's own pixels would not call the nearest point of
      // that line — the answer measuring in the artwork gave.
      _expectPoint(released.last, 23.75, 95);
    });

    test('the ray that wins is the one the CANVAS shows the stroke along', () {
      // A row ten times as tall as it is drawn: a drag its own pixels call
      // mostly sideways, (10, 6), shows as mostly downward, (10, 60).
      const tall = GuideSpace(
        toCanvas: GuideTransform(1, 0, 0, 10, 0, 0),
        toStroke: GuideTransform(1, 0, 0, 0.1, 0, 0),
      );
      final session = RayLock.ofGuides(
        guides: _guidesWith(towards([(1, 0), (0, 1)])),
        start: _point(0, 0),
        zoom: 1,
        space: tall,
      )!;

      final released = session.follow(_point(10, 6));

      _expectPoint(released.last, 0, 6);
    });

    test('the travel that locks is travel on the CANVAS', () {
      // Shown a quarter the size, ten of the row's pixels are two and a
      // half on the canvas: no direction yet.
      const small = GuideSpace(
        toCanvas: GuideTransform(0.25, 0, 0, 0.25, 0, 0),
        toStroke: GuideTransform(4, 0, 0, 4, 0, 0),
      );
      final slow = RayLock.ofGuides(
        guides: _guidesWith(_horizontalVanishing()),
        start: _point(0, 0),
        zoom: 1,
        space: small,
      )!;
      expect(slow.follow(_point(10, 1)), isEmpty);
      expect(slow.follow(_point(40, 2)), hasLength(2));

      // Shown four times the size, two of them are eight.
      const large = GuideSpace(
        toCanvas: GuideTransform(4, 0, 0, 4, 0, 0),
        toStroke: GuideTransform(0.25, 0, 0, 0.25, 0, 0),
      );
      final quick = RayLock.ofGuides(
        guides: _guidesWith(_horizontalVanishing()),
        start: _point(0, 0),
        zoom: 1,
        space: large,
      )!;
      expect(quick.follow(_point(2, 0.1)), hasLength(1));
    });

    test('a short flick settles on the canvas\'s ray too', () {
      final session = RayLock.ofGuides(
        guides: _guidesWith(towards([(1, 1)])),
        start: _point(10, 40),
        zoom: 1,
        space: stretched,
      )!;
      // Shown at (22, 21): under the lock travel, so it is held.
      expect(session.follow(_point(11, 42)), isEmpty);

      final released = session.finish();

      final shown = stretched.toCanvas.apply(released.single);
      _expectPoint(shown, 21.5, 21.5);
    });
  });

  // 🗣️I-61-Q1 (유저 2026-10-08): 「둘 다 — Shift 는 45° 잠금, 직선 긋기는
  // 도형 도구로」.
  group('RayLock.eightWays', () {
    test('🚨locks onto the nearest of the eight ways — across, down and '
        'both diagonals, either way along each', () {
      for (final (dx, dy, x, y) in const [
        (20.0, 3.0, 120.0, 100.0),
        (-20.0, 2.0, 80.0, 100.0),
        (2.0, 20.0, 100.0, 120.0),
        (15.0, 12.0, 113.5, 113.5),
        (-14.0, 11.0, 87.5, 112.5),
        (10.0, -12.0, 111.0, 89.0),
      ]) {
        final lock = RayLock.eightWays(start: _point(100, 100), zoom: 1);

        final out = lock.follow(_point(100 + dx, 100 + dy));

        expect(out, hasLength(1), reason: '($dx, $dy)');
        _expectPoint(out.single, x, y);
      }
    });
  });

  // 🗣️I-61-Q2 (유저 2026-10-08): 「누르고 있는 동안만 — 누른 그 자리에서부터
  // 잠긴다」.
  group('StrokeLock', () {
    StrokeLock free() =>
        StrokeLock(guides: CutGuides.empty, start: _point(0, 0), zoom: 1);

    test('with Shift up and no guide snapping, each point goes as it '
        'came', () {
      final lock = free();

      _expectPoint(lock.follow(_point(3, 1), shift: false).single, 3, 1);
      _expectPoint(lock.follow(_point(9, -4), shift: false).single, 9, -4);
      expect(lock.finish(), isEmpty);
    });

    test('🚨Shift held from the start holds the stroke to the nearest of '
        'the eight ways from where it began', () {
      final lock = free();

      expect(lock.follow(_point(2, 1), shift: true), isEmpty);
      final out = lock.follow(_point(20, 18), shift: true);

      expect(out, hasLength(2));
      _expectPoint(out[0], 1.5, 1.5);
      _expectPoint(out[1], 19, 19);
      _expectPoint(lock.follow(_point(30, 0), shift: true).single, 15, 15);
    });

    test('🚨pressed in the MIDDLE it locks from where the stroke has got '
        'to — and let go, the stroke is free again from there', () {
      final lock = free();
      _expectPoint(lock.follow(_point(10, 5), shift: false).single, 10, 5);

      expect(lock.follow(_point(12, 9), shift: true), isEmpty);
      final down = lock.follow(_point(11, 25), shift: true);

      expect(down, hasLength(2));
      _expectPoint(down[0], 10, 9);
      _expectPoint(down[1], 10, 25);

      _expectPoint(lock.follow(_point(30, 31), shift: false).single, 30, 31);
    });

    test('pressed and let go again and again in one stroke: each stretch '
        'starts where the last one ended', () {
      final lock = free();

      _expectPoint(lock.follow(_point(20, 3), shift: true).single, 20, 0);
      _expectPoint(lock.follow(_point(25, 7), shift: false).single, 25, 7);
      _expectPoint(
        lock.follow(_point(40, 21), shift: true).single,
        39.5,
        21.5,
      );
      _expectPoint(lock.follow(_point(41, 40), shift: false).single, 41, 40);
    });

    test('a Shift let go before the stroke went far enough to choose still '
        'straightens what it held — and pen-up settles a stretch the '
        'same way', () {
      final lock = free();
      expect(lock.follow(_point(1, 0), shift: true), isEmpty);
      expect(lock.follow(_point(3, 1), shift: true), isEmpty);

      final out = lock.follow(_point(4, 4), shift: false);

      expect(out, hasLength(3));
      _expectPoint(out[0], 1, 0);
      _expectPoint(out[1], 3, 0);
      _expectPoint(out[2], 4, 4);

      expect(lock.follow(_point(6, 5), shift: true), isEmpty);
      _expectPoint(lock.finish().single, 5.5, 5.5);
    });

    test('🚨with a snapping perspective the guides\' ray is the stroke\'s '
        'until Shift is pressed; Shift wins while it is held, and let go '
        'the stroke goes on along a ray of the guides chosen afresh '
        'there', () {
      final lock = StrokeLock(
        guides: _guidesWith(_horizontalVanishing()),
        start: _point(0, 0),
        zoom: 1,
      );

      _expectPoint(lock.follow(_point(20, 3), shift: false).single, 20, 0);
      _expectPoint(lock.follow(_point(50, -80), shift: false).single, 50, 0);
      _expectPoint(lock.follow(_point(52, 20), shift: true).single, 50, 20);
      _expectPoint(lock.follow(_point(80, 30), shift: false).single, 80, 20);
    });
  });

  // 🗣️I-121 (유저 2026-10-21): 「스냅 발생하면 쉬프트 떼기 전까지는
  // 같은스냅 … 스트로크만 떼고 다음 포인트에서 같은 라인의 직선을 그릴 수
  // 있게되는거지. 그걸 기본으로.」
  group('ShiftLine', () {
    StrokeLock strokeFrom(CanvasPoint start, ShiftLine line) => StrokeLock(
      guides: CutGuides.empty,
      start: start,
      zoom: 1,
      line: line,
    );

    /// A stroke under Shift from the origin, locked across: y = 0.
    ShiftLine lockedAcross({bool Function()? held}) {
      final line = ShiftLine(held: held);
      strokeFrom(_point(0, 0), line)
        ..follow(_point(10, 1), shift: true)
        ..follow(_point(20, 2), shift: true)
        ..finish();
      return line;
    }

    test('🚨the next stroke, under the same Shift, goes on along the line '
        'from its press — whichever way it heads', () {
      final line = lockedAcross();
      final press = line.onTheLine(_point(5, 7));
      _expectPoint(press, 5, 0);

      // Heading down — afresh, that would lock down.
      final lock = strokeFrom(press, line);
      _expectPoint(lock.follow(_point(6, 30), shift: true).single, 6, 0);
      _expectPoint(lock.follow(_point(40, 31), shift: true).single, 40, 0);
    });

    test('Shift let go between the strokes: the next chooses afresh', () {
      final line = lockedAcross()..heldNow(false);
      _expectPoint(line.onTheLine(_point(5, 7)), 5, 7);

      final lock = strokeFrom(_point(5, 7), line);
      expect(lock.follow(_point(6, 9), shift: true), isEmpty);
      _expectPoint(lock.follow(_point(6, 30), shift: true).last, 5, 30);
    });

    test('a stroke that goes without Shift lets the line go', () {
      final line = lockedAcross();
      strokeFrom(_point(5, 7), line).follow(_point(6, 9), shift: false);
      _expectPoint(line.onTheLine(_point(5, 7)), 5, 7);
    });

    test('a line Shift locked onto in the middle of a stroke is held too', () {
      final line = ShiftLine();
      strokeFrom(_point(0, 0), line)
        ..follow(_point(10, 10), shift: false)
        ..follow(_point(10, 30), shift: true)
        ..finish();
      _expectPoint(line.onTheLine(_point(3, 50)), 10, 50);
    });

    test('a press in a placed row lands on the line the CANVAS shows', () {
      final line = lockedAcross();
      // The row's (x, y) shows at (2x, y/2) — and back at (x/2, 2y).
      const stretched = GuideSpace(
        toCanvas: GuideTransform(2, 0, 0, 0.5, 0, 0),
        toStroke: GuideTransform(0.5, 0, 0, 2, 0, 0),
      );
      _expectPoint(line.onTheLine(_point(3, 8), space: stretched), 3, 0);
    });

    // 🗣️F-592 (유저 2026-11-15): 「스냅확정되고 첫 선 그려지면 어디에 뭘
    // 어떻게 그리던 거기에 스냅이된단거임. 이상한 규칙 만들지말고」 — the
    // hold ends when Shift is let go and at nothing else, so the line asks
    // what holds it, for as long as it keeps a ray.
    testWidgets('🚨held, the line is kept however long till the next press, '
        'and wherever that falls; let go, it is gone before one', (
      tester,
    ) async {
      var held = true;
      final line = lockedAcross(held: () => held);
      addTearDown(line.letGo);

      await tester.pump(const Duration(seconds: 30));
      _expectPoint(line.onTheLine(_point(5000, 7)), 5000, 0);

      held = false;
      await tester.pump(const Duration(milliseconds: 16));
      // Pressed again: a new hold, with no line of the last.
      held = true;
      _expectPoint(line.onTheLine(_point(5, 7)), 5, 7);
    });

    testWidgets('it asks while it keeps a line, and at no other time', (
      tester,
    ) async {
      var asked = 0;
      final line = ShiftLine(
        held: () {
          asked += 1;
          return true;
        },
      );
      addTearDown(line.letGo);
      await tester.pump(const Duration(seconds: 1));
      expect(asked, 0, reason: 'no line kept yet');

      strokeFrom(_point(0, 0), line)
        ..follow(_point(10, 1), shift: true)
        ..follow(_point(20, 2), shift: true)
        ..finish();
      await tester.pump(const Duration(milliseconds: 100));
      expect(asked, greaterThan(0), reason: 'a line is kept');

      line.letGo();
      final then = asked;
      await tester.pump(const Duration(seconds: 1));
      expect(asked, then, reason: 'let go of');
      _expectPoint(line.onTheLine(_point(5, 7)), 5, 7);
    });
  });

  group('replicateDabs', () {
    final transforms = symmetryTransforms(
      SymmetryShape(
        axis: GuideAxis(origin: _point(100, 0), angleDegrees: 90),
        lineCount: 2,
      ),
    );

    test('no acting symmetry leaves the dabs exactly as they were', () {
      final dabs = [_dab(x: 1, y: 2, sequence: 7)];

      expect(replicateDabs(dabs, const [], firstSequence: 7), same(dabs));
      expect(
        replicateDabs(
          dabs,
          const [GuideTransform.identity()],
          firstSequence: 7,
        ),
        same(dabs),
      );
    });

    test('produces one run per copy, original first', () {
      final dabs = [
        _dab(x: 150, y: 10, sequence: 4),
        _dab(x: 160, y: 10, sequence: 5),
      ];

      final replicated = replicateDabs(dabs, transforms, firstSequence: 4);

      expect(replicated.length, 4);
      _expectPoint(replicated[0].center, 150, 10);
      _expectPoint(replicated[1].center, 160, 10);
      _expectPoint(replicated[2].center, 50, 10);
      _expectPoint(replicated[3].center, 40, 10);
    });

    test('sequence numbers stay contiguous from firstSequence', () {
      final dabs = [
        _dab(x: 150, y: 10, sequence: 9),
        _dab(x: 160, y: 10, sequence: 10),
      ];

      final replicated = replicateDabs(dabs, transforms, firstSequence: 9);

      expect(
        replicated.map((dab) => dab.sequence).toList(),
        [9, 10, 11, 12],
        reason: 'the caller advances _nextSequence by the emitted length',
      );
    });

    test('the original run keeps every field but its position', () {
      final dab = _dab(x: 150, y: 10, sequence: 3, angleDegrees: 22);

      final replicated = replicateDabs([dab], transforms, firstSequence: 3);

      expect(replicated.first.center, dab.center);
      expect(replicated.first.angleDegrees, dab.angleDegrees);
      expect(replicated.first.size, dab.size);
      expect(replicated.first.pressure, dab.pressure);
    });

    test('a mirrored copy mirrors the tip angle too', () {
      // An asymmetric tip drawn on the left must lean the other way on the
      // right, or the two halves are not each other's reflection.
      //
      // 30° is the visual counter-clockwise lean of the tip's major axis, so
      // in y-down canvas space it points up-and-RIGHT. Mirrored across a
      // vertical axis it must point up-and-LEFT, which reads as 150°. The
      // tempting answer, -30°, points down-and-right — that is the mirror
      // across a HORIZONTAL axis. The two differ by 180°, which an ellipse
      // would not notice but a bitmap tip mask certainly would: it would
      // come out upside down.
      final dab = _dab(x: 150, y: 10, sequence: 0, angleDegrees: 30);

      final replicated = replicateDabs([dab], transforms, firstSequence: 0);

      expect(replicated[1].angleDegrees, closeTo(150, 1e-9));
    });

    test('mirroring a tip angle twice returns it unchanged', () {
      // The guard against a mirror that is right up to a half turn: applying
      // the same reflection twice is the identity, and a 180° slip would
      // show up here as a 360° round trip that lands 180° away.
      final reflection = transforms[1];

      for (final angle in [0.0, 30.0, 95.0, -140.0]) {
        final once = reflection.mapTipAngleDegrees(angle);
        final twice = reflection.mapTipAngleDegrees(once);
        expect(
          twice,
          closeTo(angle, 1e-9),
          reason: 'reflecting $angle twice should come home',
        );
      }
    });

    test('a rotational copy turns the tip by the rotation', () {
      final rotational = symmetryTransforms(
        SymmetryShape(
          axis: GuideAxis(origin: _point(0, 0), angleDegrees: 90),
          lineCount: 4,
          lineSymmetry: false,
        ),
      );
      final dab = _dab(x: 10, y: 0, sequence: 0, angleDegrees: 0);

      final replicated = replicateDabs([dab], rotational, firstSequence: 0);

      // Copy 1 is a quarter turn clockwise; the tip angle is measured the
      // other way round, so it reads as -90.
      expect(replicated[1].angleDegrees, closeTo(-90, 1e-9));
    });

    test('a sixteen-line kaleidoscope emits sixteen runs', () {
      final wide = symmetryTransforms(
        SymmetryShape(
          axis: GuideAxis(origin: _point(0, 0), angleDegrees: 90),
          lineCount: maxSymmetryLineCount,
        ),
      );
      final dabs = [_dab(x: 30, y: 40, sequence: 0), _dab(x: 31, y: 41)];

      final replicated = replicateDabs(dabs, wide, firstSequence: 0);

      expect(replicated.length, maxSymmetryLineCount * 2);
      expect(replicated.last.sequence, maxSymmetryLineCount * 2 - 1);
    });

    test('replication preserves spacing, because the maps are rigid', () {
      // Spacing is computed once, before replication; a copy that stretched
      // it would show as a different dab density on one side.
      final dabs = [
        _dab(x: 150, y: 0),
        _dab(x: 160, y: 0),
        _dab(x: 170, y: 0),
      ];

      final replicated = replicateDabs(dabs, transforms, firstSequence: 0);

      double gap(BrushDab a, BrushDab b) =>
          (a.center.x - b.center.x).abs() + (a.center.y - b.center.y).abs();
      expect(gap(replicated[0], replicated[1]), closeTo(10, 1e-9));
      expect(gap(replicated[3], replicated[4]), closeTo(10, 1e-9));
    });
  });
}
