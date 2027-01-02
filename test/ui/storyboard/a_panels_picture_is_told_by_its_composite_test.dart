import 'dart:ui' as ui;

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_basis.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/camera_pose_resolver.dart';
import 'package:anicel/src/services/playback/cut_frame_composite_signature.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-small-picture-of-a-cut-stays-as-it-was (2027-01-02): a cut's small
/// pictures are drawn again wherever its composite is another, or its camera
/// sees it another way — and for nothing else. What the composite comes to
/// read, its signature says, and they are told by that one.
///
/// ↩️The store spelled by hand what a picture is made of, and six edits of a
/// row left the storyboard and the conte as they were.
void main() {
  /// The frame each picture here is of: past the first key of a row's fx and
  /// short of its second, in the middle of the first drawing.
  const at = 5;

  TransformTrack moving() => TransformTrack(
    keyframes: {
      0: TransformPose(center: CanvasPoint(x: 4, y: 4)),
      10: TransformPose(center: CanvasPoint(x: 12, y: 4)),
    },
  );

  Layer row(String id) => Layer(
    id: LayerId(id),
    name: id,
    frames: [
      for (final nth in [1, 2]) Frame(id: FrameId('$id-$nth'), duration: 1),
    ],
    timeline: {
      0: TimelineExposure.drawing(FrameId('$id-1'), length: 12),
      12: TimelineExposure.drawing(FrameId('$id-2'), length: 12),
    },
  );

  MediaReference file(String path) => MediaReference(
    assetPath: path,
    pose: TransformPose(center: CanvasPoint(x: 4, y: 4)),
    pictureSize: const CanvasSize(width: 8, height: 8),
  );

  /// Two drawn rows, the first moving, a still and a movie kept as
  /// references, and a camera that moved.
  Cut cut() => Cut(
    id: const CutId('cut'),
    name: 'Cut',
    duration: 24,
    canvasSize: const CanvasSize(width: 8, height: 8),
    camera: CutCamera(
      keyframes: {0: CameraPose(center: CanvasPoint(x: 1, y: 1), scale: 0.5)},
    ),
    layers: [
      row('A').copyWith(transformTrack: moving()),
      row('B'),
      row('still').copyWith(mediaReference: file('a/b.png')),
      row('movie').copyWith(mediaReference: file('a/b.mp4')),
      Layer(
        id: const LayerId('camera'),
        name: 'camera',
        kind: LayerKind.camera,
        frames: const [],
      ),
    ],
  );

  Cut edited(String id, Layer Function(Layer row) edit) {
    final before = cut();
    return before.copyWith(
      layers: [
        for (final layer in before.layers)
          if (layer.id.value == id) edit(layer) else layer,
      ],
    );
  }

  /// What the small picture is drawn from, read apart from the store.
  Object drawnFrom(Cut cut) => (
    computeCutFrameCompositeSignature(
      cut: cut,
      frameIndex: at,
      revisionOf: (_, _) => 0,
    ),
    cameraPoseSeenThrough(cut, at),
  );

  /// A store that says in [drawn] the frame of each picture it draws.
  StoryboardCutThumbnailStore storeOf(
    List<int> drawn, {
    ui.Size Function()? camera,
    LayerLinkRegistry Function()? links,
  }) {
    final store = StoryboardCutThumbnailStore(
      links: links,
      originalSize: camera ?? () => const ui.Size(1920, 1080),
      render: (_, frame, _, _) async {
        drawn.add(frame);
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawPaint(ui.Paint());
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(2, 2);
        } finally {
          picture.dispose();
        }
      },
    );
    addTearDown(store.dispose);
    return store;
  }

  Future<void> shown(
    WidgetTester tester,
    StoryboardCutThumbnailStore store,
    Cut cut, {
    int frame = at,
  }) async {
    store.thumbnailFor(cut, frame, shownHeight: 72);
    await tester.runAsync(() async {
      for (var wait = 0; store.pending && wait < 400; wait += 1) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    expect(store.pending, isFalse, reason: '⛔premise: the picture landed');
  }

  final redrawn = <String, Cut Function()>{
    "a row's fx switch": () =>
        edited('A', (row) => row.copyWith(transformEnabled: false)),
    'a matte': () => edited(
      'A',
      (row) => row.copyWith(matte: const TrackMatte(row: LayerId('B'))),
    ),
    "what a row's fx are read by": () =>
        edited('A', (row) => row.copyWith(transformBasis: FxBasis.block)),
    "a reference's own fx": () => edited(
      'still',
      (row) => row.copyWith(
        mediaReference: row.mediaReference!.copyWith(fx: moving()),
      ),
    ),
    'a row attached': () => edited(
      'B',
      (row) => row.copyWith(
        attachedToLayerId: const LayerId('A'),
        attachedMode: AttachedMode.free,
      ),
    ),
    "the camera's switch": () =>
        edited('camera', (row) => row.copyWith(transformEnabled: false)),
    "a movie's head skipped": () => edited(
      'movie',
      (row) => row.copyWith(
        mediaReference: row.mediaReference!.copyWith(frameOffset: 3),
      ),
    ),
    'an eye': () => edited('A', (row) => row.copyWith(isVisible: false)),
    'a strength': () => edited('B', (row) => row.copyWith(opacity: 0.5)),
    'an exposure': () => edited(
      'B',
      (row) => row.copyWith(
        timeline: {
          0: const TimelineExposure.drawing(FrameId('B-1'), length: 3),
          3: const TimelineExposure.drawing(FrameId('B-2'), length: 21),
        },
      ),
    ),
    'the rows in another order': () {
      final before = cut();
      return before.copyWith(
        layers: [before.layers[1], before.layers[0], ...before.layers.skip(2)],
      );
    },
  };
  for (final MapEntry(key: what, value: after) in redrawn.entries) {
    testWidgets('🎯$what changed draws the small picture again', (
      tester,
    ) async {
      expect(
        drawnFrom(after()),
        isNot(drawnFrom(cut())),
        reason: '⛔premise: the picture is another',
      );
      final drawn = <int>[];
      final store = storeOf(drawn);
      final madeOf = store.thumbnails.madeOf;
      expect(
        madeOf(after(), at),
        isNot(madeOf(cut(), at)),
        reason: 'to a painter',
      );

      await shown(tester, store, cut());
      await shown(tester, store, cut());
      expect(drawn, hasLength(1), reason: '⛔premise: the same cut, once');
      await shown(tester, store, after());
      expect(drawn, hasLength(2));
    });
  }

  testWidgets("🎯the project's camera in another size draws it again", (
    tester,
  ) async {
    var camera = const ui.Size(1920, 1080);
    final drawn = <int>[];
    final store = storeOf(drawn, camera: () => camera);
    await shown(tester, store, cut());
    // Lower, and as wide: the picture held is as wide as the one asked for.
    camera = const ui.Size(1920, 1000);
    await shown(tester, store, cut());
    expect(drawn, hasLength(2));
  });

  testWidgets('a row whose pictures are kept elsewhere now is drawn again, '
      'the cut as it was — and not for another row joining it', (
    tester,
  ) async {
    LayerLinkMember at(String cut) => LayerLinkMember(
      trackId: const TrackId('v'),
      cutId: CutId(cut),
      layerId: const LayerId('A'),
    );
    LayerLinkRegistry linked(List<String> cuts) => LayerLinkRegistry(
      groups: [
        LayerLinkGroup(id: 'g', members: [for (final id in cuts) at(id)]),
      ],
    );
    var links = linked(['cut', 'second']);
    final drawn = <int>[];
    final store = storeOf(drawn, links: () => links);
    final same = cut();
    await shown(tester, store, same);

    links = linked(['cut', 'second', 'third']);
    await shown(tester, store, same);
    expect(drawn, hasLength(1), reason: 'its own pictures still');

    links = linked(['second', 'cut']);
    await shown(tester, store, same);
    expect(drawn, hasLength(2), reason: 'the other cut\'s now');
  });

  testWidgets('a picture asked for past the cut\'s end is of the last frame '
      'the cut has, and is drawn again for what changes there', (
    tester,
  ) async {
    final drawn = <int>[];
    final store = storeOf(drawn);
    await shown(tester, store, cut(), frame: 40);
    await shown(tester, store, redrawn['an eye']!(), frame: 40);
    expect(drawn, [23, 23]);
  });

  final left = <String, Cut Function()>{
    'a lane twirled': () =>
        edited('A', (row) => row.copyWith(lanesExpanded: true)),
    'a row muted': () => edited('A', (row) => row.copyWith(muted: true)),
    'a row renamed': () => edited('A', (row) => row.copyWith(name: 'Z')),
    'a row off the sheet': () =>
        edited('A', (row) => row.copyWith(onTimesheet: false)),
    'another drawing moved': () => edited(
      'B',
      (row) => row.copyWith(
        timeline: {
          0: const TimelineExposure.drawing(FrameId('B-1'), length: 12),
          14: const TimelineExposure.drawing(FrameId('B-2'), length: 10),
        },
      ),
    ),
  };
  for (final MapEntry(key: what, value: after) in left.entries) {
    testWidgets('$what leaves the small picture as it is', (tester) async {
      expect(
        drawnFrom(after()),
        drawnFrom(cut()),
        reason: '⛔premise: the picture is the same one',
      );
      final drawn = <int>[];
      final store = storeOf(drawn);
      await shown(tester, store, cut());
      await shown(tester, store, after());
      expect(drawn, hasLength(1));
    });
  }
}
