import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_moves.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/import/digital_sheet.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/camera_pose_resolver.dart';
import 'package:anicel/src/services/import/digital_sheet_cameraworks.dart';
import 'package:flutter_test/flutter_test.dart';

/// A CAMERAWORK'S NUMBERS SAY WHOSE IT IS: untouched ones a direction's,
/// ones that change the camera's, ones that stand somewhere both's
/// (🗣️유저 2026-12-20, card a-digital-timesheet-comes-in-and-goes-out-whole)
/// — and the five screen changes are the transition row's.
void main() {
  const canvas = CanvasSize(width: 864, height: 648);

  /// A camera at [x] · [y], as Clip Studio writes one.
  DigitalSheetCameraValue at(
    double x,
    double y, {
    double scale = 100,
    double rotation = 0,
  }) => (
    x: x,
    y: y,
    scale: scale,
    rotation: rotation,
    pivotX: 360,
    pivotY: 270,
  );
  final middle = at(432, 324);
  const untouched = (
    x: 0.0,
    y: 0.0,
    scale: 100.0,
    rotation: 0.0,
    pivotX: 0.0,
    pivotY: 0.0,
  );

  DigitalSheetCamerawork work(
    String term, {
    int start = 0,
    int length = 13,
    String? endA,
    String? endB,
    String text = '',
    List<DigitalSheetCameraValue>? camera,
  }) => (
    start: start,
    length: length,
    term: term,
    text: text,
    endA: endA,
    endB: endB,
    camera: camera,
  );

  /// A pan from the middle 120 to the right, over thirteen frames.
  final pan = [for (var i = 0; i < 13; i += 1) at(432 + i * 10, 324)];

  CameraworksRead read(
    List<DigitalSheetCamerawork> works, {
    CutCamera? camera,
    int duration = 48,
    ({bool before, bool after}) neighbours = (before: true, after: true),
    CanvasSize frame = const CanvasSize(width: 720, height: 540),
    CameraInstructionSet? vocabulary,
  }) => readCameraworks(
    [(name: 'CAM1', works: works)],
    duration: duration,
    vocabulary: vocabulary ?? CameraInstructionSet.standard,
    cut: (
      canvas: canvas,
      camera: camera ?? CutCamera.empty(),
      frame: frame,
      neighbours: neighbours,
    ),
  );

  Map<int, InstructionEvent> directions(CameraworksRead read) =>
      read.directions.single.spans;

  CameraPose poseOn(CutCamera camera, int frame) => resolveCameraPoseAt(
    camera: camera,
    canvasSize: canvas,
    frameIndex: frame,
  );

  test('🎯a PAN nobody gave numbers is a direction, and the camera is let be', () {
    for (final camera in [
      null,
      List.filled(13, untouched),
      List.filled(13, middle),
    ]) {
      final sheet = read([work('PAN', camera: camera)]);
      expect(sheet.camera, isNull);
      expect(directions(sheet), {
        0: const InstructionEvent(instructionId: 'pan', length: 13),
      });
    }
  });

  test('🎯one whose numbers change is the camera\'s, keyed where it starts and '
      'ends — and no direction says it again', () {
    final sheet = read([work('PAN', start: 6, camera: pan)]);

    final camera = sheet.camera!;
    expect(camera.track.position.keys.keys, [6, 18]);
    expect(camera.track.scale.keys.keys, [6], reason: 'a lane at rest');
    expect(poseOn(camera, 12).center, CanvasPoint(x: 492, y: 324));
    expect(cameraMoves(camera.track).single.term, 'pan');
    expect(directions(sheet), isEmpty);
  });

  test('its frame\'s size is how far back the camera stands, and its turn is '
      'clockwise as ours', () {
    final sheet = read([
      work(
        'TB',
        camera: [
          for (var i = 0; i < 13; i += 1)
            at(432, 324, scale: 100 + i * 10, rotation: i * 2),
        ],
      ),
    ]);
    final last = poseOn(sheet.camera!, 12);
    expect(last.scale, closeTo(2.2, 1e-9), reason: 'a larger frame');
    expect(last.rotationDegrees, closeTo(24, 1e-9));
  });

  test('🎯a scale is of the sheet\'s own frame: its camera shows the same of the '
      'canvas on a frame of another size', () {
    const half = CanvasSize(width: 360, height: 270);
    final sheet = read([work('PAN', camera: pan)], frame: half);
    expect(poseOn(sheet.camera!, 0).scale, 2);
    expect(poseOn(sheet.camera!, 12).center, CanvasPoint(x: 552, y: 324));
    expect(
      read(
        [work('PAN', camera: List.filled(13, middle))],
        frame: half,
      ).camera,
      isNull,
      reason: 'one nobody touched is let be all the same',
    );
    final wide = read(
      [work('PAN', camera: pan)],
      frame: const CanvasSize(width: 640, height: 270),
    );
    expect(
      poseOn(wide.camera!, 0).scale,
      1,
      reason: 'a point that is no middle of this shape says no size',
    );
  });

  test('🎯a sheet of another canvas is counted from its own camera at rest: '
      'one nobody touched is no camera\'s, and a pan goes as far across the '
      'frame', () {
    // 720 × 540 looking at 1440 × 1080 with no margin: rest is 720 · 540.
    DigitalSheetCameraValue there(double x, double y) => (
      x: x,
      y: y,
      scale: 100,
      rotation: 0,
      pivotX: 720,
      pivotY: 540,
    );
    final resting = read([
      work('PAN', camera: List.filled(13, there(720, 540))),
    ]);
    expect(resting.camera, isNull);
    expect(directions(resting), {
      0: const InstructionEvent(instructionId: 'pan', length: 13),
    });
    final moved = read([
      work(
        'PAN',
        camera: [for (var i = 0; i < 13; i += 1) there(720 + i * 20, 540)],
      ),
    ]).camera!;
    expect(poseOn(moved, 0).center, CanvasPoint(x: 432, y: 324));
    expect(
      poseOn(moved, 12),
      CameraPose(center: CanvasPoint(x: 552, y: 324)),
      reason: 'a third of its frame, as a third of this one',
    );
  });

  test('a pan of this canvas that goes by a place shaped as its frame is of '
      'this canvas all the same', () {
    // 600 · 450 is 4:3 as the frame is, and no canvas's middle.
    final camera = read([
      work('PAN', camera: [
        for (var i = 0; i < 13; i += 1) at(540 + i * 10, 450),
      ]),
    ]).camera!;
    expect(poseOn(camera, 6).center, CanvasPoint(x: 600, y: 450));
  });

  // An ease pulled under the least a camera has is read back in ways of its
  // own, the first a T.U; the camera that plays it has one, a T.B (swept
  // 2026-12-20).
  test('🎯an ease of ours that swings past its key is one move still, and its '
      'word the camera row\'s', () {
    const under = EaseSide(influence: 1, speed: -6);
    final own = CutCamera.fromTrack(
      TransformTrack.properties(
        anchorPoint: PropertyTrack.empty(),
        position: PropertyTrack.empty(),
        halves: null,
        scale: PropertyTrack(
          keys: {
            0: PropertyKey(CanvasPoint(x: 0.5, y: 0.5), outgoing: under),
            24: PropertyKey(CanvasPoint(x: 1, y: 1)),
          },
        ),
        rotation: PropertyTrack.empty(),
        opacity: PropertyTrack.empty(),
      ),
    );
    final works = [
      work(
        'TB',
        length: 25,
        camera: [
          for (var frame = 0; frame < 25; frame += 1)
            at(432, 324, scale: 100 * poseOn(own, frame).scale),
        ],
      ),
    ];
    expect(
      cameraMoves(read(works).camera!.track).first.term,
      'tu',
      reason: '⛔premise: read by itself it is no one T.B',
    );

    final sheet = read(works, camera: own);
    expect(sheet.camera, isNull);
    expect(directions(sheet), isEmpty);
  });

  test('a word the camera row would not write stays a direction beside it', () {
    final upward = read([work('PAN UP', camera: pan)]);
    expect(upward.camera, isNotNull);
    expect(directions(upward), {
      0: const InstructionEvent(
        instructionId: 'pan',
        length: 13,
        text: 'PAN UP',
      ),
    });
    final named = read([work('PAN', endA: 'A', endB: 'B', camera: pan)]);
    expect(directions(named), {
      0: const InstructionEvent(
        instructionId: 'pan',
        length: 13,
        valueA: 'A',
        valueB: 'B',
      ),
    });
  });

  test('one that stands where somebody put it is both: the camera there, and '
      'the word', () {
    final sheet = read([
      work('FIX', camera: List.filled(13, at(300, 200, scale: 80))),
    ]);
    expect(poseOn(sheet.camera!, 40).center, CanvasPoint(x: 300, y: 200));
    expect(poseOn(sheet.camera!, 40).scale, 0.8);
    expect(sheet.camera!.track.keyedFrames, [0]);
    expect(directions(sheet)[0]!.instructionId, 'fix');
  });

  test('🚨the Toei counts from 0 · 0, its camera at rest: never the top left', () {
    final sheet = read([
      work(
        'PAN',
        camera: [
          for (var i = 0; i < 13; i += 1)
            (
              x: i * 10.0,
              y: 0.0,
              scale: 100.0,
              rotation: 0.0,
              pivotX: 0.0,
              pivotY: 0.0,
            ),
        ],
      ),
      work('SL', start: 20, camera: List.filled(13, untouched)),
    ]);
    expect(poseOn(sheet.camera!, 0).center, CanvasPoint(x: 432, y: 324));
    expect(poseOn(sheet.camera!, 12).center, CanvasPoint(x: 552, y: 324));
    expect(
      poseOn(sheet.camera!, 30).center,
      CanvasPoint(x: 552, y: 324),
      reason: 'untouched numbers do not bring it back',
    );
  });

  test('two moves in turn meet on one key, and the camera stands where it was '
      'left between two apart', () {
    final back = [for (var i = 0; i < 13; i += 1) at(562 - i * 10, 324)];
    final turn = read([
      work('PAN', camera: pan),
      work('PAN', start: 13, camera: back),
    ]);
    expect(turn.camera!.track.position.keys.keys, [0, 13, 25]);

    final apart = read([
      work('PAN', camera: pan),
      work('PAN', start: 24, camera: [for (final value in pan.reversed) value]),
    ]);
    expect(poseOn(apart.camera!, 18).center, CanvasPoint(x: 552, y: 324));
    expect(apart.camera!.track.position.keys.keys, [0, 12, 24, 36]);
  });

  // Clip Studio EX 3.0.0's own numbers of a pan that stops six frames before
  // its instruction does (card a-held-camera-read-from-a-sheet-stays-still):
  // one way was laid over the pan and the stop, and swayed over the stop.
  test('🎯a camera that stops before its instruction does stands still from '
      'there — and the stop is a key', () {
    const written = [
      (476.0, 350.5, 125.0, 15.0),
      (486.9, 357.1, 131.2, 18.7),
      (497.2, 363.3, 137.0, 22.2),
      (506.3, 368.7, 142.2, 25.3),
      (513.5, 373.1, 146.3, 27.8),
      (518.3, 376.0, 149.0, 29.4),
      (520.0, 377.0, 150.0, 30.0),
      (520.0, 377.0, 150.0, 30.0),
      (520.0, 377.0, 150.0, 30.0),
      (520.0, 377.0, 150.0, 30.0),
      (520.0, 377.0, 150.0, 30.0),
      (520.0, 377.0, 150.0, 30.0),
    ];
    final camera = read([
      work('PAN', start: 6, length: 12, camera: [
        for (final (x, y, scale, rotation) in written)
          at(x, y, scale: scale, rotation: rotation),
      ]),
    ]).camera!;
    expect(
      {for (var frame = 12; frame <= 17; frame += 1) poseOn(camera, frame)},
      hasLength(1),
      reason: 'the file stands still on all six',
    );
    expect(poseOn(camera, 15).center, CanvasPoint(x: 520, y: 377));
    expect(camera.track.position.keys.keys, [6, 12, 17]);
  });

  test('🎯a camera that already plays the sheet is kept, its keys as they are', () {
    final own = read([work('PAN', camera: pan)]).camera!
        .withKeyframe(40, CameraPose(center: CanvasPoint(x: 90, y: 90)));
    expect(read([work('PAN', camera: pan)], camera: own).camera, isNull);
    expect(
      read([
        work('PAN', camera: [for (final value in pan.reversed) value]),
      ], camera: own).camera,
      isNotNull,
    );
  });

  test('🎯the five screen changes are the transition row\'s; an O.L only where '
      'it runs to a cut', () {
    final fades = read([
      work('FI', length: 12),
      work('WO', start: 30, length: 12),
    ]);
    expect(
      [for (final event in fades.transitions.values) event.instructionId],
      ['fi', 'wo'],
    );
    expect(directions(fades), isEmpty);

    final over = work('OL', start: 24, length: 24);
    expect(read([over]).transitions.keys, [24]);
    for (final lone in [
      read([over], neighbours: (before: true, after: false)),
      read([work('OL', start: 12, length: 24)]),
    ]) {
      expect(lone.transitions, isEmpty);
      expect(directions(lone).values.single.instructionId, 'ol');
    }
    expect(
      read([
        work('OL', length: 24),
      ], neighbours: (before: false, after: true)).transitions,
      isEmpty,
    );
  });

  // 🐛2026-12-22 (상담): the two over one another threw with the sheet half
  // laid, and of two that start together the first was gone.
  test('🚨two of them over one another in two columns: the first column\'s is the '
      'track\'s, and the other a direction of its own', () {
    CameraworksRead both(
      DigitalSheetCamerawork one,
      DigitalSheetCamerawork other,
    ) => readCameraworks(
      [
        (name: '1', works: [one]),
        (name: '2', works: [other]),
      ],
      duration: 48,
      vocabulary: CameraInstructionSet.standard,
      cut: (
        canvas: canvas,
        camera: CutCamera.empty(),
        frame: const CanvasSize(width: 720, height: 540),
        neighbours: (before: true, after: true),
      ),
    );
    List<(int, String?)> on(Map<int, InstructionEvent> row) => [
      for (final MapEntry(key: start, value: event) in row.entries)
        (start, event.instructionId),
    ];
    for (final (one, other) in [
      (work('FO', start: 12, length: 12), work('WO', start: 18, length: 6)),
      (work('FO', start: 18, length: 6), work('WO', start: 12, length: 7)),
      (work('FI', length: 12), work('WI', length: 6)),
    ]) {
      final read = both(one, other);
      expect(on(read.transitions), [(one.start, one.term.toLowerCase())]);
      expect(
        [for (final column in read.directions) (column.name, on(column.spans))]
            .toString(),
        [
          ('1', const <Object>[]),
          ('2', [(other.start, other.term.toLowerCase())]),
        ].toString(),
      );
    }
    // One after the other is no two at once, whichever column has the first.
    final (first, second) = (
      work('FO', start: 12, length: 6),
      work('WI', start: 18, length: 6),
    );
    for (final turns in [both(first, second), both(second, first)]) {
      expect(
        on(turns.transitions),
        unorderedEquals([(12, 'fo'), (18, 'wi')]),
      );
    }
  });

  test('a PAN UP keeps its word with what is written beside it', () {
    expect(
      directions(read([work('PAN UP', text: '背景のみ')])).values.single,
      const InstructionEvent(
        instructionId: 'pan',
        text: 'PAN UP 背景のみ',
        length: 13,
      ),
    );
    expect(
      directions(read([work('PAN', text: '背景のみ')])).values.single.text,
      '背景のみ',
    );
  });

  test('a word of the Toei\'s we have no term for is added as one; a hand\'s '
      'own word is writing alone; a level is a strength', () {
    final sheet = read([
      work('CAM SHAKE S', length: 6),
      work('CAM SHAKE S', start: 6, length: 6),
      work('うねり', start: 12, length: 6),
      work('DF2', start: 18, length: 6),
    ]);
    final added = sheet.vocabulary.defs.where(
      (def) => def.name == 'CAM SHAKE S',
    );
    expect(added, hasLength(1));
    expect(directions(sheet).values, [
      InstructionEvent(instructionId: added.single.id, length: 6),
      InstructionEvent(instructionId: added.single.id, length: 6),
      const InstructionEvent(instructionId: null, text: 'うねり', length: 6),
      const InstructionEvent(
        instructionId: 'df',
        strength: InstructionStrength.medium,
        length: 6,
      ),
    ]);
  });
}
