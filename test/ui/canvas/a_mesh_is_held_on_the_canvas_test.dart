import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/mesh_shape.dart';
import 'package:anicel/src/models/mesh_surface.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/row_transform_box.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';

import '../../helpers/a_folder_written_around_a_row.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q1 (유저 2026-12-29): 「캔버스에서
/// 최대한 조작하게하고싶어서」 — fx Mesh Warp's mesh is held on the canvas,
/// a square handle for each crossing of its lines.
void main() {
  /// The editing canvas with the brush in hand, its drawing row wearing a
  /// mesh of two cells by three nobody has carried a handle of — in a folder
  /// that shows it [large] so many times.
  Future<({EditorSessionManager session, LayerId row, EffectId mesh})> shown(
    WidgetTester tester, {
    double large = 1,
  }) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    final cut = s.requireActiveCut;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput).id;
    if (large != 1) {
      const folder = LayerId('mesh-folder');
      writeAFolderAround(
        s.repository,
        cutId: cut.id,
        member: row,
        folderId: folder,
      );
      s.repository.updateLayerTransformTrack(
        cutId: cut.id,
        layerId: folder,
        transformTrack: TransformTrack(
          keyframes: {
            0: TransformPose.uniform(
              center: CanvasPoint(
                x: cut.canvasSize.width / 2,
                y: cut.canvasSize.height / 2,
              ),
              zoom: large,
            ),
          },
        ),
      );
    }
    s.selectLayer(row);
    s.effectsAndFx.addEffectToActiveLayer(EffectKind.meshWarp);
    final mesh = s.layerById(row)!.effects.single.id;
    s.standOnRow(LaneRowAddress(row, effectGroupLaneId(mesh)));
    for (final (lane, cells) in const [(meshColumnsId, 2), (meshRowsId, 3)]) {
      s.laneVerbs.setLaneValueAt(
        row,
        effectLaneId(mesh, lane),
        0,
        '$cells',
        frameIsGlobal: false,
        description: 'Cells',
        scaleLinked: false,
      );
    }
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(false);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: s,
            brushToolState: brushTool,
            cameraViewEnabled: cameraView,
            cameraDimOpacity: cameraDim,
          ),
        ),
      ),
    );
    await tester.pump();
    return (session: s, row: row, mesh: mesh);
  }

  /// The test's own epilogue: the edit's timers run out.
  Future<void> wrapUp(WidgetTester tester) async {
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  RowTransformBox box(WidgetTester tester) =>
      tester.widget<RowTransformBox>(find.byType(RowTransformBox));

  void expectAt(CanvasPoint actual, CanvasPoint expected, {String? reason}) {
    expect(actual.x, closeTo(expected.x, 1e-6), reason: reason);
    expect(actual.y, closeTo(expected.y, 1e-6), reason: reason);
  }

  testWidgets('🎯a handle at every crossing, and the one taken goes with the '
      'hand alone, its line through it: one undo', (tester) async {
    final on = await shown(tester);
    final s = on.session;
    final paper = s.requireActiveCut.canvasSize;
    CanvasPoint rest(int index) {
      final at = MeshShape.restOf(index, columns: 2, rows: 3);
      return CanvasPoint(x: at.x * paper.width, y: at.y * paper.height);
    }

    expect(box(tester).corners, isEmpty, reason: 'it frames nothing');
    expect(box(tester).points, hasLength(3 * 4));
    expect(box(tester).guides, hasLength(3 + 4));
    for (final (index, knob) in box(tester).points.indexed) {
      expectAt(knob.at, rest(index), reason: '$index');
    }

    final before = s.layerById(on.row)!.effects.single;
    // The middle one of the second line down.
    const taken = 4;
    final viewport = box(tester).viewport;
    final hand = await tester.startGesture(
      tester.getTopLeft(find.byType(RowTransformBox)) +
          viewport.canvasToViewportOffset(rest(taken)),
      kind: PointerDeviceKind.mouse,
    );
    final by =
        viewport.canvasToViewportOffset(CanvasPoint(x: 120, y: 60)) -
        viewport.canvasToViewportOffset(CanvasPoint(x: 0, y: 0));
    await hand.moveBy(by / 2);
    await tester.pump();
    await hand.moveBy(by / 2);
    await tester.pump();
    final to = CanvasPoint(x: rest(taken).x + 120, y: rest(taken).y + 60);
    void isCarried(String reason) {
      for (final (index, knob) in box(tester).points.indexed) {
        expectAt(knob.at, index == taken ? to : rest(index), reason: reason);
      }
    }

    isCarried('it goes with the hand');
    await hand.up();
    await tester.pump();
    isCarried('and stays');
    final keyed = s.layerById(on.row)!.effects.single.handDrawn[meshId]!;
    expect(keyed.keys.keys, {0});
    final surface = MeshSurface(keyed.keyAt(0)!.value as MeshShape);
    expectAt(
      surface.goes(MeshShape.restOf(taken, columns: 2, rows: 3)),
      CanvasPoint(x: to.x / paper.width, y: to.y / paper.height),
    );
    // Of the level lines the second, and of the upright the middle one.
    final lines = box(tester).guides;
    for (final line in [lines[1].line, lines[4 + 1].line]) {
      expect(
        line.any(
          (at) => (at.x - to.x).abs() < 1e-6 && (at.y - to.y).abs() < 1e-6,
        ),
        isTrue,
      );
    }
    s.undo();
    await tester.pump();
    expect(s.layerById(on.row)!.effects.single, before, reason: 'one undo');
    await wrapUp(tester);
  });

  testWidgets('in a folder that shows the row twice as large its handles lie '
      'where that is, and one goes where it is dropped', (tester) async {
    final on = await shown(tester, large: 2);
    final s = on.session;
    final paper = s.requireActiveCut.canvasSize;
    // Twice as far from the middle, on which the middle column stands.
    final first = box(tester).points.first.at;
    expectAt(first, CanvasPoint(x: -paper.width / 2, y: -paper.height / 2));
    final to = CanvasPoint(x: paper.width / 2 + 200, y: paper.height / 2);
    box(tester).points[4].landing.committed(to);
    await tester.pump();
    expectAt(box(tester).points[4].at, to);
    final shape =
        s.layerById(on.row)!.effects.single.handDrawn[meshId]!.keyAt(0)!.value
            as MeshShape;
    // A hundred pixels of the paper to two of the canvas.
    expect(
      MeshSurface(shape).goes(MeshShape.restOf(4, columns: 2, rows: 3)).x,
      closeTo(0.5 + 100 / paper.width, 1e-9),
    );
    await wrapUp(tester);
  });

  testWidgets('held by other cells its handles lie on the shape it has', (
    tester,
  ) async {
    final on = await shown(tester);
    final s = on.session;
    box(tester).points[4].landing.committed(CanvasPoint(x: 900, y: 500));
    await tester.pump();
    final shape =
        s.layerById(on.row)!.effects.single.handDrawn[meshId]!.keyAt(0)!.value
            as MeshShape;
    s.laneVerbs.setLaneValueAt(
      on.row,
      effectLaneId(on.mesh, meshColumnsId),
      0,
      '5',
      frameIsGlobal: false,
      description: 'Cells',
      scaleLinked: false,
    );
    await tester.pump();
    final after = s.layerById(on.row)!.effects.single;
    expect(after.handDrawn[meshId]!.keyAt(0)!.value, shape);
    final paper = s.requireActiveCut.canvasSize;
    final points = box(tester).points;
    expect(points, hasLength(6 * 4));
    for (final (index, knob) in points.indexed) {
      final at = MeshSurface(shape).goes(
        MeshShape.restOf(index, columns: 5, rows: 3),
      );
      expectAt(
        knob.at,
        CanvasPoint(x: at.x * paper.width, y: at.y * paper.height),
        reason: '$index',
      );
    }
    // And one of those goes where it is dropped, from where the shape had it.
    final to = CanvasPoint(x: 700, y: 640);
    points[8].landing.committed(to);
    await tester.pump();
    expectAt(box(tester).points[8].at, to);
    final lane = effectPropertyLanes(
      [after],
      isExpanded: (_) => true,
    ).singleWhere((each) => each.laneId == effectLaneId(on.mesh, meshId));
    expect(lane.valueLabel!(0), contains('1'), reason: 'one is carried');
    for (final value in [meshRowsId, meshColumnsId, meshId]) {
      s.standOnRow(LaneRowAddress(on.row, effectLaneId(on.mesh, value)));
      await tester.pump();
      expect(box(tester).points, hasLength(6 * 4), reason: value);
    }
    await wrapUp(tester);
  });
}
