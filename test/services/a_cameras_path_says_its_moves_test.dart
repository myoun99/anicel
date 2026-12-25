import 'package:anicel/src/core/convex_clip.dart';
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
import '../helpers/words_written.dart';

/// A camera's path on the canvas and in the export says what the camera does
/// between its keys, in the words the timeline and the sheet call it (I-232).
///
/// 🗣️유저 2026-12-25 (card each-path-of-the-camera-says-its-own-word): 「그냥
/// 키의 궤도마다 적어주도록. 같은 T.U라면 생략하는거 이제 안하고. 하나하나
/// 궤도마다. 그러고 1f->10f 이런 이름적어주는건 … 중복되니까 생략」.
/// ↩️I-232-Q1 (12-22): 「A->B PAN 이런식으로 적어줄것. 이어지면 생략할때 A->C
/// PAN 이런식으로」.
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

  /// The corners of a key's one letter, written at the start of its slot.
  List<Offset> letterOf(SheetWords label) {
    final right = Offset.fromDirection(label.turn);
    final down = Offset(-right.dy, right.dx) * 12;
    final from = label.slot.topLeft;
    return [from, from + right * 7, from + right * 7 + down, from + down];
  }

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

  test('🎯a move is called by its term alone, the keys having names of their '
      'own, and ends in an arrowhead by the second', () {
    final path = pathOf({0: at(100), 12: at(300)});
    expect(said(path), ['PAN']);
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
          expect(
            convexIntersection(moveWordsWritten(words.single), letterOf(mark)),
            isEmpty,
            reason: what,
          );
        }
      }
    }
  });

  test('🎯every stretch between two keys is called, however many of one term '
      'follow on — each over the top left corner\'s trail there, and each '
      'ends in its arrowhead', () {
    final path = pathOf({0: at(100), 12: at(300), 24: at(500)});
    final words = saidIn(marksOf(path));
    expect([for (final one in words) one.text], ['PAN', 'PAN']);
    expect([for (final one in words) one.slot.center.dx], [
      closeTo(200 - 80, 1e-6),
      closeTo(400 - 80, 1e-6),
    ]);
    expect(arrowsAt(path), [
      closeTo(300 + 80 - 3, 1e-6),
      closeTo(500 + 80 - 3, 1e-6),
    ]);
  });

  // The camera of the user's own picture (2026-12-25), which they wrote the
  // words of by hand.
  test('🎯the user\'s picture: a T.U over each of the two trails the keys\' '
      'names stand by, turned with it', () {
    CameraPose framing(double x, double y, double scale) => CameraPose(
      center: CanvasPoint(x: x, y: y),
      scale: scale,
    );
    final path = pathOf({
      0: framing(960, 540, 12),
      9: framing(944, 645, 11.41),
      20: framing(961, 540, 10.68),
    }, names: const {});
    final words = saidIn(marksOf(path));
    expect([for (final one in words) one.text], ['T.U', 'T.U']);
    final [first, second, third] = [
      for (final frame in [0, 9, 20]) path.frameAt(frame).first,
    ];
    for (final (index, (from, to)) in [(first, second), (second, third)]
        .indexed) {
      final way = to - from;
      expect(words[index].turn, closeTo(way.direction, 0.02));
      // Off the middle of its trail square to it, on the side that is up as
      // the words are read: right of the one that goes down, over the other.
      final box = words[index].slot;
      final reads = Offset.fromDirection(words[index].turn);
      final middle =
          box.topLeft +
          reads * (box.width / 2) +
          Offset(-reads.dy, reads.dx) * (box.height / 2);
      final off = middle - (from + to) / 2;
      expect(off.dx * reads.dx + off.dy * reads.dy, closeTo(0, 2));
      expect(
        off.dx * reads.dy - off.dy * reads.dx,
        closeTo(sizes.labelInset + sizes.moveSize * 1.25 / 2, 1),
      );
    }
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
      ['PAN', 'T.U'],
    );
    expect(
      said(pathOf({0: at(100), 12: at(300), 24: at(500, turn: 30)})),
      ['PAN', '回転 PAN'],
    );
  });

  test('a camera that stands between two moves parts them, and has no '
      'arrowhead of its own', () {
    final path = pathOf({0: at(100), 12: at(300), 24: at(300), 36: at(500)});
    expect(said(path), ['PAN', 'PAN']);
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
    expect(saidIn(marks).single.text, '付けPAN');
  });

  test('where some frames are shown, a move is told as far as they go: its '
      'arrowhead ends the trail there, its words over the middle of it', () {
    final path = pathOf({0: at(100), 24: at(500)}, names: const {
      0: 'A',
      24: 'B',
    });
    expect(arrowsAt(path, from: 6, to: 18), [closeTo(400 + 80 - 3, 1e-6)]);
    final words = saidIn(marksOf(path, from: 6, to: 18)).single;
    expect(words.text, 'PAN');
    expect(words.slot.center.dx, closeTo(300 - 80, 1e-6));

    final two = pathOf({0: at(100), 12: at(300), 24: at(300), 36: at(500)});
    expect(said(two, from: 0, to: 18), ['PAN']);
    expect(said(two, from: 12, to: 24), isEmpty);
    expect(arrowsAt(two, from: 12, to: 24), isEmpty);
    expect(said(two, from: 18, to: 36), ['PAN']);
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
        expect(
          convexIntersection(moveWordsWritten(words), letterOf(label)),
          isEmpty,
        );
      }
    }
  });
}
