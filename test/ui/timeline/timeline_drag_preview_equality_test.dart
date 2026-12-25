// A DRAG PREVIEW REBUILT WITH THE SAME CONTENT IS THE SAME PREVIEW — the
// per-track rows and cut orders compare by what they hold, never by the
// identity of the object a step happened to allocate.
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

void main() {
  const track = TrackId('t');
  Layer blurred() => Layer(
    id: trackTransformLaneCarrierId(track),
    name: 'V',
    frames: const [],
    effects: [
      LayerEffect.defaults(id: const EffectId('e'), kind: EffectKind.blur),
    ],
  );

  test('a block move with a rebuilt track row reads as unchanged', () {
    final a = BlockMoveDragPreview(
      previewLayers: const {},
      previewTrackRows: {track: blurred()},
    );
    final b = BlockMoveDragPreview(
      previewLayers: const {},
      previewTrackRows: {track: blurred()},
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  test('a block move whose track row differs, or is absent, reads as '
      'changed', () {
    final some = BlockMoveDragPreview(
      previewLayers: const {},
      previewTrackRows: {track: blurred()},
    );
    final bare = BlockMoveDragPreview(
      previewLayers: const {},
      previewTrackRows: {track: blurred().copyWith(effects: const [])},
    );
    const none = BlockMoveDragPreview(previewLayers: {});
    expect(some, isNot(none));
    expect(some, isNot(bare));
    expect(none, const BlockMoveDragPreview(previewLayers: {}));
  });

  test('a V row\'s lane edited otherwise reads as changed; rebuilt the same, '
      'as unchanged', () {
    final some = LaneEditPreview.track(trackId: track, trackRow: blurred());
    final same = LaneEditPreview.track(trackId: track, trackRow: blurred());
    expect(some, same);
    expect(some.hashCode, same.hashCode);
    expect(
      some,
      isNot(
        LaneEditPreview.track(
          trackId: track,
          trackRow: blurred().copyWith(effects: const []),
        ),
      ),
    );
  });

  test('the V row a block move carries is the one it shows', () {
    final row = blurred();
    final move = BlockMoveDragPreview(
      previewLayers: const {},
      previewTrackRows: {track: row},
    );
    expect(timelineDragPreviewTrackRowFor(move, track), same(row));
    expect(
      timelineDragPreviewLayerFor(move, trackTransformLaneCarrierId(track)),
      same(row),
      reason: 'asked for as a row is, by the id its lanes go by',
    );
    expect(
      timelineDragPreviewTrackRowFor(move, const TrackId('other')),
      isNull,
    );
  });

  test('a cut trim with a rebuilt order list reads as unchanged', () {
    final a = CutTrimDragPreview(
      previewDurations: const {},
      previewOrder: {
        track: [const CutId('a'), const CutId('b')],
      },
    );
    final b = CutTrimDragPreview(
      previewDurations: const {},
      previewOrder: {
        track: [const CutId('a'), const CutId('b')],
      },
    );
    final reordered = CutTrimDragPreview(
      previewDurations: const {},
      previewOrder: {
        track: [const CutId('b'), const CutId('a')],
      },
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(reordered));
  });

  test('a cut trim carrying the transition row otherwise reads as changed', () {
    final row = createDefaultProject().tracks.first.transitionLayer;
    CutTrimDragPreview carrying(int start) => CutTrimDragPreview(
      previewDurations: const {},
      previewGlobalLayers: {
        row.id: row.copyWith(
          instructions: {
            start: const InstructionEvent(instructionId: 'ol', length: 12),
          },
        ),
      },
    );
    final three = carrying(3);
    expect(
      three,
      CutTrimDragPreview(
        previewDurations: const {},
        previewGlobalLayers: three.previewGlobalLayers,
      ),
    );
    expect(three, isNot(carrying(4)));
  });

  // The camera keys a block move carries ride as the camera's TRACK
  // (F-309) — the lanes as they are, compared as what they hold.
  group('a block move\'s camera track', () {
    const cut = CutId('c');
    TransformTrack positionAt(int frame) => TransformTrack.empty().copyWith(
      position: PropertyTrack<CanvasPoint>.empty().withKey(
        frame,
        CanvasPoint(x: 40, y: 30),
      ),
    );
    BlockMoveDragPreview carrying(TransformTrack track) => BlockMoveDragPreview(
      previewLayers: const {},
      cameraCutId: cut,
      cameraTrack: track,
    );

    test('rebuilt with the same keys it reads as unchanged; with a key a '
        'frame on, as changed', () {
      final a = carrying(positionAt(4));
      final b = carrying(positionAt(4));
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(carrying(positionAt(5))));
    });

    test('reaches the project the storyboard and the sheet read, lane for '
        'lane — no key on a lane the drag did not key', () {
      final project = createDefaultProject();
      final open = project.tracks.first.cuts.first;
      final shown = projectWithTimelineDragPreview(
        project,
        BlockMoveDragPreview(
          previewLayers: const {},
          cameraCutId: open.id,
          cameraTrack: positionAt(4),
        ),
      );

      final camera = shown.tracks.first.cuts.first.camera.track;
      expect(camera, positionAt(4));
      expect(camera.scale.keys, isEmpty);
      expect(camera.rotation.keys, isEmpty);
    });
  });
}
