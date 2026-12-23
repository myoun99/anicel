import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:anicel/src/core/convex_clip.dart';
import 'package:anicel/src/core/neighbour_pairs.dart';
import 'package:anicel/src/core/point_bounds.dart';
import 'package:anicel/src/models/camera_move_marks.dart';
import 'package:anicel/src/models/camera_work_marks.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:flutter_test/flutter_test.dart';

/// I-232 (유저 2026-12-22: 「궤도 위에 … 궤도에 화살표같은 어디를 향하는건지
/// 알려주는 방향도 그려줄것. 꼭짓점의 궤도마다. 끝나는곳전부분에」) — where
/// the arrowheads and the words of a camera's moves stand along its trails.
void main() {
  const sizes = CameraMarkSizes(
    frameWidth: 1.8,
    trailWidth: 1.4,
    labelSize: 10,
    crossArm: 5,
    crossWidth: 1.6,
    labelInset: 4,
    arrowHead: 6,
    moveSize: 12,
  );

  /// A 160×90 frame's corners.
  const corners = [
    Offset.zero,
    Offset(160, 0),
    Offset(160, 90),
    Offset(0, 90),
  ];

  /// The trails a frame's corners draw as it goes through [walk].
  List<List<Offset>> trailsAlong(List<Offset> walk) => [
    for (final corner in corners) [for (final at in walk) corner + at],
  ];

  /// The frame at [at], as a surface draws it.
  SheetStroke frameAt(Offset at) => SheetStroke(
    SheetPaintLayer.picture,
    points: [for (final corner in corners) corner + at],
    argb: 0xFF000000,
    width: 1,
    closed: true,
  );

  /// What is written along [walk], one move from its first point to its
  /// last called [called], over the frames at its ends and [drawn].
  List<SheetMark> along(
    List<Offset> walk, {
    List<String> called = const ['A→B PAN'],
    List<SheetMark> drawn = const [],
    List<List<Offset>> worn = const [],
  }) {
    final over = (from: 0, to: walk.length - 1);
    final trails = trailsAlong(walk);
    return cameraMoveMarks(
      (
        trails: trails,
        moves: [over],
        said: [for (final text in called) (over: over, text: text)],
      ),
      among: (
        drawn: [
          for (final trail in trails)
            SheetStroke(
              SheetPaintLayer.picture,
              points: trail,
              argb: cameraTrailArgb,
              width: 1,
            ),
          frameAt(walk.first),
          frameAt(walk.last),
          ...drawn,
        ],
        worn: worn,
      ),
      sizes: sizes,
      layer: SheetPaintLayer.picture,
    ).toList();
  }

  List<SheetStroke> headsIn(List<SheetMark> marks) =>
      marks.whereType<SheetStroke>().toList();

  List<SheetWords> wordsIn(List<SheetMark> marks) =>
      marks.whereType<SheetWords>().toList();

  /// The corners of [words]' slot as it is turned.
  List<Offset> boxOf(SheetWords words) {
    final right = Offset.fromDirection(words.turn);
    final down = Offset(-right.dy, right.dx);
    return [
      words.slot.topLeft,
      words.slot.topLeft + right * words.slot.width,
      words.slot.topLeft +
          right * words.slot.width +
          down * words.slot.height,
      words.slot.topLeft + down * words.slot.height,
    ];
  }

  /// The corners of what [words] cover, about: their slot has half their
  /// width to spare.
  List<Offset> writtenBy(SheetWords words) {
    final [topLeft, topRight, bottomRight, bottomLeft] = boxOf(words);
    final spare = (topRight - topLeft) / 6;
    return [
      topLeft + spare,
      topRight - spare,
      bottomRight - spare,
      bottomLeft + spare,
    ];
  }

  Offset middleOf(SheetWords words) {
    final box = boxOf(words);
    return (box[0] + box[2]) / 2;
  }

  List<Offset> cornersOf(Rect rect) => [
    rect.topLeft,
    rect.topRight,
    rect.bottomRight,
    rect.bottomLeft,
  ];

  /// How far level [words] stand off the nearest of the lines the corners
  /// of a camera going across draw.
  double offTheTrails(SheetWords words) => [
    for (final line in [0.0, 90.0])
      for (final edge in [words.slot.top, words.slot.bottom])
        (line - edge).abs(),
  ].reduce(math.min);

  const right = [Offset.zero, Offset(120, 0), Offset(240, 0)];

  group('an arrowhead on every corner\'s trail', () {
    test('stands just before its end and points the way it goes there', () {
      final heads = headsIn(along(right));
      expect(heads, hasLength(4));
      for (final (index, head) in heads.indexed) {
        final end = corners[index] + const Offset(240, 0);
        final [side, tip, other] = head.points;
        expect(tip.dy, closeTo(end.dy, 1e-9), reason: 'on the trail');
        expect(tip.dx, closeTo(end.dx - 3, 1e-9), reason: 'before the frame');
        for (final arm in [side, other]) {
          expect((arm - tip).distance, closeTo(sizes.arrowHead, 1e-9));
          expect(arm.dx, lessThan(tip.dx), reason: 'it leans back');
        }
        expect(side.dy + other.dy, closeTo(2 * tip.dy, 1e-9));
        expect(side.dy, isNot(closeTo(other.dy, 1)));
        expect(head.width, sizes.trailWidth);
        expect(head.closed, isFalse);
      }
    });

    test('a trail that bends is pointed along as it arrives, not from its '
        'first point to its last', () {
      final head = headsIn(
        along(const [Offset.zero, Offset(100, 0), Offset(100, 100)]),
      ).first;
      final [side, tip, other] = head.points;
      expect(tip.dx, closeTo(100, 1e-9));
      expect(side.dy, lessThan(tip.dy), reason: 'it comes down on its key');
      expect(other.dy, lessThan(tip.dy));
      expect(side.dx + other.dx, closeTo(2 * tip.dx, 1e-9));
    });

    test('is half as long as a trail with no room for a whole one, and '
        'stands on none that goes nowhere', () {
      double longOn(double trail) {
        final heads = headsIn(along([Offset.zero, Offset(trail, 0)]));
        expect(heads, hasLength(4));
        final [side, tip, _] = heads.first.points;
        return (side - tip).distance;
      }

      expect(longOn(13), closeTo(sizes.arrowHead, 1e-9));
      expect(longOn(8), closeTo(4, 1e-9));
      expect(headsIn(along(const [Offset.zero, Offset.zero])), isEmpty);
    });
  });

  group('a move\'s words', () {
    test('lie along a trail, just over it, at its middle — inside what the '
        'camera sweeps', () {
      final words = wordsIn(along(right)).single;
      expect(words.text, 'A→B PAN');
      expect(words.size, sizes.moveSize);
      expect(words.argb, cameraBetweenArgb);
      expect(words.bold, isTrue);
      expect(words.turn, closeTo(0, 1e-9));
      expect(words.h, SheetAlign.center);
      expect(
        words.slot.bottom,
        closeTo(90 - sizes.labelInset, 1e-9),
        reason: 'the bottom right corner\'s: over the top one\'s no frame of '
            'the film would show them',
      );
      expect(words.slot.center.dx, closeTo(160 + 120, 1e-9));
      expect(
        words.slot.width,
        greaterThan(1.2 * 12 * (6 * 0.7 + 1)),
        reason: 'room past them: letters wider than they were taken for are '
            'written, not cut',
      );
    });

    test('read left to right on a trail that goes left, and up on one '
        'straight up or down', () {
      double turnAlong(Offset to) =>
          wordsIn(along([Offset.zero, to])).single.turn;
      expect(turnAlong(const Offset(-240, 0)), closeTo(0, 1e-9));
      expect(turnAlong(const Offset(0, 240)), closeTo(-math.pi / 2, 1e-9));
      expect(turnAlong(const Offset(0, -240)), closeTo(-math.pi / 2, 1e-9));
      expect(turnAlong(const Offset(1e-9, 240)), closeTo(-math.pi / 2, 1e-6));
      expect(turnAlong(const Offset(-200, -200)), closeTo(math.pi / 4, 1e-9));
    });

    test('over a trail that bends they stand off the top of the bend', () {
      final walk = [
        for (var x = 0; x <= 240; x += 10)
          Offset(x.toDouble(), -100 * math.sin(math.pi * x / 240)),
      ];
      final words = wordsIn(along(walk)).single;
      final box = boxOf(words);
      for (final trail in trailsAlong(walk)) {
        for (final point in trail) {
          expect(convexContains(box, point), isFalse, reason: '$point');
        }
      }
    });

    // 🗣️관제 · 검증/메인PC (2026-12-24, card I-232). ↩️They were left out.
    test('🚨stand beside a trail shorter than they are, inside what the '
        'camera sweeps, and across none of its frames\' sides', () {
      final swept = const Rect.fromLTRB(0, 0, 160 + 40, 90).inflate(1e-6);
      for (final (what, walk) in [
        ('shorter', const [Offset.zero, Offset(40, 0)]),
        ('going back', const [Offset(40, 0), Offset.zero]),
        ('folded back on itself', const [
          Offset.zero,
          Offset(40, 0),
          Offset.zero,
        ]),
      ]) {
        final words = wordsIn(
          along(walk, drawn: [frameAt(walk[1])]),
        ).single;
        expect(words.turn, closeTo(0, 1e-9), reason: what);
        final written = writtenBy(words);
        expect(written.every(swept.contains), isTrue, reason: what);
        for (final at in [walk.first, walk[1]]) {
          final sides = frameAt(at).points;
          for (var side = 0; side < 4; side += 1) {
            expect(
              convexIntersection([sides[side], sides[(side + 1) % 4]], written),
              isEmpty,
              reason: '$what, side $side of the frame at $at',
            );
          }
        }
        expect(
          offTheTrails(words),
          closeTo(sizes.labelInset, 1e-9),
          reason: what,
        );
      }
    });

    test('beside a trail they stand in the nearest line of it that is clear '
        '— of what is worn, though a frame\'s side runs through it', () {
      const short = [Offset.zero, Offset(40, 0)];
      List<Offset> band(double top, double bottom) =>
          cornersOf(Rect.fromLTRB(-200, top, 600, bottom));
      SheetWords besideWorn(List<List<Offset>> worn) =>
          wordsIn(along(short, worn: worn)).single;
      // Over the bottom trail and under the top one: either is the first.
      for (final (line, taken) in [
        ('under the top one', band(68, 88)),
        ('over the bottom one', band(2, 22)),
      ]) {
        final words = besideWorn([taken]);
        expect(offTheTrails(words), closeTo(4, 1e-9), reason: line);
        expect(words.slot.top, greaterThan(0), reason: line);
        expect(words.slot.bottom, lessThan(90), reason: line);
        expect(convexIntersection(taken, writtenBy(words)), isEmpty);
      }
      // Both taken, and outside as far as the first line goes: the second.
      final second = besideWorn([band(-20, 18), band(72, 110)]);
      expect(offTheTrails(second), closeTo(4 + 15, 1e-9));
      // A side through the whole first line of both is no reason to leave
      // it.
      final crossed = wordsIn(
        along(
          short,
          drawn: [
            SheetStroke(
              SheetPaintLayer.picture,
              points: cornersOf(const Rect.fromLTRB(-200, 10, 600, 80)),
              argb: 0xFF000000,
              width: 1,
              closed: true,
            ),
          ],
        ),
      ).single;
      expect(offTheTrails(crossed), closeTo(4, 1e-9));
    });

    test('beside a trail that bends they stand off the top of the bend', () {
      // A shake: too bent for words to lie along any of it.
      final shake = [
        for (var step = 0; step <= 6; step += 1)
          Offset(20.0 * step, step.isOdd ? -30 : 0),
      ];
      final written = writtenBy(wordsIn(along(shake)).single);
      for (final trail in trailsAlong(shake)) {
        for (final (from, to) in neighbourPairs(trail)) {
          expect(
            convexIntersection([from, to], written),
            isEmpty,
            reason: '$from to $to',
          );
        }
      }
    });

    test('over a trail as long as they are, by a hair — and beside one a '
        'hair shorter', () {
      // They are about 62 wide.
      double middleOver(double trail) =>
          middleOf(wordsIn(along([Offset.zero, Offset(trail, 0)])).single).dx;
      expect(middleOver(63), closeTo(160 + 63 / 2, 1e-9));
      expect(middleOver(62), isNot(closeTo(160 + 62 / 2, 1)));
    });

    test('are none on a surface that calls its moves elsewhere', () {
      final trails = trailsAlong(right);
      final marks = cameraMoveMarks(
        (
          trails: trails,
          moves: const [(from: 0, to: 2)],
          said: const [(over: (from: 0, to: 2), text: 'A→B PAN')],
        ),
        sizes: const CameraMarkSizes(
          frameWidth: 1.8,
          trailWidth: 1.4,
          labelSize: 10,
          crossArm: 5,
          crossWidth: 1.6,
          labelInset: 4,
          arrowHead: 6,
        ),
        layer: SheetPaintLayer.picture,
      ).toList();
      expect(headsIn(marks), hasLength(4));
      expect(wordsIn(marks), isEmpty);
    });

    test('are read across beside a trail that comes back where it began', () {
      final words = wordsIn(
        along(const [
          Offset.zero,
          Offset(10, 0),
          Offset(10, 10),
          Offset(0, 10),
          Offset.zero,
        ]),
      ).single;
      expect(words.turn, closeTo(0, 1e-9));
    });

    test('keep off what is worn over the picture wherever the camera takes '
        'it, before they keep to a trail', () {
      final first = wordsIn(along(right)).single;
      final moved = wordsIn(
        along(right, worn: [cornersOf(first.slot)]),
      ).single;
      expect(convexIntersection(boxOf(first), writtenBy(moved)), isEmpty);
      // Over every trail, end to end: beside one, clear of them all.
      final bands = [
        for (final y in [0.0, 90.0])
          cornersOf(Rect.fromLTRB(0, y - 20, 400, y - 2)),
      ];
      final beside = wordsIn(along(right, worn: bands)).single;
      for (final band in bands) {
        expect(convexIntersection(band, writtenBy(beside)), isEmpty);
      }
      // …and on it, before they are on other words: those have the trails
      // tried first.
      final onOne = wordsIn(
        along(
          right,
          drawn: [
            SheetWords(
              SheetPaintLayer.picture,
              text: 'x' * 200,
              slot: const Rect.fromLTRB(150, -500, 900, 700),
              size: 10,
              argb: 0xFF000000,
            ),
          ],
          worn: [cornersOf(const Rect.fromLTRB(-500, -500, 150, 700))],
        ),
      ).single;
      expect(writtenBy(onOne).every((at) => at.dx < 150), isTrue);
    });

    test('keep off what is worn where it is, not off all it lies within', () {
      const uphill = [Offset.zero, Offset(200, -200)];
      final first = wordsIn(along(uphill)).single;
      // Within what they lie within, clear of them: they run aslant.
      final corner = pointsBounds(writtenBy(first)).topLeft;
      final beside = cornersOf(corner & const Size(12, 12));
      expect(convexIntersection(beside, writtenBy(first)), isEmpty);
      expect(wordsIn(along(uphill, worn: [beside])).single, first);
    });

    test('stand clear of the words already there — and are written still '
        'where every place is written on', () {
      final first = wordsIn(along(right)).single;
      SheetWords written(Rect slot) => SheetWords(
        SheetPaintLayer.picture,
        text: 'x' * 200,
        slot: slot,
        size: 10,
        argb: 0xFF000000,
      );
      final moved = wordsIn(
        along(right, drawn: [written(first.slot)]),
      ).single;
      expect(
        convexIntersection(boxOf(moved), boxOf(first)),
        isEmpty,
      );
      expect(
        wordsIn(
          along(
            right,
            drawn: [written(const Rect.fromLTRB(-500, -500, 900, 700))],
          ),
        ),
        hasLength(1),
      );
      final two = wordsIn(along(right, called: const ['A→B PAN', 'B→C PAN']));
      expect(two, hasLength(2));
      expect(convexIntersection(boxOf(two[0]), boxOf(two[1])), isEmpty);
    });

    test('a label is in the way as far as it is written, not as far as it '
        'may be', () {
      final first = wordsIn(along(right)).single;
      final label = SheetWords(
        SheetPaintLayer.picture,
        text: 'A',
        slot: Rect.fromLTWH(100, first.slot.top, 400, first.slot.height),
        size: 10,
        argb: 0xFF000000,
      );
      expect(wordsIn(along(right, drawn: [label])).single, first);
    });

    test('stand at the middle of another corner\'s trail before off the '
        'middle of this one\'s', () {
      final first = wordsIn(along(right)).single;
      final label = SheetWords(
        SheetPaintLayer.picture,
        text: 'A',
        slot: Rect.fromLTWH(
          middleOf(first).dx - 24,
          first.slot.top,
          10,
          first.slot.height,
        ),
        size: 10,
        argb: 0xFF000000,
      );
      final moved = wordsIn(along(right, drawn: [label])).single;
      expect(middleOf(moved).dx, closeTo(120, 1e-9));
      expect(moved.slot.bottom, closeTo(90 - sizes.labelInset, 1e-9));
    });

    test('go across as few of the frames\' sides as they can', () {
      final first = wordsIn(along(right)).single;
      // A frame whose left side runs through their middle.
      final across = frameAt(Offset(middleOf(first).dx, 10));
      final moved = wordsIn(along(right, drawn: [across])).single;
      expect(middleOf(moved).dx, isNot(closeTo(middleOf(first).dx, 1)));
      const width = 12 * (6 * 0.7 + 1);
      expect(
        (middleOf(moved).dx - middleOf(first).dx).abs(),
        greaterThan(width / 2),
        reason: 'the side runs beside them now',
      );
    });
  });
}
