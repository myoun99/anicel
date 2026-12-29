import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/key_mark.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart' show offsetAlong;
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineDrawingStartColor;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart'
    show TimelineGridMetrics;
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart'
    show TimelineLaneKeyMarker, timelineLaneUnionKeyMarkerSize;
import 'package:anicel/src/ui/timeline/lane_span_keys_shift.dart';
import 'package:anicel/src/ui/timeline/scale_lane_form.dart';
import 'package:anicel/src/ui/timeline/transform_lane_editing.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerLaneValueSlotWidth;
import 'package:anicel/src/ui/widgets/drag_value_label.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/instant_tap_region.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge;
import 'package:anicel/src/ui/timeline/timeline_zoom_limits.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart';

import '../../helpers/a_hand_held.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/drawn_shapes.dart';
import '../../helpers/scrollable_of.dart';
import '../../helpers/shared_pill.dart';
import 'timeline_cell_probe.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

/// A straight key that holds from there on — AE's Toggle Hold Keyframe.
const _heldOut = SidesKeyMark(
  incoming: KeySideKind.linear,
  outgoing: KeySideKind.hold,
);

const _cameraLayerId = LayerId('lane-cam-layer');
const _laneToggleName = 'timeline-lane-toggle-lane-cam-layer';

Project _project({CutCamera? camera}) {
  return Project(
    id: const ProjectId('lanes-project'),
    name: 'Lanes Project',
    createdAt: DateTime.utc(2026, 7, 7),
    tracks: [
      Track(
        id: const TrackId('lanes-track'),
        name: 'Video Track',
        cuts: [
          Cut(
            id: const CutId('lanes-cut'),
            name: 'Lanes Cut',
            duration: 12,
            canvasSize: const CanvasSize(width: 1280, height: 720),
            camera: camera ?? CutCamera.empty(),
            layers: [
              Layer(
                id: const LayerId('lane-draw-layer'),
                name: 'Drawing',
                frames: const [],
              ),
              Layer(
                id: _cameraLayerId,
                name: 'Camera',
                kind: LayerKind.camera,
                frames: const [],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

CameraPose _pose(double x) => CameraPose(
  center: CanvasPoint(x: x, y: x),
  scale: 1.5,
);

/// The timeline tab alone ([pumpTimelineHost]), as [_pumpApp]'s window lays
/// it — the lanes are the panel's.
Future<EditorSessionManager> _pump(WidgetTester tester, Project project) =>
    pumpTimelineHost(
      tester,
      project,
      surface: const Size(843, 610),
      sharedPill: true,
    );

/// The app, its dock pulled up for room — where the app's own buttons and
/// tools answer.
Future<void> _pumpApp(WidgetTester tester, Project project) async {
  // The AE 'Transform' group header (+ anchor/opacity lanes on drawing
  // layers) deepens the twirl-down; a wide surface and a taller bottom
  // dock (splitter drag, like a user would) keep every lane row on screen.
  //
  // R10 R6: the drag went from -300 to -520. The old figure was calibrated
  // against a 112px x-sheet header; the sheet's header is the whole rail
  // stood up now, so a dock that used to leave several frame rows left
  // barely one — and a marker at the clip edge cannot be dragged.
  // ⚠️결정 8 (2026-08-22): a drag may open the bottom dock to HALF the
  // window and no further, so the window has to be twice what these rows
  // need. It used to lean on a ceiling of "everything but the canvas's
  // floor", which let this drag reach 1074 of 1200 — 89% of the screen.
  // 1280 → 1360 wide (tool-settings-panel-tidy, 2026-10-10): the rail took
  // 76 for its lane values' hands, which the frames beside it gave up — a
  // key dragged two frames right then reached the edge that scrolls.
  await tester.binding.setSurfaceSize(const Size(1360, 2200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(home: HomePage(initialProject: project)));
  await tester.pumpAndSettle();
  await openSharedPill(tester);
  await tester.drag(
    find.byKey(const ValueKey<String>('dock-resize-bottom')),
    const Offset(0, -520),
  );
  await tester.pumpAndSettle();
}

Finder _laneLabel(String laneId) =>
    find.byKey(ValueKey<String>('timeline-lane-label-lane-cam-layer-$laneId'));

/// Twirls a layer's Transform GROUP open (R4: default collapsed — member
/// lanes only render after the group header toggle) — [group], which on an
/// S row is its name tag, whose members the transform's lanes are
/// (audio-fx-grows-like-the-pros-Q3 · Q4). No-op while the header is absent
/// (layer twirl-down closed).
Future<void> _expandTransformGroup(
  WidgetTester tester,
  String layerId, {
  String keyPrefix = 'timeline',
  String group = 'transform-group',
}) async {
  final toggle = find.named(
    '$keyPrefix-lane-group-toggle-$layerId-$group',
  );
  if (toggle.evaluate().isEmpty) {
    return;
  }
  await tester.ensureVisible(toggle);
  await tester.pumpAndSettle();
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

/// A scrub of [cell] by [dx] as a hand makes one: past the slop a
/// number box waits out before its number moves (`DragValueLabel`),
/// then the travel.
Future<void> _scrubBy(
  WidgetTester tester,
  Finder cell,
  double dx, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
  Axis along = Axis.horizontal,
}) async {
  // From the first pixel, whatever the pointer: the box has no tap to
  // keep apart from a drag (tool-settings-panel-tidy, 2026-10-10).
  final gesture = await tester.startGesture(
    tester.getCenter(cell),
    kind: kind,
  );
  await gesture.moveBy(offsetAlong(along, along: dx, across: 0));
  await tester.pump();
  await gesture.up();
}

Finder _laneKey(String laneId, int frame) => find.byKey(
  ValueKey<String>('timeline-lane-key-lane-cam-layer-$laneId-$frame'),
);

void main() {
  group('buildTimelineDisplayRows', () {
    test('interleaves lane rows under expanded layers only', () {
      final drawing = Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: const [],
      );
      final camera = Layer(
        id: const LayerId('cam'),
        name: 'Cam',
        kind: LayerKind.camera,
        frames: const [],
      );
      const lane = PropertyLaneRow(
        laneId: 'position',
        label: 'Position',
        keyMarks: {1: KeyMark.linear},
      );

      final collapsed = buildTimelineDisplayRows(
        layers: [drawing, camera],
        expandedLayerIds: const {},
        lanesForLayer: (layer) =>
            layer.kind == LayerKind.camera ? const [lane] : const [],
      );
      expect(collapsed.length, 2);
      expect(collapsed.every((row) => !row.isLane), isTrue);

      final expanded = buildTimelineDisplayRows(
        layers: [drawing, camera],
        expandedLayerIds: {const LayerId('cam')},
        lanesForLayer: (layer) =>
            layer.kind == LayerKind.camera ? const [lane] : const [],
      );
      expect(expanded.length, 3);
      expect(expanded[2].isLane, isTrue);
      expect(expanded[2].layer.id, const LayerId('cam'));
      // Lane rows keep their layer's index so section dividers stay put.
      expect(expanded[2].layerIndex, 1);
    });

    // F-249 (유저 2026-10-01): 「기준레이어 fx펼치면 기준레이어 밑에 fx행오도록」
    // — ↩️R26 #36 had held them past the whole attach group.
    test('a base\'s lanes land right under the base, before its attach '
        'rows', () {
      final base = Layer(
        id: const LayerId('base'),
        name: 'B',
        frames: const [],
      );
      final attach1 = Layer(
        id: const LayerId('at1'),
        name: 'B+1',
        frames: const [],
        attachedToLayerId: const LayerId('base'),
      );
      final attach2 = Layer(
        id: const LayerId('at2'),
        name: 'B+2',
        frames: const [],
        attachedToLayerId: const LayerId('base'),
      );
      const lane = PropertyLaneRow(
        laneId: 'position',
        label: 'Position',
        keyMarks: {},
      );
      List<String> orderOf(List<Layer> layers, Set<LayerId> expanded) =>
          buildTimelineDisplayRows(
            layers: layers,
            expandedLayerIds: expanded,
            lanesForLayer: (layer) => const [lane],
          )
              .map(
                (row) => row.isLane
                    ? 'lane:${row.layer.id.value}'
                    : row.layer.id.value,
              )
              .toList();

      // Trailing attach rows: the base's lanes come first, right under it.
      expect(orderOf([base, attach1, attach2], {base.id}), [
        'base',
        'lane:base',
        'at1',
        'at2',
      ]);

      // Attach rows PRECEDING the base: the same answer — under the base.
      expect(orderOf([attach1, attach2, base], {base.id}), [
        'at1',
        'at2',
        'base',
        'lane:base',
      ]);

      // Every layer's lanes sit under its own row, a base's and an attach
      // layer's alike.
      expect(orderOf([base, attach1, attach2], {base.id, attach1.id}), [
        'base',
        'lane:base',
        'at1',
        'lane:at1',
        'at2',
      ]);
    });
  });

  group('transformPropertyLanes', () {
    test('exposes the AE transform group with keyed/hold frames', () {
      final track = TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>()
            .withKey(0, CanvasPoint(x: 0, y: 0))
            .withKey(
              6,
              CanvasPoint(x: 5, y: 5),
              outgoing: KeyExit.hold,
            ),
        rotation: PropertyTrack<double>().withKey(3, 90),
      );

      final lanes = transformPropertyLanes(
        track,
        scaleForm: const OneScale(),
      );

      // The AE structure: the 'Transform' GROUP HEADER leads its lanes
      // (Effects stack below on the same substrate later).
      expect(lanes.map((lane) => lane.laneId), [
        'transform-group',
        'position',
        'scale',
        'rotation',
      ]);
      expect(lanes.first.isGroupHeader, isTrue);
      expect(lanes.first.showsKeyNavigator, isFalse);
      expect(lanes[1].keyMarks, {0: KeyMark.linear, 6: _heldOut});
      expect(lanes[2].keyedFrames, isEmpty);
      expect(lanes[3].keyedFrames, {3});
    });

    test('includeAnchorAndOpacity adds the two layer-only lanes in AE '
        'order (Anchor Point first, Opacity last)', () {
      final track = TransformTrack.empty().copyWith(
        anchorPoint: PropertyTrack<CanvasPoint>().withKey(
          2,
          CanvasPoint(x: 10, y: 20),
        ),
        opacity: PropertyTrack<double>().withKey(5, 0.5),
      );

      final lanes = transformPropertyLanes(
        track,
        scaleForm: const TwoScales(),
        includeAnchorAndOpacity: true,
        anchorAt: (_) => CanvasPoint(x: 10, y: 20),
        opacityAt: (_) => 0.5,
      );

      expect(lanes.map((lane) => lane.laneId), [
        'transform-group',
        'anchor-point',
        'position',
        'scale',
        'rotation',
        'opacity',
      ]);
      expect(lanes[1].keyedFrames, {2});
      expect(lanes[1].valueLabel!(0), '10.00, 20.00');
      expect(lanes[5].keyedFrames, {5});
      expect(lanes[5].valueLabel!(0), '50.00%');
    });
  });

  group('camera property lanes in the timeline', () {
    testWidgets('twirl-down shows the AE transform lanes with key '
        'diamonds', (tester) async {
      await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 8: _pose(80)})),
      );

      // Collapsed by default: chevron present, lanes hidden.
      expect(find.named(_laneToggleName), findsOneWidget);
      expect(_laneLabel('position'), findsNothing);

      await tester.tap(find.named(_laneToggleName));
      await tester.pumpAndSettle();

      // ㉙ (유저 2026-08-12): the camera row has NO Transform group header —
      // it IS that group, and its own band already draws the members' key
      // union, so a header on top said the same noun twice. ONE twirl is the
      // whole way in here; every other kind still opens onto its header,
      // which `lane_row_standing_test` pins on the drawing row.
      expect(_laneLabel('transform-group'), findsNothing);

      // The whole AE Transform group, with no second twirl.
      expect(_laneLabel('position'), findsOneWidget);
      expect(_laneLabel('scale'), findsOneWidget);
      expect(_laneLabel('rotation'), findsOneWidget);
      // Pose keys write synchronized keys on all three lanes.
      for (final laneId in ['position', 'scale', 'rotation']) {
        expect(_laneKey(laneId, 0), findsOneWidget);
        expect(_laneKey(laneId, 8), findsOneWidget);
      }

      // EVERY key mark fills like the frame blocks (UI-R24 #9) — union
      // headers and member lanes alike; selection speaks through the
      // accent silhouette alone.
      expect(
        tester.renderObject(
          find.descendant(
            of: _laneKey('position', 0),
            matching: find.byType(CustomPaint),
          ),
        ),
        paintsShape(color: timelineDrawingStartColor),
      );

      // ㉙: no header to collapse here, so the ROW's twirl is the only fold —
      // and it takes every lane with it.
      await tester.tap(find.named(_laneToggleName));
      await tester.pumpAndSettle();
      expect(_laneLabel('position'), findsNothing);
      expect(_laneLabel('scale'), findsNothing);
      expect(_laneLabel('rotation'), findsNothing);
    });

    testWidgets('independently keyed properties diamond only their own '
        'lane', (tester) async {
      await _pump(
        tester,
        _project(
          camera: CutCamera.fromTrack(
            TransformTrack.empty().copyWith(
              position: PropertyTrack<CanvasPoint>().withKey(
                4,
                CanvasPoint(x: 1, y: 1),
                outgoing: KeyExit.hold,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.named(_laneToggleName));
      await tester.pumpAndSettle();
      await _expandTransformGroup(tester, 'lane-cam-layer');

      expect(_laneKey('position', 4), findsOneWidget);
      expect(_laneKey('scale', 4), findsNothing);
      expect(_laneKey('rotation', 4), findsNothing);
    });

    testWidgets('a lane group\'s twirl keeps the box its glyph had — the one '
        'twirl, as small as the header is', (tester) async {
      await _pump(tester, _project());
      final rowTwirl = find.named('timeline-lane-toggle-lane-draw-layer');
      await tester.ensureVisible(rowTwirl);
      await tester.pumpAndSettle();
      await tester.tap(rowTwirl);
      await tester.pumpAndSettle();

      final groupTwirl = find.named(
        'timeline-lane-group-toggle-lane-draw-layer-transform-group',
      );
      expect(groupTwirl, findsOneWidget, reason: 'fixture premise');
      expect(
        tester.getSize(groupTwirl),
        const Size(16, 16),
        reason: 'it was its 16px glyph alone before it was the one twirl',
      );
    });

    testWidgets('drawing layers twirl down the same Transform lanes onto '
        'their OWN track (L3), keyed and undone through the session', (
      tester,
    ) async {
      late ProjectRepository repository;
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            initialProject: _project(),
            onRepositoryCreated: (repo) => repository = repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openSharedPill(tester);
      await tester.drag(
        find.byKey(const ValueKey<String>('dock-resize-bottom')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();

      Layer drawLayer() => repository
          .requireProject()
          .tracks
          .single
          .cuts
          .single
          .layers
          .firstWhere((layer) => layer.id == const LayerId('lane-draw-layer'));

      // The drawing layer carries the twirl-down chevron now.
      final toggle = find.named('timeline-lane-toggle-lane-draw-layer');
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await _expandTransformGroup(tester, 'lane-draw-layer');
      expect(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-label-lane-draw-layer-position',
          ),
        ),
        findsOneWidget,
      );

      // The navigator diamond keys the layer's own track at the playhead
      // (freezing the identity pose) — one undo step.
      expect(drawLayer().transformTrack.isEmpty, isTrue);
      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-key-toggle-lane-draw-layer-position',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(drawLayer().transformTrack.position.keys.keys, {0});
      expect(
        drawLayer().transformTrack.position.keys[0]!.value.x,
        640,
        reason: 'identity pose = canvas center (1280/2)',
      );

      await tester.tap(find.byKey(const ValueKey<String>('undo-button')));
      await tester.pumpAndSettle();
      expect(drawLayer().transformTrack.isEmpty, isTrue);
    });

    // 🗣️`transform-fx-scale-x-y-Q1` (유저 2026-10-07): 「Scale 행에 사슬 버튼
    // — 변형 도구의 「배율 연동」과 한 스위치」. The app's half: the switch
    // the row's chain flips is the one the transform tool's settings show.
    testWidgets("🔗a layer's Scale row wears the chain, and it is the "
        "transform tool's own switch — the camera's one scale wears none", (
      tester,
    ) async {
      await _pumpApp(tester, _project());
      for (final twirl in const [
        'timeline-lane-toggle-lane-draw-layer',
        _laneToggleName,
      ]) {
        await tester.tap(find.named(twirl));
        await tester.pumpAndSettle();
      }
      await _expandTransformGroup(tester, 'lane-draw-layer');

      Finder draw(String cell) => find.byKey(
        ValueKey<String>('timeline-lane-$cell-lane-draw-layer-scale'),
      );
      final workspace = tester.widget<EditorWorkspace>(
        find.byType(EditorWorkspace),
      );
      final tool = workspace.transformOptions!;
      CanvasPoint? scaleKey() => workspace.session.requireActiveCut.layers
          .firstWhere((layer) => layer.id == const LayerId('lane-draw-layer'))
          .transformTrack
          .scale
          .keyAt(0)
          ?.value;

      /// Types [across] into the first of the Scale lane's two boxes and
      /// leaves the second as it is shown.
      Future<void> typeAcross(String across) async {
        await tester.tap(
          find.byKey(
            const ValueKey<String>(
              'timeline-lane-value-lane-draw-layer-scale-edit',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await openThePadsKeyboard(tester);
        expect(
          find.byKey(
            const ValueKey<String>(
              'timeline-lane-value-lane-draw-layer-scale-1',
            ),
          ),
          findsOneWidget,
          reason: 'two boxes: across, and down — the second as shown',
        );
        await tester.enterText(
          find.byKey(
            const ValueKey<String>(
              'timeline-lane-value-lane-draw-layer-scale-input',
            ),
          ),
          across,
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }

      expect(draw('value-link'), findsOneWidget);
      expect(
        find.byKey(
          const ValueKey<String>('timeline-lane-value-lane-cam-layer-scale'),
        ),
        findsOneWidget,
        reason: "LIVENESS — the camera's Scale row is on the rail",
      );
      expect(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-value-link-lane-cam-layer-scale',
          ),
        ),
        findsNothing,
        reason: 'one scale has nothing to link',
      );
      expect(tool.value.scaleLinked, isTrue);
      expect(tester.appIconButton(draw('value-link')).isSelected, isTrue);

      // Linked: one box typed, and the other follows it.
      await typeAcross('200');
      expect(scaleKey(), uniformScale(2));

      // The chain's press is the tool's switch…
      await tester.tap(draw('value-link'));
      await tester.pumpAndSettle();
      expect(tool.value.scaleLinked, isFalse);
      expect(tester.appIconButton(draw('value-link')).isSelected, isFalse);
      await typeAcross('100');
      expect(scaleKey(), CanvasPoint(x: 1, y: 2));

      // …and the tool's switch, flipped from its own side, is the chain's.
      tool.value = tool.value.copyWith(scaleLinked: true);
      await tester.pump();
      expect(tester.appIconButton(draw('value-link')).isSelected, isTrue);
      await typeAcross('300');
      expect(scaleKey(), CanvasPoint(x: 3, y: 6));
    });
  });

  // ⑤ unified lanes: truly EVERY kind twirls down the same Transform
  // group — SE rows (their transform moves the canvas dialogue) keep the
  // audio lane BELOW the transform lanes, instruction rows get the lanes
  // too (entrance parity).
  group('transform lanes on SE and instruction rows', () {
    const seLayerId = LayerId('lane-se-layer');
    const instructionLayerId = LayerId('lane-instr-layer');

    Project seInstructionProject() {
      return Project(
        id: const ProjectId('lanes-se-project'),
        name: 'Lanes SE Project',
        createdAt: DateTime.utc(2026, 7, 10),
        tracks: [
          Track(
            id: const TrackId('lanes-track'),
            name: 'Video Track',
            cuts: [
              Cut(
                id: const CutId('lanes-cut'),
                name: 'Lanes Cut',
                duration: 12,
                canvasSize: const CanvasSize(width: 1280, height: 720),
                layers: [
                  Layer(
                    id: const LayerId('lane-draw-layer'),
                    name: 'Drawing',
                    frames: const [],
                  ),
                  Layer(
                    id: seLayerId,
                    name: 'S1',
                    kind: LayerKind.se,
                    frames: const [],
                    audioClips: [
                      AudioClip(
                        filePath: 'hit.wav',
                        frameId: const FrameId('se-frame'),
                      ),
                    ],
                  ),
                  Layer(
                    id: instructionLayerId,
                    name: 'CAM 1',
                    kind: LayerKind.instruction,
                    frames: const [],
                  ),
                  Layer(
                    id: _cameraLayerId,
                    name: 'Camera',
                    kind: LayerKind.camera,
                    frames: const [],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
    }

    testWidgets('SE rows twirl down Transform lanes above the audio lane '
        'and key their own track', (tester) async {
      final s = await _pump(tester, seInstructionProject());

      Layer seLayer() => s.repository
          .requireProject()
          .tracks
          .single
          .cuts
          .single
          .layers
          .firstWhere((layer) => layer.id == seLayerId);

      await tester.tap(
        find.named('timeline-lane-toggle-lane-se-layer'),
      );
      await tester.pumpAndSettle();

      final groupHeader = find.byKey(
        const ValueKey<String>(
          'timeline-lane-label-lane-se-layer-name-tag-group',
        ),
      );
      final audioLabel = find.byKey(
        const ValueKey<String>(
          'timeline-lane-label-lane-se-layer-sound-group',
        ),
      );
      expect(groupHeader, findsOneWidget);
      expect(audioLabel, findsOneWidget);
      // R4 ordering: the sound leads the SE twirl-down (its 「오디오」 group,
      // I-140), its name tag BELOW it (collapsed by default) — the
      // transform's lanes its members (audio-fx-grows-like-the-pros-Q3 · Q4).
      expect(
        tester.getTopLeft(audioLabel).dy,
        lessThan(tester.getTopLeft(groupHeader).dy),
      );

      await _expandTransformGroup(
        tester,
        'lane-se-layer',
        group: 'name-tag-group',
      );
      final positionLabel = find.byKey(
        const ValueKey<String>('timeline-lane-label-lane-se-layer-position'),
      );
      expect(positionLabel, findsOneWidget);
      expect(
        tester.getTopLeft(audioLabel).dy,
        lessThan(tester.getTopLeft(positionLabel).dy),
      );
      // R6-④: the group is the FULL AE set, identical to drawing layers —
      // Anchor Point and Opacity included. The layer axis is virtualized,
      // so rows below the viewport need a scroll to be built at all.
      //
      // Drive the scroll through the viewport's own controller, the way the
      // pinned rail scrollbar does (see timeline_expand_scroll_anchor_test).
      // A `drag` on the body cannot scroll here — the cells under the drag
      // point own their own drag recognizers, so the gesture never reaches
      // the Scrollable. `scrollUntilVisible` used to sit here and looked
      // green only because the last lane happened to be built already.
      final verticalScroll = scrollableOf(
        tester,
        find.byKey(
          const ValueKey<String>('timeline-vertical-scroll-viewport'),
        ),
      ).controller!;
      expect(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-label-lane-se-layer-anchor-point',
          ),
        ),
        findsOneWidget,
      );
      verticalScroll.jumpTo(verticalScroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          const ValueKey<String>('timeline-lane-label-lane-se-layer-opacity'),
        ),
        findsOneWidget,
      );

      // The navigator diamond keys the SE layer's OWN transform track.
      expect(seLayer().transformTrack.isEmpty, isTrue);
      verticalScroll.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-key-toggle-lane-se-layer-position',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-key-toggle-lane-se-layer-position',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(seLayer().transformTrack.position.keys.keys, {0});
    });

    testWidgets('instruction rows twirl down the same Transform lanes', (
      tester,
    ) async {
      final s = await _pump(tester, seInstructionProject());

      Layer instructionLayer() => s.repository
          .requireProject()
          .tracks
          .single
          .cuts
          .single
          .layers
          .firstWhere((layer) => layer.id == instructionLayerId);

      final toggle = find.named('timeline-lane-toggle-lane-instr-layer');
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await _expandTransformGroup(tester, 'lane-instr-layer');

      expect(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-label-lane-instr-layer-position',
          ),
        ),
        findsOneWidget,
      );
      // No sound on instruction rows.
      expect(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-label-lane-instr-layer-sound-group',
          ),
        ),
        findsNothing,
      );

      expect(instructionLayer().transformTrack.isEmpty, isTrue);
      await tester.ensureVisible(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-key-toggle-lane-instr-layer-rotation',
          ),
        ),
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-key-toggle-lane-instr-layer-rotation',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(instructionLayer().transformTrack.rotation.keys.keys, {0});
    });
  });

  group('collapsed camera row key-union summary', () {
    // The camera row PAINTS its cells (R28 #4); the key summary rides the
    // SHARED lane key markers since B4 (2026-08-17) — the same
    // [TimelineLaneKeyMarker] the fx transform header's union draws — so
    // the text-glyph channel stays empty on this row.
    String cameraGlyph(WidgetTester tester, int frame) =>
        timelineCellModel(tester, 'lane-cam-layer', frame).glyph;

    TimelineLaneKeyMarker cameraUnionMarker(WidgetTester tester, int frame) =>
        tester.widget<TimelineLaneKeyMarker>(
          find.byKey(
            ValueKey<String>(
              'timeline-lane-key-lane-cam-layer-transform-group-$frame',
            ),
          ),
        );

    testWidgets('keyed frames show the shared union diamonds instead of '
        'paper cells', (tester) async {
      await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 8: _pose(80)})),
      );

      // The union marks are the SHARED widget at the SHARED union size —
      // not a text glyph of their own any more.
      expect(cameraUnionMarker(tester, 0).mark, KeyMark.linear);
      expect(cameraUnionMarker(tester, 8).mark, KeyMark.linear);
      // Frame 0's cell as the axis lays it, at the zoom a cut opens at.
      expect(
        cameraUnionMarker(tester, 0).markerSize,
        timelineLaneUnionKeyMarkerSize(
          TimelineGridMetrics.defaults.layerRowHeight,
          frameCellExtent: timelineFrameEdge(
            1,
            TimelineZoomLimits.referencePixelsPerFrame,
          ),
        ),
      );
      // The text channel says NOTHING on a camera row — no ◆/■, and never
      // the paper-cell ○; the cells carry no block chrome either.
      for (var frame = 0; frame < 12; frame += 1) {
        expect(cameraGlyph(tester, frame), '', reason: 'frame $frame');
        expect(
          timelineCellDecoration(tester, 'lane-cam-layer', frame).borderRadius,
          isNull,
          reason: 'frame $frame draws no paper block',
        );
      }
      // The a11y surface moved from a per-cell Semantics widget to the row
      // painter's semanticsBuilder — still a real semantics tree, just not
      // one `find.bySemanticsLabel` can see — and says the row in one
      // sentence (I-57-Q3 c): both keys, at their frames.
      final semantics = tester.ensureSemantics();
      await tester.pumpAndSettle();
      expect(
        RegExp(r'camera keyframe, frame (\d+)')
            .allMatches(
              timelineCellSemanticsLabels(tester, 'lane-cam-layer').join('\n'),
            )
            .map((match) => match.group(1)),
        ['1', '9'],
      );
      semantics.dispose();
    });

    testWidgets('a frame whose keyed lanes ALL hold shows the hold SQUARE', (
      tester,
    ) async {
      await _pump(
        tester,
        _project(
          camera: CutCamera.fromTrack(
            TransformTrack.empty().copyWith(
              position: PropertyTrack<CanvasPoint>().withKey(
                4,
                CanvasPoint(x: 1, y: 1),
                outgoing: KeyExit.hold,
              ),
              rotation: PropertyTrack<double>().withKey(8, 12),
            ),
          ),
        ),
      );

      expect(cameraUnionMarker(tester, 4).mark, _heldOut);
      // A LINEAR key reads as a diamond even when another lane would hold
      // elsewhere — [transformKeyMarkUnion], the one union law. ⚠️This fixture
      // used to MAKE that key by overwriting a hold one, back when a value
      // edit reset the type; it keeps the type now (유저 2026-09-12), so the
      // linear key is written as one.
      expect(cameraUnionMarker(tester, 8).mark, KeyMark.linear);
    });
  });

  group('transform lane editing policy', () {
    test('toggle adds a key with the resolved value and removes it again', () {
      TransformPose layerPose(double x) => TransformPose.ofCamera(_pose(x));
      final track = TransformTrack(
        keyframes: {0: layerPose(0), 8: layerPose(80)},
      );

      final added = transformTrackWithLaneKeyToggled(
        track,
        laneId: 'position',
        frameIndex: 4,
        resolvedPose: track.resolveAt(
          frameIndex: 4,
          orElse: () => layerPose(0),
        ),
      )!;
      expect(added.position.keyAt(4)!.value, CanvasPoint(x: 40, y: 40));
      // Only the position lane changed.
      expect(added.scale.keyAt(4), isNull);

      final removed = transformTrackWithLaneKeyToggled(
        added,
        laneId: 'position',
        frameIndex: 4,
        resolvedPose: layerPose(0),
      )!;
      expect(removed.position.keyAt(4), isNull);
    });

    // 🗣️F-256-Q1 (유저 2026-10-06): 「가른다 — AE 처럼 Scale X · Y」.
    test('🚨toggling a Scale key on keys BOTH numbers the row shows there', () {
      final added = transformTrackWithLaneKeyToggled(
        TransformTrack.empty(),
        laneId: 'scale',
        frameIndex: 4,
        resolvedPose: TransformPose(
          center: CanvasPoint(x: 0, y: 0),
          scaleX: 2,
          scaleY: -3,
        ),
      )!;

      expect(added.scale.keyAt(4)!.value, CanvasPoint(x: 2, y: -3));
      expect(added.position.isEmpty, isTrue, reason: 'one lane');
    });

    test('an anchor nobody resolved takes no new key, and gives up the one '
        'it has', () {
      TransformTrack? toggled(int frame) => transformTrackWithLaneKeyToggled(
        TransformTrack.empty().copyWith(
          anchorPoint: PropertyTrack<CanvasPoint>()
              .withKey(4, CanvasPoint(x: 1, y: 1)),
        ),
        laneId: 'anchor-point',
        frameIndex: frame,
        resolvedPose: TransformPose(center: CanvasPoint(x: 0, y: 0)),
      );

      expect(toggled(8), isNull);
      expect(toggled(4)!.anchorPoint.isEmpty, isTrue);
    });

    test('lane-range shift (UI-R23 #3 part 2) moves ONLY the named lane\'s '
        'keys in range; landings below 0 or on an unshifted key void', () {
      final track = TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>()
            .withKey(2, CanvasPoint(x: 1, y: 1))
            .withKey(8, CanvasPoint(x: 9, y: 9)),
        scale: PropertyTrack<CanvasPoint>().withKey(2, uniformScale(1.5)),
      );

      final shifted = transformLaneLens('position')!.keysMoved(track, (
        rangeStartIndex: 0,
        rangeEndIndexExclusive: 4,
        to: (frame) => frame + 3,
      ))!;
      expect(shifted.position.keys.keys.toSet(), {5, 8});
      expect(shifted.scale.keys.keys.toSet(), {2}, reason: 'other lanes stay');

      // Landing on the UNSHIFTED key at 8 voids (nothing merges silently).
      expect(
        transformLaneLens('position')!.keysMoved(track, (
          rangeStartIndex: 0,
          rangeEndIndexExclusive: 4,
          to: (frame) => frame + 6,
        )),
        isNull,
      );
      // Below frame 0 voids.
      expect(
        transformLaneLens('position')!.keysMoved(track, (
          rangeStartIndex: 0,
          rangeEndIndexExclusive: 4,
          to: (frame) => frame - 3,
        )),
        isNull,
      );
      // No keys in range = nothing to move.
      expect(
        transformLaneLens('rotation')!.keysMoved(track, (
          rangeStartIndex: 0,
          rangeEndIndexExclusive: 4,
          to: (frame) => frame + 1,
        )),
        isNull,
      );
    });

    // 2026-08-08: the single-key MOVE policy went out with the key
    // marker's private drag — re-timing is the span shift below, which
    // this group already covers ('lane-range shift … moves ONLY the named
    // lane's keys in range').

    test('value edits parse AE units and preserve interpolation', () {
      final track = TransformTrack.empty().copyWith(
        scale: PropertyTrack<CanvasPoint>().withKey(
          0,
          uniformScale(1),
          outgoing: KeyExit.hold,
        ),
      );

      TransformTrack? edited(
        String laneId,
        int frameIndex,
        String input, {
        ScaleLaneForm scaleForm = const TwoScales(),
        bool scaleLinked = false,
        TransformTrack? of,
      }) => transformTrackWithLaneValueEdited(
        of ?? track,
        laneId: laneId,
        frameIndex: frameIndex,
        input: input,
        scaleForm: scaleForm,
        scaleLinked: scaleLinked,
      );

      final scaled = edited('scale', 0, '250%')!;
      expect(scaled.scale.keyAt(0)!.value, uniformScale(2.5));
      expect(
        scaled.scale.keyAt(0)!.outgoing,
        KeyExit.hold,
        reason: 'editing a value keeps the key interpolation',
      );

      final positioned = edited('position', 4, ' 320, 180 ')!;
      expect(positioned.position.keyAt(4)!.value, CanvasPoint(x: 320, y: 180));

      final rotated = edited('rotation', 2, '-45°')!;
      expect(rotated.rotation.keyAt(2)!.value, -45);

      // Garbage input is rejected.
      expect(edited('scale', 0, 'abc'), isNull);
      expect(edited('position', 0, '12'), isNull);

      // 🗣️F-256-Q1 (유저 2026-10-06): 「가른다 — AE 처럼 Scale X · Y(마이너스
      // = 반전)」, 「카메라는 줌 하나 그대로」 — the row's FORM reads the
      // text, so the same two numbers are a layer's scale and not a
      // camera's.
      expect(
        edited('scale', 0, '150, -80%')!.scale.keyAt(0)!.value,
        CanvasPoint(x: 1.5, y: -0.8),
      );
      expect(
        edited('scale', 0, '150, -80%', scaleForm: const OneScale()),
        isNull,
      );

      // The chain is read against what the lane SHOWS at the frame — here
      // halfway between two keys, where no key stands.
      final ramp = TransformTrack.empty().copyWith(
        scale: PropertyTrack<CanvasPoint>()
            .withKey(0, uniformScale(1))
            .withKey(10, CanvasPoint(x: 2, y: 1)),
      );
      expect(
        edited('scale', 5, '300, 100%', scaleLinked: true, of: ramp)!
            .scale
            .keyAt(5)!
            .value,
        CanvasPoint(x: 3, y: 2),
        reason: 'across stood at 150 and doubled, so down doubled with it',
      );
      expect(
        edited('scale', 5, '300, 100%', of: ramp)!.scale.keyAt(5)!.value,
        CanvasPoint(x: 3, y: 1),
        reason: 'unlinked, each number is its own',
      );
      // A row with no Scale key shows 100, 100 — and links from there.
      expect(
        edited(
          'scale',
          3,
          '100, 50%',
          scaleLinked: true,
          of: TransformTrack.empty(),
        )!.scale.keyAt(3)!.value,
        uniformScale(0.5),
      );
    });

    test("the key TYPE lands on the range's keys and nothing else — the "
        "key window's second half (F-17)", () {
      final track = TransformTrack.empty().copyWith(
        rotation: PropertyTrack<double>()
            .withKey(3, 45)
            .withKey(5, 90)
            .withKeyName(3, 'A'),
      );

      final held = transformTrackWithLaneKeysWritten(
        track,
        laneId: 'rotation',
        frames: {3},
        pick: const KeyTypePick(sides: KeySidesEdit.hold),
      )!;
      final key = held.rotation.keyAt(3)!;
      expect(key.outgoing, KeyExit.hold);
      expect(key.name, 'A', reason: 'the name rides across');
      expect(key.value, 45, reason: 'and so does the value');
      expect(
        held.rotation.keyAt(5)!.outgoing,
        KeySide.linear,
        reason: 'outside the range, untouched',
      );
      expect(
        transformTrackWithLaneKeysWritten(
          held,
          laneId: 'rotation',
          frames: {3},
          pick: const KeyTypePick(sides: KeySidesEdit.hold),
        ),
        isNull,
        reason: 'already that type: nothing to write',
      );
    });
  });

  group('camera lane key editing in the timeline', () {
    Future<void> expand(WidgetTester tester) async {
      await tester.tap(find.named(_laneToggleName));
      await tester.pumpAndSettle();
      await _expandTransformGroup(tester, 'lane-cam-layer');
    }

    testWidgets('the navigator diamond toggles a key at the playhead on '
        'ONE lane', (tester) async {
      final s = await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 8: _pose(80)})),
      );
      await expand(tester);

      // Playhead starts at frame 0 where all lanes are keyed; toggling the
      // position lane removes only its key.
      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-key-toggle-lane-cam-layer-position',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_laneKey('position', 0), findsNothing);
      expect(_laneKey('scale', 0), findsOneWidget);

      // Toggling again re-keys the property at its resolved value.
      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-key-toggle-lane-cam-layer-position',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_laneKey('position', 0), findsOneWidget);

      // One undo step per toggle — the session's; the app's button is the
      // drawing layer's test's.
      s.undo();
      await tester.pumpAndSettle();
      expect(_laneKey('position', 0), findsNothing);
    });

    testWidgets('a camera key is SELECTED and then moved, like every other '
        'lane and like a frame block', (tester) async {
      await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 8: _pose(80)})),
      );
      await expand(tester);

      // 2026-08-08: this used to be a marker drag that re-timed the key on
      // the spot — the camera row was the last place on this axis with a
      // grammar of its own, because the lane-move path had no arm for the
      // track its lanes actually edit (`cut.camera.track`).
      //
      // A cut opens at 19.2px a frame (F-403; ↩️24). The first drag SELECTS
      // from frame 8; the second, starting inside that selection, moves it
      // +2. The select
      // travels past [InstantTapRegion.travelSlop]: a press that travels
      // less is a TAP, and a tap clears — on this row exactly as on a cells
      // row, since the lane band rides the cells' own release rule.
      final band = find.byKey(
        const ValueKey<String>(
          'timeline-lane-range-gesture-lane-cam-layer-position',
        ),
      );
      final keyAt8 = tester.getCenter(_laneKey('position', 8));
      await tester.dragFrom(
        keyAt8,
        const Offset(InstantTapRegion.travelSlop + 2, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(band, findsOneWidget, reason: 'the camera lane has a band now');

      await tester.dragFrom(
        keyAt8,
        const Offset(2 * TimelineZoomLimits.referencePixelsPerFrame, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(_laneKey('position', 8), findsNothing);
      expect(_laneKey('position', 10), findsOneWidget);
      // Other lanes keep their key at 8 — the camera's lanes are per
      // PROPERTY, whatever the row's cells summarise.
      expect(_laneKey('scale', 8), findsOneWidget);
    });

    testWidgets('a LAYER lane hands its key to Frame ▾ Delete — press the '
        'diamond to stand there, then Delete. R10 R3 retired the marker\'s '
        'own menu and the toolbar is the home', (tester) async {
      await _pump(tester, _project());
      // Open the DRAWING layer's Transform lanes: unlike the camera's
      // atomic keyframes, they carry the lane selection domain, which is
      // what lets a press make the lane the verb's subject.
      await tester.tap(
        find.named('timeline-lane-toggle-lane-draw-layer'),
      );
      await tester.pumpAndSettle();
      await _expandTransformGroup(tester, 'lane-draw-layer');

      Finder drawKey(String laneId, int frame) => find.byKey(
        ValueKey<String>('timeline-lane-key-lane-draw-layer-$laneId-$frame'),
      );

      // Key rotation at the playhead through its navigator diamond.
      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-key-toggle-lane-draw-layer-rotation',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(drawKey('rotation', 0), findsOneWidget);

      // A press does all three at once (R10 #19's _standOnLane): seek,
      // take the layer, and make the LANE the verb's subject. It lands on
      // the DIAMOND, which is the point — its hit box covers the cell, so
      // a keyed frame would otherwise be the one frame no press can reach.
      await tester.tap(drawKey('rotation', 0));
      await tester.pumpAndSettle();

      // The ONE delete (T24 retired the frame menu's copy). Standing on the
      // lane names no ROWS, so the ladder falls through to the cell rung —
      // and that rung has always answered a lane key first.
      final sharedDelete = find.byKey(
        const ValueKey<String>('shared-delete-button'),
      );
      // The bar scrolls, so the pill can sit off the right edge.
      await tester.ensureVisible(sharedDelete);
      await tester.pumpAndSettle();
      await tester.tap(sharedDelete);
      await tester.pumpAndSettle();

      expect(drawKey('rotation', 0), findsNothing);
    });

    testWidgets('the marker\'s long-press and right-click open nothing', (
      tester,
    ) async {
      await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 8: _pose(80)})),
      );
      await expand(tester);
      await tester.ensureVisible(_laneKey('rotation', 8));
      await tester.pumpAndSettle();

      await longPress(tester, _laneKey('rotation', 8));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('lane-key-menu-delete')),
        findsNothing,
      );

      await tester.tap(_laneKey('rotation', 8), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      expect(_laneKey('rotation', 8), findsOneWidget);
    });

    testWidgets('the value column shows AE units and typing keys the '
        'value at the playhead', (tester) async {
      await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(100), 8: _pose(80)})),
      );
      await expand(tester);

      // Resolved values at the playhead (frame 0), AE display units.
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(
                  const ValueKey<String>(
                    'timeline-lane-value-lane-cam-layer-scale',
                  ),
                ),
                matching: find.anyText(),
              ),
            )
            .data,
        '150.00%',
      );

      // Type a new scale from its pencil: Enter commits and keys the value
      // there.
      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-value-lane-cam-layer-scale-edit',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openThePadsKeyboard(tester);
      // F-22 ②: the percent sign is CHROME. The box opens holding the
      // number alone, and a bare number is what commits.
      expect(
        tester
            .widget<TextField>(
              find.byKey(
                const ValueKey<String>(
                  'timeline-lane-value-lane-cam-layer-scale-input',
                ),
              ),
            )
            .controller!
            .text,
        '150.00',
        reason: 'the unit is not in the box the user types in',
      );
      await tester.enterText(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-value-lane-cam-layer-scale-input',
          ),
        ),
        '200',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(
                  const ValueKey<String>(
                    'timeline-lane-value-lane-cam-layer-scale',
                  ),
                ),
                matching: find.anyText(),
              ),
            )
            .data,
        '200.00%',
      );
      // The scale lane stays keyed at frame 0 with the new value; other
      // lanes are untouched.
      expect(_laneKey('scale', 0), findsOneWidget);
    });

    testWidgets('F-22 ③: a two-element value is TWO boxes, and the comma is '
        'not one of them', (tester) async {
      await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(100), 8: _pose(80)})),
      );
      await expand(tester);

      const valueKey = ValueKey<String>(
        'timeline-lane-value-lane-cam-layer-position',
      );
      const xKey = ValueKey<String>(
        'timeline-lane-value-lane-cam-layer-position-input',
      );
      const yKey = ValueKey<String>(
        'timeline-lane-value-lane-cam-layer-position-1-input',
      );

      const secondKey = ValueKey<String>(
        'timeline-lane-value-lane-cam-layer-position-1',
      );
      String shown(ValueKey<String> box) => tester
          .widget<DragValueLabel>(
            find.ancestor(
              of: find.byKey(box),
              matching: find.byType(DragValueLabel),
            ),
          )
          .text;
      final x = shown(valueKey);
      final y = shown(secondKey);

      // 🚨Two boxes, each holding one bare number. One box holding
      // `120, 45` is what this replaced — nudging y meant retyping x, the
      // comma and the space around the one number that changed.
      expect(x, isNot(contains(',')));
      expect(y, isNot(contains(',')));

      // Its pencil opens the box it stands by, and that one alone.
      await tester.tap(
        find.byKey(ValueKey<String>('${secondKey.value}-edit')),
      );
      await tester.pumpAndSettle();
      await openThePadsKeyboard(tester);
      expect(find.byKey(yKey), findsOneWidget);
      expect(find.byKey(xKey), findsNothing, reason: 'x stands as shown');
      expect(
        tester.widget<TextField>(find.byKey(yKey)).controller!.text,
        y,
      );

      // Type into the SECOND box alone; the first stands.
      await tester.enterText(find.byKey(yKey), '77');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(shown(valueKey), x, reason: 'the untouched element survived');
      expect(shown(secondKey), '77.00');
      expect(_laneKey('position', 0), findsOneWidget);
    });

    test('scrubTransformLaneValue maps drag axes onto components in the '
        'editor text form', () {
      expect(
        scrubTransformLaneValue('position', '12, -3', const Offset(10, 5)),
        '22.00, 2.00',
      );
      // An angle's two: its turns across, its degrees down.
      expect(
        scrubTransformLaneValue('rotation', '0x+0°', const Offset(0, -10)),
        '0x-5.00°',
      );
      expect(
        scrubTransformLaneValue('rotation', '0x+0°', const Offset(-10, 0)),
        '-5x+0.00°',
      );
      // The anchor lane scrubs like position; opacity clamps to 0–100.
      expect(
        scrubTransformLaneValue('anchor-point', '10, 20', const Offset(4, -6)),
        '14.00, 14.00',
      );
      expect(
        scrubTransformLaneValue('opacity', '100%', const Offset(-30, 0)),
        '85.00%',
      );
      expect(
        scrubTransformLaneValue('opacity', '100%', const Offset(30, 0)),
        '100.00%',
      );
      expect(
        scrubTransformLaneValue('rotation', 'garbage', const Offset(1, 0)),
        isNull,
      );
    });

    testWidgets('dragging the value scrubs it and commits ONE key on '
        'release', (tester) async {
      await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(100), 8: _pose(80)})),
      );
      await expand(tester);

      // +40px horizontally = +20% at the scale lane's 0.5%/px rate.
      await _scrubBy(
        tester,
        find.byKey(
          const ValueKey<String>('timeline-lane-value-lane-cam-layer-scale'),
        ),
        40,
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(
                  const ValueKey<String>(
                    'timeline-lane-value-lane-cam-layer-scale',
                  ),
                ),
                matching: find.anyText(),
              ),
            )
            .data,
        '170.00%',
      );
      expect(_laneKey('scale', 0), findsOneWidget);
    });

    testWidgets('🚨…and a FINGER scrubs it too, while one finger scrolls the '
        'timeline — the value is a control, and a press on a control is the '
        'control\'s on every device (F-163 재발, 유저 09-23: 「버튼은 무조건 '
        '강한클레임」)', (tester) async {
      // ⚠️The PRODUCT input default. The corpus runs touch-as-pen, where
      // timeline edits took a finger before this fix as well.
      AppInput.settings.value = const AppInputSettings();
      addTearDown(
        () => AppInput.settings.value = AppInputSettings.testCorpusBaseline,
      );
      await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(100), 8: _pose(80)})),
      );
      await expand(tester);

      await _scrubBy(
        tester,
        find.byKey(
          const ValueKey<String>('timeline-lane-value-lane-cam-layer-scale'),
        ),
        40,
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(
                  const ValueKey<String>(
                    'timeline-lane-value-lane-cam-layer-scale',
                  ),
                ),
                matching: find.anyText(),
              ),
            )
            .data,
        '170.00%',
      );
    });

    testWidgets('prev/next navigator jumps the playhead between keys', (
      tester,
    ) async {
      final session = await _pump(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 8: _pose(80)})),
      );
      await expand(tester);

      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'timeline-lane-next-key-lane-cam-layer-position',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(session.currentFrameIndex, 8);
    });
  });

  group('camera property lanes in the X-sheet', () {
    const laneToggleName = 'xsheet-lane-toggle-lane-cam-layer';

    Finder laneLabel(String laneId) => find.byKey(
      ValueKey<String>('xsheet-lane-label-lane-cam-layer-$laneId'),
    );
    Finder laneKey(String laneId, int frame) => find.byKey(
      ValueKey<String>('xsheet-lane-key-lane-cam-layer-$laneId-$frame'),
    );

    // Lane COLUMNS extend the sheet rightward and the default 36px frame
    // rows put late frames below the bottom dock's fold — a wide surface,
    // near keys (frames 0/4) AND a tall panel keep every gesture target on
    // screen.
    Future<EditorSessionManager> pumpXSheet(
      WidgetTester tester,
      Project project,
    ) async {
      final session = await _pump(tester, project);
      await tester.tap(
        find.byKey(
          const ValueKey<String>('timeline-orientation-toggle-button'),
        ),
      );
      await tester.pumpAndSettle();
      return session;
    }

    Future<void> expand(WidgetTester tester) async {
      await tester.tap(find.named(laneToggleName));
      await tester.pumpAndSettle();
      await _expandTransformGroup(
        tester,
        'lane-cam-layer',
        keyPrefix: 'xsheet',
      );
    }

    testWidgets('twirl-down opens the transform lanes as COLUMNS with key '
        'markers', (tester) async {
      await pumpXSheet(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 4: _pose(80)})),
      );

      // Collapsed by default: chevron on the camera column header, no lane
      // columns.
      expect(find.named(laneToggleName), findsOneWidget);
      expect(laneLabel('position'), findsNothing);

      await expand(tester);

      expect(laneLabel('position'), findsOneWidget);
      expect(laneLabel('scale'), findsOneWidget);
      expect(laneLabel('rotation'), findsOneWidget);
      for (final laneId in ['position', 'scale', 'rotation']) {
        expect(laneKey(laneId, 0), findsOneWidget);
        expect(laneKey(laneId, 4), findsOneWidget);
      }

      await expand(tester);
      expect(laneLabel('position'), findsNothing);
    });

    testWidgets('the navigator diamond toggles a key at the playhead on '
        'ONE lane', (tester) async {
      await pumpXSheet(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 4: _pose(80)})),
      );
      await expand(tester);

      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'xsheet-lane-key-toggle-lane-cam-layer-position',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(laneKey('position', 0), findsNothing);
      expect(laneKey('scale', 0), findsOneWidget);

      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'xsheet-lane-key-toggle-lane-cam-layer-position',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(laneKey('position', 0), findsOneWidget);
    });

    testWidgets('select, then move — VERTICALLY, frame-snapped', (
      tester,
    ) async {
      await pumpXSheet(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 4: _pose(80)})),
      );
      await expand(tester);

      // R10: the slop is part of the travel, so the TOTAL snaps — two
      // frame rows is +2 frames. Read from the zoom a cut opens at rather
      // than typed: R6 made the sheet's frame row the timeline's frame cell
      // (36 → 24), F-403 opened a cut at 19.2, and a literal here just meant
      // a different answer, silently. ↩️The sheet's default metrics, which
      // the app's sheet stopped being laid out at with F-403.
      //
      // Drag the key at frame 0, not the one at 4: R6's header is the whole
      // rail stood up, so even a maxed bottom dock leaves the sheet about
      // four rows and frame 4's marker sits on the clip edge, where a drag
      // cannot start. (The sheet is meant for a tall SIDE dock; the bottom
      // dock's own 640 ceiling is what bounds this.)
      const step = TimelineZoomLimits.referencePixelsPerFrame;
      final keyAt0 = tester.getCenter(laneKey('position', 0));
      // 2026-08-08: two drags, not one. The first selects frame 0 — the
      // marker has no drag of its own any more, on this row or any other —
      // and it travels past [InstantTapRegion.travelSlop], or it is a tap,
      // and a tap clears (the cells' release rule, which the lane rides).
      await tester.dragFrom(
        keyAt0,
        const Offset(0, InstantTapRegion.travelSlop + 2),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await tester.dragFrom(
        keyAt0,
        const Offset(0, step * 2),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(laneKey('position', 0), findsNothing);
      expect(laneKey('position', 2), findsOneWidget);
      // The lane's OTHER key is untouched, and so is every other lane.
      expect(laneKey('position', 4), findsOneWidget);
      expect(laneKey('scale', 0), findsOneWidget);
    });

    testWidgets('the marker\'s long-press and right-click open nothing (the '
        'x-sheet twin) — the camera lane keeps its navigator diamond as '
        'the per-key home', (tester) async {
      await pumpXSheet(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 4: _pose(80)})),
      );
      await expand(tester);

      // Frame 0's marker, not frame 4's. The sheet is a tall panel in a
      // dock capped at 640, so its last row sits right on the content
      // edge — and the 문턱 is on that edge now. A marker under the
      // threshold is a fact about the sheet's height, not about what a
      // long-press does to a key, and this test is about the latter.
      await longPress(tester, laneKey('rotation', 0));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('lane-key-menu-delete')),
        findsNothing,
      );

      await tester.tap(laneKey('rotation', 0), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      expect(laneKey('rotation', 0), findsOneWidget);
    });

    testWidgets('the header value cell shows AE units, types and scrubs', (
      tester,
    ) async {
      await pumpXSheet(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(100), 4: _pose(80)})),
      );
      await expand(tester);

      // The readout is stacked LINES of horizontal text (user, 2026-08-08).
      // It used to go through the vertical writer with the rest of the
      // sheet's labels, which spelled a number out one glyph per cell.
      List<String> valueLines() => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(
                const ValueKey<String>('xsheet-lane-value-lane-cam-layer-scale'),
              ),
              matching: find.anyText(),
            ),
          )
          .map((text) => text.data ?? '')
          .toList();

      expect(valueLines(), ['150.00%']);

      // Typing keys the value at the playhead (Enter commits).
      await tester.tap(
        find.byKey(
          const ValueKey<String>('xsheet-lane-value-lane-cam-layer-scale-edit'),
        ),
      );
      await tester.pumpAndSettle();
      await openThePadsKeyboard(tester);
      // F-22 ②: a bare number here too — the sheet's editor wears the unit
      // the same way the rail's does.
      await tester.enterText(
        find.byKey(
          const ValueKey<String>(
            'xsheet-lane-value-lane-cam-layer-scale-input',
          ),
        ),
        '200',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(valueLines(), ['200.00%']);

      // Scrubbing: +40px DOWN the column = +20% at the 0.5%/px rate — the
      // box is the rail's, turned, so its drag runs along the column; the
      // rate is the LANE's, identical in both orientations.
      await _scrubBy(
        tester,
        find.byKey(
          const ValueKey<String>('xsheet-lane-value-lane-cam-layer-scale'),
        ),
        40,
        along: Axis.vertical,
      );
      await tester.pumpAndSettle();
      expect(valueLines(), ['220.00%']);
      expect(laneKey('scale', 0), findsOneWidget);
    });

    testWidgets('a coordinate pair is the rail\'s two boxes TURNED: X then Y '
        'down the column, each with its ± and its pencil after it, at the '
        'rail\'s length', (tester) async {
      await pumpXSheet(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(100), 4: _pose(80)})),
      );
      await expand(tester);

      // 🗣️유저 2026-10-11: 「일본어 세로쓰기에서 영어 세로쓰기인데 진짜로
      // 90도눕혀서 쓰는것처럼 하면 길이 다 타임라인이랑 똑같이
      // 들어갈거같은데 그렇게하자」. ↩️Two small boxes stood one under the
      // other, each with its pencil under it and no ± (2026-10-10); three
      // lines down the column before that (2026-08-08).
      final x = find.byKey(
        const ValueKey<String>('xsheet-lane-value-lane-cam-layer-position'),
      );
      final y = find.byKey(
        const ValueKey<String>('xsheet-lane-value-lane-cam-layer-position-1'),
      );
      Finder hand(String suffix) => find.byKey(
        ValueKey<String>('xsheet-lane-value-lane-cam-layer-position-$suffix'),
      );
      for (final box in [x, y]) {
        expect(
          find.ancestor(of: box, matching: find.byType(RotatedBox)),
          findsOneWidget,
        );
        final rect = tester.getRect(box);
        expect(rect.width, FieldSlider.defaultHeight, reason: 'on its side');
        expect(rect.height, greaterThan(rect.width));
      }
      expect(
        find.descendant(of: x, matching: find.text('X')),
        findsOneWidget,
        reason: 'named, as on the rail',
      );
      expect(
        tester.getRect(hand('step-up')).top,
        greaterThanOrEqualTo(tester.getRect(x).bottom - 0.01),
        reason: 'its ± after it, down the column',
      );
      expect(
        tester.getRect(hand('edit')).top,
        greaterThanOrEqualTo(tester.getRect(hand('step-up')).top),
      );
      expect(
        tester.getRect(y).top,
        greaterThan(tester.getRect(hand('edit')).bottom - 0.01),
        reason: 'Y after X',
      );
      expect(
        tester.getRect(hand('1-edit')).bottom - tester.getRect(x).top,
        closeTo(layerLaneValueSlotWidth, 0.01),
        reason: 'the rail\'s value column, its length unchanged',
      );

      // Its drag runs down the column, and its cursor says so.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(x));
      addTearDown(mouse.removePointer);
      await tester.pump();
      expect(
        // A test mouse is device 1, whatever its pointer.
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.resizeUpDown,
      );
    });

    testWidgets('prev/next navigator jumps the playhead between keys', (
      tester,
    ) async {
      final session = await pumpXSheet(
        tester,
        _project(camera: CutCamera(keyframes: {0: _pose(0), 4: _pose(80)})),
      );
      await expand(tester);

      await tester.tap(
        find.byKey(
          const ValueKey<String>(
            'xsheet-lane-next-key-lane-cam-layer-position',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(session.currentFrameIndex, 4);
    });
  });
}
