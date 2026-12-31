import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/guide_transform.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/canvas/ants_strip.dart';
import 'package:anicel/src/ui/canvas/outline_in_hand.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/canvas/selection_drag.dart';

/// Card an-outline-drawn-by-hand-keeps-up-with-the-cursor (유저 2026-12-31):
/// the ants of a line under the hand, as pixels — and what a point the line
/// grows by costs.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const wide = 320;
  const high = 120;
  const size = ui.Size(wide * 1.0, high * 1.0);
  const wall = ui.Rect.fromLTWH(0, 0, 300, 100);

  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);

  SelectionAntsPainter ants({
    double turn = 0,
    List<OutlineInHand> outlines = const [],
    List<List<CanvasPoint>> trails = const [],
    CanvasViewport? view,
  }) => SelectionAntsPainter(
    repaint: AlwaysStoppedAnimation<double>(turn),
    viewport: view ?? CanvasViewport(),
    committed: null,
    screenOffset: ui.Offset.zero,
    outlines: outlines,
    openTrails: trails,
  );

  /// What [paint] draws, a letter a pixel: `b` black, `w` white, `.` none,
  /// `?` anything between.
  Future<List<String>> pixels(void Function(ui.Canvas canvas) paint) async {
    final recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(wide, high);
    final bytes = (await image.toByteData())!;
    image.dispose();
    picture.dispose();
    String letterAt(int x, int y) =>
        switch (bytes.getUint32((y * wide + x) * 4)) {
          0x000000FF => 'b',
          0xFFFFFFFF => 'w',
          0 => '.',
          _ => '?',
        };
    return [
      for (var y = 0; y < high; y += 1)
        [for (var x = 0; x < wide; x += 1) letterAt(x, y)].join(),
    ];
  }

  Future<List<String>> drawn(SelectionAntsPainter painter) =>
      pixels((canvas) => painter.paint(canvas, size));

  // 301 points a pixel apart, past two whole pieces of the strip.
  final straight = [for (var x = 0; x <= 300; x += 1) p(10.0 + x, 20.5)];

  test('🚨are five black and four white, one after another for as long as '
      'the line is, a pixel wide', () async {
    final rows = await drawn(ants(trails: [straight]));

    expect(rows[20].substring(10, 310), ('bbbbbwwww' * 34).substring(0, 300));
    expect(rows[20].substring(0, 10), '.' * 10);
    expect(rows[20].substring(310), '.' * 10);
    for (final beside in [19, 21]) {
      expect(rows[beside], '.' * wide);
    }
  });

  test('🚨and they MARCH: four ninths of a turn on, the pattern has slid four '
      'pixels back', () async {
    final rows = await drawn(ants(turn: 4 / 9, trails: [straight]));

    expect(
      rows[20].substring(10, 310),
      'b${('wwwwbbbbb' * 34).substring(0, 299)}',
    );
  });

  test('a turn is joined, and one too sharp for a point is cut across',
      () async {
    final box = OutlineInHand.of(
      CanvasSelectionShape([
        p(40.5, 20.5),
        p(90.5, 20.5),
        p(90.5, 60.5),
        p(40.5, 60.5),
      ]),
      wall,
    )!;
    final rows = await drawn(ants(outlines: [box]));
    for (final (x, y) in [(40, 20), (90, 20), (90, 60), (40, 60)]) {
      expect(rows[y][x], isNot('.'), reason: 'the corner ($x, $y)');
    }
    expect(rows[19], '.' * wide);
    expect(rows[61], '.' * wide);

    final hairpin = [p(20.5, 50.5), p(200.5, 50.5), p(20.5, 51.5)];
    final turned = await drawn(ants(trails: [hairpin]));
    for (final row in turned) {
      expect(row.substring(203), '.' * (wide - 203));
    }
  });

  test('🚨and it is joined so at every turn, wherever the strip\'s pieces '
      'meet', () async {
    // It turns at its 129th point and its 257th, where a piece ends and the
    // next begins — and with one point more on its first side, inside a
    // piece. Drawn wide, for a joint of a strip a pixel wide is half one.
    final line = [
      for (var i = 0; i < 128; i += 1) p(20.0 + i, 20),
      for (var i = 0; i < 128; i += 1) p(148, 20 + i / 2),
      for (var i = 0; i < 100; i += 1) p(148.0 - i, 84),
    ];
    Future<List<String>> laid(List<CanvasPoint> line) => pixels(
      (canvas) => AntsStrip(line).paint(
        canvas,
        length: line.length,
        then: const [],
        closed: false,
        view: CanvasViewport(),
        phase: 0,
        width: 12,
      ),
    );
    final rows = await laid(line);
    expect(rows[15][152], isNot('.'), reason: '⛔premise: the first joint');
    expect(rows[88][152], isNot('.'), reason: '⛔premise: the second');
    expect(rows, await laid([line.first, p(20.5, 20), ...line.skip(1)]));
  });

  test('copies that overlap have one outline between them', () async {
    OutlineInHand box(double left) => OutlineInHand.of(
      CanvasSelectionShape([
        p(left, 20),
        p(left + 40, 20),
        p(left + 40, 60),
        p(left, 60),
      ]),
      wall,
    )!;
    final rows = await drawn(ants(outlines: [box(40), box(60)]));

    // The sides that stand inside the other are of no outline.
    expect(rows[40], '${'.' * 39}${rows[40][39]}${'.' * 60}${rows[40][100]}'
        '${'.' * (wide - 101)}');
    expect(rows[40][39], isNot('.'));
    expect(rows[40][100], isNot('.'));
    expect(rows[19].substring(40, 100), isNot(contains('.')));
    expect(rows[20], isNot(contains(RegExp('[bw]{2}'))));
  });

  test('and one that stands in what another goes round twice is seen: that '
      'is no inside of it, as it is none of a selection\'s', () async {
    final twiceRound = CanvasSelectionShape([
      p(40.5, 20.5), p(140.5, 20.5), p(140.5, 80.5), p(40.5, 80.5),
      p(40.5, 20.5), //
      p(60.5, 35.5), p(120.5, 35.5), p(120.5, 65.5), p(60.5, 65.5),
      p(60.5, 35.5),
    ]);
    expect(twiceRound.containsPoint(p(90, 50)), isFalse, reason: '⛔premise');
    final within = CanvasSelectionShape([
      p(80, 45), p(100, 45), p(100, 55), p(80, 55), //
    ]);
    final rows = await drawn(
      ants(
        outlines: [
          for (final shape in [twiceRound, within])
            OutlineInHand.of(shape, wall)!,
        ],
      ),
    );
    expect(rows[44].substring(79, 101), isNot(contains('.')));
  });

  group('a lasso', () {
    // A flower that goes out past every side of the wall and back.
    CanvasPoint flower(int i) {
      final turn = i * math.pi * 2 / 97;
      final far = 60 + 70 * math.sin(5 * turn);
      return p(150 + far * 1.6 * math.cos(turn), 50 + far * math.sin(turn));
    }

    MarqueeDrag lasso() => MarqueeDrag(
      pointer: 1,
      shapeKind: CanvasShapeKind.lasso,
      before: null,
      at: flower(0),
      guides: CutGuides(),
      zoom: 1,
    );

    test('🚨shows at every point what its release would land — it and each '
        'copy a guide makes of it, cut at the wall', () {
      final carries = [
        const GuideTransform.identity(),
        const GuideTransform(-1, 0, 0, 1, 300, 0),
      ];
      final drag = lasso();
      var cut = 0;
      for (var i = 1; i < 400; i += 1) {
        drag.update(flower(i));
        final shown = drag.outlines(wall: wall, carries: carries);
        final landing = [
          if (drag.shape() case final drawn?)
            for (final points in guideCopiesOf(drawn.points, carries))
              ?CanvasSelectionShape(points).clippedTo(wall),
        ];
        expect(
          [for (final outline in shown) outline.points],
          [for (final shape in landing) shape.points],
          reason: '$i points',
        );
        cut += shown.any(
          (outline) => outline.points.length != drag.shape()!.points.length,
        ) ? 1 : 0;
      }
      expect(cut, greaterThan(100), reason: '⛔premise: the wall cuts it');
    });

    test('🚨is drawn by its end as it grows, and is what it is drawn whole',
        () async {
      final view = CanvasViewport(zoom: 1.5, panX: -60, panY: 3);
      final drag = lasso();
      List<OutlineInHand> shown() =>
          drag.outlines(wall: wall, carries: const []);
      late List<String> grown;
      for (var i = 1; i < 700; i += 1) {
        drag.update(flower(i));
        grown = i % 50 == 49
            ? await drawn(ants(outlines: shown(), view: view))
            : grown = const [];
      }
      final whole = await drawn(
        ants(
          outlines: [OutlineInHand.of(drag.shape()!, wall)!],
          view: view,
        ),
      );
      expect(grown, whole);
    });

    test('asked for under another guide or within another wall, it is cut '
        'and copied anew', () {
      const mirrored = GuideTransform(-1, 0, 0, 1, 300, 0);
      const narrow = ui.Rect.fromLTWH(20, 0, 200, 80);
      List<List<CanvasPoint>> shownBy(
        MarqueeDrag drag,
        ui.Rect wall,
        List<GuideTransform> carries,
      ) => [
        for (final outline in drag.outlines(wall: wall, carries: carries))
          outline.points,
      ];
      final drag = lasso();
      for (var i = 1; i < 60; i += 1) {
        drag.update(flower(i));
        shownBy(drag, wall, const []);
      }
      final asked = [
        (narrow, const <GuideTransform>[]),
        (narrow, const [GuideTransform.identity(), mirrored]),
        (narrow, const [mirrored]),
        (wall, const [mirrored]),
      ];
      final afresh = lasso();
      for (var i = 1; i < 60; i += 1) {
        afresh.update(flower(i));
      }
      final before = shownBy(drag, wall, const []);
      for (final (wall, carries) in asked) {
        final shown = shownBy(drag, wall, carries);
        expect(shown, isNot(before));
        expect(shown, [
          for (final points in guideCopiesOf(
            afresh.shape()!.points,
            carries.isEmpty ? const [GuideTransform.identity()] : carries,
          ))
            ?CanvasSelectionShape(points).clippedTo(wall)?.points,
        ]);
      }
    });

    test('a copy that comes into the wall late is drawn beside the one that '
        'was alone, each as wide as the other', () async {
      // The copy stands past the wall until the lasso turns back its way.
      const carries = [
        GuideTransform.identity(),
        GuideTransform(1, 0, 0, 1, 200, 0),
      ];
      final path = [
        for (var y = 50.2; y > 20; y -= 1) p(290.2, y),
        for (var x = 290.0; x > 40; x -= 1) p(x, 20.2),
        for (var y = 20.5; y < 80; y += 1) p(40.5, y),
        for (var x = 40.0; x < 90; x += 1) p(x, 80.5),
      ];
      final drag = MarqueeDrag(
        pointer: 1,
        shapeKind: CanvasShapeKind.lasso,
        before: null,
        at: path.first,
        guides: CutGuides(),
        zoom: 1,
      );
      final alone = <int>{};
      late List<String> grown;
      for (final (i, point) in path.skip(1).indexed) {
        drag.update(point);
        final outlines = drag.outlines(wall: wall, carries: carries);
        alone.add(outlines.length);
        if (i % 60 == 59 || i == path.length - 2) {
          grown = await drawn(ants(outlines: outlines));
        }
      }
      expect(alone, {0, 1, 2}, reason: '⛔premise: one was alone, then two');
      expect(
        grown,
        await drawn(
          ants(
            outlines: [
              for (final points in guideCopiesOf(drag.shape()!.points, carries))
                ?OutlineInHand.of(CanvasSelectionShape(points), wall),
            ],
          ),
        ),
      );
    });

    test('🚨a point more costs a point, however long it is', () {
      final drag = lasso();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final costs = <int>[];
      for (var i = 1; i <= 4000; i += 1) {
        drag.update(flower(i));
        final before = AntsStrip.debugLaid;
        ants(
          outlines: drag.outlines(wall: wall, carries: const []),
        ).paint(canvas, size);
        costs.add(AntsStrip.debugLaid - before);
      }
      recorder.endRecording().dispose();
      // The end not yet a piece, and once in a while the piece it makes.
      expect(costs.reduce(math.max), lessThan(300));
    });

    test('seen by another view it is laid for that one', () async {
      final drag = lasso();
      for (var i = 1; i < 300; i += 1) {
        drag.update(flower(i));
      }
      final outlines = drag.outlines(wall: wall, carries: const []);
      final view = CanvasViewport(zoom: 0.5, panX: 40, panY: 20);
      await drawn(ants(outlines: outlines));
      expect(
        await drawn(ants(outlines: outlines, view: view)),
        await drawn(
          ants(
            outlines: [OutlineInHand.of(drag.shape()!, wall)!],
            view: view,
          ),
        ),
      );
    });

    test('one that has not grown is the same input, one that has is not', () {
      final drag = lasso();
      for (var i = 1; i < 10; i += 1) {
        drag.update(flower(i));
      }
      SelectionAntsPainter now() =>
          ants(outlines: drag.outlines(wall: wall, carries: const []));
      final before = now();
      expect(now().shouldRepaint(before), isFalse);

      drag.update(flower(10));
      expect(now().shouldRepaint(before), isTrue);
    });
  });
}
