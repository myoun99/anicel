import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/line_arrowheads.dart';
import 'package:anicel/src/services/arrow_line_path.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shape tool's line with heads (🗣️I-190-Q7, 유저 2026-12-04: 「직선에
/// 화살촉(시작 · 끝 · 양쪽)」): the one path both types draw — a triangle at
/// each end named, its point where the line ended, walked once — and the
/// value the line tile keeps.
void main() {
  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);

  List<(double, double)> placesOf(Iterable<CanvasPoint> points) => [
    for (final point in points)
      (
        (point.x * 1000).roundToDouble() / 1000,
        (point.y * 1000).roundToDouble() / 1000,
      ),
  ];

  // tan 30° of a head 40 long, to a thousandth.
  const wing = 23.094;
  final line = [p(100, 200), p(220, 200)];

  group('the path', () {
    test('no heads is the line itself', () {
      expect(arrowLinePath(line, LineArrowheads.none), same(line));
    });

    test('a head at the end: the line to its base, round its outline to its '
        'point where the line ended, and back to its base', () {
      expect(
        placesOf(
          arrowLinePath(
            line,
            const LineArrowheads(ends: ArrowEnds.end, size: 40),
          ),
        ),
        [(100, 200), (180, 200), (180, wing + 200), (220, 200),
          (180, 200 - wing), (180, 200)],
      );
    });

    test('a head at the start: begun at its base, round it, and on along '
        'the line', () {
      expect(
        placesOf(
          arrowLinePath(
            line,
            const LineArrowheads(ends: ArrowEnds.start, size: 40),
          ),
        ),
        [(140, 200), (140, 200 - wing), (100, 200), (140, wing + 200),
          (140, 200), (220, 200)],
      );
    });

    test('both: one at each end, and no part of the path walked twice', () {
      final path = arrowLinePath(
        line,
        const LineArrowheads(ends: ArrowEnds.both, size: 40),
      );
      expect(placesOf(path).first, (140, 200));
      expect(placesOf(path)[2], (100, 200), reason: 'the start\'s point');
      expect(placesOf(path)[7], (220, 200), reason: 'the end\'s point');
      expect(path, hasLength(10));
      final walked = <String>{};
      for (var i = 0; i + 1 < path.length; i += 1) {
        final a = placesOf([path[i]]).single;
        final b = placesOf([path[i + 1]]).single;
        final sorted = [a.toString(), b.toString()]..sort();
        expect(
          walked.add(sorted.join(' — ')),
          isTrue,
          reason: 'the part from $a to $b walked again',
        );
      }
    });

    test('its sides are 30° from the line at its point', () {
      final path = arrowLinePath(
        [p(0, 0), p(60, 80)],
        const LineArrowheads(ends: ArrowEnds.end, size: 25),
      );
      final tip = path[3];
      final base = path[1];
      for (final side in [path[2], path[4]]) {
        final toBase = math.atan2(base.y - tip.y, base.x - tip.x);
        final toSide = math.atan2(side.y - tip.y, side.x - tip.x);
        var apart = (toSide - toBase).abs();
        if (apart > math.pi) {
          apart = 2 * math.pi - apart;
        }
        expect(apart, closeTo(math.pi / 6, 1e-9));
      }
      expect(
        math.sqrt(math.pow(tip.x - base.x, 2) + math.pow(tip.y - base.y, 2)),
        closeTo(25, 1e-9),
        reason: 'as long as it is set',
      );
    });

    test('a head is as long as its segment lets it be — half of it where '
        'the one segment has a head at each end', () {
      expect(
        placesOf(
          arrowLinePath(
            line,
            const LineArrowheads(ends: ArrowEnds.end, size: 500),
          ),
        )[1],
        (100, 200),
        reason: 'its base at the start',
      );
      final both = placesOf(
        arrowLinePath(
          line,
          const LineArrowheads(ends: ArrowEnds.both, size: 500),
        ),
      );
      expect(both[0], (160, 200));
      expect(both[5], (160, 200), reason: 'the two bases meet halfway');
    });

    test('on a path of more than one segment, each head stands on its end '
        'segment, as long as that segment lets it be, and the middle is '
        'kept', () {
      final both = placesOf(
        arrowLinePath(
          [p(0, 0), p(100, 0), p(100, 100)],
          const LineArrowheads(ends: ArrowEnds.both, size: 100),
        ),
      );
      expect(
        both[0],
        (100, 0),
        reason: 'the whole first segment, its own length — not half: the '
            'two heads do not share it',
      );
      expect(both[5], (100, 0), reason: 'the middle');
      expect(both[6], (100, 0), reason: 'the whole last segment');
    });

    test('a segment that goes nowhere has no way to point, and no head', () {
      final still = [p(5, 5), p(5, 5)];
      expect(
        placesOf(
          arrowLinePath(
            still,
            const LineArrowheads(ends: ArrowEnds.both, size: 10),
          ),
        ),
        [(5, 5), (5, 5)],
      );
    });
  });

  group('the value', () {
    test('which ends carry a head', () {
      expect(LineArrowheads.none.atStart, isFalse);
      expect(LineArrowheads.none.atEnd, isFalse);
      const start = LineArrowheads(ends: ArrowEnds.start);
      expect((start.atStart, start.atEnd), (true, false));
      const end = LineArrowheads(ends: ArrowEnds.end);
      expect((end.atStart, end.atEnd), (false, true));
      const both = LineArrowheads(ends: ArrowEnds.both);
      expect((both.atStart, both.atEnd), (true, true));
    });

    test('a size past its reach stops at it', () {
      expect(
        LineArrowheads.none.copyWith(size: 9000).size,
        LineArrowheads.mostSize,
      );
      expect(
        LineArrowheads.none.copyWith(size: 0).size,
        LineArrowheads.leastSize,
      );
    });

    test('is written and read back whole, and a part it cannot read keeps '
        'its default', () {
      const set = LineArrowheads(ends: ArrowEnds.both, size: 31);
      expect(LineArrowheads.fromJson(set.toJson()), set);
      expect(set, isNot(LineArrowheads.none));
      expect(set.hashCode, isNot(LineArrowheads.none.hashCode));
      expect(
        LineArrowheads.fromJson({'ends': 'sideways', 'size': 12}),
        const LineArrowheads(size: 12),
      );
      expect(
        LineArrowheads.fromJson({'ends': 'end', 'size': 'big'}),
        const LineArrowheads(ends: ArrowEnds.end),
      );
      expect(LineArrowheads.fromJson(null), LineArrowheads.none);
    });
  });
}
