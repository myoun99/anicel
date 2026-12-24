import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_work_marks.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/services/camera_path.dart';

/// I-89-Q9 — a layer's position walks a path by the camera's code (유저
/// 2026-10-12: 「같은 코드로 레이어 위치 레인에도」): a point where the
/// camera has its frame, crossed square to the surface at every key, its
/// label beside the cross where the path leaves room — below and right,
/// below and left, above and right, above and left (「이름 내가 카메라에서
/// 말한대로 오른쪽아래,왼쪽아래 이런순으로 두려고 시도」).
void main() {
  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);

  /// Right, then down and right: frame 0 → 10 → 20.
  final lane = PropertyTrack<CanvasPoint>()
      .withKey(0, p(0, 0))
      .withKey(10, p(100, 0))
      .withKey(20, p(200, 100));

  CameraPath pathOf(PropertyTrack<CanvasPoint> lane, {int axisOffset = 0}) =>
      CameraPath.ofLane(lane, axisOffset: axisOffset)!;

  // The canvas's: a row's path says no camera's move, though they have the
  // letters for one (I-232).
  const sizes = CameraMarkSizes(
    frameWidth: 1.8,
    trailWidth: 1.4,
    labelSize: 12,
    crossArm: 5,
    crossWidth: 1.6,
    labelInset: 4,
    arrowHead: 6,
    moveSize: 14,
  );

  Offset same(Offset point) => point;

  List<SheetMark> marksOf(
    CameraPath path, {
    CameraMarkSizes at = sizes,
    List<Rect> written = const [],
  }) => cameraPathMarks(
    path,
    place: same,
    sizes: at,
    layer: SheetPaintLayer.picture,
    defById: CameraInstructionSet.standard.defById,
    written: written,
  ).toList();

  List<SheetWords> wordsIn(Iterable<SheetMark> marks) =>
      marks.whereType<SheetWords>().toList();

  void expectPoints(List<Offset> actual, List<Offset> expected) {
    expect(actual, hasLength(expected.length));
    for (final (index, point) in expected.indexed) {
      expect(actual[index].dx, closeTo(point.dx, 1e-9), reason: '#$index');
      expect(actual[index].dy, closeTo(point.dy, 1e-9), reason: '#$index');
    }
  }

  group('told apart into its X and its Y', () {
    final halves = (
      x: PropertyTrack<double>()
          .withKey(0, 0)
          .withKey(10, 100)
          .withKey(20, 200),
      y: PropertyTrack<double>().withKey(10, 0).withKey(20, 100),
    );
    test('🎯it is the path the two walk together: a point on every frame '
        'either is keyed on, and between them where the two stand', () {
      final path = CameraPath.ofHalves(halves, rest: p(7, 7))!;
      expect([for (final key in path.keys) key.frameIndex], [0, 10, 20]);
      expectPoints(
        [for (final key in path.keys) key.corners.single],
        const [Offset.zero, Offset(100, 0), Offset(200, 100)],
      );
      expectPoints(path.frameAt(15), const [Offset(150, 50)]);
    });

    test('a half with no key walks at rest, on the cut\'s own frames', () {
      final path = CameraPath.ofHalves(
        (x: halves.x, y: PropertyTrack.empty()),
        rest: p(7, 9),
        axisOffset: 4,
      )!;
      expect(path.firstFrame, -4);
      expectPoints(path.frameAt(1), const [Offset(50, 9)]);
    });

    test('two that move nothing walk none', () {
      expect(
        CameraPath.ofHalves(
          (x: PropertyTrack<double>().withKey(3, 5), y: PropertyTrack.empty()),
          rest: p(0, 0),
        ),
        isNull,
      );
    });
  });

  test('its keys stand at their values, and between them it is where the '
      'lane takes it at that time — one trail, through every frame and the '
      'half between', () {
    final path = pathOf(lane);
    expect([for (final key in path.keys) key.frameIndex], [0, 10, 20]);
    expect([for (final key in path.keys) key.corners], [
      [Offset.zero],
      [const Offset(100, 0)],
      [const Offset(200, 100)],
    ]);
    expect([for (final key in path.keys) key.role], [
      CameraKeyRole.first,
      CameraKeyRole.between,
      CameraKeyRole.last,
    ]);
    expectPoints(path.frameAt(5), const [Offset(50, 0)]);

    final trails = [
      for (final mark in marksOf(path))
        if (mark is SheetStroke && mark.argb == cameraTrailArgb) mark,
    ];
    expect(trails, hasLength(1), reason: 'a point draws one');
    expect(trails.single.points, hasLength(41));
    expectPoints(
      [for (final half in [10, 11, 30]) trails.single.points[half]],
      const [Offset(50, 0), Offset(55, 0), Offset(150, 50)],
    );
  });

  test('a point has no frame to draw: its cross stands square to the '
      'surface, and its label beside it where the path either side leaves '
      'room', () {
    final marks = marksOf(pathOf(lane));
    expect(
      [for (final mark in marks) if (mark is SheetStroke && mark.closed) mark],
      isEmpty,
    );
    final arms = [
      for (final mark in marks)
        if (mark is SheetStroke && !mark.closed && mark.points.length == 2)
          mark,
    ];
    expect(arms, hasLength(6), reason: 'two arms a key');
    for (final arm in arms) {
      final run = arm.points[1] - arm.points[0];
      expect(
        run.dx == 0 || run.dy == 0,
        isTrue,
        reason: 'square to the surface: $run',
      );
    }

    final labels = wordsIn(marks);
    expect(labels.map((label) => label.text), ['1f', '11f', '21f']);
    expect(labels.map((label) => label.argb), [
      cameraInArgb,
      cameraBetweenArgb,
      cameraOutArgb,
    ]);
    expect(labels.first.size, sizes.labelSize);
    // Frame 0: frame 1 level on its right — below and right is free.
    expectPoints([labels[0].slot.topLeft], const [Offset(4, 4)]);
    expect((labels[0].h, labels[0].v), (SheetAlign.start, SheetAlign.start));
    // Frame 10 at (100, 0): 9 level on its left, 11 below and right of it —
    // below and left.
    expect(labels[1].slot.right, closeTo(100 - 4, 1e-9));
    expect(labels[1].slot.top, closeTo(4, 1e-9));
    expect((labels[1].h, labels[1].v), (SheetAlign.end, SheetAlign.start));
    // Frame 20 at (200, 100): 19 above and left of it.
    expectPoints([labels[2].slot.topLeft], const [Offset(204, 104)]);
  });

  test('a named key is called by its name, and shown in time its frame '
      'stands in the next quarter the path leaves free; an unnamed key\'s '
      'label is its frame already', () {
    final named = pathOf(lane.withKeyName(10, 'A'));
    final label = wordsIn(marksOf(named))[1];
    expect(label.text, 'A');
    expect(label.slot.right, closeTo(100 - 4, 1e-9), reason: 'below-left');

    final inTime = wordsIn(
      cameraPathTicks(
        named,
        place: same,
        every: 5,
        playhead: 0,
        arm: 3,
        width: 1.1,
        labelSize: 10,
        labelGap: 2,
        layer: SheetPaintLayer.picture,
      ),
    );
    expect(
      inTime.map((label) => label.text),
      ['6f', '16f', '11f'],
      reason: 'frames 5 and 15, and the named key\'s',
    );
    final frame = inTime.last;
    expect(frame.argb, cameraBetweenArgb);
    expect(frame.slot.left, closeTo(100 + 2, 1e-9), reason: 'above-right');
    expect(frame.slot.bottom, closeTo(0 - 2, 1e-9));
    expect((frame.h, frame.v), (SheetAlign.start, SheetAlign.end));
  });

  test('a named key\'s frame never stands on its name: both read the path a '
      'frame either side of the key, not the crosses in time either side', () {
    // A peak at 10 between 9 below-left and 11 below-right of it — where
    // the crosses in time, at 5 and 15, both lie below and right.
    final peak = pathOf(
      PropertyTrack<CanvasPoint>()
          .withKey(5, p(30, 40))
          .withKey(8, p(-20, 20))
          .withKey(10, p(0, 0))
          .withKey(11, p(10, 10))
          .withKey(15, p(60, 40))
          .withKeyName(10, 'A'),
    );
    final name = wordsIn(marksOf(peak)).singleWhere((w) => w.text == 'A');
    expect(name.slot.left, closeTo(4, 1e-9), reason: 'above-right');
    expect(name.slot.bottom, closeTo(-4, 1e-9));

    final frame = wordsIn(
      cameraPathTicks(
        peak,
        place: same,
        every: 5,
        playhead: 0,
        arm: 3,
        width: 1.1,
        labelSize: 10,
        labelGap: 2,
        layer: SheetPaintLayer.picture,
      ),
    ).singleWhere((w) => w.text == '11f');
    expect(frame.slot.right, closeTo(-2, 1e-9), reason: 'above-left');
    expect(frame.slot.bottom, closeTo(-2, 1e-9));
    expect((frame.h, frame.v), (SheetAlign.end, SheetAlign.end));
  });

  test('a label beside a cross where another path\'s word stands goes across '
      'from it, off its own path, and its frame into a third quarter; a word '
      'written elsewhere moves nothing', () {
    final own = wordsIn(marksOf(pathOf(lane)));
    final across = wordsIn(
      marksOf(pathOf(lane), written: [own[0].slot]),
    );
    expect(own[0].slot.topLeft, const Offset(4, 4), reason: 'below-right');
    expect(across[0].slot.bottomRight, const Offset(-4, -4));
    expect((across[0].h, across[0].v), (SheetAlign.end, SheetAlign.end));
    expect(across[2].slot, own[2].slot, reason: 'the last key stands far off');
    // The middle key's label, below-left of it, would cover the word's last
    // four points: it goes where it covers none of it.
    expect(own[1].slot.overlaps(own[0].slot), isTrue, reason: 'the premise');
    expect(across[1].slot.overlaps(own[0].slot), isFalse);

    // A path that leaves through the quarter across: it stands above and
    // right, on neither that path nor the word's line.
    final back = wordsIn(
      marksOf(
        pathOf(
          PropertyTrack<CanvasPoint>()
              .withKey(0, p(0, 0))
              .withKey(10, p(-100, -100))
              .withKeyName(0, 'A'),
        ),
        written: [own[0].slot],
      ),
    );
    expect(back[0].slot.bottomLeft, const Offset(4, -4));
    // A word's side of the cross before the path: above and left of one
    // whose path leaves below and right, a label stands below and left.
    final under = wordsIn(
      marksOf(
        pathOf(
          PropertyTrack<CanvasPoint>()
              .withKey(0, p(0, 0))
              .withKey(10, p(100, 100)),
        ),
        written: [across[0].slot],
      ),
    );
    expect(under[0].slot.topRight, const Offset(-4, 4));
    final frame = wordsIn(
      cameraPathTicks(
        pathOf(lane.withKeyName(0, 'A')),
        place: same,
        every: 100,
        playhead: 0,
        arm: 3,
        width: 1.1,
        labelSize: 10,
        labelGap: 2,
        layer: SheetPaintLayer.picture,
        written: [own[0].slot],
      ),
    ).single;
    expect(frame.text, '1f');
    expect(frame.slot.bottomLeft, const Offset(2, -2), reason: 'above-right');
  });

  test('an anchor\'s path is told from a position\'s: every key\'s cross in a '
      'ring of its colour, and its crosses in time in colours of their own', () {
    List<SheetStroke> ringsIn(List<SheetMark> marks) => [
      for (final mark in marks)
        if (mark is SheetStroke && mark.closed) mark,
    ];
    expect(ringsIn(marksOf(pathOf(lane))), isEmpty);
    final rings = ringsIn(marksOf(pathOf(lane), at: sizes.ringed));
    expect([for (final ring in rings) ring.argb], [
      cameraInArgb,
      cameraBetweenArgb,
      cameraOutArgb,
    ]);
    for (final (index, at) in const [
      Offset.zero,
      Offset(100, 0),
      Offset(200, 100),
    ].indexed) {
      for (final point in rings[index].points) {
        expect((point - at).distance, closeTo(5 + 1.6, 1e-9));
      }
    }

    Set<int> inksOf(CameraPathLook look) => {
      for (final mark in cameraPathTicks(
        pathOf(lane),
        place: same,
        every: 4,
        playhead: 8,
        arm: 3,
        width: 1.1,
        labelSize: 10,
        labelGap: 2,
        layer: SheetPaintLayer.picture,
        look: look,
      ))
        if (mark is SheetStroke) mark.argb,
    };
    expect(inksOf(CameraPathLook.own), {
      cameraTickPastArgb,
      cameraBetweenArgb,
      cameraTickAheadArgb,
    });
    for (final look in [CameraPathLook.next, CameraPathLook.anchor]) {
      expect(inksOf(look), {
        look.tickPastArgb,
        cameraBetweenArgb,
        look.tickAheadArgb,
      });
      expect(
        inksOf(look).intersection(inksOf(CameraPathLook.own)),
        {cameraBetweenArgb},
        reason: 'the frame it stands on alone is inked alike',
      );
    }
  });

  test('a lane whose frames run ahead of the cut\'s — a track-SE row\'s — '
      'is read back on the cut\'s', () {
    final ahead = PropertyTrack<CanvasPoint>()
        .withKey(100, p(0, 0))
        .withKey(110, p(100, 0));
    final path = pathOf(ahead, axisOffset: 100);
    expect([for (final key in path.keys) key.frameIndex], [0, 10]);
    expectPoints(path.frameAt(5), const [Offset(50, 0)]);
    expect(wordsIn(marksOf(path)).map((label) => label.text), ['1f', '11f']);
  });

  // 🐛card a-burn-ins-path-counts-its-keys-from-the-cut (검증 2026-12-24).
  test('and under a ruler that counts the film\'s frames it is called by '
      'those, its crosses in time standing on the ruler\'s numbers', () {
    final ahead = PropertyTrack<CanvasPoint>()
        .withKey(102, p(0, 0))
        .withKey(112, p(100, 0));
    final path = CameraPath.ofLane(ahead, axisOffset: 102, counted: 102)!;
    expect([for (final key in path.keys) key.frameIndex], [0, 10]);
    expect(
      wordsIn(marksOf(path)).map((label) => label.text),
      ['103f', '113f'],
    );
    final inTime = wordsIn(
      cameraPathTicks(
        path,
        place: same,
        every: 5,
        playhead: 0,
        arm: 3,
        width: 1.1,
        labelSize: 10,
        labelGap: 2,
        layer: SheetPaintLayer.picture,
      ),
    );
    expect(
      inTime.map((label) => label.text),
      ['106f', '111f'],
      reason: 'the film\'s 105 and 110, the cut\'s 3 and 8',
    );
    // Told apart into its X and its Y, the same.
    final halves = CameraPath.ofHalves(
      (
        x: PropertyTrack<double>().withKey(102, 0).withKey(112, 100),
        y: PropertyTrack.empty(),
      ),
      rest: p(0, 0),
      axisOffset: 102,
      counted: 102,
    )!;
    expect(
      wordsIn(marksOf(halves)).map((label) => label.text),
      ['103f', '113f'],
    );
  });

  test('one that walks nowhere has no path: one key, or none, or every key '
      'at one place', () {
    expect(
      CameraPath.ofLane(
        PropertyTrack<CanvasPoint>().withKey(0, p(5, 5)).withKey(9, p(5, 5)),
      ),
      isNull,
    );
    expect(
      CameraPath.ofLane(PropertyTrack<CanvasPoint>().withKey(0, p(5, 5))),
      isNull,
    );
    expect(CameraPath.ofLane(PropertyTrack<CanvasPoint>()), isNull);
    expect(CameraPath.ofLane(lane), isNotNull, reason: '⛔전제');
  });
}
