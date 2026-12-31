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

  /// What [painter] draws, a letter a pixel: `b` black, `w` white, `.` none,
  /// `?` anything between.
  Future<List<String>> drawn(SelectionAntsPainter painter) async {
    final recorder = ui.PictureRecorder();
    painter.paint(ui.Canvas(recorder), size);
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
    // Teeth ten high with a turn at every point: cut into pieces at other
    // points once one more stands on the first tooth's side.
    final teeth = [
      for (var i = 0; i < 300; i += 1)
        p(10.0 + i, i.isEven ? 30.5 : 40.5),
    ];
    final oneMore = [teeth.first, p(10.5, 35.5), ...teeth.skip(1)];
    expect(
      await drawn(ants(trails: [teeth])),
      await drawn(ants(trails: [oneMore])),
    );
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
        const GuideTransform(-1, 0, 300, 0, 1, 0),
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
