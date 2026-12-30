import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/block_move_commands.dart';
import 'package:anicel/src/ui/session/drags/frame_range_move_drag.dart';
import 'package:anicel/src/ui/session/frame_range_move_drag.dart';
import 'package:anicel/src/ui/session/lane_range_move_drag.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;
import '../helpers/an_empty_drawing_row.dart';

/// UI-R8: frame-range selection (block-snapped) + the range move drag
/// session — channel-only previews, one undo per drag, selection follows
/// the landing.
void main() {
  // 🚨THE TWO DRAG COLLABORATORS, HELD BY THEIR OWN TYPES (2026-09-08).
  // `tool/mutation_run.dart` picks a file's witnesses by which tests
  // IMPORT it, so a collaborator only ever spelled `s.rangeMove` /
  // `s.laneMove` is one the campaign reports UNNAMED and never runs a
  // mutant against — every law below lives in those two files and they
  // had no witness the campaign could see.
  //
  // ⚠️Since G5 (2026-09-10) the frame-range move's laws live in TWO files:
  // the verbs here and the gesture object under `drags/`. Both are imported
  // and both are named below, for the same reason.
  FrameRangeMoveDragVerbs rangeMove(EditorSessionManager s) => s.rangeMove;
  LaneRangeMoveDragVerbs laneMove(EditorSessionManager s) => s.laneMove;

  /// The cut-local move's FACTORY, asked directly — the refusal itself,
  /// rather than the bool the verb translates it into.
  FrameRangeMoveDrag? beginRangeMoveDrag(EditorSessionManager s) =>
      FrameRangeMoveDrag.begin(
        roles: (
          project: s,
          selection: s,
          changes: s,
          controllers: s.activeCutControllers,
          retime: s,
          dragPreview: s.dragPreview,
          blockMove: blockMoveCommandsOf(s),
          laneVerbs: s.laneVerbs,
          transitions: s.transitions,
          trackSe: s.trackSe,
          trackAxis: s.projectSettings.axisForTrack,
          conteWords: s.conteWords,
        ),
        rowSpans: s.rowSpans,
        folders: s.folders,
        rangeSelections: s.rangeSelections,
      );

  /// A session with TWO blocks on layer A (frames 0 and 3, length 1 each)
  /// and an empty layer B below.
  (EditorSessionManager, Layer a, Layer b) fixture() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame();
    final layerA = s.activeLayer!;
    s.selectFrameIndex(3);
    s.createDrawingAtCurrentFrame();
    addAnEmptyDrawingRow(s);
    final layerB = s.activeLayer!;
    s.selectLayer(layerA.id);
    s.selectFrameIndex(0);
    return (
      s,
      s.layers.firstWhere((l) => l.id == layerA.id),
      s.layers.firstWhere((l) => l.id == layerB.id),
    );
  }

  test('the FACTORY is the refusal (G5): a span with nothing to move builds '
      'NO drag, a span with a block builds one', () {
    final (s, a, _) = fixture();

    // A camera row's raw span carries no keys and no blocks.
    s.updateFrameRangeSelectionDrag(
      layerId: s.layers.firstWhere((l) => l.kind == LayerKind.camera).id,
      anchorIndex: 2,
      headIndex: 5,
    );
    expect(
      beginRangeMoveDrag(s),
      isNull,
      reason:
          'a refused move builds NOTHING — mid-drag state that cannot exist '
          'while there is no drag is the whole point of the shape',
    );

    // …and a MULTI-row span of rows that carry nothing refuses on the
    // other arm — the frame-axis slide's, which asks its own question
    // ("is any row retimable AND carrying a whole block, or is a key
    // riding?") and must answer no the same way.
    final instruction = s.layers.firstWhere(
      (l) => l.kind == LayerKind.instruction,
    );
    s.updateFrameRangeSelectionDrag(
      layerId: instruction.id,
      anchorIndex: 2,
      headIndex: 3,
      headLayerId: s.layers.firstWhere((l) => l.kind == LayerKind.camera).id,
    );
    expect(s.frameRangeSelection.value!.spanLayerIds.length, greaterThan(1));
    expect(beginRangeMoveDrag(s), isNull);

    // A whole block inside the span IS a move.
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 0,
    );
    final drag = beginRangeMoveDrag(s);
    expect(drag, isNotNull);
    drag!.cancel();
  });

  test('a drag SNAPS to whole blocks: half-covering a block extends the '
      'selection through it', () {
    final (s, a, _) = fixture();

    // Raw drag from frame 1 (inside nothing — the blocks are at 0 and 3,
    // both length 1)… drag 0→3 half-covers nothing; drag over block cells
    // snaps outward.
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 3,
    );
    final selection = s.frameRangeSelection.value;
    expect(selection, isNotNull);
    expect(selection!.layerId, a.id);
    expect(selection.startIndex, 0);
    // The head cell (3) is a block start: the block extends the range to
    // its end.
    expect(selection.endIndexExclusive, 4);
  });

  test('EVERY layer row selects (UI-R20 #2): camera/instruction rows take '
      'raw spans and cross-section spans walk the display order; empty '
      'key rows contribute nothing to a move', () {
    final (s, a, _) = fixture();
    final camera = s.layers.firstWhere((l) => l.kind == LayerKind.camera);
    final instruction = s.layers.firstWhere(
      (l) => l.kind == LayerKind.instruction,
    );

    // Camera-origin: no blocks to snap → the raw span selects as-is.
    s.updateFrameRangeSelectionDrag(
      layerId: camera.id,
      anchorIndex: 2,
      headIndex: 5,
    );
    var selection = s.frameRangeSelection.value;
    expect(selection, isNotNull);
    expect(selection!.layerId, camera.id);
    expect(selection.startIndex, 2);
    expect(selection.endIndexExclusive, 6);
    expect(
      rangeMove(s).beginFrameRangeMoveDrag(),
      isFalse,
      reason:
          'no keys in range — nothing to move (P3b-2: WITH keys the '
          'camera row moves; see the key-move tests)',
    );

    // Instruction-origin too.
    s.updateFrameRangeSelectionDrag(
      layerId: instruction.id,
      anchorIndex: 0,
      headIndex: 1,
    );
    expect(s.frameRangeSelection.value!.layerId, instruction.id);

    // A drawing→camera cross-row drag spans the SECTIONED display order:
    // drawing rows, the track-SE rows, instruction, camera. Empty key
    // rows in the span are silent — the blocks still move.
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: camera.id,
    );
    selection = s.frameRangeSelection.value;
    expect(selection!.spanLayerIds.first, a.id);
    expect(selection.spanLayerIds.last, camera.id);
    expect(
      selection.spanLayerIds.length,
      greaterThanOrEqualTo(5),
      reason: 'SE + instruction rows in between join the span',
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).cancelFrameRangeMoveDrag();

    // Regression pin: a drawing-only span still moves.
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 3,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).cancelFrameRangeMoveDrag();
  });

  test('selection clears on layer switch and cut refresh', () {
    final (s, a, b) = fixture();
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 0,
    );
    expect(s.frameRangeSelection.value, isNotNull);

    s.selectLayer(b.id);
    expect(s.frameRangeSelection.value, isNull);
  });

  test('range move slides BOTH blocks as one rigid group: channel-only '
      'preview, one commit notify, one undo', () {
    final (s, a, _) = fixture();
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 3,
    );
    var notifies = 0;
    s.addListener(() => notifies += 1);

    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 2);

    final preview = s.dragPreview.value;
    expect(preview, isA<BlockMoveDragPreview>());
    final previewLayer = (preview! as BlockMoveDragPreview).previewLayers[a.id]!;
    expect(previewLayer.timeline[0], isNull);
    expect(previewLayer.timeline[2], isNotNull);
    expect(previewLayer.timeline[5], isNotNull, reason: 'gap preserved');
    // The selection outline follows the previewed landing.
    expect(s.frameRangeSelection.value!.startIndex, 2);
    expect(s.frameRangeSelection.value!.endIndexExclusive, 6);
    // Repository untouched, no session notify per step.
    expect(s.layers.firstWhere((l) => l.id == a.id).timeline[0], isNotNull);
    expect(notifies, 0);

    rangeMove(s).endFrameRangeMoveDrag();
    expect(s.dragPreview.value, isNull);
    expect(notifies, 1);
    final moved = s.layers.firstWhere((l) => l.id == a.id);
    expect(moved.timeline[2], isNotNull);
    expect(moved.timeline[5], isNotNull);
    expect(moved.timeline[0], isNull);
    // The selection stays on the landed frames.
    expect(s.frameRangeSelection.value!.startIndex, 2);

    s.undo();
    final back = s.layers.firstWhere((l) => l.id == a.id);
    expect(back.timeline[0], isNotNull);
    expect(back.timeline[3], isNotNull);
    expect(back.timeline[2], isNull);
  });

  test('cross-layer range move carries BOTH cels, re-keys the store, one '
      'undo restores everything', () {
    final (s, a, b) = fixture();
    final frameIds = [a.timeline[0]!.frameId!, a.timeline[3]!.frameId!];
    final cut = s.requireActiveCut;
    final fromKeys = [
      for (final id in frameIds) s.brushFrameKeyForCut(
        cut,
        a.id,
        PictureId.first(id),
      ),
    ];
    final toKeys = [
      for (final id in frameIds) s.brushFrameKeyForCut(
        cut,
        b.id,
        PictureId.first(id),
      ),
    ];
    for (final key in fromKeys) {
      s.renderCaches.brushFrameStore.getOrCreateFrame(key);
    }

    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 3,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: b.id);
    rangeMove(s).endFrameRangeMoveDrag();

    expect(s.activeLayer!.id, b.id, reason: 'selection follows the frames');
    final movedA = s.layers.firstWhere((l) => l.id == a.id);
    final movedB = s.layers.firstWhere((l) => l.id == b.id);
    expect(movedA.timeline, isEmpty);
    expect(movedB.timeline[0], isNotNull);
    expect(movedB.timeline[3], isNotNull);
    for (var i = 0; i < frameIds.length; i += 1) {
      expect(s.renderCaches.brushFrameStore.frameOrNull(fromKeys[i]), isNull);
      expect(s.renderCaches.brushFrameStore.frameOrNull(toKeys[i]), isNotNull);
    }

    s.undo();
    final backA = s.layers.firstWhere((l) => l.id == a.id);
    final backB = s.layers.firstWhere((l) => l.id == b.id);
    expect(backA.timeline[0], isNotNull);
    expect(backA.timeline[3], isNotNull);
    expect(backB.timeline, isEmpty);
    for (var i = 0; i < frameIds.length; i += 1) {
      expect(s.renderCaches.brushFrameStore.frameOrNull(fromKeys[i]), isNotNull);
      expect(s.renderCaches.brushFrameStore.frameOrNull(toKeys[i]), isNull);
    }
  });

  test('P3b-2 (#2 second half): camera keys RIDE the range move — live '
      'preview through the cell resolution, one undo, and a colliding '
      'landing voids the whole move', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final camera = s.layers.firstWhere((l) => l.kind == LayerKind.camera);
    s.selectLayer(camera.id);
    s.selectFrameIndex(2);
    s.camera.setCameraKeyframeAtCurrentFrame(s.camera.cameraPoseAtCurrentFrame);
    s.selectFrameIndex(4);
    s.camera.setCameraKeyframeAtCurrentFrame(s.camera.cameraPoseAtCurrentFrame);

    // Select the camera row across both keys and slide +3.
    s.updateFrameRangeSelectionDrag(
      layerId: camera.id,
      anchorIndex: 2,
      headIndex: 4,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 3);
    // The cells follow the preview keys while the repository stays put.
    expect(
      s.exposureStateForLayer(camera, 5),
      TimelineCellExposureState.drawingStart,
    );
    expect(
      s.exposureStateForLayer(camera, 2),
      TimelineCellExposureState.uncovered,
    );
    expect(s.activeCutOrNull!.camera.keyframeAt(2), isNotNull);

    rangeMove(s).endFrameRangeMoveDrag();
    expect(s.activeCutOrNull!.camera.keyframeAt(5), isNotNull);
    expect(s.activeCutOrNull!.camera.keyframeAt(7), isNotNull);
    expect(s.activeCutOrNull!.camera.keyframeAt(2), isNull);

    // ONE undo restores both keys.
    s.undo();
    expect(s.activeCutOrNull!.camera.keyframeAt(2), isNotNull);
    expect(s.activeCutOrNull!.camera.keyframeAt(4), isNotNull);

    // A landing on an unmoved key voids: select just the key at 2, slide
    // +2 (onto 4) — the preview clears and the end commits nothing.
    s.updateFrameRangeSelectionDrag(
      layerId: camera.id,
      anchorIndex: 2,
      headIndex: 2,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 2);
    expect(s.dragPreview.value, isNull);
    final undoDepth = s.canUndo;
    rangeMove(s).endFrameRangeMoveDrag();
    expect(s.activeCutOrNull!.camera.keyframeAt(2), isNotNull);
    expect(s.canUndo, undoDepth, reason: 'void moves commit nothing');
  });

  // 🗣️F-309 (유저 2026-10-06): 「존재하지 않는 키를 새로 만들어서 이동함.
  // 떼도 커밋되있음. 멋대로 키를 만들어내지 않도록, 있는 키만 움직이도록
  // 근본/구조적 해결」.
  group('🚨F-309: the camera row\'s keys move on the lanes they are on', () {
    /// A session whose camera holds [track], standing on the camera row.
    (EditorSessionManager, Layer camera) cameraKeyed(TransformTrack track) {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final camera = s.layers.firstWhere((l) => l.kind == LayerKind.camera);
      s.selectLayer(camera.id);
      s.camera.updateCameraTrack(camera.id, track, description: 'fixture');
      return (s, camera);
    }

    /// The camera keying Position at 2 — held, and named — and Scale at 6.
    (EditorSessionManager, Layer camera) keyedOnTwoLanes() => cameraKeyed(
      TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>.empty()
            .withKey(
              2,
              CanvasPoint(x: 40, y: 30),
              outgoing: KeyExit.hold,
            )
            .withKeyName(2, 'in'),
        scale: PropertyTrack<CanvasPoint>.empty().withKey(6, uniformScale(2)),
      ),
    );

    void slide(
      EditorSessionManager s,
      Layer camera, {
      required int from,
      required int by,
    }) {
      s.updateFrameRangeSelectionDrag(
        layerId: camera.id,
        anchorIndex: from,
        headIndex: from,
      );
      expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
      rangeMove(s).updateFrameRangeMoveDrag(frameDelta: by);
    }

    TransformTrack landed(EditorSessionManager s) =>
        s.activeCutOrNull!.camera.track;

    // 🔬Measured before the fix by the timeline session (2026-10-07, the
    // default project, the camera row moved +3): keyed on Zoom alone, the
    // camera came back with a Position key at (0, 0) — in the canvas's
    // corner — and a Rotation key; keyed on Opacity alone, it came back
    // WITHOUT its Opacity key and with the other three.
    final keyedAlone = <String, TransformTrack Function(int frame)>{
      'Anchor Point': (frame) => TransformTrack.empty().copyWith(
        anchorPoint: PropertyTrack<CanvasPoint>.empty().withKey(
          frame,
          CanvasPoint(x: 7, y: 9),
        ),
      ),
      'Position': (frame) => TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>.empty().withKey(
          frame,
          CanvasPoint(x: 40, y: 30),
        ),
      ),
      'Scale': (frame) => TransformTrack.empty().copyWith(
        scale: PropertyTrack<CanvasPoint>.empty().withKey(
          frame,
          uniformScale(2),
        ),
      ),
      'Rotation': (frame) => TransformTrack.empty().copyWith(
        rotation: PropertyTrack<double>().withKey(frame, 15),
      ),
      'Opacity': (frame) => TransformTrack.empty().copyWith(
        opacity: PropertyTrack<double>().withKey(frame, 0.5),
      ),
    };
    for (final MapEntry(key: lane, value: keyedAt) in keyedAlone.entries) {
      test('a camera keyed on $lane ALONE comes back keyed on $lane alone, '
          'the key as it was', () {
        final (s, camera) = cameraKeyed(keyedAt(2));
        slide(s, camera, from: 2, by: 3);
        rangeMove(s).endFrameRangeMoveDrag();

        expect(landed(s), keyedAt(5));
      });
    }

    test('a frame keyed on Position alone lands keyed on Position alone — '
        'its hold a hold, its name its name', () {
      final (s, camera) = keyedOnTwoLanes();
      slide(s, camera, from: 2, by: 2);
      rangeMove(s).endFrameRangeMoveDrag();

      final position = landed(s).position;
      expect(position.keys.keys, [4]);
      expect(position.keyAt(4)!.value, CanvasPoint(x: 40, y: 30));
      expect(position.keyAt(4)!.outgoing, KeyExit.hold);
      expect(position.keyAt(4)!.name, 'in');
      expect(
        landed(s).scale.keys.keys,
        [6],
        reason: 'Scale had no key in the range: none is made, none moves',
      );
      expect(landed(s).rotation.keys, isEmpty);
    });

    test('a frame only Scale keys rides the row\'s move too — the row is every '
        'lane it has', () {
      final (s, camera) = keyedOnTwoLanes();
      slide(s, camera, from: 6, by: 1);
      rangeMove(s).endFrameRangeMoveDrag();

      expect(landed(s).scale.keys.keys, [7]);
      expect(landed(s).position.keys.keys, [2]);
    });

    test('what the drag shows is the track the release lands', () {
      final (s, camera) = keyedOnTwoLanes();
      slide(s, camera, from: 2, by: 2);
      final shown = s.camera.activeCutCameraTrack;
      expect(shown, isNot(landed(s)), reason: 'nothing is written yet');
      // The channel hands the project's views — the storyboard, the sheet
      // — the same track, for the cut it is the camera of.
      final onChannel = s.dragPreview.value! as BlockMoveDragPreview;
      expect(onChannel.cameraTrack, shown);
      expect(onChannel.cameraCutId, s.activeCutOrNull!.id);

      rangeMove(s).endFrameRangeMoveDrag();
      expect(landed(s), shown);
      expect(s.camera.activeCutCameraTrack, landed(s));
    });

    test('a key slid onto a frame ANOTHER lane keys lands there: the two '
        'stand at one frame, each on its lane', () {
      final (s, camera) = keyedOnTwoLanes();
      slide(s, camera, from: 2, by: 4);
      rangeMove(s).endFrameRangeMoveDrag();

      expect(landed(s).position.keys.keys, [6]);
      expect(landed(s).scale.keys.keys, [6]);
      expect(landed(s).scale.keyAt(6)!.value, uniformScale(2));
    });

    // The other header rows — a layer's Transform header, and the camera's
    // own, reached as a LANE — ride the same law by the lane move.
    for (final onTheCamera in [false, true]) {
      final where = onTheCamera ? 'the camera\'s' : 'a layer\'s';
      test('a move on $where Transform header moves the key its Position '
          'lane holds and makes none on the others', () {
        final s = EditorSessionManager(initialProject: createDefaultProject());
        addTearDown(s.dispose);
        final row = onTheCamera
            ? s.layers.firstWhere((l) => l.kind == LayerKind.camera)
            : s.activeLayer!;
        final keyed = TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>.empty().withKey(
            5,
            CanvasPoint(x: 10, y: 20),
          ),
        );
        if (onTheCamera) {
          s.camera.updateCameraTrack(row.id, keyed, description: 'fixture');
        } else {
          s.laneVerbs.updateLayerTransformTrack(row.id, keyed);
        }
        final header = transformGroupHeaderLane.laneId;
        s.updateLaneRangeSelectionDrag(
          layerId: row.id,
          laneId: header,
          anchorIndex: 5,
          headIndex: 5,
          spanLaneIds: [header],
        );
        expect(laneMove(s).beginLaneRangeMoveDrag(), isTrue);
        laneMove(s).updateLaneRangeMoveDrag(frameDelta: 3);
        laneMove(s).endLaneRangeMoveDrag();

        final after = onTheCamera
            ? s.activeCutOrNull!.camera.track
            : s.layers.firstWhere((l) => l.id == row.id).transformTrack;
        expect(after.position.keys.keys, [8]);
        expect(after.scale.keys, isEmpty);
        expect(after.rotation.keys, isEmpty);
        expect(after.opacity.keys, isEmpty);
        expect(after.anchorPoint.keys, isEmpty);
      });
    }

    test('a key slid onto a key of ITS lane is held back, and nothing is '
        'written', () {
      final (s, camera) = keyedOnTwoLanes();
      final before = landed(s).copyWith(
        position: landed(s).position.withKey(5, CanvasPoint(x: 1, y: 1)),
      );
      s.camera.updateCameraTrack(camera.id, before, description: 'fixture');
      slide(s, camera, from: 2, by: 3);
      rangeMove(s).endFrameRangeMoveDrag();

      expect(landed(s), before);
    });
  });

  test('P3b-2: instruction spans ride the range move too — shifted rows '
      'preview as substituted layers and commit in the same undo', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final instruction = s.layers.firstWhere(
      (l) => l.kind == LayerKind.instruction,
    );
    _laySpans(s, instruction, const {
      1: InstructionEvent(instructionId: 'pan', length: 2),
    });

    s.updateFrameRangeSelectionDrag(
      layerId: instruction.id,
      anchorIndex: 1,
      headIndex: 2,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 4);
    final preview = s.dragPreview.value;
    expect(preview, isA<BlockMoveDragPreview>());
    final previewLayer =
        (preview! as BlockMoveDragPreview).previewLayers[instruction.id];
    expect(previewLayer!.instructions.containsKey(5), isTrue);

    rangeMove(s).endFrameRangeMoveDrag();
    final moved = s.layers.firstWhere((l) => l.id == instruction.id);
    expect(moved.instructions.containsKey(5), isTrue);
    expect(moved.instructions.containsKey(1), isFalse);
    s.undo();
    expect(
      s.layers
          .firstWhere((l) => l.id == instruction.id)
          .instructions
          .containsKey(1),
      isTrue,
    );
  });

  test('UI-R23 #3: a frame-range move does NOT carry the layer\'s own '
      'transform keys (frame selection ⊥ transform keys), and a key-only '
      'span has nothing to move', () {
    final (s, a, _) = fixture();
    // Key the position lane at frames 0 and 3 (where the blocks sit).
    s.repository.replaceLayer(
      layer: a.copyWith(
        transformTrack: TransformTrack.properties(
          anchorPoint: PropertyTrack.empty(),
          position: PropertyTrack<CanvasPoint>()
              .withKey(0, CanvasPoint(x: 1, y: 1))
              .withKey(3, CanvasPoint(x: 2, y: 2)),
          halves: null,
          scale: PropertyTrack.empty(),
          rotation: PropertyTrack.empty(),
          opacity: PropertyTrack.empty(),
        ),
      ),
    );

    // The blocks slide (+2) but the transform keys STAY put.
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 3,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 2);
    final preview = s.dragPreview.value! as BlockMoveDragPreview;
    expect(
      preview.previewLayers[a.id]!.transformTrack.position.keys.keys.toSet(),
      {0, 3},
      reason: 'the transform keys do NOT ride the frame move',
    );
    rangeMove(s).endFrameRangeMoveDrag();
    final moved = s.layers.firstWhere((l) => l.id == a.id);
    expect(moved.timeline.containsKey(2), isTrue);
    expect(moved.transformTrack.position.keys.keys.toSet(), {0, 3});

    // A span over EMPTY cells holding ONLY a transform key can't move —
    // frame selection no longer picks transform keys up.
    s.repository.replaceLayer(
      layer: s.layers
          .firstWhere((l) => l.id == a.id)
          .copyWith(
            transformTrack: TransformTrack.properties(
              anchorPoint: PropertyTrack.empty(),
              position: PropertyTrack<CanvasPoint>().withKey(
                8,
                CanvasPoint(x: 3, y: 3),
              ),
              halves: null,
              scale: PropertyTrack.empty(),
              rotation: PropertyTrack.empty(),
              opacity: PropertyTrack.empty(),
            ),
          ),
    );
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 8,
      headIndex: 8,
    );
    expect(
      rangeMove(s).beginFrameRangeMoveDrag(),
      isFalse,
      reason: 'a key-only span has no blocks to move',
    );
    expect(
      s.layers
          .firstWhere((l) => l.id == a.id)
          .transformTrack
          .position
          .keys
          .keys
          .toSet(),
      {8},
    );
  });

  test('P3b-3 (#2): cross-row drops land within the SAME SECTION now — '
      'animation ↔ storyboard/art interchange', () {
    final (s, a, _) = fixture();
    s.layerStack.addLayerOfKind(LayerKind.storyboard);
    final storyboard = s.activeLayer!;
    final panel = storyboard.timeline[0]!.frameId;
    s.selectLayer(a.id);

    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 0,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: storyboard.id);
    rangeMove(s).endFrameRangeMoveDrag();

    final landed = s.layers.firstWhere((l) => l.id == storyboard.id);
    expect(
      landed.timeline.containsKey(0),
      isTrue,
      reason: 'the block landed on the storyboard-kind row',
    );
    expect(
      s.layers.firstWhere((l) => l.id == a.id).timeline[0]?.frameId,
      panel,
      reason: 'the panel it landed on went back to the row it left — the '
          'two rows trade places (F-384)',
    );
  });

  test('UI-R22 #4: covering ONE cell of an instruction event selects its '
      'whole span (the block rule on CAM rows)', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final instruction = s.layers.firstWhere(
      (l) => l.kind == LayerKind.instruction,
    );
    _laySpans(s, instruction, const {
      1: InstructionEvent(instructionId: 'pan', length: 3),
      7: InstructionEvent(instructionId: 'zoom', length: 2),
    });

    // One mid-event cell → the whole [1,4) span.
    s.updateFrameRangeSelectionDrag(
      layerId: instruction.id,
      anchorIndex: 2,
      headIndex: 2,
    );
    var selection = s.frameRangeSelection.value!;
    expect(selection.startIndex, 1);
    expect(selection.endIndexExclusive, 4);

    // A sweep half-covering the second event swallows it whole.
    s.updateFrameRangeSelectionDrag(
      layerId: instruction.id,
      anchorIndex: 2,
      headIndex: 7,
    );
    selection = s.frameRangeSelection.value!;
    expect(selection.startIndex, 1);
    expect(selection.endIndexExclusive, 9);
  });

  test('P3b-4 (#2): SE→SE row moves land blocks WITH their cels and '
      'audio clips on the sibling SE row — one undo restores both rows', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final seIds = [for (final l in s.activeTrack.seLayers) l.id];
    expect(seIds, hasLength(2));
    final s1 = s.activeTrack.seLayers.first;
    s.repository.replaceLayer(
      layer: s1.copyWith(
        frames: [
          Frame(id: const FrameId('se-cel'), duration: 1),
        ],
        timeline: const {
          2: TimelineExposure.drawing(FrameId('se-cel'), length: 3),
        },
        audioClips: [
          AudioClip(filePath: 'a.wav', frameId: const FrameId('se-cel')),
        ],
      ),
    );

    s.updateFrameRangeSelectionDrag(
      layerId: seIds[0],
      anchorIndex: 2,
      headIndex: 4,
    );
    expect(s.frameRangeSelection.value, isNotNull);
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: seIds[1]);
    final preview = s.dragPreview.value! as BlockMoveDragPreview;
    expect(preview.previewLayers.keys.toSet(), seIds.toSet());
    rangeMove(s).endFrameRangeMoveDrag();

    Layer seLayer(int index) =>
        s.activeTrack.seLayers.firstWhere((l) => l.id == seIds[index]);
    expect(seLayer(0).timeline, isEmpty);
    expect(seLayer(0).audioClips, isEmpty);
    expect(seLayer(1).timeline.containsKey(2), isTrue);
    expect(seLayer(1).frames.single.id, const FrameId('se-cel'));
    expect(
      seLayer(1).audioClips.single.frameId,
      const FrameId('se-cel'),
      reason: 'the clip follows its cel to the landing row',
    );
    expect(s.activeLayer!.id, seIds[1], reason: 'selection follows');

    s.undo();
    expect(seLayer(0).timeline.containsKey(2), isTrue);
    expect(seLayer(0).audioClips, hasLength(1));
    expect(seLayer(1).timeline, isEmpty);
  });

  test('P3b-4 (#2): instruction→instruction row moves carry the events; '
      'an overlapping landing sends what it lands on back; cross-kind '
      'hovers clear the preview', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final first = s.layers.firstWhere((l) => l.kind == LayerKind.instruction);
    s.layerStack.addLayerOfKind(LayerKind.instruction);
    final second = s.layers.lastWhere(
      (l) => l.kind == LayerKind.instruction && l.id != first.id,
    );
    _laySpans(s, first, const {
      1: InstructionEvent(instructionId: 'pan', length: 2),
    });

    s.updateFrameRangeSelectionDrag(
      layerId: first.id,
      anchorIndex: 1,
      headIndex: 2,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 2, targetLayerId: second.id);
    expect(s.dragPreview.value, isNotNull);
    rangeMove(s).endFrameRangeMoveDrag();

    Layer row(LayerId id) => s.layers.firstWhere((l) => l.id == id);
    expect(row(first.id).instructions, isEmpty);
    expect(row(second.id).instructions.containsKey(3), isTrue);
    s.undo();
    expect(row(first.id).instructions.containsKey(1), isTrue);
    expect(row(second.id).instructions, isEmpty);

    // A direction row's spans are its blocks (R27), so the drop is the
    // drawing rows' own move: the span it lands on goes back to the row it
    // left, on its own frames (🗣️F-384-Q1 「덮인 블록이 떠난 자리로 — 자리
    // 바꾸기」), and nothing is lost. ↩️An overlapping landing VOIDED the
    // drop (the span law), then pushed the span along (R12-②).
    _laySpans(s, second, const {
      2: InstructionEvent(instructionId: 'zoom', length: 2),
    });
    s.updateFrameRangeSelectionDrag(
      layerId: first.id,
      anchorIndex: 1,
      headIndex: 2,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 2, targetLayerId: second.id);
    expect(s.dragPreview.value, isNotNull, reason: '[3,5) meets [2,4)');
    rangeMove(s).endFrameRangeMoveDrag();
    Map<int, String> spans(LayerId id) => {
      for (final MapEntry(:key, :value) in row(id).instructions.entries)
        key: '${value.instructionId}×${value.length}',
    };
    expect(spans(first.id), {2: 'zoom×2'});
    expect(spans(second.id), {3: 'pan×2'});
    s.undo();

    // A cross-kind hover (instruction → drawing row) clears the preview.
    final drawing = s.layers.firstWhere((l) => l.kind == LayerKind.animation);
    s.updateFrameRangeSelectionDrag(
      layerId: first.id,
      anchorIndex: 1,
      headIndex: 2,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 1, targetLayerId: drawing.id);
    expect(s.dragPreview.value, isNull);
    rangeMove(s).cancelFrameRangeMoveDrag();
  });

  test('GHOST exposures are TEXT-ONLY (UI-R23 #6): repeat instances never '
      'extend a snap, a ghost press selects the one cell, and the real '
      'source still slides with its ghosts re-derived at the landing', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame();
    final layerId = s.activeLayer!.id;
    // Author a repeat edge after the single 1-frame block at 0 (UI-R9
    // #10: ghosts fill to the cut end).
    rangeMove(s).setRunEdgeBehavior(
      layerId: layerId,
      blockStartIndex: 0,
      side: TimelineRunEdgeSide.end,
      mode: TimelineRunEdgeMode.repeat,
    );
    final layer = s.layers.firstWhere((l) => l.id == layerId);
    expect(layer.timeline[1]!.ghost, isTrue);
    expect(layer.timeline[2]!.ghost, isTrue);

    // The sweep spans the raw drag: the real block at 0 is covered, the
    // ghosts read as empty cells and never extend the span past the head.
    s.updateFrameRangeSelectionDrag(
      layerId: layerId,
      anchorIndex: 0,
      headIndex: 2,
    );
    expect(s.frameRangeSelection.value!.startIndex, 0);
    expect(s.frameRangeSelection.value!.endIndexExclusive, 3);

    // A drag STARTING on a ghost selects that ghost cell alone (empty-cell
    // semantics — no expansion into the derived run).
    s.updateFrameRangeSelectionDrag(
      layerId: layerId,
      anchorIndex: 2,
      headIndex: 2,
    );
    expect(s.frameRangeSelection.value!.startIndex, 2);
    expect(s.frameRangeSelection.value!.endIndexExclusive, 3);

    // A move over a ghost-covering selection slides the REAL source and
    // re-derives the ghosts at the landing.
    s.updateFrameRangeSelectionDrag(
      layerId: layerId,
      anchorIndex: 0,
      headIndex: 2,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 4);
    rangeMove(s).endFrameRangeMoveDrag();
    final moved = s.layers.firstWhere((l) => l.id == layerId);
    expect(moved.timeline[4]!.ghost, isFalse);
    expect(moved.timeline[5]!.ghost, isTrue);
    expect(moved.timeline[6]!.ghost, isTrue);
    expect(moved.timeline.containsKey(1), isFalse);

    // A GHOST-ONLY selection has nothing real to move — the begin refuses.
    s.updateFrameRangeSelectionDrag(
      layerId: layerId,
      anchorIndex: 6,
      headIndex: 6,
    );
    expect(s.frameRangeSelection.value, isNotNull);
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isFalse);
  });

  test('a HOLD-edge ghost (one multi-frame span) never swallows the '
      'selection (UI-R23 #6): a press deep inside it selects one cell', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame();
    final layerId = s.activeLayer!.id;
    rangeMove(s).setRunEdgeBehavior(
      layerId: layerId,
      blockStartIndex: 0,
      side: TimelineRunEdgeSide.end,
      mode: TimelineRunEdgeMode.hold,
    );
    final layer = s.layers.firstWhere((l) => l.id == layerId);
    // Hold fills [1, cutEnd) as ONE multi-frame ghost — the case where the
    // old block-snap would have swallowed the whole derived span.
    expect(layer.timeline[1]!.ghost, isTrue);
    expect(layer.timeline[1]!.length, greaterThan(1));

    s.updateFrameRangeSelectionDrag(
      layerId: layerId,
      anchorIndex: 5,
      headIndex: 5,
    );
    expect(s.frameRangeSelection.value!.startIndex, 5);
    expect(s.frameRangeSelection.value!.endIndexExclusive, 6);
  });

  test('a REPEAT-edge block ROW-MOVES to another layer (UI-R23 #5): the '
      'derived ghosts sharing its cel no longer void the cross-row drop', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame();
    final aId = s.activeLayer!.id;
    rangeMove(s).setRunEdgeBehavior(
      layerId: aId,
      blockStartIndex: 0,
      side: TimelineRunEdgeSide.end,
      mode: TimelineRunEdgeMode.repeat,
    );
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;

    // Select the REAL block on A and drop it on the empty layer B.
    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(layerId: aId, anchorIndex: 0, headIndex: 0);
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    expect(
      s.dragPreview.value,
      isNotNull,
      reason: 'the cross-row drop is legal now (ghosts are not real links)',
    );
    rangeMove(s).endFrameRangeMoveDrag();

    final aAfter = s.layers.firstWhere((l) => l.id == aId);
    final bAfter = s.layers.firstWhere((l) => l.id == bId);
    // The real block landed on B; A no longer owns it (and, with its
    // anchor gone, the repeat behavior self-heals away).
    expect(bAfter.timeline[0]!.ghost, isFalse);
    expect(aAfter.timeline.containsKey(0), isFalse);
  });

  test('a blocked / incompatible landing HOLDS the last valid preview '
      '(UI-R23 #10): a row-move stops at the last legal spot and resumes on '
      'return — it never snaps back to the origin', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame();
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;
    final camId = s.layers.firstWhere((l) => l.kind == LayerKind.camera).id;

    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(layerId: aId, anchorIndex: 0, headIndex: 0);
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);

    // A valid drop on B: preview + outline follow to B.
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    expect(s.dragPreview.value, isNotNull);
    expect(s.frameRangeSelection.value!.layerId, bId);

    // Wander onto the incompatible camera section: the last valid landing
    // HOLDS (preview stays, outline stays on B) — no snap-back to A.
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: camId);
    expect(
      s.dragPreview.value,
      isNotNull,
      reason: 'a blocked hover keeps the last valid preview',
    );
    expect(s.frameRangeSelection.value!.layerId, bId);

    // Return to B resumes cleanly; the release commits on B.
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    expect(s.frameRangeSelection.value!.layerId, bId);
    rangeMove(s).endFrameRangeMoveDrag();
    final aAfter = s.layers.firstWhere((l) => l.id == aId);
    final bAfter = s.layers.firstWhere((l) => l.id == bId);
    expect(bAfter.timeline.containsKey(0), isTrue);
    expect(aAfter.timeline.containsKey(0), isFalse);
  });

  test('a multi-layer drawing selection ROW-MOVES as one rigid group '
      '(UI-R23 #9): every selected row shifts together, cels travel, and one '
      'undo restores all rows', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame(); // block on A
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;
    s.selectLayer(bId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame(); // block on B
    addAnEmptyDrawingRow(s);
    final cId = s.activeLayer!.id; // empty target row below

    Layer layer(LayerId id) => s.layers.firstWhere((l) => l.id == id);
    final aFrameId = layer(aId).frames.single.id;
    final bFrameId = layer(bId).frames.single.id;

    // Select A..B, then drag the anchor down one row (A->B, B->C).
    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: bId,
    );
    expect(s.frameRangeSelection.value!.spanLayerIds, [aId, bId]);
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    expect(s.dragPreview.value, isNotNull);
    expect(s.frameRangeSelection.value!.spanLayerIds, [bId, cId]);
    rangeMove(s).endFrameRangeMoveDrag();

    // The whole group shifted down one row; cels rode along.
    expect(layer(aId).timeline.keys, isEmpty);
    expect(layer(bId).timeline[0]!.frameId, aFrameId);
    expect(layer(cId).timeline[0]!.frameId, bFrameId);
    expect(layer(bId).frames.map((f) => f.id), contains(aFrameId));
    expect(layer(cId).frames.map((f) => f.id), contains(bFrameId));

    // ONE undo restores every affected row.
    s.undo();
    expect(layer(aId).timeline[0]!.frameId, aFrameId);
    expect(layer(bId).timeline[0]!.frameId, bFrameId);
    expect(layer(cId).timeline.keys, isEmpty);
  });

  test('a multi-row row-move carries every row\'s PICTURES: each cel\'s '
      'brush frame re-keys to the row it landed on, and one undo keys it '
      'back', () {
    // 🧪Pinned when the audit's eighteenth family (2026-09-28) moved the
    // brush key onto the project role: a mutant that keyed either side of
    // the multi-row re-key wrong survived every suite — the rigid-group
    // test above reads the cels' timelines, not their pictures.
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame(); // block on A
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;
    s.selectLayer(bId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame(); // block on B
    addAnEmptyDrawingRow(s);
    final cId = s.activeLayer!.id; // empty target row below

    Layer layer(LayerId id) => s.layers.firstWhere((l) => l.id == id);
    final cut = s.requireActiveCut;
    final store = s.renderCaches.brushFrameStore;
    final aFrameId = layer(aId).frames.single.id;
    final bFrameId = layer(bId).frames.single.id;
    final aFrom = s.brushFrameKeyForCut(cut, aId, PictureId.first(aFrameId));
    final aTo = s.brushFrameKeyForCut(cut, bId, PictureId.first(aFrameId));
    final bFrom = s.brushFrameKeyForCut(cut, bId, PictureId.first(bFrameId));
    final bTo = s.brushFrameKeyForCut(cut, cId, PictureId.first(bFrameId));
    store.getOrCreateFrame(aFrom);
    store.getOrCreateFrame(bFrom);

    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: bId,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    rangeMove(s).endFrameRangeMoveDrag();
    expect(
      layer(cId).timeline[0]!.frameId,
      bFrameId,
      reason: '⛔premise: the group moved down one row',
    );

    expect(store.frameOrNull(aFrom), isNull);
    expect(store.frameOrNull(aTo), isNotNull);
    expect(store.frameOrNull(bFrom), isNull);
    expect(store.frameOrNull(bTo), isNotNull);

    s.undo();
    expect(store.frameOrNull(aFrom), isNotNull);
    expect(store.frameOrNull(aTo), isNull);
    expect(store.frameOrNull(bFrom), isNotNull);
    expect(store.frameOrNull(bTo), isNull);
  });

  test('R26 #2: a MULTI-ROW selection that also covers an SE row carries '
      'that row to its sibling SE row — one undo restores everything', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame(); // block on A at frame 0
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id; // empty drawing row below A

    final seIds = [for (final l in s.activeTrack.seLayers) l.id];
    expect(seIds, hasLength(2));
    s.repository.replaceLayer(
      layer: s.activeTrack.seLayers.first.copyWith(
        frames: [
          Frame(id: const FrameId('se-cel'), duration: 1),
        ],
        timeline: const {
          0: TimelineExposure.drawing(FrameId('se-cel'), length: 1),
        },
        audioClips: [
          AudioClip(filePath: 'a.wav', frameId: const FrameId('se-cel')),
        ],
      ),
    );

    Layer layer(LayerId id) => s.layers.firstWhere((l) => l.id == id);
    Layer seLayer(int index) =>
        s.activeTrack.seLayers.firstWhere((l) => l.id == seIds[index]);
    final aFrameId = layer(aId).frames.single.id;

    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: seIds[0],
    );
    final span = s.frameRangeSelection.value!.spanLayerIds;
    expect(span, containsAll(<LayerId>[aId, seIds[0]]));
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    final preview = s.dragPreview.value! as BlockMoveDragPreview;
    expect(
      preview.previewLayers.keys,
      containsAll(<LayerId>[seIds[0], seIds[1]]),
      reason: 'the SE passenger previews on both SE rows',
    );
    rangeMove(s).endFrameRangeMoveDrag();

    expect(layer(aId).timeline, isEmpty);
    expect(layer(bId).timeline[0]!.frameId, aFrameId);
    expect(
      seLayer(0).timeline,
      isEmpty,
      reason: 'the SE row travelled with the rigid shift (R26 #2)',
    );
    expect(seLayer(1).timeline.containsKey(0), isTrue);
    expect(seLayer(1).audioClips.single.frameId, const FrameId('se-cel'));

    s.undo();
    expect(layer(aId).timeline[0]!.frameId, aFrameId);
    expect(seLayer(0).timeline.containsKey(0), isTrue);
    expect(seLayer(1).timeline, isEmpty);
  });

  // 🗣️F-384-Q1 (유저 2026-10-21): 「여러 행을 함께 옮기면 덮인 블록이 그
  // 묶음을 건너 반대편 행으로 갑니다」. ↩️A landing on a block that stayed
  // voided the whole move: the drag held where it was.
  test('🚨a multi-row move onto a row\'s block sends that block across the '
      'moved rows, to the row they left — one undo puts every row back', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame(); // block on A
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;
    s.selectLayer(bId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame(); // block on B
    addAnEmptyDrawingRow(s);
    final cId = s.activeLayer!.id;
    s.selectLayer(cId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame(); // block on C, where B's lands

    Layer layer(LayerId id) => s.layers.firstWhere((l) => l.id == id);
    final aCel = layer(aId).frames.single.id;
    final bCel = layer(bId).frames.single.id;
    final cCel = layer(cId).frames.single.id;

    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: bId,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    expect(s.dragPreview.value, isNotNull, reason: 'it lands');
    rangeMove(s).endFrameRangeMoveDrag();

    expect(layer(aId).timeline[0]!.frameId, cCel);
    expect(layer(bId).timeline[0]!.frameId, aCel);
    expect(layer(cId).timeline[0]!.frameId, bCel);
    expect(layer(aId).frames.map((f) => f.id), [cCel]);

    s.undo();
    expect(layer(aId).timeline[0]!.frameId, aCel);
    expect(layer(bId).timeline[0]!.frameId, bCel);
    expect(layer(cId).timeline[0]!.frameId, cCel);
  });

  test('🚨an SE passenger trades places the same way: the sound it lands '
      'on goes back to its row, with its take', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame(); // block on A at frame 0
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;

    final seIds = [for (final l in s.activeTrack.seLayers) l.id];
    Layer saying(Layer row, String cel, String file) => row.copyWith(
      frames: [Frame(id: FrameId(cel), duration: 1)],
      timeline: {0: TimelineExposure.drawing(FrameId(cel), length: 1)},
      audioClips: [AudioClip(filePath: file, frameId: FrameId(cel))],
    );
    final [first, second, ...] = s.activeTrack.seLayers;
    s.repository.replaceLayer(layer: saying(first, 'se-1', 'one.wav'));
    s.repository.replaceLayer(layer: saying(second, 'se-2', 'two.wav'));
    Layer seLayer(int index) =>
        s.activeTrack.seLayers.firstWhere((l) => l.id == seIds[index]);

    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: seIds[0],
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    rangeMove(s).endFrameRangeMoveDrag();

    expect(seLayer(0).timeline[0]!.frameId, const FrameId('se-2'));
    expect(seLayer(0).audioClips.map((clip) => clip.filePath), ['two.wav']);
    expect(seLayer(1).timeline[0]!.frameId, const FrameId('se-1'));
    expect(seLayer(1).audioClips.map((clip) => clip.filePath), ['one.wav']);

    s.undo();
    expect(seLayer(0).audioClips.map((clip) => clip.filePath), ['one.wav']);
    expect(seLayer(1).audioClips.map((clip) => clip.filePath), ['two.wav']);
  });

  test('…and in a later cut, where an SE passenger reads the selection on '
      'the track\'s frames', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.cutVerbs.createCut();
    addAnEmptyDrawingRow(s);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame(); // block on A at cut frame 0
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;
    final start = s.activeCutGlobalStartFrame;
    expect(start, greaterThan(0), reason: 'LIVENESS — a cut after the first');

    final seIds = [for (final l in s.activeTrack.seLayers) l.id];
    Layer saying(Layer row, Map<int, String> cels) => row.copyWith(
      frames: [
        for (final cel in cels.values)
          Frame(id: FrameId(cel), duration: 1),
      ],
      timeline: {
        for (final MapEntry(key: at, value: cel) in cels.entries)
          at: TimelineExposure.drawing(FrameId(cel), length: 1),
      },
    );
    final [first, second, ...] = s.activeTrack.seLayers;
    // The first row holds a sound in the FIRST cut too, at the frame the
    // selection would name on the track were it read as the cut's.
    s.repository.replaceLayer(
      layer: saying(first, {0: 'first-cut', start: 'se-1'}),
    );
    s.repository.replaceLayer(layer: saying(second, {start: 'se-2'}));
    Map<int, String> seRow(int index) => {
      for (final MapEntry(:key, :value) in s.activeTrack.seLayers
          .firstWhere((l) => l.id == seIds[index])
          .timeline
          .entries)
        key: value.frameId!.spelling,
    };

    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: seIds[0],
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    rangeMove(s).endFrameRangeMoveDrag();

    expect(seRow(0), {0: 'first-cut', start: 'se-2'});
    expect(seRow(1), {start: 'se-1'});
  });

  test('a multi-row shift that would push a row off the lattice HOLDS the '
      'last valid landing (UI-R23 #9 + #10)', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame();
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;
    s.selectLayer(bId);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();
    addAnEmptyDrawingRow(s);
    final cId = s.activeLayer!.id;

    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: bId,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    // A valid one-row shift (A->B, B->C).
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    expect(s.frameRangeSelection.value!.spanLayerIds, [bId, cId]);

    // Dragging further so B would fall off the bottom is illegal — the last
    // valid one-row shift HOLDS (no snap-back, no partial move).
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: cId);
    expect(s.frameRangeSelection.value!.spanLayerIds, [bId, cId]);
    expect(s.dragPreview.value, isNotNull);
    rangeMove(s).cancelFrameRangeMoveDrag();
  });

  test('a span with EMPTY rows row-moves its content (UI-R24 #3): '
      'selecting two layers where only one holds blocks still lands the '
      'blocks on the target row', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame(); // block on A
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id; // stays EMPTY, joins the selection
    addAnEmptyDrawingRow(s);
    final cId = s.activeLayer!.id; // target row

    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: bId,
    );
    expect(s.frameRangeSelection.value!.spanLayerIds, [aId, bId]);
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    // Drag down one row: A's block lands on B; the empty B maps to C but
    // carries nothing — the move must NOT refuse.
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: bId);
    expect(
      s.dragPreview.value,
      isNotNull,
      reason: 'empty selected rows never block the row move',
    );
    rangeMove(s).endFrameRangeMoveDrag();

    Layer layer(LayerId id) => s.layers.firstWhere((l) => l.id == id);
    expect(layer(aId).timeline.keys, isEmpty);
    expect(layer(bId).timeline.containsKey(0), isTrue);
    expect(layer(cId).timeline.keys, isEmpty);
  });

  test('the LANE selection domain (UI-R23 #3 part 2): a lane span selects '
      'independently, moves ONLY that lane\'s keys as one undo, holds on a '
      'blocked landing, and is mutually exclusive with the cell selection', () {
    final (s, a, _) = fixture();
    s.repository.replaceLayer(
      layer: s.layers
          .firstWhere((l) => l.id == a.id)
          .copyWith(
            transformTrack: TransformTrack.properties(
              anchorPoint: PropertyTrack.empty(),
              position: PropertyTrack<CanvasPoint>()
                  .withKey(2, CanvasPoint(x: 1, y: 1))
                  .withKey(8, CanvasPoint(x: 9, y: 9)),
              halves: null,
              scale: PropertyTrack<CanvasPoint>().withKey(2, uniformScale(1.5)),
              rotation: PropertyTrack.empty(),
              opacity: PropertyTrack.empty(),
            ),
          ),
    );

    // A lane span selects the (layer, lane) domain — raw cells.
    s.updateLaneRangeSelectionDrag(
      layerId: a.id,
      laneId: 'position',
      anchorIndex: 1,
      headIndex: 3,
      spanLaneIds: const [],
    );
    final selection = s.laneRangeSelection.value;
    expect(selection, isNotNull);
    expect(selection!.laneId, 'position');
    expect(selection.startIndex, 1);
    expect(selection.endIndexExclusive, 4);

    // Starting a CELL selection clears the lane selection — and back.
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 0,
    );
    expect(s.laneRangeSelection.value, isNull);
    expect(s.frameRangeSelection.value, isNotNull);
    s.updateLaneRangeSelectionDrag(
      layerId: a.id,
      laneId: 'position',
      anchorIndex: 1,
      headIndex: 3,
      spanLaneIds: const [],
    );
    expect(s.frameRangeSelection.value, isNull);

    // The move shifts ONLY the position lane's covered key (+2): the
    // scale key at 2 and the position key at 8 stay put.
    expect(laneMove(s).beginLaneRangeMoveDrag(), isTrue);
    laneMove(s).updateLaneRangeMoveDrag(frameDelta: 2);
    expect(s.dragPreview.value, isNotNull);
    // A blocked further step (landing on the unmoved key at 8: 2+2 range
    // would collide at... use a big delta landing 2->8) HOLDS the last
    // valid preview (UI-R23 #10).
    laneMove(s).updateLaneRangeMoveDrag(frameDelta: 6);
    expect(s.laneRangeSelection.value!.startIndex, 3, reason: 'held at +2');
    laneMove(s).endLaneRangeMoveDrag();

    Layer layer() => s.layers.firstWhere((l) => l.id == a.id);
    expect(layer().transformTrack.position.keys.keys.toSet(), {4, 8});
    expect(layer().transformTrack.scale.keys.keys.toSet(), {2});

    // ONE undo restores the lane.
    s.undo();
    expect(layer().transformTrack.position.keys.keys.toSet(), {2, 8});
  });

  test('a REFUSED lane-move begin leaves the drag in flight alone', () {
    // 🚨The same law the block move wears, pinned on the family that also
    // moved to a drag object: a begin that refuses must not touch a drag
    // already running. The first wiring of the drag-session type wrote null
    // over a live drag and stranded its preview in the channel.
    //
    // The second begin here refuses at the KEYED gate — the selection moved
    // onto a lane with no keys in range — which is the reachable refusal
    // for this family.
    final (s, a, _) = fixture();
    s.repository.replaceLayer(
      layer: s.layers
          .firstWhere((l) => l.id == a.id)
          .copyWith(
            transformTrack: TransformTrack.properties(
              anchorPoint: PropertyTrack.empty(),
              position: PropertyTrack<CanvasPoint>().withKey(
                2,
                CanvasPoint(x: 1, y: 1),
              ),
              halves: null,
              scale: PropertyTrack.empty(),
              rotation: PropertyTrack.empty(),
              opacity: PropertyTrack.empty(),
            ),
          ),
    );
    s.updateLaneRangeSelectionDrag(
      layerId: a.id,
      laneId: 'position',
      anchorIndex: 1,
      headIndex: 3,
      spanLaneIds: const [],
    );
    expect(laneMove(s).beginLaneRangeMoveDrag(), isTrue);
    laneMove(s).updateLaneRangeMoveDrag(frameDelta: 2);
    expect(s.dragPreview.value, isNotNull, reason: 'a move is in flight');

    // A keyless span on the SAME row: nothing to move, so the begin refuses.
    s.updateLaneRangeSelectionDrag(
      layerId: a.id,
      laneId: 'scale',
      anchorIndex: 1,
      headIndex: 3,
      spanLaneIds: const [],
    );
    expect(laneMove(s).beginLaneRangeMoveDrag(), isFalse);
    expect(
      s.dragPreview.value,
      isNotNull,
      reason: 'the refusal is not a cancel — the live drag kept its preview',
    );

    // And the original drag still closes the normal way.
    laneMove(s).cancelLaneRangeMoveDrag();
    expect(s.dragPreview.value, isNull);
  });

  test('R26 #3: a lane span covers MULTIPLE lane rows (spanLaneIds), the '
      'group header anchors the whole group, and the move shifts every '
      'spanned lane as one rigid undo', () {
    final (s, a, _) = fixture();
    s.repository.replaceLayer(
      layer: s.layers
          .firstWhere((l) => l.id == a.id)
          .copyWith(
            transformTrack: TransformTrack.properties(
              anchorPoint: PropertyTrack.empty(),
              position: PropertyTrack<CanvasPoint>().withKey(
                2,
                CanvasPoint(x: 1, y: 1),
              ),
              halves: null,
              scale: PropertyTrack<CanvasPoint>().withKey(3, uniformScale(1.5)),
              rotation: PropertyTrack<double>().withKey(9, 45),
              opacity: PropertyTrack.empty(),
            ),
          ),
    );

    // A cross-row drag position→scale spans both lanes.
    s.updateLaneRangeSelectionDrag(
      layerId: a.id,
      laneId: 'position',
      anchorIndex: 1,
      headIndex: 4,
      spanLaneIds: const ['position', 'scale'],
    );
    final span = s.laneRangeSelection.value!;
    expect(span.spanLaneIds, ['position', 'scale']);
    expect(span.coversLane(a.id, 'scale'), isTrue);
    expect(span.coversLane(a.id, 'rotation'), isFalse);

    // The move shifts BOTH covered keys (+2) in one undo; the rotation
    // key outside the span stays put.
    expect(laneMove(s).beginLaneRangeMoveDrag(), isTrue);
    laneMove(s).updateLaneRangeMoveDrag(frameDelta: 2);
    laneMove(s).endLaneRangeMoveDrag();
    Layer layer() => s.layers.firstWhere((l) => l.id == a.id);
    expect(layer().transformTrack.position.keys.keys.toSet(), {4});
    expect(layer().transformTrack.scale.keys.keys.toSet(), {5});
    expect(layer().transformTrack.rotation.keys.keys.toSet(), {9});
    s.undo();
    expect(layer().transformTrack.position.keys.keys.toSet(), {2});
    expect(layer().transformTrack.scale.keys.keys.toSet(), {3});

    // R9 #20: a drag along the HEADER row alone selects the header row
    // alone — selection covers what the drag drew. The MOVE still grabs
    // every member lane's keys, because the header band is what shows
    // them (follow-up: 한번에 잡아 이동). Keeping those two apart is the
    // whole of #20.
    s.updateLaneRangeSelectionDrag(
      layerId: a.id,
      laneId: 'transform-group',
      anchorIndex: 0,
      headIndex: 4,
      spanLaneIds: const [],
    );
    expect(s.laneRangeSelection.value!.spanLaneIds, ['transform-group']);
    expect(laneMove(s).beginLaneRangeMoveDrag(), isTrue);
    laneMove(s).updateLaneRangeMoveDrag(frameDelta: 3);
    laneMove(s).endLaneRangeMoveDrag();
    expect(layer().transformTrack.position.keys.keys.toSet(), {5});
    expect(layer().transformTrack.scale.keys.keys.toSet(), {6});
    expect(
      layer().transformTrack.rotation.keys.keys.toSet(),
      {9},
      reason: 'the rotation key at 9 sits outside the [0,5) range',
    );
    s.undo();
  });

  test('R26 #3: selecting ANOTHER layer\'s lane rows activates that layer; '
      'the active layer\'s own lanes leave it unchanged', () {
    final (s, a, b) = fixture();
    expect(s.activeLayerId, a.id);

    // Lanes of the ACTIVE layer: selection lands, active layer holds.
    s.updateLaneRangeSelectionDrag(
      layerId: a.id,
      laneId: 'position',
      anchorIndex: 0,
      headIndex: 1,
      spanLaneIds: const [],
    );
    expect(s.activeLayerId, a.id);
    expect(s.laneRangeSelection.value!.layerId, a.id);

    // Another layer's lanes: the active layer FOLLOWS (원문: 다른
    // 레이어의 fx행쪽 선택하면 액티브 레이어는 바뀜) and the fresh
    // selection survives the switch.
    s.updateLaneRangeSelectionDrag(
      layerId: b.id,
      laneId: 'position',
      anchorIndex: 0,
      headIndex: 1,
      spanLaneIds: const [],
    );
    expect(s.activeLayerId, b.id);
    expect(s.laneRangeSelection.value!.layerId, b.id);
  });

  group('R27 #8: the row hop is a DISPLAY fact, not a lattice one', () {
    /// The reported layout: A · S1 · S2 · CAM1 (the default cut's rows),
    /// with one sound block sitting on S2.
    (EditorSessionManager, List<LayerId> se, LayerId cam) soundOnS2() {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final seIds = [for (final l in s.activeTrack.seLayers) l.id];
      expect(seIds, hasLength(2));
      s.repository.replaceLayer(
        layer: s.activeTrack.seLayers[1].copyWith(
          frames: [
            Frame(id: const FrameId('se-cel'), duration: 1),
          ],
          timeline: const {
            0: TimelineExposure.drawing(FrameId('se-cel'), length: 1),
          },
        ),
      );
      final cam = s.layers
          .firstWhere((l) => l.kind == LayerKind.instruction)
          .id;
      return (s, seIds, cam);
    }

    Layer seRow(EditorSessionManager s, LayerId id) =>
        s.activeTrack.seLayers.firstWhere((l) => l.id == id);

    test('a span ANCHORED on the CAM row still carries the sound block to '
        'the empty S1 — the anchor row owns no lattice, which used to '
        'kill the whole move', () {
      final (s, seIds, cam) = soundOnS2();

      // Drag out the selection from CAM1 up over S2: the anchor is the
      // CAM row, which is on neither the drawing nor the SE lattice.
      s.updateFrameRangeSelectionDrag(
        layerId: cam,
        anchorIndex: 0,
        headIndex: 0,
        headLayerId: seIds[1],
      );
      expect(
        s.frameRangeSelection.value!.spanLayerIds,
        containsAll(<LayerId>[seIds[1], cam]),
      );
      expect(s.frameRangeSelection.value!.layerId, cam);

      // The pointer went down on the SOUND block (S2) — that row, not the
      // selection's anchor, is what lands on the row under the pointer.
      expect(rangeMove(s).beginFrameRangeMoveDrag(seIds[1]), isTrue);
      rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0, targetLayerId: seIds[0]);
      rangeMove(s).endFrameRangeMoveDrag();

      expect(seRow(s, seIds[1]).timeline, isEmpty, reason: 'the sound left S2');
      expect(seRow(s, seIds[0]).timeline.containsKey(0), isTrue);

      s.undo();
      expect(seRow(s, seIds[1]).timeline.containsKey(0), isTrue);
      expect(seRow(s, seIds[0]).timeline, isEmpty);
    });

    test('a CAM row carrying instruction keys RIDES the frame axis instead '
        'of vetoing the row move', () {
      final (s, seIds, cam) = soundOnS2();
      // Put an instruction event inside the selected range.
      final camLayer = s.layers.firstWhere((l) => l.id == cam);
      _laySpans(s, camLayer, const {
        0: InstructionEvent(instructionId: 'pan', length: 1),
      });

      s.updateFrameRangeSelectionDrag(
        layerId: seIds[1],
        anchorIndex: 0,
        headIndex: 0,
        headLayerId: cam,
      );
      expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
      // Up one row AND one frame right: the sound changes rows, the
      // instruction key stays on CAM1 but travels the frame delta.
      rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 1, targetLayerId: seIds[0]);
      rangeMove(s).endFrameRangeMoveDrag();

      expect(seRow(s, seIds[1]).timeline, isEmpty);
      expect(seRow(s, seIds[0]).timeline.containsKey(1), isTrue);
      final camAfter = s.layers.firstWhere((l) => l.id == cam);
      expect(camAfter.instructions.containsKey(1), isTrue);
      expect(camAfter.instructions.containsKey(0), isFalse);

      // ONE undo puts both back.
      s.undo();
      expect(seRow(s, seIds[1]).timeline.containsKey(0), isTrue);
      expect(
        s.layers.firstWhere((l) => l.id == cam).instructions.containsKey(0),
        isTrue,
      );
    });
  });

  test('R28 #5: dragging back to the START returns the block home — a zero '
      'delta is the origin, not a blocked landing', () {
    final (s, a, _) = fixture();
    s.updateFrameRangeSelectionDrag(
      layerId: a.id,
      anchorIndex: 0,
      headIndex: 0,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);

    // Out to the right…
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 2);
    expect(s.dragPreview.value, isNotNull);
    expect(s.frameRangeSelection.value!.startIndex, 2);

    // …and back home. This used to read as "blocked" — planDrawingRangeMove
    // answers null for a no-op exactly as it does for an impossible
    // landing — so the preview HELD at +2 and the block refused to come
    // back: "더 이상 왼쪽으로 이동이 안먹혀버리고 그 자리에서 멈춰버린다".
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0);
    expect(
      s.dragPreview.value,
      isNull,
      reason: 'R28 #5: at zero delta the block shows at its REAL position',
    );
    expect(
      s.frameRangeSelection.value!.startIndex,
      0,
      reason: 'the outline comes home with it',
    );

    // …and the drag still works afterwards, in both directions.
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 1);
    expect(s.frameRangeSelection.value!.startIndex, 1);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 0);
    expect(s.frameRangeSelection.value!.startIndex, 0);

    rangeMove(s).endFrameRangeMoveDrag();
    // Ending at the origin commits nothing.
    expect(
      s.layers.firstWhere((l) => l.id == a.id).timeline[0],
      isNotNull,
      reason: 'the block never left frame 0',
    );
  });

  test('R27 #8: a MULTI-ROW rigid move carries the camera keys inside its '
      'span in the SAME undo step — the rider arm is the multi-row '
      'branch\'s too, not just the plain slide\'s', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame(); // block on A at frame 0
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id; // empty drawing row below A

    final camera = s.layers.firstWhere((l) => l.kind == LayerKind.camera);
    s.selectLayer(camera.id);
    s.selectFrameIndex(0);
    s.camera.setCameraKeyframeAtCurrentFrame(s.camera.cameraPoseAtCurrentFrame);

    Layer layer(LayerId id) => s.layers.firstWhere((l) => l.id == id);
    final aFrameId = layer(aId).frames.single.id;

    // Span A .. the camera row, then hop A -> B while sliding +2.
    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: camera.id,
    );
    expect(
      s.frameRangeSelection.value!.spanLayerIds,
      containsAll(<LayerId>[aId, camera.id]),
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 2, targetLayerId: bId);
    expect(
      s.activeCutOrNull!.camera.keyframeAt(0),
      isNotNull,
      reason: 'the repository stays put while the drag previews',
    );
    // The multi-row arm previews the camera's keys where the plain slide
    // does: to the session's readers and on the channel, the one track.
    final shown = s.camera.activeCutCameraTrack!;
    expect(shown.position.keys.keys, [2]);
    expect(
      (s.dragPreview.value! as BlockMoveDragPreview).cameraTrack,
      shown,
    );
    final undoDepthBefore = s.canUndo;
    rangeMove(s).endFrameRangeMoveDrag();

    expect(layer(aId).timeline, isEmpty);
    expect(layer(bId).timeline[2]!.frameId, aFrameId);
    expect(s.activeCutOrNull!.camera.keyframeAt(2), isNotNull);
    expect(s.activeCutOrNull!.camera.keyframeAt(0), isNull);

    // ONE undo takes the row hop AND the camera key back together.
    expect(s.canUndo, isTrue);
    expect(undoDepthBefore, isNotNull);
    s.undo();
    expect(layer(aId).timeline[0]!.frameId, aFrameId);
    expect(layer(bId).timeline, isEmpty);
    expect(s.activeCutOrNull!.camera.keyframeAt(0), isNotNull);
    expect(s.activeCutOrNull!.camera.keyframeAt(2), isNull);
  });

  test('a multi-source drag that never moved commits NOTHING and leaves '
      'the selection where it started — an empty command list is not an '
      'undo step', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame(); // block on A at frame 0
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame(); // block on B at frame 0

    s.selectLayer(aId);
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
      headLayerId: bId,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    rangeMove(s).endFrameRangeMoveDrag();

    expect(s.frameRangeSelection.value!.startIndex, 0);
    expect(
      s.frameRangeSelection.value!.spanLayerIds,
      containsAll(<LayerId>[aId, bId]),
    );
    // The NEXT undo is the drawing that was made before the drag — the
    // drag itself put no step on the stack. I-41 makes that visible: the
    // press walks to B, where the drawing was made; a step the drag had
    // pushed would have been taken back right here on A instead.
    s.undo();
    expect(s.activeLayerId, bId, reason: 'walked to the drawing, not a step');
    s.undo();
    expect(
      s.layers.firstWhere((l) => l.id == bId).timeline,
      isEmpty,
      reason: 'an empty command list must not become an undo step',
    );
  });

  test('the outline never slides past frame 0: a selection whose empty '
      'head reaches further left than the block can travel keeps the '
      'outline it had', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.selectFrameIndex(3);
    s.createDrawingAtCurrentFrame(); // the row's only block, at 3
    final aId = s.activeLayer!.id;

    // Sweep from the empty frame 0 through the block: [0, 4).
    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 3,
    );
    expect(s.frameRangeSelection.value!.startIndex, 0);
    expect(s.frameRangeSelection.value!.endIndexExclusive, 4);

    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    // The block can only travel 3 frames left; the outline would need to
    // start at -3.
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: -3);
    expect(
      s.frameRangeSelection.value!.startIndex,
      0,
      reason: 'a negative start is not a selection',
    );
    expect(s.frameRangeSelection.value!.endIndexExclusive, 4);
    rangeMove(s).endFrameRangeMoveDrag();
    expect(s.layers.firstWhere((l) => l.id == aId).timeline[0], isNotNull);
  });
  // 🗣️F-384-Q1 (유저 2026-10-21): 「덮인 블록이 떠난 자리로 — 자리 바꾸기」.
  // ↩️The block in the way was pushed along behind the landing (R12-②). And
  // ↩️this pin drove the whole-block drag until that drag went (2026-10-24):
  // the range move is the door a block moves by.
  test('🚨a block moved onto an occupied landing sends the block in the way '
      'back to the row the move left, on its own frame — its cel re-keyed '
      'with it', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame();
    final aId = s.activeLayer!.id;
    addAnEmptyDrawingRow(s);
    final bId = s.activeLayer!.id;
    s.selectFrameIndex(6);
    s.createDrawingAtCurrentFrame();
    s.selectLayer(aId);
    s.selectFrameIndex(0);
    Layer layer(LayerId id) => s.layers.firstWhere((l) => l.id == id);
    final aCel = layer(aId).timeline[0]!.frameId!;
    final bCel = layer(bId).timeline[6]!.frameId!;
    final cut = s.requireActiveCut;
    final bCelOnB = s.brushFrameKeyForCut(cut, bId, PictureId.first(bCel));
    final bCelOnA = s.brushFrameKeyForCut(cut, aId, PictureId.first(bCel));
    s.renderCaches.brushFrameStore.getOrCreateFrame(bCelOnB);

    s.updateFrameRangeSelectionDrag(
      layerId: aId,
      anchorIndex: 0,
      headIndex: 0,
    );
    expect(rangeMove(s).beginFrameRangeMoveDrag(), isTrue);
    // Layer B's block sits at frame 6 — the landing is on it.
    rangeMove(s).updateFrameRangeMoveDrag(frameDelta: 6, targetLayerId: bId);
    final preview = s.dragPreview.value! as BlockMoveDragPreview;
    Map<int, FrameId?> cels(LayerId row) => {
      for (final MapEntry(:key, :value)
          in preview.previewLayers[row]!.timeline.entries)
        key: value.frameId,
    };
    expect(cels(bId), {6: aCel}, reason: 'the moved block alone on B');
    expect(cels(aId), {6: bCel});

    rangeMove(s).endFrameRangeMoveDrag();
    expect(layer(bId).timeline.keys, [6]);
    expect(layer(bId).timeline[6]!.frameId, aCel);
    expect(layer(aId).timeline.keys, [6]);
    expect(layer(aId).timeline[6]!.frameId, bCel);
    expect(layer(aId).frames.map((f) => f.id), [bCel]);
    expect(s.renderCaches.brushFrameStore.frameOrNull(bCelOnB), isNull);
    expect(s.renderCaches.brushFrameStore.frameOrNull(bCelOnA), isNotNull);

    // ONE undo puts both rows back, and the cel's brush frame with them.
    s.undo();
    expect(layer(aId).timeline.keys, [0]);
    expect(layer(bId).timeline[6]!.frameId, bCel);
    expect(s.renderCaches.brushFrameStore.frameOrNull(bCelOnB), isNotNull);
  });
}

/// [spans] laid on the direction row [row] of [s]'s active cut — each span a
/// block on a cel of its own, the way a row from before R27 opens (the
/// layer lays them, `Layer`'s constructor).
void _laySpans(
  EditorSessionManager s,
  Layer row,
  Map<int, InstructionEvent> spans,
) => s.repository.replaceLayer(
  layer: Layer(
    id: row.id,
    name: row.name,
    kind: row.kind,
    frames: const [],
    timeline: const {},
    instructions: spans,
  ),
);

/// What a block move lands by, under its OWN name.
///
/// 🚨`tool/mutation_run.dart` picks the tests that will witness a mutation by
/// asking which tests IMPORT the file: a collaborator that holds a law gets
/// a test that names it. ↩️The whole-block drag's test named this one until
/// that drag went (2026-10-24); the range move is what lands by it now.
BlockMoveCommands blockMoveCommandsOf(EditorSessionManager session) =>
    session.blockMoveCommands;
