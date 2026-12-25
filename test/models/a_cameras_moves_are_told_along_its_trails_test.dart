import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:anicel/src/core/convex_clip.dart';
import 'package:anicel/src/core/point_bounds.dart';
import 'package:anicel/src/models/camera_move_marks.dart';
import 'package:anicel/src/models/camera_work_marks.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/words_written.dart';

/// I-232 (유저 2026-12-22: 「궤도 위에 … 궤도에 화살표같은 어디를 향하는건지
/// 알려주는 방향도 그려줄것. 꼭짓점의 궤도마다. 끝나는곳전부분에」, and
/// 2026-12-25: 「스샷처럼 이름 쓰는곳의 궤도에 적어주기」) — where the
/// arrowheads and the words of a camera's moves stand along its trails.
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

  List<Offset> cornersOf(Rect rect) => [
    rect.topLeft,
    rect.topRight,
    rect.bottomRight,
    rect.bottomLeft,
  ];

  /// What a surface has of [moves] and of what is [said] along [trails],
  /// where there is [drawn] already: the words placed once, among [film] — a
  /// camera at 1 at every point of the trails where none is handed — and all
  /// of it as it is [printed].
  List<SheetMark> told(
    List<List<Offset>> trails, {
    List<CameraTrailStretch> moves = const [],
    List<CameraMoveWords> said = const [],
    List<SheetWords> drawn = const [],
    List<CameraPicture>? film,
    double printed = 1,
  }) {
    final places = cameraWordsPlaces(
      said,
      trails: trails,
      sizes: sizes,
      among: (
        written: [
          for (final words in drawn) (at: words.slot.topLeft, words: words),
        ],
        film:
            film ??
            [
              for (var at = 0; at < trails.first.length; at += 1)
                (
                  frame: [for (final trail in trails) trail[at]],
                  scale: 1,
                  worn: const [],
                ),
            ],
      ),
    );
    return cameraMoveMarks(
      (
        trails: trails,
        moves: moves,
        said: [
          for (final (index, words) in said.indexed)
            (words: words, place: places[index]),
        ],
      ),
      sizes: sizes.scaledBy(printed),
      layer: SheetPaintLayer.picture,
    ).toList();
  }

  /// What is written along [walk], one move from its first point to its
  /// last called [called], where there is [drawn] already, and under what is
  /// [worn] over the picture of a camera that stands at each, at [scale].
  List<SheetMark> along(
    List<Offset> walk, {
    List<String> called = const ['T.U'],
    List<SheetWords> drawn = const [],
    Rect Function(Offset at)? worn,
    double scale = 1,
  }) {
    final over = (from: 0, to: walk.length - 1);
    return told(
      trailsAlong(walk),
      moves: [over],
      said: [for (final text in called) (over: over, text: text)],
      drawn: drawn,
      film: [
        for (final at in walk)
          (
            frame: [for (final corner in corners) corner + at],
            scale: scale,
            worn: worn == null ? const [] : cornersOf(worn(at)),
          ),
      ],
    );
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

  /// Words over the whole of [slot].
  SheetWords writtenOver(Rect slot) => SheetWords(
    SheetPaintLayer.picture,
    text: 'x' * 200,
    slot: slot,
    size: 10,
    argb: 0xFF000000,
  );

  /// The way from the first place to [to], as a camera goes it: a point to
  /// every frame of it.
  List<Offset> going(Offset to) => [
    for (var frame = 0; frame <= 24; frame += 1) to * (frame / 24),
  ];

  final right = going(const Offset(240, 0));

  /// Down and to the right, 300 long: over the top left corner's trail is
  /// what the camera showed before it went.
  final downhill = going(const Offset(240, 180));
  const downhillReads = Offset(0.8, 0.6);
  const downhillUp = Offset(0.6, -0.8);

  /// How far the middle of [words] is along [downhill], and how far over it.
  (double, double) byDownhill(SheetWords words) {
    final middle = middleOf(words);
    return (
      middle.dx * downhillReads.dx + middle.dy * downhillReads.dy,
      middle.dx * downhillUp.dx + middle.dy * downhillUp.dy,
    );
  }

  /// A line of words is a quarter taller than its letters.
  final lineHeight = sizes.moveSize * 1.25;
  final overTheLine = sizes.labelInset + lineHeight / 2;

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
    // 🗣️유저 2026-12-25, over a picture of it: 「스샷처럼 이름 쓰는곳의
    // 궤도에 적어주기」 · 「왼쪽위에 적은게 내가 임시로 적어본거야」.
    test('🎯stand over the middle of the top left corner\'s trail, turned '
        'with it', () {
      final words = wordsIn(along(downhill)).single;
      expect(words.text, 'T.U');
      expect(words.size, sizes.moveSize);
      expect(words.argb, cameraBetweenArgb);
      expect(words.bold, isTrue);
      expect(words.h, SheetAlign.center);
      expect(words.turn, closeTo(math.atan2(0.6, 0.8), 1e-9));
      final (alongIt, over) = byDownhill(words);
      expect(alongIt, closeTo(150, 1e-9));
      expect(over, closeTo(overTheLine, 1e-9));
      expect(
        words.slot.width,
        greaterThan(1.2 * 12 * 3 * 0.7),
        reason: 'room past them: letters wider than they were taken for are '
            'written, not cut',
      );
    });

    test('read left to right on a trail that goes left, and up on one '
        'straight up or down', () {
      double turnAlong(Offset to) =>
          wordsIn(along(going(to))).single.turn;
      expect(turnAlong(const Offset(-240, 0)), closeTo(0, 1e-9));
      expect(turnAlong(const Offset(0, 240)), closeTo(-math.pi / 2, 1e-9));
      expect(turnAlong(const Offset(0, -240)), closeTo(-math.pi / 2, 1e-9));
      expect(turnAlong(const Offset(1e-9, 240)), closeTo(-math.pi / 2, 1e-6));
      expect(turnAlong(const Offset(-200, -200)), closeTo(math.pi / 4, 1e-9));
    });

    test('🎯stand under the line where no frame of the film shows what is '
        'over it — the edge a pan goes along — and at its middle still', () {
      final across = wordsIn(along(right)).single;
      expect(middleOf(across).dx, closeTo(120, 1e-9));
      expect(across.slot.top, closeTo(sizes.labelInset, 1e-9));
      // Read up, over it is to the left: off the film.
      final down = wordsIn(along(going(const Offset(0, 240)))).single;
      expect(middleOf(down).dy, closeTo(120, 1e-9));
      expect(middleOf(down).dx, closeTo(overTheLine, 1e-9));
      // Up and to the right no frame has been where they would stand.
      final uphill = wordsIn(along(going(const Offset(240, -180)))).single;
      expect(middleOf(uphill).dx, closeTo(120 + 0.6 * overTheLine, 1e-9));
      expect(middleOf(uphill).dy, closeTo(-90 + 0.8 * overTheLine, 1e-9));
    });

    // 🗣️유저 2026-12-25 (「그렇게 하자」): 「시계 방향으로 다음 모서리의
    // 궤도에 같은 법으로」.
    test('🎯where the top left corner stands still they are by the next one\'s '
        'round that moves', () {
      SheetWords by(List<Offset> goes) => wordsIn(
        told(
          [
            for (final (index, corner) in corners.indexed)
              [corner, corner + goes[index]],
          ],
          said: const [(over: (from: 0, to: 1), text: 'T.U')],
        ),
      ).single;
      // A zoom into the top left corner.
      final intoIt = by(const [
        Offset.zero,
        Offset(-80, 0),
        Offset(-80, -45),
        Offset(0, -45),
      ]);
      expect(middleOf(intoIt).dx, closeTo(120, 1e-9), reason: 'top right');
      expect(intoIt.slot.top, closeTo(sizes.labelInset, 1e-9));
      final leftSide = by(const [
        Offset.zero,
        Offset.zero,
        Offset.zero,
        Offset(0, -45),
      ]);
      expect(middleOf(leftSide).dy, closeTo(90 - 45 / 2, 1e-9));
      // Too little to be seen for a trail is no trail.
      final hair = by(const [
        Offset(1, 0),
        Offset(-80, 0),
        Offset(-80, -45),
        Offset(0, -45),
      ]);
      expect(middleOf(hair).dx, closeTo(120, 1e-9));
      // And where no corner has any, they are written still.
      expect(
        by(const [Offset.zero, Offset.zero, Offset.zero, Offset.zero]).text,
        'T.U',
      );
    });

    test('🎯by a trail that turns sharply they stand off the farthest it '
        'bends, over it as under it', () {
      // Up to a corner and down again, where the camera has shown what is
      // over it: the turn stands ten over the line between the words' ends.
      final over = wordsIn(
        told(
          trailsAlong(const [
            Offset(-60, -70),
            Offset.zero,
            Offset(20, -30),
            Offset(40, 0),
          ]),
          said: const [(over: (from: 1, to: 3), text: 'T.U')],
        ),
      ).single;
      expect(middleOf(over).dx, closeTo(20, 1e-9));
      expect(middleOf(over).dy, closeTo(-30 - overTheLine, 1e-9));
      // Down to one and up again, all over it taken.
      final under = wordsIn(
        along(
          const [Offset.zero, Offset(20, 30), Offset(40, 0)],
          drawn: [writtenOver(const Rect.fromLTRB(-500, -500, 900, 31))],
        ),
      ).single;
      expect(middleOf(under).dx, closeTo(20, 1e-9));
      expect(middleOf(under).dy, closeTo(30 + overTheLine, 1e-9));
    });

    // 🗣️관제 · 검증/메인PC (2026-12-24, card I-232). ↩️They were left out,
    // and then stood beside whichever trail had room for them.
    test('🚨a trail shorter than they are has them over its middle too', () {
      final words = wordsIn(
        along(going(const Offset(8, 6))),
      ).single;
      final (alongIt, over) = byDownhill(words);
      expect(alongIt, closeTo(5, 1e-9));
      expect(over.abs(), closeTo(overTheLine, 1e-9));
      expect(words.turn, closeTo(math.atan2(0.6, 0.8), 1e-9));
    });

    test('are none on a surface that calls its moves elsewhere', () {
      final marks = cameraMoveMarks(
        (
          trails: trailsAlong(right),
          moves: const [(from: 0, to: 24)],
          said: const [
            (
              words: (over: (from: 0, to: 24), text: 'T.U'),
              place: (corner: 0, along: 0.5, toward: Offset(120, -10)),
            ),
          ],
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

    test('are read across by a trail that comes back where it began', () {
      final words = wordsIn(
        along(const [
          Offset.zero,
          Offset(2, 0),
          Offset(2, 2),
          Offset(0, 2),
          Offset.zero,
        ]),
      ).single;
      expect(words.turn, closeTo(0, 1e-9));
    });

    // 🗣️유저 2026-12-25 (「그렇게 하자」): 「그 궤도 위에서만 비켜 선다.
    // 다른 모서리로 가지 않는다」.
    test('🎯go along the same trail off what is written there, no farther '
        'than they must — and never to another corner\'s', () {
      final first = wordsIn(along(downhill)).single;
      final moved = wordsIn(
        along(
          downhill,
          drawn: [
            writtenOver(
              Rect.fromCenter(center: middleOf(first), width: 12, height: 12),
            ),
          ],
        ),
      ).single;
      expect(moved.turn, closeTo(first.turn, 1e-9));
      final (alongIt, over) = byDownhill(moved);
      expect(over, closeTo(overTheLine, 1e-9), reason: 'over the line still');
      expect((alongIt - 150).abs(), inInclusiveRange(15, 45));
    });

    test('stand under it where what is over it is taken a long way', () {
      // From 2 over the line up, a hundred either side of its middle.
      final corner = downhillReads * 50 + downhillUp * 62;
      final taken = SheetWords(
        SheetPaintLayer.picture,
        text: 'x' * 200,
        slot: Rect.fromLTWH(corner.dx, corner.dy, 200, 60),
        size: 10,
        argb: 0xFF000000,
        turn: math.atan2(0.6, 0.8),
      );
      final moved = wordsIn(along(downhill, drawn: [taken])).single;
      final (alongIt, over) = byDownhill(moved);
      expect(over, closeTo(-overTheLine, 1e-9));
      expect(alongIt, closeTo(150, 1e-9));
    });

    test('keep off what is worn over the picture wherever the camera takes '
        'it', () {
      final first = wordsIn(along(right)).single;
      final moved = wordsIn(along(right, worn: (_) => first.slot)).single;
      expect(convexIntersection(boxOf(first), moveWordsWritten(moved)), isEmpty);
      expect(moved.slot.top, first.slot.top, reason: 'by the same trail');
      // …and are on it before they are on other words.
      final onOne = wordsIn(
        along(
          right,
          drawn: [writtenOver(const Rect.fromLTRB(110, -500, 900, 700))],
          worn: (_) => const Rect.fromLTRB(-500, -500, 110, 700),
        ),
      ).single;
      expect(moveWordsWritten(onOne).every((at) => at.dx < 110), isTrue);
    });

    test('keep off what is worn where it is, not off all it lies within', () {
      final uphill = going(const Offset(200, -200));
      final first = wordsIn(along(uphill)).single;
      // Within what they lie within, clear of them: they run aslant.
      final corner = pointsBounds(moveWordsWritten(first)).topLeft;
      final beside = corner & const Size(8, 8);
      expect(
        convexIntersection(cornersOf(beside), moveWordsWritten(first)),
        isEmpty,
      );
      expect(wordsIn(along(uphill, worn: (_) => beside)).single, first);
    });

    group('where what the camera carries over the picture sweeps the whole of '
        'the trail', () {
      // Too near the frame's left for words to stand before it, so none by
      // [right] are read but after it has gone by.
      Rect carried(Offset at) => const Rect.fromLTRB(20, 0, 110, 40).shift(at);

      test('🎯they stand in the film still, where some frame has them to be '
          'read', () {
        final under = wordsIn(along(right, worn: carried)).single;
        expect(under.slot.top, closeTo(sizes.labelInset, 1e-9));
        // At the middle, 120, they are under it from the first.
        expect(middleOf(under).dx, closeTo(132, 1e-9));
      });

      test('🎯…and where they are read as long as they are hidden, no farther '
          'off the middle than that takes', () {
        // Resting with what it carries from 80 to 170: beside it they are
        // hidden in twelve frames, and read in twelve.
        final rested = [
          for (final at in right) ...[
            at,
            if (at.dx == 60)
              for (var frame = 0; frame < 10; frame += 1) at,
          ],
        ];
        final under = wordsIn(along(rested, worn: carried)).single;
        expect(under.slot.top, closeTo(sizes.labelInset, 1e-9));
        expect(middleOf(under).dx, closeTo(192, 1e-9));
      });

      test('they are read on the canvas at least where no frame of the film '
          'has them', () {
        final over = wordsIn(
          along(
            right,
            worn: (at) => const Rect.fromLTRB(5, 0, 155, 40).shift(at),
          ),
        ).single;
        expect(over.slot.bottom, closeTo(-sizes.labelInset, 1e-9));
        expect(middleOf(over).dx, closeTo(120, 1e-9));
      });
    });

    // 🔬검증/서피스 (2026-12-26): in an exported film the second T.U of a zoom
    // went from place to place along its trail as the frames went by.
    group('where a film writes them one size on every frame, so smaller and '
        'smaller on the canvas as it pulls in', () {
      /// The scale of each of twenty-four frames, pulling in to half of the
      /// first by its top left corner.
      final scales = [
        for (var frame = 0; frame <= 24; frame += 1) 1 - frame / 48,
      ];

      /// The words by the trail its top right corner draws, with something
      /// worn over the picture near there, in a film that writes them [by]
      /// what the frame's scale says.
      SheetWords inAZoom({
        double printed = 1,
        double Function(double scale)? by,
      }) => wordsIn(
        told(
          [
            for (final corner in corners)
              [for (final scale in scales) corner * scale],
          ],
          said: const [(over: (from: 0, to: 24), text: 'T.U')],
          film: [
            for (final scale in scales)
              (
                frame: [for (final corner in corners) corner * scale],
                scale: by == null ? scale : by(scale),
                worn: [
                  for (final corner in cornersOf(
                    const Rect.fromLTRB(112, 0, 152, 27),
                  ))
                    corner * scale,
                ],
              ),
          ],
          printed: printed,
        ),
      ).single;

      test('🎯they stand at one point of the trail on every frame, and on the '
          'canvas', () {
        final onTheCanvas = inAZoom();
        expect(onTheCanvas.slot.top, closeTo(sizes.labelInset, 1e-9));
        for (final scale in scales) {
          final inTheFilm = inAZoom(printed: scale);
          expect(
            middleOf(inTheFilm).dx,
            closeTo(middleOf(onTheCanvas).dx, 1e-9),
          );
          expect(inTheFilm.size, closeTo(sizes.moveSize * scale, 1e-9));
          expect(
            inTheFilm.slot.top,
            closeTo(sizes.labelInset * scale, 1e-9),
            reason: 'as far under the line of the picture as on the canvas',
          );
        }
      });
    });

    test('keep off what they would cover where the film writes them larger '
        'than the canvas does', () {
      final first = wordsIn(along(right)).single;
      // Clear of them by less than as much again as they are.
      final label = SheetWords(
        SheetPaintLayer.picture,
        text: 'A',
        slot: Rect.fromLTWH(
          pointsBounds(moveWordsWritten(first)).right + 6,
          first.slot.top,
          20,
          first.slot.height,
        ),
        size: 10,
        argb: 0xFF000000,
      );
      expect(wordsIn(along(right, drawn: [label])).single, first);
      final wide = wordsIn(along(right, drawn: [label], scale: 2)).single;
      expect(middleOf(wide).dx, lessThan(middleOf(first).dx));

      Rect beside(Offset at) => label.slot;
      expect(wordsIn(along(right, worn: beside)).single, first);
      final off = wordsIn(along(right, worn: beside, scale: 2)).single;
      expect(middleOf(off).dx, lessThan(middleOf(first).dx));
    });

    test('keep off what is worn where the canvas writes them larger than the '
        'film does', () {
      final first = wordsIn(along(right)).single;
      // Over the end of them alone.
      final end = pointsBounds(moveWordsWritten(first)).centerRight;
      final moved = wordsIn(
        along(
          right,
          worn: (_) => Rect.fromCenter(center: end, width: 2, height: 2),
          scale: 0.5,
        ),
      ).single;
      expect(middleOf(moved).dx, isNot(closeTo(middleOf(first).dx, 1)));
    });

    test('are shown by a frame that has room for them as large as the film '
        'writes them', () {
      // The camera has shown ten over the trail before it goes along it.
      const walk = [Offset(0, -10), Offset.zero, Offset(100, 0)];
      SheetWords by(double scale) => wordsIn(
        told(
          trailsAlong(walk),
          said: const [(over: (from: 1, to: 2), text: 'T.U')],
          film: [
            for (final at in walk)
              (
                frame: [for (final corner in corners) corner + at],
                scale: scale,
                worn: const [],
              ),
          ],
        ),
      ).single;
      expect(by(1).slot.top, greaterThan(0), reason: 'they need nineteen');
      expect(by(0.5).slot.bottom, lessThan(0));
    });

    test('are written still where every place is written on, and two on one '
        'stretch stand clear of each other', () {
      expect(
        wordsIn(
          along(
            right,
            drawn: [writtenOver(const Rect.fromLTRB(-500, -500, 900, 700))],
          ),
        ),
        hasLength(1),
      );
      final two = wordsIn(along(right, called: const ['T.U', '回転']));
      expect(two, hasLength(2));
      expect(convexIntersection(moveWordsWritten(two[0]), moveWordsWritten(two[1])), isEmpty);
    });

    test('a label is in the way as far as it is written, not as far as it '
        'may be', () {
      final first = wordsIn(along(right)).single;
      final label = SheetWords(
        SheetPaintLayer.picture,
        text: 'A',
        slot: Rect.fromLTWH(60, first.slot.top, 400, first.slot.height),
        size: 10,
        argb: 0xFF000000,
      );
      expect(wordsIn(along(right, drawn: [label])).single, first);
    });
  });
}
