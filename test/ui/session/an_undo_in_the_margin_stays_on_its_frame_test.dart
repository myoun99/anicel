import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/transform_pose.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';

/// 🗣️F-636 (유저 2026-12-01: 「OL이 있는 컷에서 OL여백끝에서 레이어 변형으로
/// 키 조절할때, 위치나 비율이나 그런거. 언두누르면 엔드라인으로 헤드가
/// 이동해버림. 원인파악하고 근본/구조적으로 해결」): a cut's own frames run
/// past its 尺 — the のりしろ an O.L leaving it asks, and the one an O.L
/// arriving into it asks before its conte — and an edit made standing on
/// one of them is undone and redone standing there, whatever the edit.
void main() {
  EditorSessionManager open() {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    return session;
  }

  /// An O.L of 12 laid across the end of the cut stood in: six frames of
  /// のりしろ after its 尺.
  void olLeavingTheCut(EditorSessionManager s) {
    final duration = s.activeCutSpan.activeCutPlaybackFrameCount;
    s.transitions.updateTransitionInstructions({
      duration - 6: const InstructionEvent(instructionId: 'ol', length: 12),
    });
  }

  final edits = <String, void Function(EditorSessionManager s)>{
    'a transform key': (s) => s.laneVerbs.editLayerTransformAtPlayhead(
      s.activeLayerId!,
      (track, frame) => track.withKeyframe(
        frame,
        TransformPose(center: CanvasPoint(x: 12, y: 34)),
      ),
      description: 'Move',
    ),
    'an opacity': (s) => s.opacityVerbs.commitLayerOpacity(
      s.activeLayerId!,
      0.5,
    ),
    'a new row': (s) => s.layerStack.addLayer(),
  };

  /// [edit] made standing on [frame], undone and redone: the frame stays.
  void editUndoRedoOn(
    EditorSessionManager s,
    int frame,
    void Function(EditorSessionManager s) edit,
  ) {
    s.selectFrameIndex(frame);
    expect(s.currentFrameIndex, frame, reason: '⛔premise: it stands there');
    edit(s);
    expect(s.currentFrameIndex, frame, reason: 'the edit');
    s.undo();
    expect(s.currentFrameIndex, frame, reason: 'the undo');
    s.redo();
    expect(s.currentFrameIndex, frame, reason: 'the redo');
  }

  for (final MapEntry(key: kind, value: edit) in edits.entries) {
    test('🎯$kind at the end of the のりしろ an O.L leaving the cut asks — '
        'undone and redone there, not on the end line', () {
      final s = open();
      final duration = s.activeCutSpan.activeCutPlaybackFrameCount;
      olLeavingTheCut(s);
      final end = s.activeCutSpan.activeCutDrawnFrameCount - 1;
      expect(end, duration + 5, reason: '⛔premise: six frames of のりしろ');

      editUndoRedoOn(s, end, edit);
    });

    test('$kind on the last frame of a cut an O.L arrives into — its own '
        'frames begin a のりしろ before its conte', () {
      final s = open();
      final first = s.requireActiveCut.id;
      s.cutVerbs.createCut();
      final next = s.requireActiveCut.id;
      s.selectCut(first);
      olLeavingTheCut(s);
      s.selectCut(next);
      final duration = s.activeCutSpan.activeCutPlaybackFrameCount;
      final last = s.activeCutSpan.activeCutDrawnFrameCount - 1;
      expect(last, duration + 5, reason: '⛔premise: six frames before it');

      editUndoRedoOn(s, last, edit);
    });

    test('$kind inside the 尺 of a cut no O.L crosses stays where it was '
        'made, as it always did', () {
      final s = open();
      final last = s.activeCutSpan.activeCutPlaybackFrameCount - 1;
      expect(s.activeCutSpan.activeCutDrawnFrameCount, last + 1);

      editUndoRedoOn(s, last, edit);
    });
  }

  // The run's landing asks the rebuild's question ([ActiveCutControllers.
  // clampedFrameIndex]): one answer for both.
  group('a run stopped on a frame of the cut\'s own past its 尺', () {
    testWidgets('🎯played alone, at the end of the のりしろ an O.L leaving it '
        'asks — it lands there', (tester) async {
      final s = open();
      final duration = s.activeCutSpan.activeCutPlaybackFrameCount;
      olLeavingTheCut(s);
      final end = s.activeCutSpan.activeCutDrawnFrameCount - 1;
      expect(end, duration + 5, reason: '⛔premise: six frames of のりしろ');

      s.playbackRig.playback.play(scope: PlaybackScope.activeCut);
      s.playbackRig.playback.seekToGlobalFrame(end);
      s.playbackRig.playback.stop();
      expect(s.currentFrameIndex, end);
      await tester.pumpAndSettle();
    });

    testWidgets('🎯on the track, on the last frame of a cut an O.L arrives '
        'into — it lands on that frame of ITS own, not of the cut the run '
        'leaves', (tester) async {
      final s = open();
      final first = s.requireActiveCut.id;
      final firstDuration = s.activeCutSpan.activeCutPlaybackFrameCount;
      s.cutVerbs.createCut();
      final next = s.requireActiveCut.id;
      final duration = s.activeCutSpan.activeCutPlaybackFrameCount;
      s.selectCut(first);
      // Four frames of のりしろ after the first cut, eight before the next:
      // the cut the run leaves has fewer frames of its own than the frame
      // it lands on.
      s.transitions.updateTransitionInstructions({
        firstDuration - 8: const InstructionEvent(
          instructionId: 'ol',
          length: 12,
        ),
      });
      expect(
        s.activeCutSpan.activeCutDrawnFrameCount,
        firstDuration + 4,
        reason: '⛔premise',
      );

      s.playbackRig.playback.play(scope: PlaybackScope.allCuts);
      // Stopped there before the crossing has landed: the stop lands it.
      s.playbackRig.playback.seekToGlobalFrame(firstDuration + duration - 1);
      s.playbackRig.playback.stop();
      expect(s.activeCutId, next, reason: '⛔premise: the run reached it');
      expect(
        s.currentFrameIndex,
        duration + 7,
        reason: 'its conte begins eight frames into its own',
      );
      await tester.pumpAndSettle();
    });
  });
}
