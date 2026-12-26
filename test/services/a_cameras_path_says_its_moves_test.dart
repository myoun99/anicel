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

  /// The path of a camera of [frame] standing at each of [keys], those in
  /// [names] called so.
  CameraPath pathOf(
    Map<int, CameraPose> keys, {
    Map<int, String> names = const {0: 'A', 12: 'B', 24: 'C', 36: 'D'},
    CanvasSize frame = const CanvasSize(width: 160, height: 90),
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
      frame,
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
    final path = pathOf(
      {
        0: framing(960, 540, 1),
        9: framing(944, 645, 0.951),
        20: framing(961, 540, 0.89),
      },
      names: const {},
      frame: const CanvasSize(width: 1920, height: 1080),
    );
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

  group('a zoom into the top left corner, with something the camera carries '
      'over the trail its words are by', () {
    const worn = [
      Offset(0.7, 0),
      Offset(0.95, 0),
      Offset(0.95, 0.3),
      Offset(0.7, 0.3),
    ];
    final closeIn = CameraPose(
      center: CanvasPoint(x: 60, y: 157.5),
      scale: 0.5,
    );
    CameraPath zoom() => pathOf({0: at(100), 12: closeIn}, names: const {});

    SheetWords words(
      CameraPath path, {
      double printed = 1,
      Offset Function(Offset point)? place,
    }) => [
      for (final mark in cameraPathMarks(
        path,
        place: place ?? (point) => point,
        sizes: sizes,
        printed: (lines: printed, words: printed),
        layer: SheetPaintLayer.picture,
        defById: CameraInstructionSet.standard.defById,
        worn: worn,
      ))
        if (mark is SheetWords && mark.text == 'T.U') mark,
    ].single;

    Offset middleOf(SheetWords words) {
      final right = Offset.fromDirection(words.turn);
      return words.slot.topLeft +
          right * (words.slot.width / 2) +
          Offset(-right.dy, right.dx) * (words.slot.height / 2);
    }

    test('the film has every frame at its scale, and what is worn over it '
        'where the camera carries it', () {
      final film = zoom().filmBetween(0, 12, worn: worn).toList();
      expect(film, hasLength(13));
      for (final (index, (:frame, :scale, worn: over)) in film.indexed) {
        expect(frame, zoom().frameAt(index));
        expect(scale, closeTo(1 - index / 24, 1e-9));
        expect((over.first - frame.first).dx, closeTo(112 * scale, 1e-6));
        expect((over[2] - frame.first).dy, closeTo(27 * scale, 1e-6));
      }
      expect(
        [for (final picture in zoom().filmBetween(-3, 1)) picture.worn],
        [isEmpty, isEmpty],
        reason: 'as far as the path goes, and none where nothing is worn',
      );
    });

    // 🔬검증/서피스 (2026-12-26), of an exported film: 「둘째 T.U 의 자리가
    // 프레임마다 바뀐다」.
    test('🎯its words stand at one point of the trail on the canvas and in '
        'every frame of a film, whichever is asked first', () {
      final path = zoom();
      final onTheCanvas = words(path);
      expect(onTheCanvas.size, sizes.moveSize);
      for (final (:scale, frame: _, worn: _) in path.filmBetween(0, 12)) {
        for (final inTheFilm in [
          words(path, printed: scale),
          words(zoom(), printed: scale),
        ]) {
          expect(
            middleOf(inTheFilm).dx,
            closeTo(middleOf(onTheCanvas).dx, 1e-9),
          );
          expect(inTheFilm.size, closeTo(sizes.moveSize * scale, 1e-9));
        }
      }
    });

    test('on a canvas turned about or mirrored they are where they were on '
        'the picture, and read left to right still', () {
      final path = zoom();
      final upright = words(path);
      for (final (what, place) in [
        ('turned about', (Offset point) => -point),
        ('mirrored', (Offset point) => Offset(-point.dx, point.dy)),
      ]) {
        final laid = words(path, place: place);
        expect(
          (middleOf(laid) - place(middleOf(upright))).distance,
          lessThan(1e-9),
          reason: what,
        );
        expect(laid.turn, closeTo(0, 1e-9), reason: what);
      }
    });

    test('a path asked of something else places them again, as one never '
        'asked before does', () {
      SheetWords by(
        CameraPath path, {
        String term = 'T.U',
        int? from,
        int? to,
        List<Offset> worn = worn,
        CameraMarkSizes sizes = sizes,
      }) => [
        for (final mark in cameraPathMarks(
          path,
          place: (point) => point,
          sizes: sizes,
          layer: SheetPaintLayer.picture,
          defById: (id) => CameraInstructionDef(
            id: id,
            name: term,
            iconKey: 'pan',
          ),
          from: from,
          to: to,
          worn: worn,
        ))
          if (mark is SheetWords && mark.text == term) mark,
      ].single;
      final first = by(zoom());
      for (final (what, asked) in <(String, SheetWords Function(CameraPath))>[
        ('another term', (path) => by(path, term: 'とても長い指示')),
        ('fewer frames at the end', (path) => by(path, to: 6)),
        ('fewer frames at the start', (path) => by(path, from: 6)),
        ('nothing worn', (path) => by(path, worn: const [])),
        ('other sizes', (path) => by(path, sizes: sizes.scaledBy(2))),
      ]) {
        final path = zoom();
        expect(by(path), first);
        final fresh = asked(zoom());
        expect(
          (middleOf(fresh).dx - middleOf(first).dx).abs(),
          greaterThan(1),
          reason: '⛔premise: $what is another place',
        );
        expect(asked(path), fresh, reason: what);
        expect(by(path), first, reason: 'and back from $what');
      }

      // Out to where the camera stays, the words clear of what it carries
      // there: the same move, and the film goes on.
      CameraPath out() => pathOf(
        {0: closeIn, 12: at(100), 36: at(100)},
        names: const {},
      );
      const narrow = [
        Offset(0.85, 0),
        Offset(0.95, 0),
        Offset(0.95, 0.3),
        Offset(0.85, 0.3),
      ];
      final path = out();
      final cutShort = by(path, to: 12, worn: narrow);
      final whole = by(out(), worn: narrow);
      expect(
        (middleOf(whole).dx - middleOf(cutShort).dx).abs(),
        greaterThan(1),
        reason: '⛔premise: another place',
      );
      expect(by(path, worn: narrow), whole);
    });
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
