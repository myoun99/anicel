import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/mask_outline.dart' show MaskShape;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/camera/camera_path_overlay.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/row_transform_box.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';

import '../../helpers/fx_plugin_file.dart';

/// 🗣️every-path-is-bent-where-its-key-stands (유저 2026-12-20): an effect's
/// points — a radial blur's centre, where a cel number stands, a mask's
/// centre, a plugin's points — show the path their keys walk on the canvas
/// as a row's position does, their curved keys' handles with it: each on
/// its own lane, and on the effect's header every one. ↩️They walked their
/// paths, and the canvas showed the cross alone.
void main() {
  void reset() => CameraPathSettings.ofFx.value = const CameraPathSettings();
  setUp(reset);
  tearDown(reset);

  const folder = LayerId('ep-folder');
  const row = LayerId('ep-row');
  const cel = FrameId('ep-cel');
  const id = EffectId('ep-fx');
  final centre = CanvasPoint(
    x: defaultCutCanvasSize.width / 2,
    y: defaultCutCanvasSize.height / 2,
  );

  /// Keys from [dx] right of the centre: 200 right of that at frame 5,
  /// smooth, then 150 down at 10.
  TransformTrack walked([double dx = 0]) => TransformTrack.empty().copyWith(
    position: PropertyTrack<CanvasPoint>()
        .withKey(0, CanvasPoint(x: centre.x + dx, y: centre.y))
        .withKey(
          5,
          CanvasPoint(x: centre.x + dx + 200, y: centre.y),
          path: KeyPath.auto,
        )
        .withKey(
          10,
          CanvasPoint(x: centre.x + dx + 200, y: centre.y + 150),
        ),
  );

  /// The row wearing [effect], in a folder that shows it twice as large
  /// about the canvas's centre, stood on [lane].
  EditorSessionManager sessionOf(LayerEffect effect, String lane) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('ep-project'),
        name: 'Points',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('ep-track'),
            name: 'Video Track',
            cuts: [
              Cut(
                id: const CutId('ep-cut'),
                name: 'ep-cut',
                duration: defaultCutDuration,
                canvasSize: defaultCutCanvasSize,
                layers: [
                  Layer(
                    id: row,
                    name: 'A',
                    folderId: folder,
                    frames: [Frame(id: cel, name: 'c', duration: 1)],
                    timeline: const {
                      0: TimelineExposure.drawing(cel, length: 12),
                    },
                    effects: [effect],
                  ),
                  createFolderLayer(id: folder, name: 'F').copyWith(
                    transformTrack: TransformTrack(
                      keyframes: {
                        0: TransformPose.uniform(center: centre, zoom: 2),
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    s
      ..selectLayer(row)
      ..selectFrameIndex(0)
      ..standOnRow(LaneRowAddress(row, lane));
    return s;
  }

  Future<void> pumpArea(WidgetTester tester, EditorSessionManager s) async {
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
  }

  /// The test's own epilogue: the edit's timers run out.
  Future<void> wrapUp(WidgetTester tester) async {
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  List<CameraPathOverlay> paths(WidgetTester tester) => tester
      .widgetList<CameraPathOverlay>(find.byType(CameraPathOverlay))
      .toList();

  RowTransformBox box(WidgetTester tester) =>
      tester.widget<RowTransformBox>(find.byType(RowTransformBox));

  LayerEffect effectOf(EditorSessionManager s) =>
      s.layerById(row)!.effects.single;

  /// A point [dx], [dy] from the centre of the row's paper, where the
  /// folder shows it.
  CanvasPoint shown(double dx, double dy) =>
      CanvasPoint(x: centre.x + 2 * dx, y: centre.y + 2 * dy);

  void expectNear(CanvasPoint actual, CanvasPoint expected, String what) {
    expect(actual.x, closeTo(expected.x, 1e-6), reason: '$what x');
    expect(actual.y, closeTo(expected.y, 1e-6), reason: '$what y');
  }

  final plugin = fxPluginDescriptionOf(
    'test.two',
    params: const [
      {'id': 'p', 'kind': 'point', 'label': 'P'},
      {'id': 'q', 'kind': 'point', 'label': 'Q'},
    ],
  );

  for (final (name, effect, lane) in [
    (
      'a radial blur\'s centre',
      LayerEffect(
        id: id,
        kind: EffectKind.radialBlur,
        points: {'center': walked()},
      ),
      'center',
    ),
    (
      'where a cel number stands',
      LayerEffect(id: id, kind: EffectKind.celNumber, stand: walked()),
      'position',
    ),
    (
      'a mask\'s centre',
      LayerEffect(
        id: id,
        kind: EffectKind.mask,
        drawn: MaskShape.rect,
        points: {maskCenterId: walked()},
      ),
      maskCenterId,
    ),
  ]) {
    testWidgets('🎯$name walks its path on the canvas, on its lane and its '
        'effect\'s header — where the row\'s folder shows it — and its '
        'curved key is bent there, one undo', (tester) async {
      final s = sessionOf(effect, effectLaneId(id, lane));
      await pumpArea(tester, s);
      for (final stood in [effectLaneId(id, lane), effectGroupLaneId(id)]) {
        s.standOnRow(LaneRowAddress(row, stood));
        await tester.pump();
        final path = paths(tester).single;
        expect(path.key, ValueKey<String>(effectLaneId(id, lane)));
        expect([for (final key in path.path.keys) key.frameIndex], [0, 5, 10]);
        expectNear(
          path.toCanvas!(CanvasPoint(x: centre.x + 200, y: centre.y)),
          shown(200, 0),
          '$stood: the key at 5',
        );

        // Smooth at 5 through its neighbours: its handle a third of the
        // way to 10 ahead.
        final handle = box(tester).tangents.single;
        expectNear(handle.at, shown(200, 0), '$stood: the handle\'s key');
        expectNear(handle.ahead!.at, shown(240, 30), '$stood: ahead');
        handle.ahead!.landing.committed(shown(250, 50));
        await tester.pump();
        final bent = effectOf(s).transformLaneAt(lane)!.keys.position;
        expect(bent.keyAt(5)!.path, isA<JoinedPath>(), reason: stood);
        expect((bent.keyAt(5)!.path as JoinedPath).degrees, closeTo(45, 1e-6));
        s.undo();
        await tester.pump();
        expect(effectOf(s), effect, reason: '$stood: one undo');
      }

      CameraPathSettings.ofFx.value = const CameraPathSettings(
        show: CameraPathShow.off,
      );
      await tester.pump();
      expect(paths(tester), isEmpty, reason: 'as the fx\'s settings say');
      expect(box(tester).tangents, isEmpty);
      reset();
      await tester.pump();
      expect(paths(tester), hasLength(1), reason: '⛔premise: back');

      s.laneVerbs.toggleLaneEffectEnabled(row, id, description: 'Effect off');
      await tester.pump();
      expect(effectOf(s).enabled, isFalse, reason: '⛔premise');
      expect(paths(tester), isEmpty, reason: 'an effect switched off');
      await wrapUp(tester);
    });
  }

  testWidgets('a number of the effect shows no path', (tester) async {
    final s = sessionOf(
      LayerEffect(
        id: id,
        kind: EffectKind.radialBlur,
        points: {'center': walked()},
      ),
      effectLaneId(id, 'amount'),
    );
    await pumpArea(tester, s);
    expect(paths(tester), isEmpty);
    await wrapUp(tester);
  });

  testWidgets('🎯the header of an effect of two points shows both: two '
      'paths, two crosses and each one\'s handle — and a cross dragged '
      'moves its own', (tester) async {
    final s = sessionOf(
      LayerEffect(
        id: id,
        kind: EffectKind.plugin,
        plugin: plugin,
        points: {'p': walked(), 'q': walked(-300)},
      ),
      effectGroupLaneId(id),
    );
    await pumpArea(tester, s);

    expect([for (final each in paths(tester)) each.key], [
      ValueKey<String>(effectLaneId(id, 'p')),
      ValueKey<String>(effectLaneId(id, 'q')),
    ]);
    expect(box(tester).crosses, hasLength(2));
    expectNear(box(tester).crosses[0].at, shown(0, 0), 'p');
    expectNear(box(tester).crosses[1].at, shown(-300, 0), 'q');
    expect(box(tester).tangents, hasLength(2));

    Future<void> dragCross(int index) async {
      final from =
          tester.getTopLeft(find.byType(RowTransformBox)) +
          box(tester).viewport.canvasToViewportOffset(
            box(tester).crosses[index].at,
          );
      final hand = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      for (var step = 0; step < 4; step += 1) {
        await hand.moveBy(const Offset(0, -15));
        await tester.pump();
      }
      await hand.up();
      await tester.pump();
    }

    CanvasPoint at0(String point) =>
        effectOf(s).points[point]!.position.keyAt(0)!.value;
    for (final (index, (moved, left)) in [('p', 'q'), ('q', 'p')].indexed) {
      final (before, stands) = (at0(moved), at0(left));
      await dragCross(index);
      expect(at0(moved).y, lessThan(before.y - 10), reason: moved);
      expect(
        at0(moved).x,
        closeTo(before.x, 1e-6),
        reason: '$moved is carried from where it stood',
      );
      expect(at0(left), stands, reason: '$left is left alone');
      s.undo();
      await tester.pump();
      expect(at0(moved), before, reason: 'one undo');
    }

    s.standOnRow(LaneRowAddress(row, effectLaneId(id, 'q')));
    await tester.pump();
    expect(
      paths(tester).single.key,
      ValueKey<String>(effectLaneId(id, 'q')),
    );
    expect(box(tester).crosses, hasLength(1));
    await wrapUp(tester);
  });
}
