import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/core/neighbour_pairs.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_moves.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_camera_lines.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/inbetween_mark.dart';
import 'package:anicel/src/models/key_range_move.dart'
    show transformKeyAgreedNames;
import 'package:anicel/src/models/key_value_spaces.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/transform_pose.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/camera_pose_resolver.dart';
import 'package:anicel/src/services/export/digital_sheet_spans.dart'
    show xdtsHyphen;
import 'package:anicel/src/services/export/tdts_builder.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_project_carry.dart';
import 'package:anicel/src/services/persistence/camera_scale_of_45.dart';
import 'package:flutter_test/flutter_test.dart';

/// The cameras 1.0.1 saved, written by its own code (the save and the camera
/// of 266c17c72 are build 1114's): a cut for every kind of way between two
/// keys of a scale — and beside them where each cut's keys stood and how
/// large its picture came out on every frame.
const _sample =
    'test/fixtures/public_files/carried_up/anicel_v44_camera_scales';

/// How far a picture may stand from what it showed: a pixel at its edge, as
/// another tool's camera may (🗣️유저 2026-10-13,
/// `camera-import-keeps-the-files-eases-Q3`: 「1px 까지 허용」).
const _within = 1;

/// 🗣️유저 2026-12-23 (card the-cameras-percent-grows-as-its-frame-shrinks):
/// 「다른 프로 애니메이션툴에 맞게 바꾸자」 — a camera's scale is its frame's
/// size, where every format before 46 wrote its picture's. 🗣️유저 2026-12-09
/// (card files-open-across-versions-from-the-public-release): 「공개하면
/// 마이그레이션 해야하긴하겟지」 — a camera saved so shows what it showed
/// ([frameScaleOfPictureScale]).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final facts =
      jsonDecode(File('$_sample.facts.json').readAsStringSync())
          as Map<String, dynamic>;
  final saved = facts['cuts'] as Map<String, dynamic>;
  late final Map<String, Cut> cuts;
  setUpAll(() async {
    final opened = await const AnicelFileService().open(
      filePath: '$_sample.anicel',
    );
    cuts = {
      for (final cut in opened.project.tracks.first.cuts) cut.id.value: cut,
    };
  });

  for (final MapEntry(key: name, value: was) in saved.entries) {
    test('the camera 1.0.1 saved shows on every frame what it showed: '
        '$name', () {
      final cut = cuts[name]!;
      final pictures = (was as Map<String, dynamic>)['pictures'] as List;
      expect(pictures, hasLength(cut.duration), reason: '⛔premise');

      final edge = (facts['frame'] as Map<String, dynamic>)['width'] as int;
      for (final (frame, picture) in pictures.cast<num>().indexed) {
        final pose = resolveCameraPoseAt(
          camera: cut.camera,
          canvasSize: cut.canvasSize,
          frameIndex: frame,
        );
        expect(
          (1 / pose.scale / picture - 1).abs() * edge / 2,
          lessThanOrEqualTo(_within),
          reason: 'on frame $frame',
        );
        expect(
          (pose.center, pose.rotationDegrees),
          (CanvasPoint(x: 900, y: 500), 0),
          reason: 'its place and its turn were the frame\'s already',
        );
      }

      // Every key it had, where it stood, named as it was and worth exactly
      // what it showed there.
      final keys = cut.camera.track.scale.keys;
      for (final [frame, name] in (was['keys'] as List).cast<List<dynamic>>()) {
        expect(keys[frame]?.name, name);
        expect(keys[frame]!.value.x, 1 / (pictures[frame as int] as num));
      }
    });
  }

  test('and a key no one laid stands only where no one ease shows it so: '
      'none between two straight keys', () {
    expect(
      {
        for (final MapEntry(key: name, value: was) in saved.entries)
          name:
              cuts[name]!.camera.track.scale.keys.length -
              ((was as Map<String, dynamic>)['keys'] as List).length,
      },
      {
        'straight-95': 0,
        'straight-98': 0,
        'straight-200': 0,
        'straight-50': 0,
        'eased-125': 0,
        'eased-200': 0,
        'pulled-200': 1,
        'smooth': 2,
        'held': 0,
        'under-zero': 3,
        'still-150': 0,
        'unkeyed': 0,
      },
    );
  });

  // 🐛card a-zoom-saved-by-1-0-1-splits-in-two-on-the-timesheet (검증/서피스
  // 2026-12-24): a key laid between two is one more line on every sheet.
  for (final MapEntry(key: name, value: was) in saved.entries) {
    if (name == 'under-zero') {
      continue; // It goes past nothing and back: its keys tell two moves.
    }
    test('and its moves are called what 1.0.1 called them, each to the key it '
        'ends on: $name', () {
      final keys = [
        for (final key in (was as Map<String, dynamic>)['keys'] as List)
          (key as List).first as int,
      ];
      final pictures = (was['pictures'] as List).cast<num>();
      final called = [
        for (final (from, to) in neighbourPairs(keys))
          if (pictures[to - 1] != pictures[from])
            (
              from: from,
              to: to,
              term: pictures[to - 1] > pictures[from] ? 'tu' : 'tb',
              turning: false,
            ),
      ];

      final track = cuts[name]!.camera.track;
      final moves = cameraMoves(track);
      if (track.scale.keys.length == keys.length) {
        expect(moves, called);
      }
      // A key that had to stand between makes two of one, and loses none.
      expect(cameraMovesRunTogether(moves), cameraMovesRunTogether(called));
    });
  }

  test('🎯an eased zoom to twice the picture is one T.U the whole of its cut '
      'on every sheet', () {
    final cut = cuts['eased-200']!;
    final moves = cameraMoves(cut.camera.track);
    expect(
      sheetCameraLine(
        moves.single,
        defById: CameraInstructionSet.standard.defById,
        keyNames: transformKeyAgreedNames(cut.camera.track),
        wholeCut: cameraMoveRunsTheCut(moves.single, drawnFrames: 48)
            ? '全尺'
            : null,
      ),
      '1f-B T.U (全尺)',
      reason: 'its place has a key on the first frame as well, unnamed',
    );
    expect(
      [
        for (final stretch in conteCameraStretches(moves, from: 0, to: 48))
          (stretch.move?.term, stretch.frames),
      ],
      [('tu', 48)],
    );

    // A file's words over its camera, by the frame each is written on.
    Map<int, String> wordsIn(Object? tables) {
      final table = (tables! as List).single as Map;
      final field = (table['fields'] as List).cast<Map>().singleWhere(
        (field) => field['fieldId'] == xdtsFieldCamerawork,
      );
      return {
        for (final frame
            in (((field['tracks'] as List).first as Map)['frames'] as List)
                .cast<Map>())
          if ((((frame['data'] as List).single as Map)['values'] as List).first
              case final String word when word != xdtsHyphen)
            frame['frame'] as int: word,
      };
    }

    final xdts = buildXdtsContent(
      cut: cut,
      half: XdtsSheetHalf.genga,
      cutLabel: cut.name,
      unnamedMark: InbetweenMark.one,
      instructionDefById: CameraInstructionSet.standard.defById,
      strengthWords: (strength) => strength.name,
    );
    expect(
      wordsIn(
        (jsonDecode(xdts.substring(xdts.indexOf('\n') + 1))
            as Map)['timeTables'],
      ),
      {0: 'TU'},
    );
    expect(
      wordsIn(
        tdtsTimeSheet(
          cut: cut,
          cutLabel: cut.name,
          unnamedMark: InbetweenMark.one,
          instructionDefById: CameraInstructionSet.standard.defById,
        )['timeTables'],
      ),
      {0: '8'},
      reason: 'T.U\'s place in the Toei\'s list',
    );
  });

  const frame = CanvasSize(width: 1920, height: 1080);
  PropertyTrack<CanvasPoint> lane(
    Map<int, (double, KeySide, KeyExit)> keys,
  ) => PropertyTrack(
    keys: {
      for (final MapEntry(key: at, value: (picture, arriving, leaving))
          in keys.entries)
        at: PropertyKey(
          uniformScale(picture),
          incoming: arriving,
          outgoing: leaving,
        ),
    },
  );

  test('a way that shows it as it was laid keeps its sides, and one that '
      'does not gives up only its own', () {
    const ease = EaseSide();
    final carried = frameScaleOfPictureScale(
      lane({
        0: (1, KeySide.auto, KeyExit.hold),
        10: (2, ease, KeySide.linear),
        11: (1, KeySide.linear, KeySide.linear),
        30: (1.02, ease, KeySide.auto),
        60: (1.02, KeySide.linear, KeySide.linear),
        90: (2, KeySide.linear, ease),
      }),
      frame: frame,
    ).keys;

    expect(carried.keys, [0, 10, 11, 30, 60, 90]);
    expect(
      (carried[0]!.incoming, carried[0]!.outgoing),
      (KeySide.auto, KeyExit.hold),
    );
    expect(
      (carried[10]!.incoming, carried[10]!.outgoing),
      (ease, KeySide.linear),
      reason: 'arrived at out of a hold, and left for the next frame',
    );
    expect(
      (carried[11]!.incoming, carried[11]!.outgoing),
      (KeySide.linear, KeySide.linear),
      reason: 'a move of two in the hundred is straight either way',
    );
    expect(carried[30]!.outgoing, KeySide.auto, reason: 'nowhere to go');
    expect(
      (carried[60]!.incoming, carried[90]!.outgoing),
      (KeySide.linear, ease),
    );
    expect(carried[60]!.outgoing, isA<EaseSide>());
    expect(carried[90]!.incoming, isA<EaseSide>());
  });

  test('and one that played it is asked again once a key stands past its '
      'end: a smooth key goes by the keys beside it', () {
    // The small way shows what it showed as it is; the one after it swings
    // back before it goes, which no one ease of the size does.
    final pictures = lane({
      0: (1.06, KeySide.auto, KeySide.auto),
      12: (1.09, KeySide.auto, const EaseSide(influence: 0.6, speed: -8)),
      36: (1, KeySide.linear, KeySide.linear),
    });
    final sizes = frameScaleOfPictureScale(pictures, frame: frame);
    final laid = [for (final at in sizes.keys.keys) if (at > 12) at];
    expect(laid, hasLength(2), reason: '⛔premise: one stands past its end');

    double at(PropertyTrack<CanvasPoint> track, int frame) => track
        .resolveAt(
          frameIndex: frame,
          orElse: () => uniformScale(1),
          space: pointKeySpace,
        )
        .x;
    for (var on = 0; on <= 36; on += 1) {
      expect(
        (at(sizes, on) * at(pictures, on) - 1).abs() * frame.width / 2,
        lessThanOrEqualTo(_within),
        reason: 'on frame $on',
      );
    }
  });

  test('the pixel is of the camera\'s own picture: a way straight '
      'enough for a small one is eased for a large', () {
    final straight = lane({
      0: (1, KeySide.linear, KeySide.linear),
      24: (1.05, KeySide.linear, KeySide.linear),
    });
    KeyExit leaving(int width, int height) => frameScaleOfPictureScale(
      straight,
      frame: CanvasSize(width: width, height: height),
    ).keys[0]!.outgoing;

    expect(leaving(960, 540), KeySide.linear);
    expect(leaving(3840, 2160), isA<EaseSide>());
    expect(leaving(540, 3840), isA<EaseSide>(), reason: 'by its longer side');
  });

  Map<String, dynamic> projectOf(Map<String, dynamic> camera, {int? width}) => {
    if (width != null) 'cameraSize': {'width': width, 'height': 540},
    'timelines': [
      {
        'tracks': [
          {
            'cuts': [
              {
                'camera': camera,
                'layers': [
                  {
                    'kind': 'camera',
                    'transform': {'scale': 'a row\'s, no camera\'s'},
                  },
                ],
              },
            ],
          },
        ],
      },
    ],
  };
  Map<String, dynamic> cameraIn(Map<String, dynamic> project) {
    final timeline = (project['timelines'] as List).single as Map;
    final track = (timeline['tracks'] as List).single as Map;
    return ((track['cuts'] as List).single as Map)['camera']
        as Map<String, dynamic>;
  }

  Map<String, dynamic> written(double to) => {
    'position': [],
    'scale': [
      {
        'index': 0,
        'value': {'x': 1, 'y': 1},
      },
      {
        'index': 24,
        'value': {'x': to, 'y': to},
        'name': 'B',
      },
    ],
  };

  test('every format before 46 is carried, a camera wherever its cut lies and '
      'nothing else — and 46 is read as it is', () {
    for (final format in [41, 44, 45]) {
      final carried = carryAnicelProjectUp(
        projectOf(written(2)),
        saved: format,
      );
      final camera = cameraIn(carried);
      expect(camera.keys, ['position', 'frameScale'], reason: '$format');
      final [first, last] = (camera['frameScale'] as List).cast<Map>();
      expect(first['value'], {'x': 1.0, 'y': 1.0});
      expect(last['value'], {'x': 0.5, 'y': 0.5});
      expect(last['name'], 'B');
    }
    final now = projectOf({'frameScale': 'as it is'});
    expect(carryAnicelProjectUp(now, saved: 46), projectOf({
      'frameScale': 'as it is',
    }));
    expect(
      carryAnicelProjectUp(projectOf({'position': []}), saved: 44),
      projectOf({'position': []}),
      reason: 'a camera with no scale keyed has none to carry',
    );
  });

  test('a project\'s own camera frame says how large the pixel is, and '
      'one that names none is 1920 wide', () {
    KeyExit leaving(int? width) => CutCamera.fromJson(
      cameraIn(
        carryAnicelProjectUp(
          projectOf(written(1.08), width: width),
          saved: 44,
        ),
      ),
    ).track.scale.keys[0]!.outgoing;

    expect(leaving(960), KeySide.linear);
    expect(leaving(null), isA<EaseSide>());
  });

  // 🗣️fx-color-key-opacity-Q1 (유저 2026-12-18): 「열되 컬러키만 경고로」, the
  // way taken here: 1.0.0 and 1.0.1 open what this build saves, say that a
  // newer Anicel saved it, and pass over a word they do not know.
  test('a camera is saved under a word no earlier format reads, and comes '
      'back', () {
    final camera = CutCamera(
      keyframes: {
        0: CameraPose(center: CanvasPoint(x: 1, y: 2), scale: 0.5),
        9: CameraPose(center: CanvasPoint(x: 3, y: 4), scale: 2),
      },
    );

    final json = camera.toJson();
    expect(json.keys, isNot(contains('scale')));
    expect(CutCamera.fromJson(json), camera);
    expect(
      CutCamera().toJson().keys,
      isEmpty,
      reason: 'one that keys nothing is saved as it was',
    );
  });
}
