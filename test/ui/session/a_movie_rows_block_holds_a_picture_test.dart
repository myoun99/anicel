import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// 🗣️F-700 (유저 2026-12-12): 「참조레이어의 블록, 비디오 넣으면 빈 블록인데
/// 잉크가 존재 안할뿐 그림이 존재하기는 하니까 최대한 법/규칙 통일하면서 채워진
/// 블록이도록」 — a movie kept as a reference shows a picture at every
/// position of its block, so its block reads drawn. The timeline's tint
/// asks it through `celHasContentForLayer`, and the conte's blocks ask
/// `celHoldsAPicture` itself: one question.
///
/// The rows are the ones a placement makes (`planMovieReferenceLayer` ·
/// `planStillImageLayer`). 🔬↩️The pin first built the movie's row by hand
/// as an image row: a movie is placed as an ANIMATION row, and the cel
/// export, which files an animation row's unnamed cel under no name
/// (유저 2026-09-25), never asks it — the claim that the export followed
/// was never pinned (F-700 검증 ③, 12-12).
void main() {
  const cutId = CutId('cut');

  MediaReference reference(String path) => MediaReference(
    assetPath: path,
    pose: TransformPose(center: CanvasPoint(x: 320, y: 180)),
    pictureSize: const CanvasSize(width: 640, height: 360),
  );

  /// The cut holding [row] alone.
  EditorSessionManager session(Layer row) {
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
                layers: [row],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    return s;
  }

  testWidgets('🚨a placed movie\'s block holds a picture over its whole hold '
      '— for the timeline and the conte alike', (tester) async {
    final row = planMovieReferenceLayer(
      reference: reference('C:/media/take.mp4'),
      displayName: 'take',
      length: 10,
      mint: ImportIdMint.forANewProject(),
    );
    final s = session(row);
    final stack = s.layerStack;

    expect(
      [
        for (var frame = 0; frame < 10; frame += 1)
          if (!stack.celHasContentForLayer(row, frame)) frame,
      ],
      isEmpty,
      reason: '「채워진 블록」 — the timeline\'s block, every frame of it',
    );
    expect(
      stack.celHoldsAPicture(s.activeCutOrNull!, row.id, row.frames.single.id),
      isTrue,
      reason: 'the conte\'s block asks this, the same',
    );
  });

  testWidgets('⛔CONTROL: a placed still not yet laid in its cel reads empty '
      '— it is the movie that fills it', (tester) async {
    final row = planStillImageLayer(
      sourceFile: 'C:/media/cloud.png',
      displayName: 'cloud',
      cutId: cutId,
      duration: 10,
      reference: reference('C:/media/cloud.png'),
      mint: ImportIdMint.forANewProject(),
    ).layer;
    final s = session(row);
    final stack = s.layerStack;

    expect(
      stack.celHasContentForLayer(row, 0),
      isFalse,
      reason: 'a still is rasterized into its cel, and this one is not',
    );
    expect(
      stack.celHoldsAPicture(s.activeCutOrNull!, row.id, row.frames.single.id),
      isFalse,
    );
  });
}
