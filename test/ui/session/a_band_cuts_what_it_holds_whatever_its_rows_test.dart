import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/timeline/transform_lane_editing.dart'
    show transformLaneKeyFrames;

import '../../helpers/home_page_probes.dart' show tapToolbarButton;
import '../timeline/timeline_cell_probe.dart' show timelineCellCenter;

/// 🗣️F-715 (유저 2026-12-16): 「위에서부터 카메라-트랜지션-디렉션 레이어가
/// 있는 경우, 디렉션 레이어의 프레임쪽부터 시작해서 카메라쪽까지
/// 선택범위 선택하고 잘라내기 작동하려하면 작동안함 … 선택범위에 있는건
/// 잘라내기 가능하면 다 잘라내고 붙여넣을때 불가능한 행이나 상황이면
/// 무시되도록. 즉 선택범위 안 잘라내기는 자유롭게 가능해야하는게 규칙」.
///
/// A band takes what it holds, whatever rows it runs over and whichever it
/// was begun on. ⚠️The transition's spans no board takes yet (F-715-Q1):
/// a cut leaves them, as it leaves all it cannot bank.
void main() {
  Layer rowOf(EditorSessionManager s, LayerKind kind) =>
      s.requireActiveCut.layers.firstWhere((layer) => layer.kind == kind);

  Set<int> cameraKeys(EditorSessionManager s) =>
      transformLaneKeyFrames(s.requireActiveCut.camera.track, 'position');

  /// The default project: the camera keyed at 2, the transition row
  /// holding a span at 1, and — where [block] — the direction row a span
  /// over 0–3.
  Project project({required bool block}) {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final camera = rowOf(s, LayerKind.camera).id;
    final transition = s.activeTrack.transitionLayer.id;
    if (block) {
      s.instructionVerbs.upsertInstructionEventAt(
        rowOf(s, LayerKind.instruction).id,
        0,
        const InstructionEvent(instructionId: 'pan', length: 4),
        createLengthFrames: 4,
      );
    }
    s.selectFrameIndex(2);
    s.standOnRow(LaneRowAddress(camera, 'position'));
    expect(s.cellInstances.createInstancesForSelection(), isTrue);
    s.selectLayer(transition);
    s.selectFrameIndex(1);
    s.transitions.createTransitionSpanInCut();
    return s.repository.requireProject();
  }

  group('a band over the camera, transition and direction rows', () {
    /// [build]'s project on a session, the press stood on [from]'s row at
    /// 0 and a band swept from there to frame 4 over the three rows — the
    /// rows the timeline's own sweep names (top down).
    EditorSessionManager swept(
      Project project, {
      required LayerKind from,
    }) {
      final s = EditorSessionManager(initialProject: project);
      addTearDown(s.dispose);
      final camera = rowOf(s, LayerKind.camera).id;
      final direction = rowOf(s, LayerKind.instruction).id;
      final start = from == LayerKind.camera ? camera : direction;
      s.standOnRow(LayerRowAddress(start), frameIndex: 0);
      s.updateFrameRangeSelectionDrag(
        layerId: start,
        anchorIndex: 0,
        headIndex: 4,
        spanRows: [
          LayerRowAddress(camera),
          LayerRowAddress(s.activeTrack.transitionLayer.id),
          LayerRowAddress(direction),
        ],
      );
      expect(s.frameRangeSelection.value, isNotNull, reason: '⛔전제');
      return s;
    }

    test('🚨its direction cells empty, it cuts the camera\'s keys — and a '
        'paste puts them back where it stands', () {
      final s = swept(project(block: false), from: LayerKind.instruction);
      final pill = TimelineToolbarPanelContext(s);
      expect((pill.canCopyFrame, pill.canCutRun), (true, true));

      pill.cutRun();
      expect(cameraKeys(s), isEmpty);
      expect(
        s.activeTrack.transitionLayer.instructions.keys,
        [1],
        reason: 'no board takes a span yet (F-715-Q1)',
      );

      s.standOnRow(
        LayerRowAddress(rowOf(s, LayerKind.instruction).id),
        frameIndex: 10,
      );
      pill.pasteIndependentFrame();
      expect(cameraKeys(s), {12});
    });

    test('begun on the camera row, it cuts what one begun on the direction '
        'row does', () {
      final s = swept(project(block: true), from: LayerKind.camera);
      final pill = TimelineToolbarPanelContext(s);
      expect((pill.canCopyFrame, pill.canCutRun), (true, true));

      pill.cutRun();
      expect(rowOf(s, LayerKind.instruction).timeline, isEmpty);
      expect(cameraKeys(s), isEmpty);
    });

    test('one undo puts back all a keys-only cut took', () {
      final s = swept(project(block: false), from: LayerKind.instruction);
      final steps = s.historyManager.undoCount;
      TimelineToolbarPanelContext(s).cutRun();
      expect(s.historyManager.undoCount, steps + 1);
      s.undo();
      expect(cameraKeys(s), {2});
    });
  });

  // The timeline's own sweep, a mouse from the direction row's cell up to
  // the camera row's, and the pill's own button.
  testWidgets('🚨in the app, the band swept up from the empty direction row '
      'to the camera cuts the camera\'s keys', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project(block: false))),
    );
    await tester.pumpAndSettle();
    final s = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    Offset cell(LayerId row, int frame) =>
        timelineCellCenter(tester, row.value, frame);

    final start = cell(rowOf(s, LayerKind.instruction).id, 4);
    final end = cell(rowOf(s, LayerKind.camera).id, 0);
    final hand = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 6; step += 1) {
      await hand.moveTo(Offset.lerp(start, end, step / 6)!);
      await tester.pump();
    }
    await hand.up();
    await tester.pumpAndSettle();
    expect(
      s.frameRangeSelection.value?.spanLayerIds,
      contains(rowOf(s, LayerKind.camera).id),
      reason: '⛔전제: the sweep took the camera row',
    );
    expect(cameraKeys(s), {2}, reason: '⛔전제');

    await tapToolbarButton(tester, const ValueKey('shared-cut-button'));
    expect(cameraKeys(s), isEmpty);
  });
}
