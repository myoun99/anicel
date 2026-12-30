// A REFERENCE ROW'S BOX STANDS ON ITS FILE (I-68). 🗣️유저 2026-10-10:
// 「참조 행에서 이동(변형) 도구로 끌면 참조 fx 의 위치값이 바뀐다 — 카메라
// 틀을 끌면 카메라 위치가 바뀌는 것과 같은 방식, 레이어 트랜스폼은 따로
// 남는다」 · 「변형으로 크기 줄였으면 같은값만큼 다른용지도 줄어들게」 ·
// I-68-Q1 「레이어의 fx버튼 꺼도 그 자리 유지」. 10-17 (F-374): 「참조fx도
// 똑같이 fx로서 법 통일. 지금 움직여도 키 안생긴다거나」.
//
// The box frames the PICTURE where the reference fx stands it at the
// playhead, and each grab keys that fx there, as the layer's box keys its
// transform: the inside its position, a corner its scale, outside its turn
// — shown while the hand moves, written on release, the canvas standing the
// file there as it is laid (F-374-Q1). ↩️The file was laid again where the
// fx then stood still.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_layer_mount.dart'
    show LayerAttachDrop;
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/bitmap_surface_geometry.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart'
    show layerPlacementAt;
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/camera/camera_path_overlay.dart';
import 'package:anicel/src/ui/canvas/row_transform_box.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId;
import 'package:anicel/src/ui/timeline/reference_lane_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/transform_lane_editing.dart'
    show transformLaneKeyFrames;
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-i68-box');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  /// The editing canvas over a session whose red 100×60 paper stands 1:1
  /// in the middle of the default 2340×1654 canvas — (1170, 827) — with the
  /// paper's row active.
  Future<(EditorSessionManager, Layer, ValueNotifier<BrushToolState>)>
  onTheCanvas(WidgetTester tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    await tester.runAsync(() async {
      final red = await writeSolidPng(
        tempDir,
        'red.png',
        width: 100,
        height: 60,
        rgba: 0xFF0000FF,
      );
      expect(
        await s.importDoors.importImageFile(
          path: red,
          destination: ImportDestination.activeCutLayer,
          copyIntoProject: false,
          fit: MediaFitMode.none,
        ),
        isTrue,
      );
    });
    final row = s.requireActiveCut.layers.firstWhere(
      (layer) => layer.mediaReference != null,
    );
    final tool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(false);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(tool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: s,
            brushToolState: tool,
            cameraViewEnabled: cameraView,
            cameraDimOpacity: cameraDim,
          ),
        ),
      ),
    );
    s.selectLayer(row.id);
    await tester.pump();
    return (s, row, tool);
  }

  RowTransformBox? boxOf(WidgetTester tester) {
    final found = find.byType(RowTransformBox);
    return found.evaluate().isEmpty
        ? null
        : tester.widget<RowTransformBox>(found);
  }

  MediaReference referenceOf(EditorSessionManager s, Layer row) =>
      s.layerById(row.id)!.mediaReference!;

  /// Where the canvas shows [row]'s picture at frame 0: its cel's ink, each
  /// corner through the row's placement — the cel holds the file where it
  /// was laid, the canvas stands it where the fx says.
  ui.Rect? shown(EditorSessionManager s, Layer row) {
    final cut = s.requireActiveCut;
    final surface = s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      s.brushFrameKeyForCut(cut, row.id, PictureId.first(row.frames.single.id)),
    );
    final box = surface == null ? null : bitmapSurfaceContentBounds(surface);
    if (box == null) {
      return null;
    }
    final placement = layerPlacementAt(
      cut: cut,
      layer: s.layerById(row.id)!,
      frameIndex: 0,
    );
    CanvasPoint shownAt(int x, int y) {
      final onCel = CanvasPoint(x: x.toDouble(), y: y.toDouble());
      return placement?.apply(onCel) ?? onCel;
    }

    final corners = [
      shownAt(box.left, box.top),
      shownAt(box.rightExclusive, box.top),
      shownAt(box.rightExclusive, box.bottomExclusive),
      shownAt(box.left, box.bottomExclusive),
    ];
    final xs = [for (final corner in corners) corner.x];
    final ys = [for (final corner in corners) corner.y];
    return ui.Rect.fromLTRB(
      xs.reduce(math.min),
      ys.reduce(math.min),
      xs.reduce(math.max),
      ys.reduce(math.max),
    );
  }

  /// The test's own epilogue: the edit's timers run out.
  Future<void> wrapUp(WidgetTester tester, EditorSessionManager s) async {
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  void expectPoint(CanvasPoint actual, CanvasPoint expected) {
    expect(actual.x, closeTo(expected.x, 1e-6));
    expect(actual.y, closeTo(expected.y, 1e-6));
  }

  // 🗣️every-path-is-bent-where-its-key-stands (유저 2026-12-20): as every
  // position does, on the group and on its own lane.
  testWidgets('its position keyed, the path it walks stands on the canvas, '
      'on the group and on its lane', (tester) async {
    final (s, row, _) = await onTheCanvas(tester);
    for (final (frame, x) in [(0, 1170), (5, 1370)]) {
      s.laneVerbs.setLaneValueAt(
        row.id,
        referencePositionLaneId,
        frame,
        '$x, 827',
        frameIsGlobal: false,
        scaleLinked: false,
        description: 'Set Position',
      );
    }
    expect(referenceOf(s, row).fx.position.keys.keys, [0, 5]);
    for (final lane in [referenceGroupLaneId, referencePositionLaneId]) {
      s.standOnRow(LaneRowAddress(row.id, lane));
      await tester.pump();
      final path = tester.widget<CameraPathOverlay>(
        find.byType(CameraPathOverlay),
      );
      expect([for (final key in path.path.keys) key.frameIndex], [0, 5]);
      expect(boxOf(tester)!.tangents, hasLength(2), reason: lane);
    }

    // A handle carried bends THAT path — the file's, not the row's own.
    final before = s.layerById(row.id)!;
    final knob = boxOf(tester)!.tangents.first.ahead!;
    final bent = CanvasPoint(x: knob.at.x, y: knob.at.y + 60);
    knob.landing.changed(bent);
    expect(s.layerById(row.id), before, reason: 'a drag writes nothing');
    knob.landing.committed(bent);
    await tester.pump();
    expect(
      referenceOf(s, row).fx.position.keyAt(0)!.path,
      isNot(before.mediaReference!.fx.position.keyAt(0)!.path),
    );
    expect(s.layerById(row.id)!.transformTrack, before.transformTrack);
    s.undo();
    expect(s.layerById(row.id), before, reason: 'ONE undo');
    await tester.pump();

    s.standOnRow(LaneRowAddress(row.id, referenceScaleLaneId));
    await tester.pump();
    expect(find.byType(CameraPathOverlay), findsNothing);
    await wrapUp(tester, s);
  });

  testWidgets('🎯standing on the group, the box frames the PICTURE where its '
      'pose lays it — and stands so with the row\'s transform switched off',
      (tester) async {
    final (s, row, _) = await onTheCanvas(tester);
    expect(boxOf(tester), isNull, reason: 'standing on nothing that asks');

    s.standOnRow(LaneRowAddress(row.id, referenceGroupLaneId));
    await tester.pump();
    final box = boxOf(tester)!;
    final corners = box.corners;
    expectPoint(corners[0], CanvasPoint(x: 1120, y: 797));
    expectPoint(corners[1], CanvasPoint(x: 1220, y: 797));
    expectPoint(corners[2], CanvasPoint(x: 1220, y: 857));
    expectPoint(corners[3], CanvasPoint(x: 1120, y: 857));
    expect(box.crosses, isEmpty, reason: 'its pivot is the picture\'s middle');

    s.effectsAndFx.toggleLayerTransformFx(row.id);
    await tester.pump();
    expect(
      boxOf(tester),
      isNotNull,
      reason: '「레이어의 fx버튼 꺼도 그 자리 유지」 — the reference fx has no switch',
    );
    await wrapUp(tester, s);
  });

  testWidgets('the move tool on the row brings the box and KEYS the '
      'reference fx at the playhead — while a transform lane brings the '
      'layer\'s own', (tester) async {
    final (s, row, tool) = await onTheCanvas(tester);
    tool.value = tool.value.copyWith(tool: CanvasTool.move);
    s.standOnRow(LayerRowAddress(row.id));
    await tester.pump();

    boxOf(tester)!.move!.committed(CanvasPoint(x: 1200, y: 827));
    expect(referenceOf(s, row).poseAt(0).center, CanvasPoint(x: 1200, y: 827));
    expect(
      transformLaneKeyFrames(referenceOf(s, row).fx, 'position'),
      {0},
      reason: '「지금 움직여도 키 안생긴다」 — one key, at the playhead',
    );
    await tester.pump();
    // The box frames the picture where the key stands it, not where the
    // file was placed.
    expectPoint(boxOf(tester)!.corners[0], CanvasPoint(x: 1150, y: 797));
    expect(
      s.layerById(row.id)!.transformTrack.position.isEmpty,
      isTrue,
      reason: '「레이어 트랜스폼은 따로 남는다」',
    );
    await tester.pump(const Duration(minutes: 1));

    s.standOnRow(LaneRowAddress(row.id, transformGroupHeaderLane.laneId));
    await tester.pump();
    boxOf(tester)!.move!.committed(CanvasPoint(x: 1300, y: 827));
    await tester.pump();
    expect(
      s.layerById(row.id)!.transformTrack.position.isEmpty,
      isFalse,
      reason: 'standing on the transform, the box is the layer\'s',
    );
    expect(referenceOf(s, row).poseAt(0).center, CanvasPoint(x: 1200, y: 827));
    await wrapUp(tester, s);
  });

  testWidgets('a row that wears its base\'s fx has no box of its file — '
      'where it stands is its base\'s (🗣️attach-rows-lose-the-base-move-'
      'when-it-bakes-Q4 「어태치줄의 참조fx는없앰」)', (tester) async {
    final (s, row, tool) = await onTheCanvas(tester);
    s.standOnRow(LaneRowAddress(row.id, referenceGroupLaneId));
    await tester.pump();
    expect(boxOf(tester), isNotNull, reason: '⛔CONTROL: on its own it has');

    final base = s.requireActiveCut.layers.firstWhere(
      (layer) => layer.kind == LayerKind.animation && layer.id != row.id,
    );
    s.cutCommandCoordinator.setLayerAttachment(
      cutId: s.requireActiveCut.id,
      attach: LayerAttachDrop(
        mounts: [
          (
            layerId: row.id,
            baseId: base.id,
            placement: AttachedPlacement.above,
          ),
        ],
      ),
    );
    expect(
      s.layerById(row.id)!.attachedToLayerId,
      base.id,
      reason: '⛔premise',
    );
    // The canvas reads the row anew once the session says it changed.
    s.selectLayer(base.id);
    s.selectLayer(row.id);

    tool.value = tool.value.copyWith(tool: CanvasTool.move);
    s.standOnRow(LayerRowAddress(row.id));
    await tester.pump();
    final fx = referenceOf(s, row).fx;
    boxOf(tester)?.move?.committed(CanvasPoint(x: 1200, y: 827));
    await tester.pump();
    expect(
      referenceOf(s, row).fx,
      fx,
      reason: 'the move tool on it keys nothing of where its file stands',
    );

    s.standOnRow(LaneRowAddress(row.id, referenceGroupLaneId));
    await tester.pump();
    expect(boxOf(tester), isNull, reason: 'standing on its 参照 header');
    await wrapUp(tester, s);
  });

  testWidgets('standing on a cel number on the file\'s row, the box is the '
      'number\'s — the move tool in hand or not (F-477)', (tester) async {
    final (s, row, tool) = await onTheCanvas(tester);
    s.effectsAndFx.addEffectToActiveLayer(EffectKind.celNumber);
    final number = s.layerById(row.id)!.effects.single;
    expect(number.kind, EffectKind.celNumber, reason: '⛔전제');

    for (final inHand in [CanvasTool.brush, CanvasTool.move]) {
      tool.value = tool.value.copyWith(tool: inHand);
      s.standOnRow(LaneRowAddress(row.id, effectGroupLaneId(number.id)));
      await tester.pump();
      expect(boxOf(tester)?.turn, isNull, reason: '$inHand: no turn');
      expect(boxOf(tester)?.move, isNotNull, reason: '$inHand');
    }
    boxOf(tester)!.move!.committed(CanvasPoint(x: 1200, y: 827));
    expect(
      s.layerById(row.id)!.effects.single.stand.position.keyAt(0)?.value,
      CanvasPoint(x: 1200, y: 827),
    );
    expect(referenceOf(s, row).fx.isEmpty, isTrue, reason: 'the file stays');
    await wrapUp(tester, s);
  });

  testWidgets('a drag shows the picture where the hand is — nothing written '
      '— and the release keys the fx there at once, the canvas standing the '
      'picture there: ONE undo', (tester) async {
    final (s, row, _) = await onTheCanvas(tester);
    s.standOnRow(LaneRowAddress(row.id, referenceGroupLaneId));
    await tester.pump();
    final before = s.layerById(row.id)!;

    boxOf(tester)!.move!.changed(CanvasPoint(x: 1250, y: 900));
    expect(
      laneEditInFlight(
        s.dragPreview.value,
      )?.row?.mediaReference?.poseAt(0).center,
      CanvasPoint(x: 1250, y: 900),
    );
    expect(s.layerById(row.id), before, reason: 'a drag writes nothing');

    boxOf(tester)!.move!.committed(CanvasPoint(x: 1250, y: 900));
    expect(
      referenceOf(s, row).poseAt(0).center,
      CanvasPoint(x: 1250, y: 900),
      reason: 'written on release',
    );
    expect(shown(s, row), const ui.Rect.fromLTRB(1200, 870, 1300, 930));

    s.undo();
    expect(s.layerById(row.id), before);
    expect(shown(s, row), const ui.Rect.fromLTRB(1120, 797, 1220, 857));
    await wrapUp(tester, s);
  });

  testWidgets('a row moved by its own transform: the box stands where the '
      'canvas shows the picture, and a drag lands back through the row — '
      'in the file\'s own place under it', (tester) async {
    final (s, row, _) = await onTheCanvas(tester);
    s.laneVerbs.updateLayerTransformTrack(
      row.id,
      TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>().withKey(
          0,
          CanvasPoint(x: 1270, y: 827),
        ),
      ),
    );
    s.standOnRow(LaneRowAddress(row.id, referenceGroupLaneId));
    await tester.pump();

    final box = boxOf(tester)!;
    expectPoint(box.corners[0], CanvasPoint(x: 1220, y: 797));
    expectPoint(box.pose.center, CanvasPoint(x: 1270, y: 827));

    box.move!.committed(CanvasPoint(x: 1300, y: 827));
    expect(
      referenceOf(s, row).poseAt(0).center,
      CanvasPoint(x: 1200, y: 827),
      reason: 'the row\'s own move taken back off — where the file stands '
          'in the row',
    );
    await wrapUp(tester, s);
  });

  testWidgets('a corner scales the reference fx, outside turns it — the '
      'pose\'s own two scales and turn, each keyed at the playhead', (
    tester,
  ) async {
    final (s, row, _) = await onTheCanvas(tester);
    s.standOnRow(LaneRowAddress(row.id, referenceGroupLaneId));
    await tester.pump();

    final scale = boxOf(tester)!.scale! as RowBoxTwoScales;
    scale.landing.committed(CanvasPoint(x: 2, y: 2));
    expect(referenceOf(s, row).poseAt(0).scale, CanvasPoint(x: 2, y: 2));
    expect(shown(s, row), const ui.Rect.fromLTRB(1070, 767, 1270, 887));
    await tester.pump(const Duration(minutes: 1));

    boxOf(tester)!.turn!.committed(90);
    expect(referenceOf(s, row).poseAt(0).rotationDegrees, 90);
    expect(
      shown(s, row),
      const ui.Rect.fromLTRB(1110, 727, 1230, 927),
      reason: 'a 200×120 picture stood on its side, about its middle',
    );
    expect(transformLaneKeyFrames(referenceOf(s, row).fx, 'scale'), {0});
    expect(transformLaneKeyFrames(referenceOf(s, row).fx, 'rotation'), {0});
    await wrapUp(tester, s);
  });
}
