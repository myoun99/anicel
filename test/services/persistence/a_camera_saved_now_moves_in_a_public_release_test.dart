import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart'
    show buildAnicelProjectJsonBytes;
import 'package:anicel/src/services/persistence/anicel_project_carry.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/project_scratch_folder.dart';

/// The cameras 1.0.1 saved: a cut for every kind of way between two keys of
/// a scale (`a_camera_a_public_release_saved_moves_as_it_did_test`).
const _sample =
    'test/fixtures/public_files/carried_up/anicel_v44_camera_scales';

/// How far a picture may stand from what this build shows: a pixel at its
/// edge (🗣️유저 2026-10-13, `camera-import-keeps-the-files-eases-Q3`: 「1px
/// 까지 허용」).
const _within = 1;

/// The other way round from
/// `a_camera_a_public_release_saved_moves_as_it_did_test`: what THIS build
/// saves, read by 1.0.0 and 1.0.1 (관제 2026-12-29, card
/// a-camera-saved-by-the-new-app-shows-its-zoom-in-1-0-1).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late final Project film;
  setUpAll(() async {
    film = (await const AnicelFileService().open(
      filePath: '$_sample.anicel',
    )).project;
  });
  List<Cut> cutsOf(Project project) => project.tracks.first.cuts;

  double at(PropertyTrack<CanvasPoint> lane, int frame) => lane
      .resolveAt(
        frameIndex: frame,
        orElse: () => uniformScale(1),
        space: pointKeySpace,
      )
      .x;

  /// The scale lane 1.0.1 reads of a saved cut: `scale`, its picture's size —
  /// `CutCamera.fromJson` of 266c17c72, which knew no other word.
  PropertyTrack<CanvasPoint> readBy101(Map<String, dynamic> saved) =>
      TransformTrack.fromJson(saved['camera'] as Map<String, dynamic>).scale;

  /// How large the picture comes out there on [frame], floored as its
  /// `CameraPose.minZoom` floored it.
  double shownBy101(PropertyTrack<CanvasPoint> pictures, int frame) =>
      math.max(0.01, at(pictures, frame));

  void expectShownAlike(Cut cut) {
    final pictures = readBy101(savedCutJson(cut));
    final sizes = cut.camera.track.scale;
    for (var frame = 0; frame < cut.duration; frame += 1) {
      final shownHere = 1 / math.max(0.01, at(sizes, frame));
      expect(
        (shownBy101(pictures, frame) / shownHere - 1).abs() *
            cut.canvasSize.width /
            2,
        lessThanOrEqualTo(_within),
        reason: '${cut.id}, on frame $frame',
      );
    }
    // Each key it has stands where it stood, by its name.
    for (final MapEntry(key: frame, value: key) in sizes.keys.entries) {
      expect(pictures.keys[frame]?.name, key.name);
      expect(pictures.keys[frame]!.value.x, closeTo(1 / key.value.x, 1e-12));
    }
  }

  test('🎯every camera 1.0.1 saved shows there what it shows here, saved by '
      'this build — the frames between two keys with it', () {
    expect(cutsOf(film), hasLength(12), reason: '⛔premise');
    cutsOf(film).forEach(expectShownAlike);
  });

  Cut cutOf(Map<int, (double, KeySide, KeyExit)> keys) => Cut(
    id: const CutId('now'),
    name: 'now',
    duration: 60,
    canvasSize: const CanvasSize(width: 1920, height: 1080),
    layers: const [],
    camera: CutCamera.fromTrack(
      TransformTrack.empty().copyWith(
        scale: PropertyTrack(
          keys: {
            for (final MapEntry(key: at, value: (size, arriving, leaving))
                in keys.entries)
              at: PropertyKey(
                uniformScale(size),
                incoming: arriving,
                outgoing: leaving,
              ),
          },
        ),
      ),
    ),
  );

  const line = KeySide.linear;
  const smooth = KeySide.auto;
  for (final (name, cut) in [
    ('straight', cutOf({0: (1, line, line), 48: (0.5, line, line)})),
    ('straight out', cutOf({0: (1, line, line), 48: (3, line, line)})),
    (
      'eased',
      cutOf({
        0: (1, line, const EaseSide()),
        48: (0.4, const EaseSide(), line),
      }),
    ),
    (
      'smooth',
      cutOf({
        0: (1, smooth, smooth),
        20: (0.5, smooth, smooth),
        48: (2, smooth, smooth),
      }),
    ),
    ('held', cutOf({0: (1, line, KeyExit.hold), 24: (0.5, line, line)})),
    ('still', cutOf({7: (0.66, line, line)})),
  ]) {
    test('a camera made here shows there what it shows here: $name', () {
      expectShownAlike(cut);
    });
  }

  test('a camera whose zoom is not keyed is saved as it was', () {
    final bare = cutOf(const {});
    expect(savedCutJson(bare), bare.toJson());
  });

  /// [cut] as this build has it after 1.0.1 opened its file and saved it: the
  /// words it knew, its format's.
  Cut backFrom101(Cut cut) {
    final saved = savedCutJson(cut);
    final camera = saved['camera'] as Map<String, dynamic>;
    saved['camera'] = TransformTrack.fromJson(camera).toJson();
    return Cut.fromJson(
      (carryAnicelProjectUp(
        jsonDecode(jsonEncode({'cuts': [saved]})) as Map<String, dynamic>,
        saved: 44,
      )['cuts'] as List).single as Map<String, dynamic>,
    );
  }

  test('🎯where both words are, this build\'s is the answer and is turned over '
      'by no one', () {
    final cut = cutOf({0: (1, line, line), 48: (0.5, line, line)});
    final both = savedCutJson(cut);
    expect((both['camera'] as Map).keys, containsAll(['scale', 'frameScale']));
    // The old word says another zoom, so whichever is read shows itself.
    (both['camera'] as Map<String, dynamic>)['scale'] =
        (savedCutJson(cutOf({0: (4, line, line)}))['camera']
            as Map<String, dynamic>)['scale'];
    expect(Cut.fromJson(both).camera, cut.camera);
    for (final format in [44, 45, 46]) {
      final carried = carryAnicelProjectUp(
        jsonDecode(jsonEncode({'cuts': [both]})) as Map<String, dynamic>,
        saved: format,
      );
      expect(
        Cut.fromJson((carried['cuts'] as List).single as Map<String, dynamic>)
            .camera,
        cut.camera,
        reason: 'of format $format',
      );
    }
  });

  test('🎯and it is what the file holds, not only what a cut can be asked '
      'for', () {
    final saved =
        jsonDecode(utf8.decode(buildAnicelProjectJsonBytes(project: film)))
            as Map<String, dynamic>;
    final project = saved['project'] as Map<String, dynamic>;
    final line = (project['timelines'] as List).first as Map<String, dynamic>;
    final track = (line['tracks'] as List).first as Map<String, dynamic>;
    expect(track['cuts'], [
      for (final cut in cutsOf(film)) jsonDecode(jsonEncode(savedCutJson(cut))),
    ]);
  });

  test('🎯saved and opened again and again, it is the camera it was, key for '
      'key', () async {
    final folder = Directory.systemTemp.createTempSync('anicel_camera_');
    deleteAfterSessionEnds(folder);
    var now = film;
    for (var turn = 0; turn < 3; turn += 1) {
      final path = '${folder.path}/$turn.anicel';
      await const AnicelFileService().save(
        project: now,
        brushFrameStore: BrushFrameStore(),
        filePath: path,
      );
      now = (await const AnicelFileService().open(filePath: path)).project;
      expect(
        [for (final cut in cutsOf(now)) cut.camera],
        [for (final cut in cutsOf(film)) cut.camera],
      );
    }
  });

  test('🎯and saved by 1.0.1 between, it keeps its zoom, and the keys do not '
      'go on growing', () {
    for (final cut in cutsOf(film)) {
      final back = backFrom101(cut);
      final there = back.camera.track.scale;
      final here = cut.camera.track.scale;
      expect(there.keys.keys, containsAll(here.keys.keys), reason: '${cut.id}');
      for (var frame = 0; frame < cut.duration; frame += 1) {
        expect(
          (at(there, frame) / at(here, frame) - 1).abs() * 960,
          // A pixel each way it was turned over.
          lessThanOrEqualTo(2 * _within),
          reason: '${cut.id}, on frame $frame',
        );
      }
      var again = back;
      for (var turn = 0; turn < 4; turn += 1) {
        again = backFrom101(again);
      }
      expect(
        again.camera.track.scale.keys.length,
        there.keys.length,
        reason: '${cut.id}',
      );
    }
  });
}
