import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/tree_nodes.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show LayerPlacement;
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/services/se_name_tag_plan.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// A cut's SE rows' name tags are its SHOT's own picture, laid over the
/// shot by every screen that shows it (🗣️F-651, 유저 2026-12-12: 「완성된
/// 카메라 위에 올리는식으로 구조 바꿔서 안흔들리게」 — I-67-Q1's 「이름표를
/// 카메라 화면 기준으로 읽는다」) — no row of the frame's picture, which the
/// camera reads back onto its grid. In the engine still (card
/// the-flutter-fx-chain-is-a-second-chain, 🗣️-Q1 유저 2026-11-12 「이름표를
/// 엔진 그림 안으로」), outside the V row's fx, each cut's its OWN speakers
/// (R5b).
///
/// ↩️Rows of the frame's picture over every other: 🔬a tag standing still
/// on screen trembled 1.37–2.58 device pixels as the camera moved (12-05).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Two cuts on the default track, a line on the SE row through each
  /// one's frames — the first cut's [first], the second's [second], none
  /// where it is null.
  (EditorSessionManager, Cut, Cut) twoCutsSpeaking({
    String first = '쿵',
    String? second = '팡',
  }) {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.cutVerbs.createCut();
    final track = s.repository.requireProject().tracks.first;
    final seRow = s.layers.firstWhere((layer) => layer.kind == LayerKind.se);
    for (final (cut, line) in [
      (track.cuts[0], first),
      (track.cuts[1], second),
    ]) {
      if (line == null) {
        continue;
      }
      s.selectCut(cut.id);
      s.selectLayer(seRow.id);
      s.selectFrameIndex(0);
      s.seEntries.createSeEntryAtCurrentFrame(name: line);
    }
    final cuts = s.repository.requireProject().tracks.first.cuts;
    s.selectCut(cuts[0].id);
    s.selectFrameIndex(0);
    return (s, cuts[0], cuts[1]);
  }

  /// The name tags [nodes] lay.
  List<ResolvedSeNameTag> tagsIn(List<CompositeNode<CanvasStackRow>> nodes) =>
      [
        for (final node in preorderNodes(nodes))
          if (node case CompositeLeaf(payload: CanvasNameTagRow(:final tag)))
            tag,
      ];

  /// The name tags of [cut]'s shot's picture at [frameIndex], as the
  /// session stacks it for every screen and warmer.
  List<ResolvedSeNameTag> shotsTags(
    EditorSessionManager s,
    Cut cut,
    int frameIndex,
  ) => tagsIn(
    s.playbackRig.framePictures.stackOf(nameTagsPictureOf(cut, frameIndex)),
  );

  test('the frame\'s picture names no one: its cut\'s names are its '
      'shot\'s own picture, standing in the shot', () {
    final (s, first, _) = twoCutsSpeaking();
    addTearDown(s.dispose);
    final tags = s.seEntries.seNameTagsForCutFrame(first, 0);
    expect(tags, hasLength(1), reason: 'LIVENESS: the first cut speaks');
    for (final (name, nodes) in [
      ('standing', s.editingCanvas.stack.nodes),
      ('with its ghosts', s.editingCanvas.stackWithItsGhosts.nodes),
      ('playing', s.editingCanvas.playingStack.nodes),
      ('played', s.editingCanvas.playedStackAt(first, 0)),
    ]) {
      expect(tagsIn(nodes), isEmpty, reason: name);
    }
    expect(shotsTags(s, first, 0), [tags.single.inItsShot]);
    expect(
      shotsTags(s, first, 0).single.placement,
      tags.single.inShot,
      reason: 'where its row lays it in the shot, and nothing more',
    );
  });

  test('a run\'s names of any cut are that cut\'s own', () {
    final (s, first, second) = twoCutsSpeaking();
    addTearDown(s.dispose);
    expect(s.activeCutId, first.id, reason: '⛔premise: the second is not open');
    for (final cut in [first, second]) {
      final tags = s.seEntries.seNameTagsForCutFrame(cut, 0);
      expect(tags, hasLength(1), reason: 'LIVENESS: ${cut.id} speaks');
      expect(
        shotsTags(s, cut, 0),
        [tags.single.inItsShot],
        reason: 'its OWN speakers, not the open cut\'s',
      );
    }
    expect(shotsTags(s, second, 0).single.line!.text, '팡');
  });

  test('a frame no line covers has no names to picture', () {
    final (s, first, quiet) = twoCutsSpeaking(second: null);
    addTearDown(s.dispose);
    expect(
      s.seEntries.seNameTagsForCutFrame(quiet, 0),
      isEmpty,
      reason: '⛔premise: nobody speaks in the second cut',
    );
    expect(shotsTags(s, first, 0), isNotEmpty);
    expect(shotsTags(s, quiet, 0), isEmpty);
  });

  test('a camera\'s move remakes no picture of the names — they stand in '
      'the shot, where the move leaves them', () {
    final (s, first, _) = twoCutsSpeaking();
    addTearDown(s.dispose);
    final pictures = s.playbackRig.framePictures;
    final before = pictures.keyOf(nameTagsPictureOf(first, 0));
    final cut = s.requireActiveCut;
    final moved = CameraPose(
      center: CanvasPoint(
        x: cut.canvasSize.width / 2 + 300.37,
        y: cut.canvasSize.height / 2 - 120,
      ),
      scale: 1.5,
      rotationDegrees: 20,
    );
    s.cutCommandCoordinator.setCutCameraKeyframe(
      cutId: cut.id,
      frameIndex: 0,
      pose: moved,
    );
    final now = s.requireActiveCut;
    expect(
      s.seEntries.seNameTagsForCutFrame(now, 0).single.shot,
      isNot(const LayerPlacement.identity()),
      reason: 'LIVENESS: the shot moved on the canvas',
    );
    expect(pictures.keyOf(nameTagsPictureOf(now, 0)), before);
  });
}
