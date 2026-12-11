import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// 🗣️F-700 (유저 2026-12-12): 「참조레이어의 블록, 비디오 넣으면 빈 블록인데
/// 잉크가 존재 안할뿐 그림이 존재하기는 하니까 최대한 법/규칙 통일하면서 채워진
/// 블록이도록」 — a movie kept as a reference shows a picture at every
/// position of its block, so its block reads drawn. The timeline's tint
/// asks it through `celHasContentForLayer`, and the conte and the cel
/// export ask `celHoldsAPicture` itself: one question for all three.
void main() {
  const cutId = CutId('cut');
  const row = LayerId('reference');
  const cel = FrameId('held');

  MediaReference reference(String path) => MediaReference(
    assetPath: path,
    pose: TransformPose(center: CanvasPoint(x: 320, y: 180)),
    pictureSize: const CanvasSize(width: 640, height: 360),
  );

  /// A reference row whose one cel is held over the first ten frames,
  /// showing the file at [path] — no pixels laid in the cel.
  EditorSessionManager session(String path) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'P',
        createdAt: DateTime.utc(2026, 12, 12),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'T',
            cuts: [
              Cut(
                id: cutId,
                name: '1',
                duration: 24,
                canvasSize: const CanvasSize(width: 640, height: 360),
                layers: [
                  Layer(
                    id: row,
                    name: 'take',
                    kind: LayerKind.image,
                    frames: [
                      Frame(id: cel, duration: 1),
                    ],
                    timeline: {
                      0: const TimelineExposure.drawing(cel, length: 10),
                    },
                    mediaReference: reference(path),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    return s;
  }

  testWidgets('🚨a movie\'s block holds a picture over its whole hold — '
      'for the timeline, the conte and the export alike', (tester) async {
    final s = session('C:/media/take.mp4');
    final stack = s.layerStack;
    final layer = s.layerById(row)!;

    expect(
      [
        for (var frame = 0; frame < 10; frame += 1)
          if (!stack.celHasContentForLayer(layer, frame)) frame,
      ],
      isEmpty,
      reason: '「채워진 블록」 — the timeline\'s block, every frame of it',
    );
    expect(
      stack.celHoldsAPicture(s.activeCutOrNull!, row, cel),
      isTrue,
      reason: 'the conte\'s block and the cel export ask this, the same',
    );
  });

  testWidgets('⛔CONTROL: the same row showing a still it has not laid in '
      'its cel yet reads empty — it is the movie that fills it', (
    tester,
  ) async {
    final s = session('C:/media/cloud.png');
    final stack = s.layerStack;

    expect(
      stack.celHasContentForLayer(s.layerById(row)!, 0),
      isFalse,
      reason: 'a still is rasterized into its cel, and this one is not',
    );
    expect(stack.celHoldsAPicture(s.activeCutOrNull!, row, cel), isFalse);
  });
}
