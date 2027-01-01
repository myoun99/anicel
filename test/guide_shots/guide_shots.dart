// Screenshots for the user guide (myoun99/anicel-site), drawn by the app's
// own widgets with the app's own faces: the same scenes in every language,
// so a UI change is one re-run away from every page again.
//
//   GUIDE_OUT=<anicel-site>/guide \
//     flutter test --run-skipped -j 1 test/guide_shots
//
// writes `<lang>/img/<scene>.png` under GUIDE_OUT (default `build/guide`),
// as the app looks on a Windows PC, and re-writes the key tables of
// `<lang>/shortcuts.md` from the app's shortcut list (how, and why, is at the
// head of guide_shortcut_table.dart) and the steps of the workflow pages from
// the app's buttons and words (guide_workflow_steps.dart). The suite skips
// them: they write pages and pictures, and check only that a picture holds
// every screen of the engine's it shows (`_capture`).
//
// One entry file per language (`ko_test.dart` …), so one language's pages
// are re-made on their own:
// `flutter test --run-skipped test/guide_shots/ja_test.dart`.
//
// Crops come from the widgets they show (keys, the window's footer), not
// from coordinates, so a moved panel still lands in its picture.
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show ContainerLayer, RenderBox, RenderRepaintBoundary, TextureLayer;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/point_bounds.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/app_ui_scale.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/services/import/import_layer_spot.dart'
    show SeCellSpot;
import 'package:anicel/src/services/import/media_import_planner.dart'
    show ImportDestination;
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/camera/camera_frame_overlay.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/effective_device_pixel_ratio.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart'
    show debugLayerOfScreen;
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/transport_column.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:anicel/src/ui/theme/app_colors_rederive.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/shared_pill_scope.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/widgets/app_window.dart' show AppWindow;
import 'package:anicel/src/ui/widgets/command_pill.dart' show CommandPill;
import 'package:anicel/src/ui/widgets/content_scrollbar.dart';
import 'package:anicel/src/ui/widgets/dock_edge_splitter.dart';
import 'package:anicel/src/ui/widgets/empty_state_text.dart';

import '../helpers/app_faces.dart';
import '../helpers/home_page_probes.dart' show tapToolbarButton;
import '../helpers/named_finders.dart';
import '../helpers/panel_finders.dart';
import '../helpers/project_scratch_folder.dart' show deleteAfterSessionEnds;
import '../helpers/settle_async.dart';
import '../ui/timeline/tile_store_idle.dart';
import 'guide_shortcut_table.dart';
import 'guide_workflow_steps.dart';

import '../helpers/rail_group_button.dart';
import '../helpers/scaled_test_binding.dart';
import '../helpers/a_folder_made_by_hand.dart';

final outRoot = Platform.environment['GUIDE_OUT'] ?? 'build/guide';

late String outDir;

/// This run's own folder — the brush library and the media files placed
/// from it — gone when the run ends.
late Directory scratch;

/// 'monospace' (the frame counter, the export window's file lines) is left
/// to the system on purpose ([AppTypography]). A test has no system faces
/// and drew boxes, so the app's own first face stands in.
Future<void> loadMonospace() =>
    loadFace('monospace', weightsOf(AppTypography.bundledFiles));

final shotKey = GlobalKey();
const window = Size(1920, 1080);

/// The window at [ratio] — with every screen of the engine's it shows in
/// it.
///
/// 🚨A PICTURE THAT DOES NOT HOLD A SCREEN IS NOT TAKEN (card
/// guide-shots-show-the-timeline-with-no-blocks, 유저 2026-11-30: 「대사의
/// se블록이 비어있는데? 흰색이아니고? … 같은문제 다른데서도 확인」): a
/// frame grid lays its blocks on a screen of the engine's, which a test
/// shows only read back ([debugLayerOfScreen]) — and the pictures of five
/// builds, 1091 to 1105, showed every block with no body: the grid's
/// screen went in as the texture it is in the app, of which a test shows
/// nothing. Each screen the picture is built with is asked whether it
/// went in read back.
Future<ui.Image> _capture(WidgetTester tester, {double ratio = 1}) async {
  final boundary =
      shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final readBack = <int>{};
  final shows = debugLayerOfScreen;
  debugLayerOfScreen =
      ({required rect, required textureId, required filterQuality}) {
        final layer = shows(
          rect: rect,
          textureId: textureId,
          filterQuality: filterQuality,
        );
        if (layer is! TextureLayer) {
          readBack.add(textureId);
        }
        return layer;
      };
  // Each is asked again for this picture: a screen whose answer stands since
  // the last scene is kept from it, and is not asked (AskedAsTheSceneIsBuilt)
  // — read back then, it was told apart from none here. ↩️Every picture with a
  // timeline in it was refused from 361b55f05 on (12-22).
  for (final screen in _screensUnder(boundary.debugLayer!)) {
    screen.markNeedsAddToScene();
  }
  final ui.Image image;
  try {
    image = await boundary.toImage(pixelRatio: ratio);
  } finally {
    debugLayerOfScreen = shows;
  }
  final unseen = [
    for (final screen in _screensUnder(boundary.debugLayer!))
      if (!screen.rect.isEmpty && !readBack.contains(screen.textureId))
        screen.textureId,
  ];
  if (unseen.isNotEmpty) {
    image.dispose();
    throw StateError(
      'the screens $unseen of the engine\'s went into the picture as '
      'textures, of which a test shows nothing — what they show would be '
      'shot empty',
    );
  }
  return image;
}

/// The textures shown under [layer]: the screens of the engine's.
Iterable<TextureLayer> _screensUnder(ContainerLayer layer) sync* {
  for (var child = layer.firstChild; child != null;) {
    if (child is TextureLayer) {
      yield child;
    } else if (child is ContainerLayer) {
      yield* _screensUnder(child);
    }
    child = child.nextSibling;
  }
}

Future<void> _write(ui.Image image, String name) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$outDir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
}

/// A scene of the pictures, with the app's shadows as the app has them: a
/// test draws each as a black band as wide as its lift
/// ([debugDisableShadows]), and every menu and pill in the guide wore one.
void pictureScene(String name, WidgetTesterCallback scene) => testWidgets(
  name,
  (tester) async {
    debugDisableShadows = false;
    try {
      await scene(tester);
    } finally {
      debugDisableShadows = true;
    }
  },
  variant: TargetPlatformVariant.only(TargetPlatform.windows),
);

/// The window, or as much of [rect] (logical pixels) as is in it, as
/// `<lang>/<name>.png` — once every frame grid has its tiles in
/// ([gridsLaid]).
Future<void> shot(
  WidgetTester tester,
  String name, {
  Rect? rect,
  double ratio = 1,
}) async {
  await gridsLaid(tester);
  await tester.runAsync(() async {
    await _write(
      await _pictured(
        tester,
        rect?.intersect(Offset.zero & windowOf(tester)),
        ratio,
      ),
      name,
    );
  });
}

/// The window, or [rect] of it, at [ratio].
Future<ui.Image> _pictured(
  WidgetTester tester,
  Rect? rect,
  double ratio,
) async {
  final full = await _capture(tester, ratio: ratio);
  if (rect == null) {
    return full;
  }
  final src = Rect.fromLTRB(
    rect.left * ratio,
    rect.top * ratio,
    rect.right * ratio,
    rect.bottom * ratio,
  );
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    full,
    src,
    Rect.fromLTWH(0, 0, src.width, src.height),
    Paint(),
  );
  return recorder.endRecording().toImage(
    src.width.round(),
    src.height.round(),
  );
}

/// Every frame grid's tiles in: asked of the grids' store — idle is its
/// word ([tileStoreIdle]) — and a frame on, in which each row lays what
/// landed for it.
///
/// 🗣️guide-shots-show-the-timeline-with-no-blocks ②: a picture waited by
/// rounds ([settleReal]) and asked no grid whether its tiles were in.
Future<void> gridsLaid(WidgetTester tester) async {
  await tileStoreIdle(TimelineGridTileStore.instance, tester: tester);
  await tester.pump();
}

Future<void> settle(WidgetTester tester, [int frames = 10]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets the real threads finish and the frames that show their results go
/// by.
Future<void> settleReal(WidgetTester tester, [int rounds = 10]) =>
    lendBothClocks(
      tester,
      rounds: rounds,
      beat: const Duration(milliseconds: 40),
      step: const Duration(milliseconds: 16),
    );

/// The app on [project], in [language], on a screen [size] × [ratio]
/// pixels large — the guide's [window] unless another is asked for (the
/// store's tablets and phones, `store_shots.dart`) — mounted as `main.dart`
/// mounts it: its scrollbars, and the UI scale ([AppUiScale]) the window's
/// logical size is divided by ([windowOf]) — under `ScaledTestBinding`,
/// where it reaches the root as the app's own does.
///
/// The guide is at 100%, on the monitor whose ratio has the chrome drawn at
/// two pixels to the logical one ([window]'s, every guide picture's).
Future<void> pumpApp(
  WidgetTester tester,
  Project project,
  AppLanguage language, {
  Size? size,
  double? ratio,
}) async {
  tester.view.physicalSize = size == null ? window * 2 : size * ratio!;
  tester.view.devicePixelRatio = ratio ?? 2 / AppUiScale.base;
  addTearDown(tester.view.reset);
  AppText.settings.value = AppLanguageSettings(
    programLanguage: language,
    notationLanguage: language,
  );
  // The app's own defaults, not the test corpus's touch-as-pen: the guide
  // shows Preferences as a new install opens them.
  AppInput.settings.value = const AppInputSettings();
  addTearDown(
    () => AppInput.settings.value = AppInputSettings.testCorpusBaseline,
  );
  scratch = Directory.systemTemp.createTempSync('anicel_guide_');
  deleteAfterSessionEnds(scratch);
  await tester.pumpWidget(
    RepaintBoundary(
      key: shotKey,
      // Drawn anew when the look's settings change, as the app's root is.
      child: AppColorsRederive(
        child: ListenableBuilder(
          listenable: AppColors.accentSettings,
          builder: (context, _) => MaterialApp(
            theme: buildAppTheme(),
            debugShowCheckedModeBanner: false,
            scrollBehavior: const AppScrollBehavior(),
            builder: (context, child) => EffectiveDevicePixelRatioScope(
              uiScale: AppUiScale.drawn,
              child: child ?? const SizedBox.shrink(),
            ),
            home: HomePage(initialProject: project),
          ),
        ),
      ),
    ),
  );
  await settleReal(tester);
  // As tall as a hand takes it, half the window: what the pictures are
  // framed by. ↩️The bottom dock opened there until it opened at a third
  // (the-bottom-panel-jumps-on-its-first-pull-Q1, 유저 2026-12-20).
  await dragGrip(tester, 'bottom', Offset(0, -windowOf(tester).height));
}

EditorSessionManager sessionOf(WidgetTester tester) =>
    tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

Finder byKey(String key) => find.byKey(ValueKey<String>(key));

/// A mouse resting on the workspace grip `dock-resize-[grip]`, shot as
/// [frame] of the grip's rect, and taken away again.
Future<void> hoverShot(
  WidgetTester tester,
  String name,
  String grip,
  Rect Function(Rect edge) frame,
) async {
  final edge = tester.getRect(byKey('dock-resize-$grip'));
  // No addPointer: the pen strokes' mouse is still on the screen, and
  // adding it a second time trips the mouse tracker. A move is a hover.
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.moveTo(edge.center - const Offset(40, 40));
  await mouse.moveTo(edge.center);
  await settle(tester, 3);
  await shot(
    tester,
    name,
    rect: frame(edge),
    ratio: 2,
  );
  await mouse.removePointer();
  await settle(tester, 3);
}

/// Drags the workspace grip `dock-resize-[grip]` by [by], as a person
/// resizing a panel would.
Future<void> dragGrip(WidgetTester tester, String grip, Offset by) async {
  final at = tester.getCenter(byKey('dock-resize-$grip'));
  final gesture = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
  for (var i = 1; i <= 10; i++) {
    await gesture.moveTo(at + by * (i / 10));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await settle(tester, 4);
}

/// The bottom dock (timeline / storyboard), from its top edge to the
/// window's bottom.
///
/// ↩️It was as wide as its grip, which stops short of the panel's round
/// corners — and cut the transport in two since that stands down the panel's
/// left edge (112f6bce2).
Rect bottomDock(WidgetTester tester) {
  final grip = tester.getRect(byKey('dock-resize-bottom'));
  return Rect.fromLTRB(
    grip.left - DockEdgeSplitter.endInset,
    grip.top,
    grip.right + DockEdgeSplitter.endInset,
    windowOf(tester).height,
  );
}

/// The bottom dock down to [bottom], with a little room under it — or to the
/// end of the transport at its left, where that stands lower.
Rect dockDownTo(WidgetTester tester, double bottom) {
  final dock = bottomDock(tester);
  final transport = find.descendant(
    of: find.byType(TransportColumn),
    matching: find.byType(Column),
  );
  final last = tester.widget<Column>(transport.first).children.last;
  return Rect.fromLTRB(
    dock.left,
    dock.top,
    dock.right,
    math.max(bottom, tester.getRect(find.byWidget(last)).bottom) + 16,
  );
}

/// The window the app is in, in logical pixels: [pumpApp]'s size over the
/// UI scale.
Size windowOf(WidgetTester tester) =>
    tester.view.physicalSize /
    (tester.view.devicePixelRatio * AppUiScale.drawn);

// ─────────────────────────────── drawing

/// The paper's rect on screen: what the camera's frame shows of it, as the
/// canvas lays that frame.
///
/// ↩️It was looked for in a capture, as the one big white block: a folder
/// opened as a cut of its own brings its background with it, and the pen
/// drew nothing there (12-24).
late Rect paper;

void findPaper(WidgetTester tester) {
  final onCanvas = inMainCanvas(find.byType(CameraFrameOverlay));
  final frame = tester.widget<CameraFrameOverlay>(onCanvas);
  final box = tester.renderObject<RenderBox>(onCanvas);
  paper = pointsBounds([
    for (final corner in cameraFrameCornersInViewport(
      pose: frame.pose,
      cameraFrameSize: frame.cameraFrameSize,
      viewport: frame.viewport,
    ))
      box.localToGlobal(corner),
  ]);
}

/// Fits the paper to the canvas and finds it — at frame 10 of the cut, where
/// no fade darkens it (the canvas shows a transition as it will play).
Future<void> fitCanvas(WidgetTester tester) async {
  sessionOf(tester).selectFrameIndex(10);
  await tester.tap(inMainCanvas(byKey('canvas-viewport-fit')));
  await settleReal(tester, 4);
  findPaper(tester);
}

/// A pen stroke through [points], given as fractions of the paper (0..1),
/// each at a time of its own.
///
/// ⚠️With no times given, every point is at 0: to the brush's steadying that
/// is one moment, and the ball of the guide's pictures was a dot (1098's
/// round's to 1110's, as looked at), its arc a straight line.
Future<void> penStroke(WidgetTester tester, List<Offset> points) async {
  Offset at(Offset f) =>
      Offset(paper.left + f.dx * paper.width, paper.top + f.dy * paper.height);
  final gesture = await tester.startGesture(
    at(points.first),
    kind: PointerDeviceKind.mouse,
  );
  const beat = Duration(milliseconds: 8);
  for (final (i, p) in points.indexed.skip(1)) {
    await gesture.moveTo(at(p), timeStamp: beat * i);
    await tester.pump(beat);
  }
  await gesture.up(timeStamp: beat * points.length);
  await tester.pump(const Duration(milliseconds: 50));
}

List<Offset> ellipse(Offset c, double rx, double ry, {int steps = 48}) => [
  for (var i = 0; i <= steps; i++)
    Offset(
      c.dx + rx * math.cos(2 * math.pi * i / steps),
      c.dy + ry * math.sin(2 * math.pi * i / steps),
    ),
];

List<Offset> line(Offset a, Offset b, {int steps = 24}) => [
  for (var i = 0; i <= steps; i++) Offset.lerp(a, b, i / steps)!,
];

/// A bounce arc from [a] to [b], peaking [lift] above them.
List<Offset> arc(Offset a, Offset b, double lift, {int steps = 32}) => [
  for (var i = 0; i <= steps; i++)
    Offset(
      a.dx + (b.dx - a.dx) * i / steps,
      a.dy + (b.dy - a.dy) * i / steps - lift * math.sin(math.pi * i / steps),
    ),
];

// ─────────────────────────────── the sample project

const cut1 = CutId('default-cut-1');
const cut2 = CutId('cut-2');
const ballLayer = LayerId('default-layer-1');
const conte1 = LayerId('c1-conte');
const conte2 = LayerId('c2-conte');

const ballFrames = 6;
const ballHold = 4;
const ballPath = [
  Offset(0.15, 0.30),
  Offset(0.27, 0.55),
  Offset(0.39, 0.78),
  Offset(0.51, 0.55),
  Offset(0.63, 0.30),
  Offset(0.75, 0.55),
];

typedef Words = ({
  String speaker,
  String line,
  String shadow,
  String field,
  String bounce,
});

Words wordsFor(AppLanguage language) => switch (language) {
  AppLanguage.ko => (
    speaker: '공',
    line: '통!',
    shadow: '그림자',
    field: '들판',
    bounce: '통',
  ),
  AppLanguage.ja => (
    speaker: 'ボール',
    line: 'ポン！',
    shadow: '影',
    field: '野原',
    bounce: 'ポン',
  ),
  AppLanguage.en => (
    speaker: 'Ball',
    line: 'Boing!',
    shadow: 'Shadow',
    field: 'Field',
    bounce: 'Boing',
  ),
  // French sets its `!` off with a space — a no-break one, so the `!`
  // never starts a line of its own.
  AppLanguage.fr => (
    speaker: 'Balle',
    line: 'Boing !',
    shadow: 'Ombre',
    field: 'Prairie',
    bounce: 'Boing',
  ),
  AppLanguage.zhHans => (
    speaker: '皮球',
    line: '嘭！',
    shadow: '影子',
    field: '原野',
    bounce: '嘭',
  ),
  AppLanguage.zhHant => (
    speaker: '皮球',
    line: '砰！',
    shadow: '影子',
    field: '原野',
    bounce: '砰',
  ),
};

const shadowLayer = LayerId('c1-shadow');

Frame cel(String id, {String? name}) =>
    Frame(id: FrameId(id), duration: 1, name: name);

Project sampleProject(AppLanguage language) {
  final base = createDefaultProject();
  final track = base.tracks.single;
  final first = track.cuts.single;
  final words = wordsFor(language);
  final one = first.copyWith(
    duration: ballFrames * ballHold,
    canvasSize: const CanvasSize(width: 1920, height: 1080),
    camera: CutCamera(
      keyframes: {
        0: CameraPose(center: CanvasPoint(x: 960, y: 540)),
        23: CameraPose(center: CanvasPoint(x: 960, y: 540), scale: 0.8),
      },
    ),
    layers: [
      // The ball's shadow: an attach layer under A, riding its timing.
      Layer(
        id: shadowLayer,
        name: words.shadow,
        frames: [for (var i = 0; i < ballFrames; i++) cel('shadow-$i')],
        timeline: const {},
        mark: const LayerMark(process: LayerProcess.key),
        attachedToLayerId: ballLayer,
        attachedPlacement: AttachedPlacement.below,
        attachedMode: AttachedMode.synced,
        baseFrameLinks: {
          for (var i = 0; i < ballFrames; i++)
            FrameId('ball-$i'): FrameId('shadow-$i'),
        },
      ),
      first.layers.first.copyWith(
        mark: const LayerMark(process: LayerProcess.key),
        frames: [
          for (var i = 0; i < ballFrames; i++) cel('ball-$i', name: '${i + 1}'),
        ],
        timeline: {
          for (var i = 0; i < ballFrames; i++)
            i * ballHold: TimelineExposure.drawing(
              FrameId('ball-$i'),
              length: ballHold,
            ),
        },
      ),
      Layer(
        id: conte1,
        name: 'Conte',
        kind: LayerKind.storyboard,
        mark: const LayerMark(process: LayerProcess.conte),
        frames: [cel('c1-p1'), cel('c1-p2')],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('c1-p1'), length: 12),
          12: const TimelineExposure.drawing(FrameId('c1-p2'), length: 12),
        },
      ),
      ...first.layers.skip(1),
    ],
  );
  final two = Cut(
    id: cut2,
    name: '2',
    duration: 36,
    canvasSize: const CanvasSize(width: 3840, height: 1080),
    camera: CutCamera(
      keyframes: {
        0: CameraPose(center: CanvasPoint(x: 960, y: 540)),
        35: CameraPose(center: CanvasPoint(x: 2880, y: 540)),
      },
    ),
    layers: [
      Layer(
        id: const LayerId('c2-a'),
        name: 'A',
        frames: const [],
        timeline: const {},
      ),
      Layer(
        id: conte2,
        name: 'Conte',
        kind: LayerKind.storyboard,
        frames: [cel('c2-p1')],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('c2-p1'), length: 36),
        },
      ),
      Layer(
        id: createInstructionLayer(cutId: cut2).id,
        name: createInstructionLayer(cutId: cut2).name,
        kind: LayerKind.instruction,
        frames: const [],
        timeline: const {},
        instructions: {
          0: const InstructionEvent(instructionId: 'pan', length: 36),
        },
      ),
      createCameraLayer(cutId: cut2),
    ],
  );
  final s1 = track.seLayers.first.copyWith(
    frames: [
      Frame(
        id: const FrameId('d1'),
        duration: 1,
        name: words.line,
        seName: words.speaker,
      ),
    ],
    // After the bounce: at the bounce itself it sat under the bounce's
    // sound, and the overview's canvas printed the two rows' name tags over
    // each other.
    timeline: {16: const TimelineExposure.drawing(FrameId('d1'), length: 8)},
  );
  return base.copyWith(
    name: 'Anicel',
    tracks: [
      track.copyWith(
        cuts: [one, two],
        seLayers: [s1, ...track.seLayers.skip(1)],
        transitionLayer: track.transitionLayer.copyWith(
          instructions: SplayTreeMap.of({
            0: const InstructionEvent(instructionId: 'fi', length: 6),
            54: const InstructionEvent(instructionId: 'fo', length: 6),
          }),
        ),
      ),
    ],
  );
}


/// The three plain layers of [firstMovesProject], the top one first.
const firstMovesLayers = [
  (LayerId('first-moves-c'), 'C', 6),
  (LayerId('first-moves-b'), 'B', 4),
  (LayerId('first-moves-a'), 'A', 3),
];

/// [sampleProject]'s first cut with three drawing layers and nothing drawn:
/// rows to take by the name and put elsewhere.
Project firstMovesProject(AppLanguage language) {
  final base = sampleProject(language);
  final track = base.tracks.single;
  final cut = track.cuts.first;
  const gone = [shadowLayer, ballLayer, conte1];
  Layer plain(LayerId id, String name, int hold) {
    final count = cut.duration ~/ hold;
    return Layer(
      id: id,
      name: name,
      mark: const LayerMark(process: LayerProcess.key),
      frames: [
        for (var i = 0; i < count; i++) cel('$id-$i', name: '${i + 1}'),
      ],
      timeline: {
        for (var i = 0; i < count; i++)
          i * hold: TimelineExposure.drawing(
            FrameId('$id-$i'),
            length: hold,
          ),
      },
    );
  }

  return base.copyWith(
    tracks: [
      track.copyWith(
        cuts: [
          cut.copyWith(
            layers: [
              for (final (id, name, hold) in firstMovesLayers.reversed)
                plain(id, name, hold),
              ...cut.layers.where((layer) => !gone.contains(layer.id)),
            ],
          ),
          ...track.cuts.skip(1),
        ],
      ),
    ],
  );
}

/// Draws the ball and its shadow, and the two cuts' conte panels, through
/// the pen.
Future<void> drawSample(WidgetTester tester) async {
  final s = sessionOf(tester);
  await fitCanvas(tester);
  s.selectLayer(ballLayer);
  for (var i = 0; i < ballFrames; i++) {
    s.selectFrameIndex(i * ballHold);
    await settle(tester, 3);
    await penStroke(tester, ellipse(ballPath[i], 0.045, 0.08));
    await settleReal(tester, 3);
  }
  // The shadow on the ground under each ball, on the attach layer.
  s.selectLayer(shadowLayer);
  for (var i = 0; i < ballFrames; i++) {
    s.selectFrameIndex(i * ballHold);
    await settle(tester, 3);
    final height = (0.86 - ballPath[i].dy) / 0.56;
    await penStroke(
      tester,
      ellipse(
        Offset(ballPath[i].dx, 0.89),
        0.05 - 0.02 * height,
        0.012,
      ),
    );
    await settleReal(tester, 3);
  }
  // Cut 1's conte: the fall, then the bounce.
  s.selectLayer(conte1);
  s.selectFrameIndex(0);
  await settle(tester, 3);
  await penStroke(tester, ellipse(const Offset(0.2, 0.25), 0.05, 0.09));
  await penStroke(
    tester,
    arc(const Offset(0.25, 0.3), const Offset(0.5, 0.8), 0.1),
  );
  await penStroke(
    tester,
    line(const Offset(0.05, 0.9), const Offset(0.95, 0.9)),
  );
  await settleReal(tester, 3);
  s.selectFrameIndex(12);
  await settle(tester, 3);
  await penStroke(tester, ellipse(const Offset(0.7, 0.4), 0.05, 0.09));
  await penStroke(
    tester,
    arc(const Offset(0.45, 0.85), const Offset(0.68, 0.48), 0.25),
  );
  await penStroke(
    tester,
    line(const Offset(0.05, 0.9), const Offset(0.95, 0.9)),
  );
  await settleReal(tester, 3);
  // Cut 2's conte: a wide field the camera pans across.
  s.selectCut(cut2);
  await settleReal(tester, 4);
  await fitCanvas(tester);
  s.selectLayer(conte2);
  s.selectFrameIndex(0);
  await settle(tester, 3);
  await penStroke(tester, [
    for (var i = 0; i <= 60; i++)
      Offset(i / 60, 0.6 - 0.12 * math.sin(i / 60 * 3 * math.pi).abs()),
  ]);
  await penStroke(
    tester,
    line(const Offset(0.0, 0.85), const Offset(1.0, 0.85)),
  );
  await penStroke(tester, ellipse(const Offset(0.8, 0.25), 0.02, 0.07));
  await settleReal(tester, 3);
}

// ─────────────────────────────── media

/// A wide sky over a green field — the background cut 2 pans across.
Future<String> writeBackground(WidgetTester tester, String name) async {
  final path = '${scratch.path}/$name.png';
  await tester.runAsync(() async {
    const w = 3840;
    const h = 1080;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, w + 0.0, h + 0.0),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          const Offset(0, h * 0.7),
          [const Color(0xFF8EC5EA), const Color(0xFFE3F1FA)],
        ),
    );
    final hills = Path()..moveTo(0, h * 0.7);
    for (var x = 0; x <= w; x += 40) {
      hills.lineTo(
        x.toDouble(),
        h * 0.62 + 60 * math.sin(x / w * 5 * math.pi),
      );
    }
    hills
      ..lineTo(w + 0.0, h + 0.0)
      ..lineTo(0, h + 0.0)
      ..close();
    canvas.drawPath(hills, Paint()..color = const Color(0xFF9CC77A));
    canvas.drawRect(
      const Rect.fromLTWH(0, h * 0.82, w + 0.0, h * 0.18),
      Paint()..color = const Color(0xFF7FAF5F),
    );
    final image = await recorder.endRecording().toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(data!.buffer.asUint8List());
  });
  return path;
}

/// A short falling tone — the bounce's sound.
String writeBoing(String name) {
  final path = '${scratch.path}/$name.wav';
  const rate = 44100;
  const samples = rate ~/ 2;
  final pcm = ByteData(samples * 2);
  var phase = 0.0;
  for (var i = 0; i < samples; i++) {
    final t = i / rate;
    final freq = 180 + 520 * math.exp(-t * 9);
    phase += 2 * math.pi * freq / rate;
    final v = math.sin(phase) * math.exp(-t * 5) * 0.8;
    pcm.setInt16(i * 2, (v * 32767).round(), Endian.little);
  }
  final header = ByteData(44);
  void ascii(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      header.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 36 + samples * 2, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, samples * 2, Endian.little);
  File(path).writeAsBytesSync([
    ...header.buffer.asUint8List(),
    ...pcm.buffer.asUint8List(),
  ]);
  return path;
}

/// The SE row the bounce's sound goes on, and the frame the ball lands.
final bounceRow = seLayerIdForTrack(const TrackId('default-track'), 2);
const bounceFrame = 2 * ballHold;

/// The field as cut 2's image layer, and the bounce's sound let go on S2's
/// cell where the ball lands — both through the import doors, so the media
/// pool lists them.
Future<void> placeMedia(WidgetTester tester, Words words) async {
  final s = sessionOf(tester);
  final field = await writeBackground(tester, words.field);
  final boing = writeBoing(words.bounce);
  s.selectCut(cut2);
  await settleReal(tester, 4);
  s.selectLayer(const LayerId('c2-a'));
  s.selectFrameIndex(0);
  await settle(tester, 3);
  await tester.runAsync(
    () => s.importDoors.importImageFile(
      path: field,
      destination: ImportDestination.activeCutLayer,
      copyIntoProject: true,
      lengthFrames: 36,
      rasterize: true,
    ),
  );
  await settleReal(tester, 30);
  s.selectCut(cut1);
  await settleReal(tester, 4);
  await tester.runAsync(
    () => s.importDoors.importSoundFile(
      path: boing,
      copyIntoProject: true,
      spot: SeCellSpot(
        layerId: bounceRow,
        trackFrame: bounceFrame,
        shownCell: bounceFrame,
      ),
    ),
  );
  await settleReal(tester, 20);
}

// ─────────────────────────────── crops

/// The bottom dock's cut, layer and frame groups, the ones the
/// getting-started page names: between them and what stands around them.
Rect toolbarRow(WidgetTester tester) {
  final cuts = tester.getRect(
    find.ancestor(
      of: byKey('cut-menu-button'),
      matching: find.byType(CommandPill),
    ),
  );
  final layers = handleRect(tester, 'timeline-toolbar-layer-group');
  final frames = handleRect(tester, 'timeline-toolbar-frame-group');
  return cuts.expandToInclude(frames).inflate((layers.left - cuts.right) / 2);
}

/// The open menus and the flyouts beside them, whole, with [under] — what
/// they were opened from — and room for their shadow: found by the surface
/// they all wear, so an entry added to one is in its picture. ↩️They were
/// framed by the keys of the entries somebody had thought of, and the cut's
/// ended in the middle.
Rect openMenus(WidgetTester tester, [String? under]) => [
  for (final surface in find.byWidgetPredicate(
    (widget) =>
        widget is Material &&
        widget.elevation == AppPopupSurface.elevation &&
        widget.color == AppPopupSurface.color,
  ).evaluate())
    tester.getRect(find.byElementPredicate((e) => e == surface)),
  if (under != null) handleRect(tester, under),
].reduce((all, one) => all.expandToInclude(one)).inflate(12);

/// The bottom dock down to its last row, with a little room under it.
Rect timelineRows(WidgetTester tester) {
  final dock = bottomDock(tester);
  var bottom = dock.top + 120;
  for (final e in find
      .namedWhere((name) => name.startsWith('timeline-layer-row-'))
      .evaluate()) {
    final box = e.renderObject as RenderBox?;
    if (box == null || !box.hasSize) continue;
    final r = box.localToGlobal(Offset.zero) & box.size;
    if (r.bottom > bottom && r.bottom <= dock.bottom) bottom = r.bottom;
  }
  return dockDownTo(tester, bottom);
}

/// Everything on screen whose string key, or name, starts with one of
/// [prefixes], as one rect.
Rect keyed(WidgetTester tester, List<String> prefixes) {
  Rect? all;
  bool chosen(String? handle) =>
      handle != null && prefixes.any(handle.startsWith);
  final found = find.byElementPredicate((e) {
    final key = e.widget.key;
    return chosen(key is ValueKey<String> ? key.value : null) ||
        chosen(nameOf(e));
  });
  for (final e in found.evaluate()) {
    final box = e.renderObject as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) continue;
    final r = box.localToGlobal(Offset.zero) & box.size;
    all = all?.expandToInclude(r) ?? r;
  }
  return all!;
}

/// The widgets keyed or named exactly [handle].
Finder byHandle(String handle) => find.byElementPredicate((e) {
  final key = e.widget.key;
  return (key is ValueKey<String> && key.value == handle) ||
      nameOf(e) == handle;
});

/// Where the one widget keyed or named exactly [handle] stands.
Rect handleRect(WidgetTester tester, String handle) =>
    tester.getRect(byHandle(handle).first);

/// [target] scrolled in as far as it takes and no further: the timeline's
/// command bar runs past the dock in a longer language, and what lies past
/// either edge comes in at that edge — what is on screen does not move.
Future<void> bringIn(WidgetTester tester, Finder target) async {
  for (final policy in [
    ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ScrollPositionAlignmentPolicy.keepVisibleAtStart,
  ]) {
    await Scrollable.ensureVisible(
      tester.element(target.first),
      alignmentPolicy: policy,
    );
  }
  await tester.pump();
}

/// The shared pill opened over the canvas for [within] and put away after it:
/// every other picture shows the canvas as the app opens it (I-228).
Future<void> withSharedPill(
  WidgetTester tester,
  Future<void> Function() within,
) async {
  final open = SharedPillScope.maybeOf(
    tester.element(byKey('timeline-shared-pill-button')),
  )!;
  open.openOn.value = open.inFront.first;
  await settleReal(tester, 4);
  await within();
  open.openOn.value = null;
  await settleReal(tester, 4);
}

/// Presses [key], a button of the shared pill, and puts the pill away. ⛔Not
/// for one that asks in a window what it is to do: with the button that
/// opened it gone, the answer does nothing (`confirmThenCommit`).
Future<void> pressShared(WidgetTester tester, String key) =>
    withSharedPill(tester, () async {
      await tester.tap(byKey(key));
      await settleReal(tester, 4);
    });

/// Each of [handles] as a picture of its own, `icon-<handle>.png` — a
/// button's face for the table row that says what it does (law-사이트,
/// 유저 2026-10-28: 「도구 막대 이런거 브러시 설명같은거 다 브러시 아이콘 스샷
/// 첨부해서 설명하면 알기쉬우니까 최대한 스샷으로」).
///
/// The transport's are taller than wide, one under another as they stand,
/// and a page draws every icon as tall as its line: cut square, theirs are as
/// large in it as the rest.
Future<void> iconShots(WidgetTester tester, List<String> handles) async {
  for (final handle in handles) {
    await bringIn(tester, byHandle(handle));
    final face = handleRect(tester, handle);
    await shot(
      tester,
      'icon-$handle',
      rect: transportButtons.contains(handle)
          ? Rect.fromCenter(
              center: face.center,
              width: face.width,
              height: face.width,
            )
          : face,
      ratio: 2,
    );
  }
}

/// The face of each workflow step's button ([workflowSteps]), as
/// `icon-<handle>.png` — one in a menu with its menu open over the window
/// ([GuideStep.under]), and shut again after. ⛔A face not on screen is an
/// error that names its step: the page would point at a button the app has
/// not.
Future<void> workflowIconShots(WidgetTester tester) async {
  for (final step in workflowSteps) {
    final under = step.under;
    if (under != null) {
      await bringIn(tester, byHandle(under));
      await tester.tap(byHandle(under).first);
      await settleReal(tester, 4);
    }
    Future<void> face() async {
      if (byHandle(step.icon).evaluate().isEmpty) {
        throw StateError(
          "the workflow step ${step.id}'s face ${step.icon} is not on screen",
        );
      }
      await iconShots(tester, [step.icon]);
    }

    await (sharedPillButtons.contains(step.icon)
        ? withSharedPill(tester, face)
        : face());
    if (under != null) {
      await closeWindow(tester);
    }
  }
}

/// The panel rail group [railId] holds, as `<name>.png`: alone on its rail
/// and as tall as what it shows, up to the rail — then the rail as it was.
///
/// Open under its neighbour, a lower panel ran past the rail's bottom and
/// its picture came out cut off below its first two rows.
Future<void> railPanelShot(
  WidgetTester tester,
  String railId,
  String name,
) => aloneOnRail(tester, railId, () => _grownShot(tester, railId, name));

/// Each of [tabs] of the rail group [railId] as `panel-<tab>.png`, alone on
/// its rail as in [railPanelShot] — and the group back on its first tab,
/// the one every group ships on.
Future<void> railTabShots(
  WidgetTester tester,
  String railId,
  List<String> tabs,
) => aloneOnRail(tester, railId, () async {
  for (final tab in tabs) {
    await tester.tap(byKey('panel-tab-$tab'));
    await settleReal(tester, 4);
    await _grownShot(tester, railId, 'panel-$tab');
  }
  await tester.tap(byKey('panel-tab-${tabs.first}'));
  await settleReal(tester, 4);
});

/// Runs [shoot] with the rail group [railId] the one open on its rail, then
/// opens and shuts the groups back as they were.
Future<void> aloneOnRail(
  WidgetTester tester,
  String railId,
  Future<void> Function() shoot,
) async {
  final toggled = [
    ..._openRailGroups(railId.substring(0, 'rail-L'.length))
        .where((id) => id != railId),
    if (byKey('rail-group-body-$railId').evaluate().isEmpty) railId,
  ];
  for (final id in toggled) {
    await tester.tap(byKey(railGroupButtonKey(id)));
    await tester.pump();
  }
  await settleReal(tester);
  await shoot();
  for (final id in toggled) {
    await tester.tap(byKey(railGroupButtonKey(id)));
    await tester.pump();
  }
  await settleReal(tester, 4);
}

/// The open rail group [railId] as `<name>.png`, pulled as tall as what it
/// shows for the picture and put back after.
Future<void> _grownShot(
  WidgetTester tester,
  String railId,
  String name,
) async {
  final body = byKey('rail-group-body-$railId');
  final grip = byKey('dock-resize-$railId-height');
  final before = tester.getRect(body).height;
  final hidden = _hiddenBelow(body);
  if (hidden > 0) {
    await tester.drag(grip, Offset(0, hidden));
    await settleReal(tester, 4);
  }
  await shot(tester, name, rect: tester.getRect(body), ratio: 2);
  final grown = tester.getRect(body).height - before;
  if (grown > 0) {
    await tester.drag(grip, Offset(0, -grown));
    await settleReal(tester, 4);
  }
}

/// The rail groups open on the rail whose ids start with [side].
List<String> _openRailGroups(String side) => [
  for (final element in find.byElementPredicate((e) {
    final key = e.widget.key;
    return key is ValueKey<String> &&
        key.value.startsWith('rail-group-body-$side');
  }).evaluate())
    (element.widget.key! as ValueKey<String>).value.substring(
      'rail-group-body-'.length,
    ),
];

/// How much of what [body] shows lies below its bottom: the most any one
/// of its up-and-down scrollers can still scroll.
double _hiddenBelow(Finder body) => [
  0.0,
  for (final element in find
      .descendant(of: body, matching: find.byType(Scrollable))
      .evaluate())
    if ((element as StatefulElement).state case final ScrollableState s
        when s.position.axis == Axis.vertical)
      s.position.maxScrollExtent,
].reduce(math.max);

/// The tool rail's buttons, top to bottom: the history and view buttons,
/// then the tools.
const railButtons = [
  'undo-button',
  'redo-button',
  'rail-onion-skin-button',
  'rail-deselect-button',
  'rail-confirm-button',
  'rail-visibility-solo-button',
];
const toolNames = [
  'brush',
  'eraser',
  'eyedropper',
  'fill',
  'text',
  'shape',
  'guide',
  'select',
  'move',
  'cut',
];

/// Every tool rail button's face, and for each tool the two panels that
/// follow it — its library (rail-L1) and its settings (rail-L2) — as
/// `tool-<name>-library.png` · `tool-<name>-settings.png`. A library that
/// says it holds nothing is not pictured.
Future<void> toolShots(WidgetTester tester) async {
  await iconShots(tester, [
    ...railButtons,
    for (final tool in toolNames) 'tool-$tool-button',
  ]);
  for (final tool in toolNames) {
    // The eraser's two panels are the brush's, pixel for pixel.
    if (tool == 'eraser') {
      continue;
    }
    await tester.tap(byKey('tool-$tool-button'));
    await settleReal(tester, 4);
    // With no guide the guide tool's two panels are an empty line each:
    // one of each kind, the perspective one picked, shows what they hold.
    final made = tool == 'guide' ? await _addGuides(tester) : 0;
    final saysEmpty = find
        .descendant(
          of: byKey('rail-group-body-rail-L1'),
          matching: find.byType(EmptyStateText),
        )
        .evaluate()
        .isNotEmpty;
    if (!saysEmpty) {
      await railPanelShot(tester, 'rail-L1', 'tool-$tool-library');
    }
    await railPanelShot(tester, 'rail-L2', 'tool-$tool-settings');
    for (var i = 0; i < made; i += 1) {
      await tester.tap(byKey('undo-button'));
      await settleReal(tester, 4);
    }
  }
  final guidesLeft = find.byElementPredicate((e) {
    final key = e.widget.key;
    return key is ValueKey<String> && key.value.startsWith('guide-row-');
  });
  if (guidesLeft.evaluate().isNotEmpty) {
    throw StateError('the guides made for the guide tool outlived its shots');
  }
  await tester.tap(byKey('tool-brush-button'));
  await settleReal(tester, 4);
}

/// Every rail button's face; the right rail's panels tab by tab — the
/// colour panel and the palettes, the onion skin; the left rail's tool
/// sizes; and the canvas's view pill with each of its buttons.
Future<void> panelShots(WidgetTester tester) async {
  await iconShots(tester, [for (final id in railIds) railGroupButtonKey(id)]);
  await railTabShots(tester, 'rail-R1', ['color', 'color-palette']);
  await railTabShots(tester, 'rail-R4', ['onion-skin']);
  // 🗣️유저 2026-12-14: the tool sizes stand under the tool settings, a
  // button of their own on the left strip.
  await railTabShots(tester, 'rail-L3', ['tool-size']);
  // A sheet panel carries a canvas and a view pill of its own, the same
  // buttons under the same keys: with every rail group shut, the floor's
  // is the only one.
  final open = _openRailGroups('rail-');
  for (final id in open) {
    await tester.tap(byKey(railGroupButtonKey(id)));
    await tester.pump();
  }
  await settleReal(tester);
  await shot(
    tester,
    'view-pill',
    rect: keyed(tester, viewButtons).inflate(6),
    ratio: 2,
  );
  await iconShots(tester, viewButtons);
  for (final id in open) {
    await tester.tap(byKey(railGroupButtonKey(id)));
    await tester.pump();
  }
  await settleReal(tester, 4);
}

/// The rail groups as they ship, left then right, top to bottom.
const railIds = [
  'rail-L1',
  'rail-L2',
  'rail-L3',
  'rail-L4',
  'rail-L5',
  'rail-R1',
  'rail-R2',
  'rail-R3',
  'rail-R4',
  'rail-R5',
];

/// The canvas view pill's buttons, left to right.
const viewButtons = [
  'canvas-viewport-fit',
  'canvas-viewport-reset',
  'canvas-viewport-zoom-out',
  'canvas-viewport-zoom-in',
  'canvas-viewport-rotate-ccw',
  'canvas-viewport-rotate-cw',
  'canvas-viewport-rotate-reset',
  'canvas-viewport-flip',
  'canvas-viewport-flip-vertical',
  'canvas-paper-color-button',
  'canvas-pasteboard-color-button',
  'canvas-backdrop-color-button',
];

/// The timeline's command pills — each whole, each button's face, and the
/// menu the layer pill opens from its name — and the transport buttons
/// beside them.
Future<void> timelineShots(WidgetTester tester) async {
  await withSharedPill(tester, () async {
    for (final pill in ['layer', 'frame', 'shared']) {
      await bringIn(tester, byHandle('timeline-toolbar-$pill-group'));
      await shot(
        tester,
        'pill-$pill',
        rect: handleRect(tester, 'timeline-toolbar-$pill-group').inflate(2),
        ratio: 2,
      );
    }
    await iconShots(tester, [
      'timeline-toolbar-add-layer-button',
      ...framePillButtons,
      ...sharedPillButtons,
      ...transportButtons,
    ]);
  });
  await barToItsStart(tester);
  await tester.tap(byKey('timeline-layer-menu-button'));
  await settleReal(tester, 4);
  await shot(
    tester,
    'menu-layer',
    rect: openMenus(tester, 'timeline-layer-menu-button'),
    ratio: 2,
  );
  await closeWindow(tester);
}

/// The ball layer's row in the rail, its cells from the label to the
/// blend, as `layer-row.png`; and the top strip's two menus, each open
/// under its button, as `menu-project.png` · `menu-settings.png`.
Future<void> rowAndMenuShots(WidgetTester tester) async {
  await shot(
    tester,
    'layer-row',
    rect: handleRect(tester, 'timeline-layer-row-$ballLayer').inflate(2),
    ratio: 2,
  );
  for (final menu in ['project', 'settings']) {
    await tester.tap(byKey('top-strip-$menu-button'));
    await settleReal(tester, 4);
    await shot(
      tester,
      'menu-$menu',
      rect: openMenus(tester, 'top-strip-$menu-button'),
      ratio: 2,
    );
    await closeWindow(tester);
  }
}

/// The two drags that move a layer, the hand still down in each: ① the
/// first, which selects its row, over ② the second, which carries the row to
/// the line it will land on — `select-then-move.png`, with the numbers and
/// no words.
///
/// 🗣️유저 2026-12-19 (the-guide-shows-the-first-moves-first): 「우리 앱이
/// 애초에 레이어를 선택하고 이동한다는, 일반적으로 첫 드래그가 바로
/// 레이어이동인 일반앱이랑 다르니까 이런 기본조작들은 페이지에서 알기쉬운곳에
/// 보여지게하고싶어」.
///
/// ⛔Each drag is asked whether it did what its picture says: a picture of a
/// row that was not selected, or that moved at the first drag, is not taken.
Future<void> firstMovesShot(WidgetTester tester) async {
  final s = sessionOf(tester);
  final (carried, name, _) = firstMovesLayers[1];
  List<LayerId> order() => [
    for (final layer in s.requireActiveCut.layers) layer.id,
  ];
  final before = order();
  final rows = keyed(tester, [
    for (final (id, _, _) in firstMovesLayers) 'timeline-layer-row-$id',
  ]);
  final frame = Rect.fromLTRB(
    rows.left,
    rows.top - 6,
    // Short of the SE row's line above (frame 16), whose foot would show.
    rows.left + menuShotWidth - 66,
    rows.bottom + 10,
  );
  final label = find.descendant(
    of: byHandle('timeline-layer-row-$carried').first,
    matching: find.text(name),
  );
  final grip = tester.getCenter(label.first);
  const ratio = 2.0;

  Future<(ui.Image, TestGesture)> held(Offset by) async {
    final hand = await tester.startGesture(grip, kind: PointerDeviceKind.mouse);
    for (var i = 1; i <= 12; i++) {
      await hand.moveTo(grip + by * (i / 12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await settleReal(tester, 4);
    await gridsLaid(tester);
    final picture = await tester.runAsync(
      () => _pictured(tester, frame, ratio),
    );
    return (picture!, hand);
  }

  final (selecting, first) = await held(const Offset(26, 3));
  await first.up();
  await settleReal(tester, 4);
  final selected = s.rowSelectionVerbs.rowSelection.value;
  if (selected.length != 1 || selected.single != LayerRowAddress(carried)) {
    throw StateError('the first drag selected $selected, not $name\'s row');
  }
  if (order().toString() != before.toString()) {
    throw StateError('the first drag moved a layer');
  }

  final row = handleRect(tester, 'timeline-layer-row-$carried');
  // To the top edge of the row above, where the line between rows shows: in
  // a row's middle the drop is ON it, and attaches (`rowBandUnder`).
  final (moving, second) = await held(Offset(34, -row.height * 1.42));
  await second.up();
  await settleReal(tester, 4);
  if (order().indexOf(carried) != before.indexOf(carried) + 1) {
    throw StateError('the second drag did not move $name past the row above');
  }

  await tester.runAsync(
    () async => _write(
      await _numbered([selecting, moving], ratio),
      'select-then-move',
    ),
  );
}

/// [pictures] one under another, each with its number at its left.
Future<ui.Image> _numbered(List<ui.Image> pictures, double ratio) async {
  final colours = buildAppTheme().colorScheme;
  final margin = 44 * ratio;
  final gap = 14 * ratio;
  final width = margin + pictures.first.width;
  final height =
      pictures.fold(0.0, (sum, picture) => sum + picture.height) +
      gap * (pictures.length - 1);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width, height),
    Paint()..color = colours.surface,
  );
  var top = 0.0;
  for (final (index, picture) in pictures.indexed) {
    canvas.drawImage(picture, Offset(margin, top), Paint());
    final at = Offset(margin / 2, top + picture.height / 2);
    canvas.drawCircle(at, 13 * ratio, Paint()..color = colours.primary);
    final number = TextPainter(
      text: TextSpan(
        text: '${index + 1}',
        style: buildAppTheme().textTheme.titleMedium!.copyWith(
          fontSize: 16 * ratio,
          height: 1,
          fontWeight: FontWeight.bold,
          color: colours.onPrimary,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    number.paint(canvas, at - Offset(number.width / 2, number.height / 2));
    top += picture.height + gap;
  }
  return recorder.endRecording().toImage(width.round(), height.round());
}

/// The settings menu with each of its drawers open over it, as
/// `menu-<drawer>.png`; the work settings window as `work-settings.png`;
/// and each tab of Preferences as `prefs-<tab>.png`, as tall as it is.
Future<void> settingsShots(WidgetTester tester) async {
  for (final drawer in ['project-settings', 'window-panels']) {
    await tester.tap(byKey('top-strip-settings-button'));
    await settleReal(tester, 4);
    await tester.tap(byKey('menu-$drawer'));
    await settleReal(tester, 4);
    await shot(
      tester,
      'menu-$drawer',
      rect: openMenus(tester, 'top-strip-settings-button'),
      ratio: 2,
    );
    await _closeMenus(tester);
  }

  await tester.tap(byKey('top-strip-settings-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('menu-work-settings'));
  await settle(tester, 10);
  await settleReal(tester, 4);
  await shot(
    tester,
    'work-settings',
    rect: windowBody(tester, byKey('work-settings-window')),
    ratio: 2,
  );
  await closeWindow(tester);

  await tester.tap(byKey('top-strip-settings-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('menu-edit-preferences'));
  await settle(tester, 10);
  await settleReal(tester, 4);
  for (final tab in [
    'input',
    'autosave',
    'audio',
    'language',
    'display',
    'memory',
  ]) {
    final key = byKey('preferences-section-$tab');
    if (key.evaluate().isEmpty) continue;
    await tester.tap(key);
    await settleReal(tester, 4);
    await scrolledWindowShot(
      tester,
      'prefs-$tab',
      byKey('preferences-dialog'),
    );
  }
  await tester.tap(byKey('preferences-close'));
  await settleReal(tester, 4);
}

/// The effects button's menu as `menu-effects.png`; then the ball layer
/// with a blur and two position keys, its lanes open (`lanes.png`), the
/// second key's edit window (`key-edit.png`) and the transform graph
/// (`lane-graph.png`) — and all of it taken away again.
Future<void> effectsShots(WidgetTester tester) async {
  final s = sessionOf(tester);
  final history = s.historyManager;
  final before = history.undoCount;
  final layer = ballLayer.value;
  s.selectLayer(ballLayer);
  await settleReal(tester, 4);
  await openEffectsMenu(tester);
  await openTheBlurs(tester);
  await shot(
    tester,
    'menu-effects',
    rect: openMenus(tester, 'timeline-effects-button'),
    ratio: 2,
  );
  // An effect added shows itself: the row's lanes open with it.
  await tester.tap(byKey('add-effect-blur'));
  await settleReal(tester, 4);
  await barToItsStart(tester);
  final lanes = find.named('timeline-lane-toggle-$layer');
  final twirl = find.named('timeline-lane-group-toggle-$layer-transform-group');
  if (twirl.evaluate().isEmpty) {
    await tester.tap(lanes);
    await settleReal(tester, 4);
  }
  // The Transform group opens folded. Its rows are built as they scroll
  // in, so each is brought in first.
  await tester.ensureVisible(twirl);
  await settleReal(tester, 4);
  await tester.tap(twirl);
  await settleReal(tester, 4);
  final position = byKey('timeline-lane-key-toggle-$layer-position');
  await tester.ensureVisible(position);
  await settleReal(tester, 4);
  // The first key by its ◆, the second by a value typed where the lane has
  // keys — elsewhere, so the graph has a slope to show.
  s.selectFrameIndex(4);
  await settleReal(tester, 4);
  await tester.tap(position);
  await settleReal(tester, 4);
  s.selectFrameIndex(16);
  s.laneVerbs.setLaneValueAt(
    ballLayer,
    'position',
    16,
    '1300, 540',
    frameIsGlobal: false,
    description: 'Set Position at frame 17',
    scaleLinked: false,
  );
  await settleReal(tester, 4);
  await shot(tester, 'lanes', rect: bottomDock(tester), ratio: 2);

  final second = byKey('timeline-lane-key-$layer-position-16');
  await tester.ensureVisible(second);
  await settleReal(tester, 4);
  await tester.tap(second);
  await settleReal(tester, 4);
  await pressShared(tester, 'shared-edit-button');
  await settle(tester, 10);
  await settleReal(tester, 4);
  await shot(
    tester,
    'key-edit',
    rect: windowBody(tester, find.byType(AppWindow).last),
    ratio: 2,
  );
  await closeWindow(tester);

  final graph = find.named('timeline-lane-group-graph-$layer-transform-group');
  await tester.ensureVisible(graph);
  await settleReal(tester, 4);
  await tester.tap(graph);
  await settleReal(tester, 4);
  await shot(tester, 'lane-graph', rect: bottomDock(tester), ratio: 2);
  await tester.tap(graph);
  await settleReal(tester, 4);

  // Back to before the blur: what opened the lanes went with it, or they
  // are shut by hand.
  while (history.undoCount > before) {
    await tester.tap(byKey('undo-button'));
    await settleReal(tester, 4);
  }
  if (twirl.evaluate().isNotEmpty) {
    await tester.ensureVisible(lanes);
    await settleReal(tester, 4);
    await tester.tap(lanes);
    await settleReal(tester, 4);
  }
  s.selectFrameIndex(9);
  await settleReal(tester, 4);
  await barToItsStart(tester);
  await rowsToTheirStart(tester);
}

/// The bar's Fx button brought in and pressed: the bar scrolls once it runs
/// past the dock, as it does in a longer language.
Future<void> openEffectsMenu(WidgetTester tester) async {
  final fx = byKey('timeline-effects-button');
  await bringIn(tester, fx);
  await tester.tap(fx);
  await settleReal(tester, 4);
}

/// The open Fx list's blurs, two levels down (I-224-Q1): 映像 ▸, then
/// ブラー＆シャープ ▸ — a tap on a level's row opens it, as a hover does.
Future<void> openTheBlurs(WidgetTester tester) async {
  await tester.tap(byKey('fx-of-picture'));
  await settleReal(tester, 4);
  await tester.tap(byKey('fx-category-blurAndSharpen'));
  await settleReal(tester, 4);
}

/// The command bar scrolled back to its start, where it opens.
Future<void> barToItsStart(WidgetTester tester) async {
  final bar = find
      .ancestor(of: byKey('cut-menu-button'), matching: find.byType(Scrollable))
      .evaluate()
      .map((e) => (e as StatefulElement).state as ScrollableState)
      .firstWhere((s) => s.position.axis == Axis.horizontal);
  bar.position.jumpTo(0);
  await settleReal(tester, 4);
}

/// The timeline's rows and frames scrolled back to their start, where the
/// scene found them: a lane brought in scrolls them ([WidgetTester
/// .ensureVisible]) and its row shut leaves them there, and a linked cut
/// made, looked at on the storyboard and undone leaves the rows a row down.
///
/// 🗣️guide-shots-show-the-timeline-with-no-blocks ⑤ (관제 2026-11-30: the
/// sound picture's Camera row cut off at the top): the frames stood one on
/// from the effects' lanes, and the rows a row down from the layer kinds,
/// in every picture after them — the folder's, the conte layer's and the
/// sound's.
Future<void> rowsToTheirStart(WidgetTester tester) async {
  final scrollers = {
    for (final row in [
      byHandle('timeline-layer-row-$ballLayer'),
      byHandle('timeline-row-$ballLayer-cells'),
    ])
      for (final element in find
          .ancestor(of: row.first, matching: find.byType(Scrollable))
          .evaluate())
        (element as StatefulElement).state as ScrollableState,
  };
  if (scrollers.isEmpty) {
    throw StateError('the timeline\'s rows were not found to scroll back');
  }
  for (final scroll in scrollers) {
    scroll.position.jumpTo(scroll.position.minScrollExtent);
  }
  await settleReal(tester, 4);
}

/// The ball in a folder (`folder.png`); an adjustment layer with a blur over
/// it (`adjustment-layer.png`); the cut pill's menu (`menu-cut.png`); and a
/// linked cut made from cut 1, beside it on the storyboard
/// (`linked-cut.png`) — each taken away again before the next.
Future<void> layerKindShots(WidgetTester tester) async {
  final s = sessionOf(tester);
  final history = s.historyManager;
  final before = history.undoCount;
  Future<void> undoAll() async {
    while (history.undoCount > before) {
      await tester.tap(byKey('undo-button'));
      await settleReal(tester, 4);
    }
    s.selectLayer(ballLayer);
    s.selectFrameIndex(9);
    await settleReal(tester, 4);
  }

  s.selectLayer(ballLayer);
  await settleReal(tester, 4);
  groupTheActiveRowIntoAFolder(s);
  await settleReal(tester, 4);
  await shot(tester, 'folder', rect: timelineRows(tester), ratio: 2);
  await undoAll();

  await tester.tap(byKey('timeline-toolbar-add-layer-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('add-layer-kind-adjustment'));
  await settleReal(tester, 4);
  await openEffectsMenu(tester);
  await openTheBlurs(tester);
  await tester.tap(byKey('add-effect-blur'));
  await settleReal(tester, 4);
  await barToItsStart(tester);
  await shot(tester, 'adjustment-layer', rect: timelineRows(tester), ratio: 2);
  await undoAll();

  await tester.tap(byKey('cut-menu-button'));
  await settleReal(tester, 4);
  await shot(
    tester,
    'menu-cut',
    rect: menuShot(tester),
    ratio: 2,
  );
  await tester.tap(byKey('add-cut-create-linked'));
  await settleReal(tester, 4);
  // Its window asks the name first (I-100-Q1).
  await tester.tap(byKey('new-cut-ok-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('timeline-mode-storyboard-button'));
  await settleReal(tester);
  await shot(
    tester,
    'linked-cut',
    rect: dockDownTo(
      tester,
      keyed(tester, ['storyboard-track-label-row-']).bottom,
    ),
    ratio: 2,
  );
  await tester.tap(byKey('timeline-mode-timeline-button'));
  await settleReal(tester);
  s.selectCut(cut1);
  await undoAll();
  await rowsToTheirStart(tester);
}

/// Escape until no menu is left open: a drawer shuts before its menu.
Future<void> _closeMenus(WidgetTester tester) async {
  for (var i = 0; i < 3 && _openMenuRows().isNotEmpty; i++) {
    await closeWindow(tester);
  }
}

Iterable<Element> _openMenuRows() => find.byElementPredicate((e) {
  final key = e.widget.key;
  return key is ValueKey<String> && key.value.startsWith('menu-');
}).evaluate();

/// An open window's body as `<name>.png`, what its scroller hides below
/// pieced on under it: the content as tall as it is. Its scrollbar's lane is
/// left empty — nothing is left to scroll in the picture.
Future<void> scrolledWindowShot(
  WidgetTester tester,
  String name,
  Finder window,
) async {
  const ratio = 2.0;
  final body = windowBody(tester, window);
  final bar = find
      .descendant(of: window, matching: find.byType(ContentScrollbar))
      .first;
  final scroller = find
      .descendant(of: bar, matching: find.byType(Scrollable))
      .first;
  final position = tester.state<ScrollableState>(scroller).position;
  final hidden = position.maxScrollExtent;
  if (hidden == 0) {
    // Down to the content and its padding: a short tab left the window's
    // fixed height empty below it.
    final scroll = tester.widget<SingleChildScrollView>(
      find.descendant(of: bar, matching: find.byType(SingleChildScrollView))
          .first,
    );
    final content = tester.getRect(find.byWidget(scroll.child!));
    final padding = scroll.padding?.resolve(TextDirection.ltr).bottom ?? 0;
    await shot(
      tester,
      name,
      rect: Rect.fromLTRB(
        body.left,
        body.top,
        body.right,
        math.min(body.bottom, content.bottom + padding),
      ),
      ratio: ratio,
    );
    return;
  }
  final view = tester.getRect(scroller);
  final lane = Rect.fromLTRB(
    view.right,
    view.top,
    tester.getRect(bar).right,
    view.bottom,
  );
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  // [from]'s [src] (screen) drawn into [dst] (the picture), both logical.
  void put(ui.Image from, Rect src, Rect dst) => canvas.drawImageRect(
    from,
    Rect.fromLTRB(
      src.left * ratio,
      src.top * ratio,
      src.right * ratio,
      src.bottom * ratio,
    ),
    Rect.fromLTRB(
      (dst.left - body.left) * ratio,
      (dst.top - body.top) * ratio,
      (dst.right - body.left) * ratio,
      (dst.bottom - body.top) * ratio,
    ),
    Paint(),
  );
  var last = (await tester.runAsync(() => _capture(tester, ratio: ratio)))!;
  // [r]'s columns between [top] and [bottom].
  Rect band(Rect r, double top, double bottom) =>
      Rect.fromLTRB(r.left, top, r.right, bottom);
  final above = band(body, body.top, view.bottom);
  put(last, above, above);
  // The window's sides down the hidden part, and the lane empty top to
  // bottom: the last row of each, stretched — the thumb never reaches it.
  final edge = band(body, view.bottom - 1 / ratio, view.bottom);
  put(last, edge, band(body, view.bottom, view.bottom + hidden));
  put(
    last,
    band(lane, edge.top, edge.bottom),
    band(lane, view.top, view.bottom + hidden),
  );
  var shown = view.height;
  while (shown < view.height + hidden) {
    final offset = math.min(shown, hidden);
    position.jumpTo(offset);
    await settleReal(tester, 4);
    last = (await tester.runAsync(() => _capture(tester, ratio: ratio)))!;
    put(
      last,
      band(view, view.top + shown - offset, view.bottom),
      band(view, view.top + shown, view.top + offset + view.height),
    );
    shown = offset + view.height;
  }
  if (body.bottom > view.bottom) {
    put(
      last,
      band(body, view.bottom, body.bottom),
      band(body, view.bottom + hidden, body.bottom + hidden),
    );
  }
  position.jumpTo(0);
  await settleReal(tester, 4);
  await tester.runAsync(() async {
    final picture = await recorder.endRecording().toImage(
      (body.width * ratio).round(),
      ((body.height + hidden) * ratio).round(),
    );
    await _write(picture, name);
  });
}

/// The frame pill's buttons, left to right.
const framePillButtons = [
  'new-frame-button',
  'blank-exposure-button',
  'toggle-mark-one-button',
  'toggle-mark-button',
  'push-blocks-button',
  'pull-blocks-button',
  'set-comma-1-button',
  'set-comma-2-button',
  'set-comma-3-button',
  'set-comma-4-button',
  'set-comma-n-button',
];

/// The shared pill's buttons, left to right.
const sharedPillButtons = [
  'shared-edit-button',
  'shared-auto-name-button',
  'shared-cut-button',
  'shared-copy-button',
  'shared-paste-independent-button',
  'shared-paste-linked-button',
  'shared-unlink-button',
  'shared-duplicate-button',
  'shared-merge-button',
  'shared-delete-button',
  'shared-colour-edit-button',
  'shared-nudge-up',
  'shared-nudge-down',
  'shared-nudge-left',
  'shared-nudge-right',
];

/// The timeline's transport, left to right.
const transportButtons = [
  'playback-skip-to-start-button',
  'playback-play-button',
  'playback-loop-toggle',
  'timeline-camera-view-button',
  'playback-record-voice-button',
];

/// One symmetry guide and one perspective guide, the second picked as an
/// added guide is: how many undos take them away again.
Future<int> _addGuides(WidgetTester tester) async {
  await tester.tap(byKey('guide-add-symmetry'));
  await settleReal(tester, 4);
  await tester.tap(byKey('guide-add-perspective'));
  await settleReal(tester, 4);
  return 2;
}

/// How wide a menu's picture is: the menu and the rows it was opened over.
const menuShotWidth = 820.0;

/// An open menu with the dock's left part behind it, down to its end or, where
/// that is lower, to [bottom].
Rect menuShot(WidgetTester tester, [double bottom = 0]) {
  final menu = openMenus(tester);
  final dock = bottomDock(tester);
  return Rect.fromLTRB(
    dock.left,
    math.min(menu.top, dock.top),
    dock.left + menuShotWidth,
    math.max(menu.bottom, bottom),
  );
}

// ─────────────────────────────── scenes

/// An open window ([AppWindow]) down to its action bar — the window found
/// by [window]; its buttons are left out.
Rect windowBody(WidgetTester tester, Finder window) {
  final column = find
      .descendant(of: window, matching: find.byType(Column))
      .first;
  final panel = tester.getRect(column);
  final footer = tester.getRect(
    find.byWidget(tester.widget<Column>(column).children.last),
  );
  return Rect.fromLTRB(panel.left, panel.top, panel.right, footer.top);
}

Future<void> closeWindow(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await settleReal(tester, 4);
}

/// Every scene of the guide in [language] — the body of a `<lang>_test.dart`.
void guideShots(AppLanguage language) {
  ScaledTestBinding.ensureInitialized();
  setUpAll(() async {
    await loadTheAppFaces();
    await loadMonospace();
    await loadIcons();
  });

  test(
    'guide shortcuts, ${language.name}',
    () {
      writeShortcutTable(outRoot, language);
      writeShortcutKeymap(outRoot);
      writeWorkflowSteps(outRoot, language);
    },
  );

  pictureScene(
    'the storyboard at work, ${language.name}',
    (tester) async {
      outDir = '$outRoot/${language.name}/img';
      Directory(outDir).createSync(recursive: true);
      final words = wordsFor(language);
      await pumpApp(tester, sampleProject(language), language);
      final s = sessionOf(tester);
      await drawSample(tester);
      await placeMedia(tester, words);

      // The storyboard step as it is worked: the conte layer stood on, the
      // cuts in a row below, the conte sheet beside the canvas.
      s.selectCut(cut1);
      await settleReal(tester, 4);
      s.selectLayer(conte1);
      s.selectFrameIndex(9);
      await tester.tap(byKey('timeline-mode-storyboard-button'));
      await settleReal(tester);
      await dragGrip(tester, 'bottom', const Offset(0, 183));
      await dragGrip(tester, 'rail-R2', const Offset(-240, 0));
      await dragGrip(tester, 'rail-R2-height', const Offset(0, 860));
      await settleReal(tester);
      final panel = tester.getRect(timesheetPanel());
      await tester.tap(byKey('timeline-mode-conte-button'));
      await settleReal(tester);
      await fitCanvas(tester);

      // The sheet brought up to read: as wide as its panel, from the top of
      // the page, so the panels' words show beside their pictures.
      final wheel = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        wheel.hover(Offset(panel.center.dx, panel.top + 190)),
      );
      for (var tick = 0; tick < 4; tick++) {
        await tester.sendEventToBinding(wheel.scroll(const Offset(0, -120)));
      }
      await tester.pump();
      await settleReal(tester);
      await shot(tester, 'overview-conte');
    },
  );

  pictureScene(
    'the first moves, ${language.name}',
    (tester) async {
      outDir = '$outRoot/${language.name}/img';
      Directory(outDir).createSync(recursive: true);
      await pumpApp(tester, firstMovesProject(language), language);
      sessionOf(tester).selectCut(cut1);
      await settleReal(tester, 4);
      await firstMovesShot(tester);
    },
  );

  pictureScene(
    'guide shots, ${language.name}',
    (tester) async {
      outDir = '$outRoot/${language.name}/img';
      Directory(outDir).createSync(recursive: true);
      final words = wordsFor(language);
      await pumpApp(tester, sampleProject(language), language);
      final s = sessionOf(tester);
      await drawSample(tester);
      await placeMedia(tester, words);

      // Cut 1 as you work on it.
      s.selectCut(cut1);
      await settleReal(tester, 4);
      await fitCanvas(tester);
      s.selectLayer(ballLayer);
      s.selectFrameIndex(9);
      await settleReal(tester);
      await shot(tester, 'overview');
      await shot(tester, 'toolbar', rect: toolbarRow(tester), ratio: 2);
      await toolShots(tester);
      await panelShots(tester);

      // The panels' edges, pointed at: lit where a drag resizes.
      await hoverShot(
        tester,
        'resize-bottom',
        'bottom',
        (edge) => Rect.fromLTRB(
          edge.left,
          edge.top - 80,
          edge.left + 760,
          edge.bottom + 70,
        ),
      );
      await hoverShot(
        tester,
        'resize-side',
        'rail-R2',
        (edge) => Rect.fromLTRB(
          edge.left - 200,
          edge.top - 8,
          edge.right + 340,
          edge.bottom + 8,
        ),
      );
      await shot(tester, 'timeline', rect: timelineRows(tester), ratio: 2);
      await timelineShots(tester);
      await workflowIconShots(tester);
      await rowAndMenuShots(tester);
      await settingsShots(tester);
      await effectsShots(tester);
      await layerKindShots(tester);

      // The conte layer: its row stood on, in its second panel.
      s.selectLayer(conte1);
      s.selectFrameIndex(13);
      await settleReal(tester, 4);
      await shot(tester, 'conte-layer', rect: timelineRows(tester), ratio: 2);
      s.selectLayer(ballLayer);
      s.selectFrameIndex(9);
      await settleReal(tester, 4);

      // The sound: S2's lanes open, the bounce's waveform under it.
      await tester.tap(find.named('timeline-lane-toggle-${bounceRow.value}'));
      await settleReal(tester, 10);
      await shot(tester, 'sound', rect: timelineRows(tester), ratio: 2);
      await tester.tap(find.named('timeline-lane-toggle-${bounceRow.value}'));
      await settleReal(tester, 4);

      // The Edit button on a line of dialogue: S1's block, its window.
      s.selectLayer(seLayerIdForTrack(const TrackId('default-track'), 1));
      s.selectFrameIndex(18);
      await settleReal(tester, 4);
      await pressShared(tester, 'shared-edit-button');
      // Past the window's fade in: caught early, the timeline showed
      // through it.
      await settle(tester, 10);
      await settleReal(tester, 4);
      await shot(
        tester,
        'se-edit',
        rect: windowBody(tester, byKey('instance-edit-dialog')),
        ratio: 2,
      );
      await closeWindow(tester);
      s.selectLayer(ballLayer);
      s.selectFrameIndex(9);
      await settleReal(tester, 4);

      // The labels: the A row's label menu, open over the rows.
      final markButton = 'timeline-layer-mark-${ballLayer.value}';
      await tester.tap(find.named(markButton));
      await settleReal(tester, 4);
      await shot(
        tester,
        'labels',
        rect: menuShot(tester, timelineRows(tester).bottom),
        ratio: 2,
      );
      await closeWindow(tester);

      // Adding a layer: the kinds and the attach layers.
      await tester.tap(byKey('timeline-toolbar-add-layer-button'));
      await settleReal(tester, 4);
      await shot(
        tester,
        'add-layer',
        rect: menuShot(tester),
        ratio: 2,
      );
      await closeWindow(tester);

      // Cut 2: the image layer, the pan, the fade out.
      s.selectCut(cut2);
      await settleReal(tester, 4);
      await fitCanvas(tester);
      s.selectFrameIndex(18);
      await settleReal(tester, 20);
      await shot(tester, 'overview-cut2');
      await shot(tester, 'timeline-cut2', rect: timelineRows(tester), ratio: 2);

      // The canvas size of this cut.
      await tapToolbarButton(
        tester,
        const ValueKey<String>('resize-cut-canvas-button'),
      );
      await settleReal(tester, 4);
      await shot(
        tester,
        'canvas-size',
        rect: windowBody(tester, byKey('canvas-size-dialog')),
        ratio: 2,
      );
      await closeWindow(tester);

      // The media pool, down to its last file.
      await tester.tap(byKey(railGroupButtonKey('rail-R3')));
      await settleReal(tester);
      final pool = tester.getRect(byKey('rail-group-body-rail-R3'));
      final files = keyed(tester, ['media-asset-row-']);
      await shot(
        tester,
        'media-pool',
        rect: Rect.fromLTRB(pool.left, pool.top, pool.right, files.bottom + 8),
        ratio: 2,
      );
      await tester.tap(byKey(railGroupButtonKey('rail-R3')));
      await settleReal(tester, 4);

      // The storyboard: the cuts in a row, each with its conte — taken
      // while the dock still has the height to show them.
      s.selectCut(cut1);
      await settleReal(tester, 4);
      s.selectFrameIndex(9);
      await tester.tap(byKey('timeline-mode-storyboard-button'));
      await settleReal(tester);
      await shot(
        tester,
        'storyboard',
        rect: dockDownTo(
          tester,
          keyed(tester, ['storyboard-track-label-row-']).bottom,
        ),
        ratio: 2,
      );

      // The sheets, made big the way a person would: the timeline lower,
      // the sheet's rail wider and taller.
      await dragGrip(tester, 'bottom', const Offset(0, 300));
      await dragGrip(tester, 'rail-R2', const Offset(-560, 0));
      await dragGrip(tester, 'rail-R2-height', const Offset(0, 860));
      await settleReal(tester);
      // The sheet's tab host goes when another tab shows: the place is
      // the panel's, kept from before.
      final sheetPanel = tester.getRect(timesheetPanel());
      await shot(tester, 'timesheet', rect: sheetPanel, ratio: 2);
      await tester.tap(byKey('timeline-mode-conte-button'));
      await settleReal(tester);
      await shot(tester, 'conte-paper', rect: sheetPanel, ratio: 2);

      // Export — the window holds no path: where it goes is asked when
      // Export is pressed.
      await tester.tap(byKey('top-strip-project-button'));
      await settleReal(tester, 4);
      await tester.tap(byKey('menu-file-export'));
      await settleReal(tester, 10);
      // Past the cut's fade in, which opens on black.
      await tester.tap(byKey('export-transport-track'));
      await settleReal(tester, 10);
      await shot(
        tester,
        'export',
        rect: windowBody(tester, find.byType(AppWindow).last),
      );

      // The same window on its Cels tab.
      await tester.tap(byKey('export-tab-cels'));
      await settleReal(tester, 10);
      await shot(
        tester,
        'export-cels',
        rect: windowBody(tester, find.byType(AppWindow).last),
      );
    },
  );
}
