// A MASK IS DRAWN ON THE CANVAS, AND HELD THERE (fx-masks-and-mattes).
//
// 🗣️유저 2026-12-17: 「작성 타입(폴리곤,사각형,원형 등?)이랑 작성버튼 누르면
// 해당 타입대로 마스크 작성 … 한번 작성되면 거기 서있을땐 마스크에 관한
// 편집(사각형 꼭짓점 이동이나 바깥은 회전이나 그런 변형도구 규칙 그대로?) …
// 왜 작성버튼으로 작성하게 하냐면, 새 도구를 만들고싶지 않아서」.
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/canvas_selection_layer.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/row_transform_box.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/effect_lane_editing.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/session_lane_callbacks.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

CanvasPoint at(double x, double y) => CanvasPoint(x: x, y: y);

/// The editing canvas over the default 2340×1654 canvas with the BRUSH in
/// hand, its drawing row active and wearing a mask nothing has drawn yet.
final class _Canvas {
  _Canvas(this.tester, this.session, this.row, this.mask, this.tool);

  static Future<_Canvas> shown(WidgetTester tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    final row = s.requireActiveCut.layers.firstWhere(layerAcceptsBrushInput);
    s.selectLayer(row.id);
    s.effectsAndFx.addEffectToActiveLayer(EffectKind.mask);
    final tool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final commands = CanvasSelectionCommands();
    final cameraView = ValueNotifier<bool>(false);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(tool.dispose);
    addTearDown(commands.dispose);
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
            canvasSelectionCommands: commands,
          ),
        ),
      ),
    );
    await tester.pump();
    final mask = s.layerById(row.id)!.effects.single;
    expect(mask.kind, EffectKind.mask, reason: '⛔premise');
    expect(mask.drawn, isNull, reason: '⛔premise: added, not drawn');
    expect(tool.value.tool, CanvasTool.brush, reason: '⛔premise');
    return _Canvas(tester, s, row.id, mask.id, tool);
  }

  final WidgetTester tester;
  final EditorSessionManager session;
  final LayerId row;
  final EffectId mask;
  final ValueNotifier<BrushToolState> tool;

  LayerEffect get effect => session.layerById(row)!.effects.single;

  CanvasSelectionLayer? get selecting {
    final found = find.byType(CanvasSelectionLayer);
    return found.evaluate().isEmpty
        ? null
        : tester.widget<CanvasSelectionLayer>(found);
  }

  RowTransformBox? get box {
    final found = find.byType(RowTransformBox);
    return found.evaluate().isEmpty
        ? null
        : tester.widget<RowTransformBox>(found);
  }

  String lane(String id) => effectLaneId(mask, id);

  PropertyLaneRow laneRow(String id) => effectPropertyLanes(
    session.layerById(row)!.effects,
    isExpanded: (_) => true,
  ).singleWhere((each) => each.laneId == lane(id));

  /// Its Shape menu holds [shape] at frame [frame], as a pick writes it.
  void pickShape(MaskShape shape, {int frame = 0}) =>
      session.laneVerbs.setLaneValueAt(
        row,
        lane(maskShapeId),
        frame,
        laneRow(maskShapeId).choices[shape.index],
        frameIsGlobal: false,
        description: 'Shape',
        scaleLinked: false,
      );

  /// Its 「作成」, as the timeline's rail presses it.
  Future<void> pressDraw() async {
    sessionLaneEditCallbacks(
      session,
      frameIsGlobal: false,
      transformOptions: null,
    ).command!.toggle(session.layerById(row)!, laneRow(maskDrawId));
    await tester.pump();
  }

  Offset onScreen(CanvasPoint point) =>
      tester.getTopLeft(find.byType(CanvasSelectionLayer)) +
      selecting!.viewport.canvasToViewportOffset(point);

  Future<void> drag(CanvasPoint from, CanvasPoint to) async {
    final gesture = await tester.startGesture(onScreen(from));
    await gesture.moveTo(onScreen(CanvasPoint.lerp(from, to, 0.5)));
    await gesture.moveTo(onScreen(to));
    await gesture.up();
    await tester.pump();
  }

  /// The test's own epilogue: the edit's timers run out.
  Future<void> wrapUp() async {
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }
}

void expectAt(CanvasPoint actual, CanvasPoint expected, {double within = 1}) {
  expect(actual.x, closeTo(expected.x, within));
  expect(actual.y, closeTo(expected.y, within));
}

void main() {
  testWidgets('🎯with the brush in hand, 「作成」 makes the next drag the '
      "mask's shape — no stroke, one undo, and the canvas the brush's again", (
    tester,
  ) async {
    final canvas = await _Canvas.shown(tester);
    final s = canvas.session;
    expect(canvas.selecting, isNull, reason: '⛔premise: the brush is in hand');
    final before = s.layerById(canvas.row)!;

    await canvas.pressDraw();
    expect(canvas.selecting!.tool, CanvasSelectionTool.drawMask);
    expect(canvas.selecting!.shapeKind, CanvasShapeKind.rect);
    expect(
      s.standing.currentRow,
      LaneRowAddress(canvas.row, canvas.lane(maskDrawId)),
      reason: 'the row it is drawn on is the row stood on',
    );

    await canvas.drag(at(600, 400), at(1400, 1000));
    expect(canvas.effect.drawn, MaskShape.rect);
    final drawn = maskSizeAt(canvas.effect, 0);
    expect(drawn.width, closeTo(800, 2));
    expect(drawn.height, closeTo(600, 2));
    expectAt(
      canvas.effect.points[maskCenterId]!.position.keyAt(0)!.value,
      at(1000, 700),
      within: 2,
    );
    expect(
      s.layerById(canvas.row)!.copyWith(effects: before.effects),
      before,
      reason: 'the drag laid no ink',
    );
    expect(canvas.selecting, isNull, reason: "the canvas is the brush's");
    expect(s.maskDrawing.now, isNull);
    expect(canvas.tool.value.tool, CanvasTool.brush, reason: 'never put down');

    s.undo();
    expect(s.layerById(canvas.row), before, reason: 'one undo');
    await canvas.wrapUp();
  });

  testWidgets('it is drawn as its Shape menu says — picked while the canvas '
      'waits too', (tester) async {
    final canvas = await _Canvas.shown(tester);
    await canvas.pressDraw();
    for (final shape in MaskShape.values) {
      canvas.pickShape(shape);
      await tester.pump();
      expect(canvas.selecting!.shapeKind, shape.drawnBy, reason: shape.name);
    }
    canvas.pickShape(MaskShape.ellipse);
    await tester.pump();
    await canvas.drag(at(600, 400), at(1400, 1000));
    expect(canvas.effect.drawn, MaskShape.ellipse);
    await canvas.wrapUp();
  });

  testWidgets('a regular polygon keeps its corners in the box it was dragged '
      'out in', (tester) async {
    final canvas = await _Canvas.shown(tester);
    canvas.pickShape(MaskShape.regularPolygon);
    await canvas.pressDraw();
    await canvas.drag(at(600, 400), at(1400, 1000));
    expect(canvas.effect.drawn, MaskShape.regularPolygon);
    final drawn = canvas.effect.handDrawn[maskPathId]!.keyAt(0)!.value;
    final corners = (drawn as MaskPath).points;
    expect(corners, hasLength(canvas.tool.value.polygonCorners));
    expectAt(corners.first, at(0, -0.5), within: 0.01);
    final size = maskSizeAt(canvas.effect, 0);
    expect(size.width, closeTo(800, 2), reason: 'the box, not its bounds');
    await canvas.wrapUp();
  });

  testWidgets('a polygon is tapped out corner by corner, and closed on its '
      'first', (tester) async {
    final canvas = await _Canvas.shown(tester);
    canvas.pickShape(MaskShape.polygon);
    await canvas.pressDraw();
    final corners = [at(600, 400), at(1400, 500), at(900, 1000)];
    for (final corner in [...corners, corners.first]) {
      expect(canvas.effect.drawn, isNull, reason: 'open till it is closed');
      await tester.tapAt(canvas.onScreen(corner));
      await tester.pump();
    }
    expect(canvas.effect.drawn, MaskShape.polygon);
    expect(canvas.box, isNotNull, reason: 'held as soon as it is drawn');
    for (final (index, corner) in corners.indexed) {
      expectAt(canvas.box!.points[index].at, corner, within: 2);
    }
    await canvas.wrapUp();
  });

  testWidgets('a click draws nothing, nor does a drag of no area, and the '
      'canvas waits on', (tester) async {
    final canvas = await _Canvas.shown(tester);
    await canvas.pressDraw();
    await tester.tapAt(canvas.onScreen(at(900, 700)));
    await tester.pump();
    expect(canvas.effect.drawn, isNull);
    expect(canvas.selecting!.tool, CanvasSelectionTool.drawMask);

    canvas.session.maskDrawing.drawn(null, description: 'no area');
    await tester.pump();
    expect(canvas.effect.drawn, isNull);
    expect(canvas.selecting!.tool, CanvasSelectionTool.drawMask);

    await canvas.drag(at(600, 400), at(1400, 1000));
    expect(canvas.effect.drawn, MaskShape.rect, reason: 'and draws the next');
    await canvas.wrapUp();
  });

  test('a size past what its lane holds is keyed at the lane\'s end', () {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    session.effectsAndFx.addEffectToActiveLayer(EffectKind.mask);
    final mask = session.activeLayer!.effects.single;
    final keyed = maskKeyedAt(mask, 0, width: 1e6, height: -3);
    for (final (id, end) in [
      (maskWidthId, mask.specOf(maskWidthId)!.maximum),
      (maskHeightId, mask.specOf(maskHeightId)!.minimum),
    ]) {
      expect(keyed.parameterOf(id).track.keyAt(0)!.value, end, reason: id);
    }
  });

  testWidgets('it is let go of by its own button, by another row stood on '
      'and by a tool put down — never by a lane of its row', (tester) async {
    final canvas = await _Canvas.shown(tester);
    final s = canvas.session;
    final ways = <String, void Function()>{
      'another row': () => s.selectLayer(
        s.requireActiveCut.layers.firstWhere((row) => row.id != canvas.row).id,
      ),
      'another tool': () => canvas.tool.value = canvas.tool.value.copyWith(
        tool: CanvasTool.eraser,
      ),
    };
    for (final MapEntry(key: way, value: go) in ways.entries) {
      s.selectLayer(canvas.row);
      await canvas.pressDraw();
      s.standOnRow(LaneRowAddress(canvas.row, canvas.lane(maskShapeId)));
      await tester.pump();
      expect(s.maskDrawing.now, isNotNull, reason: 'a lane of the same row');
      go();
      await tester.pump();
      expect(s.maskDrawing.now, isNull, reason: way);
      expect(canvas.selecting, isNull, reason: way);
    }
    s.selectLayer(canvas.row);
    await canvas.pressDraw();
    await canvas.pressDraw();
    expect(s.maskDrawing.now, isNull, reason: 'its button again');
    expect(canvas.selecting, isNull);
    await canvas.wrapUp();
  });

  testWidgets('on a row laid elsewhere, the shape lies where it was drawn and '
      'is kept on the row', (tester) async {
    final canvas = await _Canvas.shown(tester);
    final s = canvas.session;
    s.standOnRow(LaneRowAddress(canvas.row, transformGroupHeaderLane.laneId));
    await tester.pump();
    canvas.box!.move!.committed(at(1170 + 200, 827));
    await canvas.pressDraw();
    await canvas.drag(at(600, 400), at(1400, 1000));
    expectAt(
      canvas.effect.points[maskCenterId]!.position.keyAt(0)!.value,
      at(800, 700),
      within: 2,
    );
    expectAt(canvas.box!.corners.first, at(600, 400), within: 2);
    await canvas.wrapUp();
  });

  testWidgets('🎯drawn, it is held by its box wherever on it one stands — and '
      'while a new shape is waited for, nothing stands over the canvas', (
    tester,
  ) async {
    final canvas = await _Canvas.shown(tester);
    final s = canvas.session;
    s.standOnRow(LaneRowAddress(canvas.row, effectGroupLaneId(canvas.mask)));
    await tester.pump();
    expect(canvas.box, isNull, reason: 'nothing drawn, nothing to hold');
    await canvas.pressDraw();
    await canvas.drag(at(600, 400), at(1400, 1000));
    for (final lane in [
      effectGroupLaneId(canvas.mask),
      for (final spec in canvas.effect.specs) canvas.lane(spec.id),
    ]) {
      s.standOnRow(LaneRowAddress(canvas.row, lane));
      await tester.pump();
      expect(canvas.box, isNotNull, reason: lane);
      expectAt(canvas.box!.corners[2], at(1400, 1000), within: 2);
    }
    await canvas.pressDraw();
    expect(canvas.box, isNull);
    s.maskDrawing.letGo();
    s.laneVerbs.toggleLaneEffectEnabled(
      canvas.row,
      canvas.mask,
      description: 'Off',
    );
    await tester.pump();
    expect(canvas.box, isNull, reason: 'switched off, it cuts nothing');
    await canvas.wrapUp();
  });

  testWidgets('each grab keys what it says, shown while the hand moves, one '
      'undo', (tester) async {
    final canvas = await _Canvas.shown(tester);
    final s = canvas.session;
    await canvas.pressDraw();
    await canvas.drag(at(600, 400), at(1400, 1000));
    final size = maskSizeAt(canvas.effect, 0);
    s.selectFrameIndex(3);
    await tester.pump();
    final before = s.layerById(canvas.row)!;

    Set<String> keyedAt3() => {
      for (final id in [
        maskCenterId,
        maskWidthId,
        maskHeightId,
        maskRotationId,
        maskPathId,
      ])
        if (canvas.effect.laneTrack(id)!.keys.containsKey(3)) id,
    };

    final scale = (canvas.box!.scale! as RowBoxTwoScales).landing;
    scale.changed(at(500, size.height));
    final shown = laneEditInFlight(s.dragPreview.value)?.row;
    expect(maskSizeAt(shown!.effects.single, 3).width, 500);
    expect(s.layerById(canvas.row), before, reason: 'a drag writes nothing');
    scale.committed(at(500, size.height));
    expect(keyedAt3(), {maskWidthId}, reason: 'an edge keys its one way');
    s.undo();
    expect(s.layerById(canvas.row), before);
    await tester.pump();

    (canvas.box!.scale! as RowBoxTwoScales).landing.committed(
      at(-500, size.height * 2),
    );
    expect(keyedAt3(), {maskWidthId, maskHeightId});
    expect(maskSizeAt(canvas.effect, 3).width, 500, reason: 'never below none');
    s.undo();
    await tester.pump();

    canvas.box!.move!.committed(at(1100, 800));
    expect(keyedAt3(), {maskCenterId});
    await tester.pump();
    expectAt(canvas.box!.pose.center, at(1100, 800));
    expectAt(canvas.box!.crosses.single.at, at(1100, 800));
    s.undo();
    await tester.pump();

    canvas.box!.turn!.committed(540);
    expect(keyedAt3(), {maskRotationId});
    expect(
      canvas.effect.parameterOf(maskRotationId).track.keyAt(3)!.value,
      540,
      reason: 'round and round, as a row turns',
    );
    s.undo();
    await canvas.wrapUp();
  });

  testWidgets('on the V row the shape is drawn on the canvas of the cut it '
      'shows, and held there as a row\'s own is — on the track\'s frames', (
    tester,
  ) async {
    final canvas = await _Canvas.shown(tester);
    final s = canvas.session;
    s.cutVerbs.createCut();
    s.selectFrameIndex(1);
    await tester.pump();
    final global = s.activeCutGlobalStartFrame + 1;
    expect(global, greaterThan(1), reason: '⛔premise: the second cut');
    final track = s.repository.requireProject().tracks.first.id;
    final carrier = trackTransformLaneCarrierId(track);
    s.effectsAndFx.addEffectToTrack(track, EffectKind.mask);
    Layer vRow() => s.laneVerbs.laneVerbLayerFor(carrier)!;
    final mask = vRow().effects.single;
    sessionLaneEditCallbacks(
      s,
      frameIsGlobal: true,
      transformOptions: null,
    ).command!.toggle(
      vRow(),
      effectPropertyLanes(vRow().effects, isExpanded: (_) => true)
          .singleWhere((lane) => lane.laneId == effectLaneId(mask.id, maskDrawId)),
    );
    await tester.pump();
    expect(canvas.selecting!.tool, CanvasSelectionTool.drawMask);

    await canvas.drag(at(600, 400), at(1400, 1000));

    CanvasPoint centre() => vRow()
        .effects
        .single
        .points[maskCenterId]!
        .position
        .keyAt(global)!
        .value;
    expect(vRow().effects.single.drawn, MaskShape.rect);
    expectAt(centre(), at(1000, 700), within: 2);
    expect(
      [
        for (final cut in s.activeTrack.cuts)
          for (final layer in cut.layers)
            if (layer.id == canvas.row) layer.effects.single.drawn,
      ],
      [null],
      reason: "the row's own is not drawn",
    );
    // ↩️It had no box: a lane of no row of the cut was asked of none.
    expectAt(canvas.box!.pose.center, centre());
    canvas.box!.move!.committed(at(1100, 800));
    await tester.pump();
    expectAt(centre(), at(1100, 800));
    expectAt(canvas.box!.pose.center, at(1100, 800));
    await canvas.wrapUp();
  });

  testWidgets('a corner of a polygon is carried alone', (tester) async {
    final canvas = await _Canvas.shown(tester);
    canvas.pickShape(MaskShape.polygon);
    await canvas.pressDraw();
    final corners = [at(600, 400), at(1400, 500), at(900, 1000)];
    for (final corner in [...corners, corners.first]) {
      await tester.tapAt(canvas.onScreen(corner));
      await tester.pump();
    }
    final before = canvas.box!.points;
    before[1].landing.committed(at(1600, 300));
    await tester.pump();
    final after = canvas.box!.points;
    expectAt(after[1].at, at(1600, 300), within: 1e-6);
    expectAt(after[0].at, before[0].at, within: 1e-6);
    expectAt(after[2].at, before[2].at, within: 1e-6);
    expectAt(canvas.box!.corners[1], at(1600, 300), within: 1e-6);
    canvas.session.undo();
    await canvas.wrapUp();
  });

  testWidgets('drawn again as the other sort of shape, it starts over; as '
      'the same, it is a key beside the first', (tester) async {
    final canvas = await _Canvas.shown(tester);
    final s = canvas.session;
    await canvas.pressDraw();
    await canvas.drag(at(600, 400), at(1400, 1000));
    s.selectFrameIndex(5);
    await canvas.pressDraw();
    await canvas.drag(at(800, 500), at(1200, 900));
    expect(
      canvas.effect.parameterOf(maskWidthId).track.keys.keys,
      {0, 5},
      reason: 'a rectangle, then a rectangle: it walks between them',
    );
    canvas.pickShape(MaskShape.regularPolygon, frame: 5);
    await canvas.pressDraw();
    await canvas.drag(at(800, 500), at(1200, 900));
    expect(canvas.effect.drawn, MaskShape.regularPolygon);
    expect(canvas.effect.parameterOf(maskWidthId).track.keys.keys, {5});
    expect(canvas.effect.handDrawn[maskPathId]!.keys.keys, {5});
    await canvas.wrapUp();
  });
}
