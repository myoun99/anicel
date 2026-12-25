import 'dart:ui' show Size;

import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/camera_work_marks.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/services/camera_path.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/camera_key_names.dart';

/// I-232-Q1 (유저 2026-12-22): 「궤도 위에. 다만 A->B PAN 이런식으로
/// 적어줄것. 이어지면 생략할때 A->C PAN 이런식으로」 — a camera's path on
/// the canvas and in the export says what the camera does between its keys,
/// in the words the timeline and the sheet call it.
void main() {
  CameraPose at(double x, {double scale = 1, double turn = 0}) => CameraPose(
    center: CanvasPoint(x: x, y: 180),
    scale: scale,
    rotationDegrees: turn,
  );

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

  /// The path of a 160×90 camera standing at each of [keys], those in
  /// [names] called so.
  CameraPath pathOf(
    Map<int, CameraPose> keys, {
    Map<int, String> names = const {0: 'A', 12: 'B', 24: 'C', 36: 'D'},
  }) {
    var camera = CutCamera(keyframes: keys);
    for (final frame in keys.keys) {
      final name = names[frame];
      camera = cameraKeyNamed(
        camera,
        frame,
        position: name,
        scale: name,
        rotation: name,
      );
    }
    return CameraPath.of(
      Cut(
        id: const CutId('c'),
        name: '1',
        layers: const [],
        duration: 48,
        canvasSize: const CanvasSize(width: 640, height: 360),
        camera: camera,
      ),
      const CanvasSize(width: 160, height: 90),
    )!;
  }

  List<SheetMark> marksOf(
    CameraPath path, {
    CameraInstructionSet? glossary,
    int? from,
    int? to,
  }) => cameraPathMarks(
    path,
    place: (point) => point,
    sizes: sizes,
    layer: SheetPaintLayer.picture,
    defById: (glossary ?? CameraInstructionSet.standard).defById,
    from: from,
    to: to,
  ).toList();

  List<SheetWords> saidIn(List<SheetMark> marks) => [
    for (final mark in marks)
      if (mark is SheetWords && mark.size == sizes.moveSize) mark,
  ];

  List<String> said(CameraPath path, {int? from, int? to}) => [
    for (final words in saidIn(marksOf(path, from: from, to: to))) words.text,
  ];

  /// Where the arrowheads of the bottom right corner point to, first to
  /// last.
  List<double> arrowsAt(CameraPath path, {int? from, int? to}) {
    final heads = [
      for (final mark in marksOf(path, from: from, to: to))
        if (mark is SheetStroke && mark.argb == cameraArrowArgb) mark,
    ];
    expect(heads.length % 4, 0, reason: 'a corner each');
    return [for (var at = 2; at < heads.length; at += 4) heads[at].points[1].dx];
  }

  test('a move is called by the two keys it runs between and its term, and '
      'ends in an arrowhead by the second', () {
    final path = pathOf({0: at(100), 12: at(300)});
    expect(said(path), ['A→B PAN']);
    expect(arrowsAt(path), [closeTo(300 + 80 - 3, 1e-6)]);
  });

  test('🚨a move shorter than its words is called too, clear of its keys\' '
      'labels', () {
    for (final (what, keys) in [
      ('to the right', {0: at(100), 12: at(130)}),
      ('a little closer', {0: at(100), 12: at(100, scale: 0.95)}),
      ('a little turned', {0: at(100), 12: at(100, turn: 4)}),
    ]) {
      final marks = marksOf(pathOf(keys));
      final words = saidIn(marks);
      expect(words, hasLength(1), reason: what);
      for (final mark in marks) {
        if (mark is SheetWords && mark.size == sizes.labelSize) {
          final written = mark.slot.topLeft & const Size(8, 12);
          expect(words.single.slot.overlaps(written), isFalse, reason: what);
        }
      }
    }
  });

  test('an unnamed key is called by its frame, as its label calls it', () {
    expect(said(pathOf({0: at(100), 12: at(300)}, names: const {})), [
      '1f→13f PAN',
    ]);
  });

  test('moves of one term that follow on are called once, from the first key '
      'to the last — each still ends in its arrowhead', () {
    final path = pathOf({0: at(100), 12: at(300), 24: at(500)});
    expect(said(path), ['A→C PAN']);
    expect(arrowsAt(path), [
      closeTo(300 + 80 - 3, 1e-6),
      closeTo(500 + 80 - 3, 1e-6),
    ]);
  });

  test('the frames a move only touches hold none of it', () {
    final path = pathOf({0: at(100), 12: at(300), 24: at(500)});
    final [first, second] = path.moves;
    expect(path.stretchOf(first, 0, 24), (from: 0, to: 24));
    expect(path.stretchOf(first, 12, 24), isNull);
    expect(path.stretchOf(second, 0, 12), isNull);
  });

  test('another term is another move, and so is one the turn joins', () {
    expect(
      said(pathOf({0: at(100), 12: at(300), 24: at(500, scale: 0.5)})),
      ['A→B PAN', 'B→C T.U'],
    );
    expect(
      said(pathOf({0: at(100), 12: at(300), 24: at(500, turn: 30)})),
      ['A→B PAN', 'B→C 回転 PAN'],
    );
  });

  test('a pan there and back is two', () {
    final path = pathOf({0: at(100), 12: at(300), 24: at(100)});
    expect(said(path), ['A→B PAN', 'B→C PAN']);
  });

  test('a camera that stands between two moves parts them, and has no '
      'arrowhead of its own', () {
    final path = pathOf({0: at(100), 12: at(300), 24: at(300), 36: at(500)});
    expect(said(path), ['A→B PAN', 'C→D PAN']);
    expect(arrowsAt(path), hasLength(2));
  });

  test('a term renamed in the project is written renamed', () {
    final glossary = CameraInstructionSet(
      defs: const [
        CameraInstructionDef(id: 'pan', name: '付けPAN', iconKey: 'pan'),
      ],
    );
    final marks = marksOf(
      pathOf({0: at(100), 12: at(300)}),
      glossary: glossary,
    );
    expect(saidIn(marks).single.text, 'A→B 付けPAN');
  });

  test('where some frames are shown, a move is told as far as they go: its '
      'arrowhead ends the trail there, its words name the whole of it', () {
    final path = pathOf({0: at(100), 24: at(500)}, names: const {
      0: 'A',
      24: 'B',
    });
    expect(arrowsAt(path, from: 6, to: 18), [closeTo(400 + 80 - 3, 1e-6)]);
    final words = saidIn(marksOf(path, from: 6, to: 18)).single;
    expect(words.text, 'A→B PAN');
    expect(words.slot.center.dx, closeTo(300 + 80, 1e-6));

    final two = pathOf({0: at(100), 12: at(300), 24: at(300), 36: at(500)});
    expect(said(two, from: 0, to: 18), ['A→B PAN']);
    expect(said(two, from: 12, to: 24), isEmpty);
    expect(arrowsAt(two, from: 12, to: 24), isEmpty);
    expect(said(two, from: 18, to: 36), ['C→D PAN']);
    expect(arrowsAt(two, from: 18, to: 36), [closeTo(580 - 3, 1e-6)]);
  });

  test('no word is written on a key\'s label', () {
    final path = pathOf({0: at(100), 12: at(300), 24: at(500, scale: 0.5)});
    final marks = marksOf(path);
    final labels = [
      for (final mark in marks)
        if (mark is SheetWords && mark.size == sizes.labelSize) mark,
    ];
    expect(labels, hasLength(3), reason: '⛔전제');
    for (final words in saidIn(marks)) {
      for (final label in labels) {
        final written = label.slot.topLeft & const Size(8, 12);
        expect(words.slot.overlaps(written), isFalse);
      }
    }
  });
}
