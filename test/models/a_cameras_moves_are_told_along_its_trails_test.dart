import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:anicel/src/core/convex_clip.dart';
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
  }) {
    final over = (from: 0, to: walk.length - 1);
    final trails = trailsAlong(walk);
    return cameraMoveMarks(
      (
        trails: trails,
        moves: [over],
        said: [for (final text in called) (over: over, text: text)],
      ),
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

  Offset middleOf(SheetWords words) {
    final box = boxOf(words);
    return (box[0] + box[2]) / 2;
  }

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

    test('and none on a trail with no room for one, or that goes nowhere', () {
      expect(headsIn(along(const [Offset.zero, Offset(12, 0)])), hasLength(4));
      expect(headsIn(along(const [Offset.zero, Offset(11, 0)])), isEmpty);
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
        greaterThan(1.2 * 12 * (6 * 0.62 + 1)),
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

    test('are left out where the way between its keys is shorter than they '
        'are, or folds back on itself', () {
      expect(wordsIn(along(const [Offset.zero, Offset(60, 0)])), hasLength(1));
      // …by a hair too: they are about 57 wide.
      expect(wordsIn(along(const [Offset.zero, Offset(55, 0)])), isEmpty);
      expect(
        wordsIn(along(const [Offset.zero, Offset(40, 0), Offset.zero])),
        isEmpty,
      );
    });

    test('stand clear of the words already there — and are left out where '
        'every place is written on', () {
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
            drawn: [written(const Rect.fromLTRB(-50, -50, 500, 150))],
          ),
        ),
        isEmpty,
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
      const width = 12 * (6 * 0.62 + 1);
      expect(
        (middleOf(moved).dx - middleOf(first).dx).abs(),
        greaterThan(width / 2),
        reason: 'the side runs beside them now',
      );
    });
  });
}
