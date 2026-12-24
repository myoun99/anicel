import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/camera_work_marks.dart' show CameraPathLook;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/camera_projection_matrix.dart'
    show shotPlacement;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/camera/camera_path_overlay.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/row_transform_box.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/camera_path_drawn.dart';

/// I-89-Q9 — a layer's position walks a path on the canvas by the camera's
/// code (유저 2026-10-12: 「같은 코드로 레이어 위치 레인에도」): drawn
/// standing on its position lane, where the box that moves its keys is,
/// laid where the layer's position shows — through its folders, or an SE
/// row's shot — and its curved keys' handles worked there, one undo each.
/// Its anchor point's path by the same code, standing on that lane, laid
/// on its picture as it stands now (anchor-walks-a-path-Q1 A). Standing on
/// the transform's header, both (every-path-is-bent-where-its-key-stands,
/// 유저 2026-12-20: 「머리줄엔 조작가능한게 전부 나오니까」) — shown as the
/// fx's settings say, and not the camera's.
void main() {
  void reset() {
    CameraPathSettings.settings.value = const CameraPathSettings();
    CameraPathSettings.ofFx.value = const CameraPathSettings();
  }

  setUp(reset);
  tearDown(reset);

  const folder = LayerId('lp-folder');
  const row = LayerId('lp-row');
  const cel = FrameId('lp-cel');
  final centre = CanvasPoint(
    x: defaultCutCanvasSize.width / 2,
    y: defaultCutCanvasSize.height / 2,
  );

  /// The row's position: 200 right at frame 5, then 150 down at 10 —
  /// smooth at 5 alone.
  final a = centre;
  final b = CanvasPoint(x: centre.x + 200, y: centre.y);
  final c = CanvasPoint(x: centre.x + 200, y: centre.y + 150);

  /// The row in a folder standing at [folderPose], its transform [track]
  /// (the position above by default), standing on its lane [lane].
  EditorSessionManager sessionIn(
    TransformPose folderPose, {
    TransformTrack? track,
    String lane = 'position',
  }) {
    final project = Project(
      id: const ProjectId('lp-project'),
      name: 'Path',
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(
          id: const TrackId('lp-track'),
          name: 'Video Track',
          cuts: [
            Cut(
              id: const CutId('lp-cut'),
              name: 'lp-cut',
              duration: defaultCutDuration,
              canvasSize: defaultCutCanvasSize,
              layers: [
                Layer(
                  id: row,
                  name: 'A',
                  folderId: folder,
                  frames: [
                    Frame(id: cel, name: 'c', duration: 1),
                  ],
                  timeline: const {
                    0: TimelineExposure.drawing(cel, length: 12),
                  },
                  transformTrack:
                      track ??
                      TransformTrack.empty().copyWith(
                        position: PropertyTrack<CanvasPoint>()
                            .withKey(0, a)
                            .withKey(5, b, path: KeyPath.auto)
                            .withKey(10, c),
                      ),
                ),
                createFolderLayer(id: folder, name: 'F').copyWith(
                  transformTrack: TransformTrack(keyframes: {0: folderPose}),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    final s = EditorSessionManager(initialProject: project);
    s.selectLayer(row);
    s.selectFrameIndex(0);
    s.standOnRow(LaneRowAddress(row, lane));
    return s;
  }

  Future<void> pumpArea(WidgetTester tester, EditorSessionManager s) async {
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(true);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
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
  }

  /// The warmer's debounced timers cannot be cancelled by a dispose.
  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  Finder path() => find.byType(CameraPathOverlay);

  CameraPathOverlay overlay(WidgetTester tester) =>
      tester.widget<CameraPathOverlay>(path());

  RowTransformBox box(WidgetTester tester) =>
      tester.widget<RowTransformBox>(find.byType(RowTransformBox));

  /// Where the keys' crosses stand on the screen: the middle of each arm a
  /// key's cross reaches with, two a key.
  List<Offset> keyCrosses(WidgetTester tester) => [
    for (final mark in cameraPathDrawn(tester).marks)
      if (mark is SheetStroke &&
          !mark.closed &&
          mark.points.length == 2 &&
          ((mark.points[1] - mark.points[0]).distance -
                      2 * CameraPathOverlay.sizes.crossArm)
                  .abs() <
              1e-6)
        (mark.points[0] + mark.points[1]) / 2,
  ];

  void expectNear(CanvasPoint actual, CanvasPoint expected, String what) {
    expect(actual.x, closeTo(expected.x, 1e-6), reason: '$what x');
    expect(actual.y, closeTo(expected.y, 1e-6), reason: '$what y');
  }

  /// [bent], a joined pair (I-89 ②): its handle ahead reaching [ahead],
  /// the one behind as long as [behind].
  void expectJoined(
    KeyPath bent,
    ({double x, double y}) ahead,
    double behind,
    String what,
  ) {
    expect(bent, isA<JoinedPath>(), reason: what);
    final joined = bent as JoinedPath;
    final way = math.atan2(ahead.y, ahead.x) * 180 / math.pi;
    expect(joined.degrees, closeTo(way, 1e-6), reason: '$what: way');
    expect(
      joined.ahead,
      closeTo(math.sqrt(ahead.x * ahead.x + ahead.y * ahead.y), 1e-6),
      reason: '$what: ahead',
    );
    expect(joined.behind, closeTo(behind, 1e-6), reason: '$what: behind');
  }

  KeyPath pathAt5(EditorSessionManager s) => s.requireActiveCut.layers
      .byId(row)!
      .transformTrack
      .position
      .keyAt(5)!
      .path;

  testWidgets('standing on a layer\'s position lane the canvas draws the '
      'path its position walks, a point at each key — standing anywhere '
      'else, and with the path off, none', (tester) async {
    final s = sessionIn(TransformPose(center: centre));
    addTearDown(s.dispose);
    await pumpArea(tester, s);

    expect(path(), findsOneWidget);
    expect(overlay(tester).standing, isTrue, reason: 'drawn in time');
    expect([for (final key in overlay(tester).path.keys) key.corners], [
      [Offset(a.x, a.y)],
      [Offset(b.x, b.y)],
      [Offset(c.x, c.y)],
    ]);
    expect(box(tester).tangents, hasLength(1), reason: 'the key at 5\'s');
    expect(
      cameraPathDrawn(tester).centreTrail,
      isEmpty,
      reason: 'a point\'s one trail is its middle\'s — the camera\'s line '
          'is not drawn twice',
    );
    // 🗣️F-368 (유저 2026-10-16): 「공간이든 공간+시간이든 공간이라는
    // 정보로서」 — its handles in space as in space and time.
    CameraPathSettings.ofFx.value = const CameraPathSettings(
      show: CameraPathShow.space,
    );
    await tester.pump();
    expect(box(tester).tangents, hasLength(1), reason: 'in space too');
    reset();
    await tester.pump();

    // 🗣️「그건 카메라행이니까 카메라 행 전용버튼이야」 — the camera's path
    // switched off leaves the row's.
    CameraPathSettings.settings.value = const CameraPathSettings(
      show: CameraPathShow.off,
    );
    await tester.pump();
    expect(path(), findsOneWidget, reason: 'the camera\'s setting is its own');
    expect(box(tester).tangents, hasLength(1));
    reset();
    await tester.pump();

    for (final elsewhere in [
      const LaneRowAddress(row, 'scale'),
      const LayerRowAddress(row),
      const LayerRowAddress(folder),
    ]) {
      s.standOnRow(elsewhere);
      await tester.pump();
      expect(path(), findsNothing, reason: '$elsewhere');
    }
    s.standOnRow(const LaneRowAddress(row, 'scale'));
    await tester.pump();
    expect(
      box(tester).tangents,
      isEmpty,
      reason: 'the scale\'s box wears no handle of the path',
    );

    s.standOnRow(const LaneRowAddress(row, 'position'));
    await tester.pump();
    expect(path(), findsOneWidget, reason: '⛔전제');
    CameraPathSettings.ofFx.value = const CameraPathSettings(
      show: CameraPathShow.off,
    );
    await tester.pump();
    expect(path(), findsNothing);

    await drain(tester);
  });

  testWidgets('in a folder it stands where the folder shows the layer\'s '
      'position, and a curved key\'s handle carried there bends the key '
      'through the folder — one undo', (tester) async {
    // Twice as large about the canvas's centre.
    final s = sessionIn(TransformPose.uniform(center: centre, zoom: 2));
    addTearDown(s.dispose);
    await pumpArea(tester, s);
    CanvasPoint shown(double dx, double dy) =>
        CanvasPoint(x: centre.x + 2 * dx, y: centre.y + 2 * dy);

    final view = overlay(tester).viewport;
    final crosses = keyCrosses(tester);
    expect(crosses, hasLength(6), reason: '⛔전제: two arms a key');
    for (final (index, (dx, dy)) in [(0.0, 0.0), (200.0, 0.0), (200.0, 150.0)]
        .indexed) {
      final at = view.canvasToViewportOffset(shown(dx, dy));
      for (final arm in [crosses[2 * index], crosses[2 * index + 1]]) {
        expect(arm.dx, closeTo(at.dx, 1e-6), reason: 'key $index');
        expect(arm.dy, closeTo(at.dy, 1e-6), reason: 'key $index');
      }
    }

    // Smooth at 5 through its neighbours, (200, 150) apart: its handle a
    // third of the way to 10 ahead, of the way to 0 behind.
    final handle = box(tester).tangents.single;
    expectNear(handle.ahead!.at, shown(200 + 40, 30), 'ahead');
    expectNear(handle.behind!.at, shown(200 - 160 / 3, -40), 'behind');

    final trailBefore = overlay(tester).path.cornerTrailsBetween(0, 10);
    handle.ahead!.landing.committed(shown(250, 50));
    await tester.pump();
    expect(
      overlay(tester).path.cornerTrailsBetween(0, 10),
      isNot(trailBefore),
      reason: 'the path follows the bend',
    );
    expectJoined(pathAt5(s), (x: 50, y: 50), 200 / 3, 'in the folder');

    s.undo();
    await tester.pump();
    expect(pathAt5(s), KeyPath.auto, reason: 'one undo');

    await drain(tester);
  });

  testWidgets('standing on its anchor point\'s lane the canvas draws the '
      'path the anchor walks, laid on the picture as it stands now — and a '
      'curved key\'s handle carried there bends the anchor\'s key, one '
      'undo', (tester) async {
    // Twice as large about where its anchor stands at 0: the canvas's
    // centre, where its position stands too.
    TransformTrack rowTrack(EditorSessionManager s) =>
        s.requireActiveCut.layers.byId(row)!.transformTrack;
    final s = sessionIn(
      TransformPose(center: centre),
      track: TransformTrack.empty().copyWith(
        anchorPoint: PropertyTrack<CanvasPoint>()
            .withKey(0, a)
            .withKey(5, b, path: KeyPath.auto)
            .withKey(10, c),
        scale: PropertyTrack<CanvasPoint>().withKey(0, CanvasPoint(x: 2, y: 2)),
      ),
      lane: 'anchor-point',
    );
    addTearDown(s.dispose);
    await pumpArea(tester, s);
    CanvasPoint shown(double dx, double dy) =>
        CanvasPoint(x: centre.x + 2 * dx, y: centre.y + 2 * dy);

    expect(path(), findsOneWidget);
    final view = overlay(tester).viewport;
    final crosses = keyCrosses(tester);
    expect(crosses, hasLength(6), reason: '⛔전제: two arms a key');
    for (final (index, (dx, dy)) in [(0.0, 0.0), (200.0, 0.0), (200.0, 150.0)]
        .indexed) {
      final at = view.canvasToViewportOffset(shown(dx, dy));
      for (final arm in [crosses[2 * index], crosses[2 * index + 1]]) {
        expect(arm.dx, closeTo(at.dx, 1e-6), reason: 'key $index');
        expect(arm.dy, closeTo(at.dy, 1e-6), reason: 'key $index');
      }
    }

    final handle = box(tester).tangents.single;
    expectNear(handle.ahead!.at, shown(200 + 40, 30), 'ahead');
    handle.ahead!.landing.committed(shown(250, 50));
    await tester.pump();
    expectJoined(
      rowTrack(s).anchorPoint.keyAt(5)!.path,
      (x: 50, y: 50),
      200 / 3,
      'on the picture',
    );
    expect(rowTrack(s).position.keys, isEmpty, reason: 'the anchor\'s key');

    s.undo();
    await tester.pump();
    expect(
      rowTrack(s).anchorPoint.keyAt(5)!.path,
      KeyPath.auto,
      reason: 'one undo',
    );

    s.standOnRow(const LaneRowAddress(row, 'position'));
    await tester.pump();
    expect(path(), findsNothing, reason: 'a position keyed nowhere');

    await drain(tester);
  });

  testWidgets('🎯standing on the transform\'s header the canvas draws both '
      'paths, its anchor\'s and its position\'s, and each one\'s handle '
      'bends its own key', (tester) async {
    PropertyTrack<CanvasPoint> walked() => PropertyTrack<CanvasPoint>()
        .withKey(0, a)
        .withKey(5, b, path: KeyPath.auto)
        .withKey(10, c);
    final s = sessionIn(
      TransformPose(center: centre),
      track: TransformTrack.empty().copyWith(
        position: walked(),
        anchorPoint: walked(),
      ),
      lane: transformGroupHeaderLane.laneId,
    );
    addTearDown(s.dispose);
    TransformTrack rowTrack() =>
        s.requireActiveCut.layers.byId(row)!.transformTrack;
    await pumpArea(tester, s);

    List<CameraPathOverlay> shown() =>
        tester.widgetList<CameraPathOverlay>(path()).toList();
    expect(
      [for (final each in shown()) each.key],
      const [ValueKey<String>('position'), ValueKey<String>('anchor-point')],
    );
    final looks = [CameraPathLook.own, CameraPathLook.anchor];
    expect([for (final each in shown()) each.look], looks);
    for (final (index, each) in shown().indexed) {
      final strokes = each.marks.whereType<SheetStroke>();
      expect(
        {for (final look in looks) look.tickAheadArgb}.intersection({
          for (final stroke in strokes) stroke.argb,
        }),
        {looks[index].tickAheadArgb},
        reason: 'the frames ahead, in its own colour',
      );
      expect(
        strokes.where((stroke) => stroke.closed),
        hasLength(looks[index].ringed ? 3 : 0),
        reason: 'a ring a key of the anchor\'s',
      );
    }
    // Both set out from one point: the anchor's name for its first key
    // stands across the cross from the position's, not beside it.
    final [first, across] = [
      for (final each in shown())
        each.marks
            .whereType<SheetWords>()
            .firstWhere((words) => words.text == '1f')
            .slot,
    ];
    expect(across.right, lessThan(first.left));
    expect(across.bottom, lessThan(first.top));
    // A step of the playhead keeps both: a path read again at every step
    // is drawn again at every step.
    final kept = [for (final each in shown()) each.path];
    s.selectFrameIndex(1);
    await tester.pump();
    for (final (index, each) in shown().indexed) {
      expect(each.playhead, 1);
      expect(each.path, same(kept[index]));
    }
    // The anchor stands on the position at every frame, so its path meets
    // that one's where the playhead stands: that frame's two words never
    // cover each other, however near the keys' own stand.
    for (var frame = 1; frame < 10; frame += 1) {
      s.selectFrameIndex(frame);
      await tester.pump();
      final [firstNow, acrossNow] = [
        for (final each in shown())
          each.marks
              .whereType<SheetWords>()
              .singleWhere((words) => words.text == '${frame + 1}f')
              .slot,
      ];
      expect(
        acrossNow.overlaps(firstNow),
        isFalse,
        reason: '${frame + 1}f: $firstNow and $acrossNow',
      );
    }
    s.selectFrameIndex(0);
    await tester.pump();
    expect(box(tester).crosses, hasLength(1), reason: 'the header\'s box');
    expect(box(tester).tangents, hasLength(2), reason: 'a handle a path');
    // At frame 0 the anchor stands on the position: each path lies where
    // its values do.
    for (final each in box(tester).tangents) {
      expectNear(each.at, b, 'the key at 5');
    }

    final bent = CanvasPoint(x: b.x + 50, y: b.y + 50);
    box(tester).tangents[0].ahead!.landing.committed(bent);
    await tester.pump();
    expectJoined(pathAt5(s), (x: 50, y: 50), 200 / 3, 'the position\'s');
    expect(rowTrack().anchorPoint.keyAt(5)!.path, KeyPath.auto);
    s.undo();
    await tester.pump();

    box(tester).tangents[1].ahead!.landing.committed(bent);
    await tester.pump();
    expectJoined(
      rowTrack().anchorPoint.keyAt(5)!.path,
      (x: 50, y: 50),
      200 / 3,
      'the anchor\'s',
    );
    expect(pathAt5(s), KeyPath.auto, reason: 'the position\'s left alone');
    s.undo();

    // One lane shows its own alone.
    for (final lane in ['anchor-point', 'position']) {
      s.standOnRow(LaneRowAddress(row, lane));
      await tester.pump();
      expect([for (final each in shown()) each.key], [ValueKey<String>(lane)]);
      expect(box(tester).tangents, hasLength(1));
    }

    await drain(tester);
  });

  testWidgets('an anchor keyed nowhere walks no path: the header shows the '
      'position\'s alone — and, the transform switched off, none', (
    tester,
  ) async {
    final s = sessionIn(
      TransformPose(center: centre),
      lane: transformGroupHeaderLane.laneId,
    );
    addTearDown(s.dispose);
    await pumpArea(tester, s);
    expect(overlay(tester).key, const ValueKey<String>('position'));
    expect(box(tester).tangents, hasLength(1));

    s.effectsAndFx.toggleLayerTransformFx(row);
    await tester.pump();
    expect(path(), findsNothing);

    await drain(tester);
  });

  // 🐛card a-burn-ins-path-counts-its-keys-from-the-cut (검증 2026-12-24): a
  // track's row stands on both panels under one address.
  testWidgets('an SE row\'s keys are called by the frames of the ruler over '
      'the row stood on: the cut\'s on the timeline, the film\'s on the '
      'storyboard', (tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.cutVerbs.createCut();
    final start = s.activeCutGlobalStartFrame;
    expect(start, greaterThan(0), reason: '⛔premise');
    final se = s.activeTrack.seLayers.first.id;
    s.selectLayer(se);
    for (final (frame, value) in [(0, '100, 100'), (5, '300, 100')]) {
      s.laneVerbs.setLaneValueAt(
        se,
        'position',
        frame,
        value,
        frameIsGlobal: false,
        scaleLinked: false,
        description: 'Set Position',
      );
    }
    final lane = LaneRowAddress(se, 'position');
    s.standOnRow(lane, panel: WorkingPanel.timeline);
    await pumpArea(tester, s);
    List<String> called() => [
      for (final mark in cameraPathDrawn(tester).marks)
        if (mark is SheetWords) mark.text,
    ];
    expect(called(), containsAll(['1f', '6f']));

    s.standOnRow(lane, panel: WorkingPanel.storyboard);
    await tester.pump();
    expect(called(), containsAll(['${start + 1}f', '${start + 6}f']));
    expect(called(), isNot(contains('1f')));

    s.standOnRow(lane, panel: WorkingPanel.timeline);
    await tester.pump();
    expect(called(), containsAll(['1f', '6f']));
    await drain(tester);
  });

  testWidgets('an SE row\'s stands where its shot lies on the canvas, its '
      'keys on the cut\'s frames though the row keys the track\'s', (
    tester,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.cutVerbs.createCut();
    expect(s.activeCutGlobalStartFrame, greaterThan(0), reason: '⛔전제');
    final se = s.activeTrack.seLayers.first.id;
    s.selectLayer(se);
    for (final (frame, (dx, dy)) in [
      (0, (0, 0)),
      (5, (200, 0)),
      (10, (200, 150)),
    ]) {
      s.laneVerbs.setLaneValueAt(
        se,
        'position',
        frame,
        '${100 + dx}, ${100 + dy}',
        frameIsGlobal: false,
        scaleLinked: false,
        description: 'Set Position',
      );
    }
    final cut = s.requireActiveCut;
    final panned = CameraPose(
      center: CanvasPoint(
        x: cut.canvasSize.width / 2 + 300,
        y: cut.canvasSize.height / 2,
      ),
    );
    s.cutCommandCoordinator.setCutCameraKeyframe(
      cutId: cut.id,
      frameIndex: 0,
      pose: panned,
    );
    s.selectFrameIndex(0);
    s.standOnRow(LaneRowAddress(se, 'position'));
    await pumpArea(tester, s);

    expect(path(), findsOneWidget);
    expect([for (final key in overlay(tester).path.keys) key.frameIndex], [
      0,
      5,
      10,
    ]);
    final shot = shotPlacement(panned, s.camera.cameraFrameSize);
    final view = overlay(tester).viewport;
    final at = view.canvasToViewportOffset(
      shot.apply(CanvasPoint(x: 300, y: 100)),
    );
    final crosses = keyCrosses(tester);
    expect(crosses[2].dx, closeTo(at.dx, 1e-6), reason: 'the key at 5');
    expect(crosses[2].dy, closeTo(at.dy, 1e-6));

    // Kept to six frames either side of the playhead — the cut's frames,
    // where the keys at 0 and 5 stand.
    CameraPathSettings.ofFx.value = const CameraPathSettings(
      range: CameraPathRange.aroundPlayhead,
      around: 6,
    );
    await tester.pump();
    expect(box(tester).tangents, hasLength(2));
    // And back from it: four either side of 10 keep the key at 10 alone,
    // the cut's 0 and 5 before its 6.
    s.selectFrameIndex(10);
    CameraPathSettings.ofFx.value = const CameraPathSettings(
      range: CameraPathRange.aroundPlayhead,
      around: 4,
    );
    await tester.pump();
    expect(box(tester).tangents, hasLength(1));
    s.selectFrameIndex(0);
    reset();
    await tester.pump();

    // Every key smooth as it was typed (I-89-Q10 B): the end keys' handles
    // stand on them, the one at 5 a third of the way to 10 ahead.
    final handles = box(tester).tangents;
    expect(handles, hasLength(3), reason: '⛔전제');
    expectNear(
      handles[1].ahead!.at,
      shot.apply(CanvasPoint(x: 300 + 40, y: 100 + 30)),
      'in the shot',
    );
    handles[1].ahead!.landing.committed(
      shot.apply(CanvasPoint(x: 300 + 50, y: 100 + 50)),
    );
    await tester.pump();
    final written = s.activeTrack.seLayers.first.transformTrack.position
        .keyAt(s.activeCutGlobalStartFrame + 5)!
        .path;
    expectJoined(
      written,
      (x: 50, y: 50),
      200 / 3,
      'on the track\'s frame, back through the shot',
    );

    await drain(tester);
  });
}
