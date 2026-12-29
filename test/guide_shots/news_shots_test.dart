@Skip('pictures of the news, not a check: how to run them is at the head')
library;

import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kMiddleMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_canvas_scrollbar_settings.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/import/media_import_planner.dart'
    show ImportDestination;
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/theme/app_theme.dart'
    show AppColors, AppTypography;
import 'package:anicel/src/ui/widgets/app_window.dart' show AppWindow;

import '../helpers/app_faces.dart';
import '../helpers/panel_finders.dart';
import '../helpers/rail_group_button.dart';
import '../helpers/scaled_test_binding.dart';
import 'guide_material_shots.dart' show openFolder, writeCutFolders;
import 'guide_shots.dart';

/// The pictures of what's new (`assets/launch/<language>/whats_new.md`), in
/// every language, drawn as the guide's are (guide_shots.dart):
///
///   NEWS_OUT=build/news \
///     flutter test --run-skipped test/guide_shots/news_shots_test.dart
///
/// writes `<language>/` and each picture's name there (default `build/news`), where
/// tool/board_news.dart takes them from. A picture stays while its version's
/// news does: the next version's scenes take the place of these.
///
/// 🗣️유저 2026-12-20 (the-news-shows-pictures-and-a-draft-the-user-publishes):
/// 「새로운 기능 내역? 최대한 그림자료로도 보여주고싶거든?」.
const _orange = 0xFFE8743B;

final _root = Platform.environment['NEWS_OUT'] ?? 'build/news';

void main() {
  ScaledTestBinding.ensureInitialized();
  setUpAll(() async {
    await loadTheAppFaces();
    await loadMonospace();
    await loadIcons();
  });

  for (final language in AppLanguage.values) {
    pictureScene(
      'what the new effects draw, ${language.name}',
      (tester) async {
        await _open(tester, language, _plain(sampleProject(language)));
        await _glowPictures(tester);
        await _effectPictures(tester);
      },
    );

    pictureScene(
      'the canvas with its bars and without, ${language.name}',
      (tester) async {
        await _open(tester, language, sampleProject(language));
        await drawSample(tester);
        await _barPictures(tester);
        await _selectionPicture(tester);
      },
    );

    pictureScene(
      'the strips in pills, ${language.name}',
      (tester) async {
        await _open(tester, language, sampleProject(language));
        await drawSample(tester);
        await _stripPictures(tester);
      },
    );

    pictureScene(
      "the camera's moves on the canvas, ${language.name}",
      (tester) async {
        await _open(tester, language, _across(sampleProject(language)));
        await placeMedia(tester, wordsFor(language));
        await _cameraPicture(tester);
      },
    );

    pictureScene(
      "a cut's name and time on the picture, ${language.name}",
      (tester) async {
        await _open(tester, language, _stamped(sampleProject(language)));
        await placeMedia(tester, wordsFor(language));
        await _burnInPicture(tester);
      },
    );

    pictureScene(
      'the panels on the left, ${language.name}',
      (tester) async {
        await _open(tester, language, sampleProject(language));
        await _foldedPictures(tester);
        await aloneOnRail(tester, 'rail-L2', () => _curvePicture(tester));
      },
    );

    pictureScene(
      "the timeline's own buttons, ${language.name}",
      (tester) async {
        await _open(tester, language, sampleProject(language));
        await _addLayerPicture(tester);
        await _transportPicture(tester);
      },
    );

    pictureScene(
      'folders opened as bundles, ${language.name}',
      (tester) async {
        await _open(tester, language, sampleProject(language));
        await _bundlePicture(tester);
      },
    );
  }
}

Future<void> _open(
  WidgetTester tester,
  AppLanguage language,
  Project project,
) async {
  outDir = '$_root/${language.name}';
  Directory(outDir).createSync(recursive: true);
  // The camera's path marks the paper's middle, still as it stands.
  _showCameraPath(CameraPathShow.off);
  addTearDown(
    () => CameraPathSettings.settings.value = const CameraPathSettings(),
  );
  await pumpApp(tester, project, language);
}

void _showCameraPath(CameraPathShow show) =>
    CameraPathSettings.settings.value = CameraPathSettings(show: show);

/// [sample]'s first cut with nothing over the paper but what is drawn: no
/// fade, and the camera's frame on the paper's own edge.
Project _plain(Project sample) {
  final track = sample.tracks.single;
  return sample.copyWith(
    tracks: [
      track.copyWith(
        cuts: [
          track.cuts.first.copyWith(
            camera: CutCamera(
              keyframes: {0: CameraPose(center: CanvasPoint(x: 960, y: 540))},
            ),
          ),
        ],
        transitionLayer: track.transitionLayer.copyWith(
          instructions: SplayTreeMap.of({}),
        ),
      ),
    ],
  );
}

/// [sample] with its V row's burn-in on.
Project _stamped(Project sample) {
  final track = sample.tracks.single;
  return sample.copyWith(
    tracks: [
      track.copyWith(burnIn: track.burnIn.copyWith(enabled: true)),
    ],
  );
}

/// Where [_across]'s camera frame has its top left corner at the first frame,
/// in the wide cut's own pixels, and how large the frame is.
const _setsOut = Offset(28, 22);
const _frameScale = 0.7;

/// [sample] with the wide cut's camera going down across the field, its frame
/// smaller than the field on every side.
Project _across(Project sample) {
  final track = sample.tracks.single;
  final [one, two] = track.cuts;
  CameraPose at(Offset corner) => CameraPose(
    center: CanvasPoint(
      x: corner.dx + 960 * _frameScale,
      y: corner.dy + 540 * _frameScale,
    ),
    scale: _frameScale,
  );
  return sample.copyWith(
    tracks: [
      track.copyWith(
        cuts: [
          one,
          two.copyWith(
            camera: CutCamera(
              keyframes: {
                0: at(_setsOut),
                35: at(_setsOut + const Offset(1500, 240)),
              },
            ),
          ),
        ],
      ),
    ],
  );
}

/// [box], in fractions of the paper, as a rect of the window.
Rect _onPaper(Rect box) => Rect.fromLTRB(
  paper.left + box.left * paper.width,
  paper.top + box.top * paper.height,
  paper.left + box.right * paper.width,
  paper.top + box.bottom * paper.height,
);

/// What [draw] draws on 1920 × 1080, on the cut as a row named [name] — the
/// row in hand after.
Future<void> _lay(
  WidgetTester tester,
  String name,
  void Function(Canvas) draw,
) async {
  final s = sessionOf(tester);
  final path = '${scratch.path}/$name.png';
  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder));
    final image = await recorder.endRecording().toImage(1920, 1080);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(data!.buffer.asUint8List());
  });
  s.selectFrameIndex(0);
  await settle(tester, 3);
  await tester.runAsync(
    () => s.importDoors.importImageFile(
      path: path,
      destination: ImportDestination.activeCutLayer,
      copyIntoProject: true,
      lengthFrames: ballHold,
      rasterize: true,
    ),
  );
  await settleReal(tester, 30);
}

/// The whole paper, [width] pixels wide.
Future<void> _paperShot(WidgetTester tester, String name, double width) =>
    shot(
      tester,
      name,
      rect: _onPaper(const Rect.fromLTRB(0, 0, 1, 1)),
      ratio: width / paper.width,
    );

/// One [kind] on the row in hand, the only one it wears, [values] over the
/// ones it is added with.
Future<void> _wear(
  WidgetTester tester,
  EffectKind kind,
  Map<String, double> values,
) async {
  final s = sessionOf(tester);
  final row = s.activeLayer!.id;
  s.effectsAndFx.updateLayerEffects(row, const []);
  s.effectsAndFx.addEffectToActiveLayer(kind);
  await settleReal(tester, 4);
  var effect = s.activeLayer!.effects.single;
  for (final MapEntry(:key, :value) in values.entries) {
    effect = effect.withParameter(key, EffectParameter(value: value));
  }
  s.effectsAndFx.updateLayerEffects(row, [effect]);
  await settleReal(tester, 14);
}

/// Letters on a dark ground, then the light they give off
/// (`glow-before.png` · `glow.png`).
Future<void> _glowPictures(WidgetTester tester) async {
  await fitCanvas(tester);
  sessionOf(tester).selectLayer(ballLayer);
  await _lay(tester, 'NIGHT', _night);
  await _paperShot(tester, 'glow-before', 640);
  await _wear(tester, EffectKind.glow, {
    'glowThreshold': 50,
    'glowRadius': 160,
    'glowIntensity': 0.8,
  });
  await _paperShot(tester, 'glow', 640);
}

/// The same picture through one effect after another
/// (`effect-<name>.png`), and the letters through those that read an edge.
Future<void> _effectPictures(WidgetTester tester) async {
  final s = sessionOf(tester);
  Future<void> each(
    String name,
    EffectKind kind,
    Map<String, double> values,
  ) async {
    await _wear(tester, kind, values);
    await _paperShot(tester, 'effect-$name', 400);
  }

  s.layerSwitches.toggleLayerVisibility(s.activeLayer!.id);
  await _lay(tester, 'WORD', (canvas) => _letters(canvas, _outline));
  await _paperShot(tester, 'effect-none', 400);
  await each('minimax', EffectKind.minimax, {
    'minimaxOperation': 1,
    'minimaxRadius': 9,
    'minimaxChannel': 5,
  });
  await each('drop-shadow', EffectKind.dropShadow, {
    'shadowDistance': 36,
    'shadowSoftness': 40,
  });
  await each('wave-warp', EffectKind.waveWarp, {
    'waveHeight': 52,
    'waveWidth': 520,
  });
  s.layerSwitches.toggleLayerVisibility(s.activeLayer!.id);
  await _lay(tester, 'SKY', _bands);
  await each('mosaic', EffectKind.mosaic, {
    'horizontalBlocks': 32,
    'verticalBlocks': 18,
  });
  await each('venetian-blinds', EffectKind.venetianBlinds, {
    'wipeCompletion': 45,
    'blindsDirection': 30,
    'blindsWidth': 120,
  });
}

/// The app's name as large as the paper is wide, in [ink].
void _letters(Canvas canvas, Paint ink) {
  final word = TextPainter(
    text: TextSpan(
      text: 'Anicel',
      style: TextStyle(
        fontFamily: AppTypography.bundledFamily,
        fontWeight: FontWeight.w700,
        fontSize: 480,
        foreground: ink,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  word.paint(
    canvas,
    Offset((1920 - word.width) / 2, (1080 - word.height) / 2),
  );
}

final _outline = Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = 8
  ..color = const Color(0xFF1F1F1F);

/// Lit letters over a dark ground, a lamp each side of them.
void _night(Canvas canvas) {
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 1920, 1080),
    Paint()..color = const Color(0xFF10142B),
  );
  _letters(canvas, Paint()..color = const Color(0xFFFFF1C9));
  for (final (at, colour) in const [
    (Offset(230, 190), _orange),
    (Offset(1690, 880), 0xFF58C4F2),
  ]) {
    canvas.drawCircle(at, 64, Paint()..color = Color(colour));
  }
}

/// An evening sky, its colours in bands, with the sun in it.
void _bands(Canvas canvas) {
  const colours = [
    Color(0xFF2B2F6B),
    Color(0xFF5A4B9A),
    Color(0xFFB0578D),
    Color(_orange),
    Color(0xFFF5B841),
    Color(0xFF7DB9E8),
  ];
  for (final (i, colour) in colours.indexed) {
    canvas.drawRect(
      Rect.fromLTWH(0, i * 180, 1920, 180),
      Paint()..color = colour,
    );
  }
  canvas.drawCircle(
    const Offset(1180, 520),
    230,
    Paint()..color = const Color(0xFFFFF1C9),
  );
}

/// The canvas with its two bars, and the same with the bars off
/// (`scrollbars-shown.png` · `scrollbars-hidden.png`).
Future<void> _barPictures(WidgetTester tester) async {
  sessionOf(tester).selectCut(cut1);
  await settleReal(tester, 4);
  await fitCanvas(tester);
  final upright = tester.getRect(
    inMainCanvas(byKey('canvas-panbar-vertical')),
  );
  final flat = tester.getRect(
    inMainCanvas(byKey('canvas-panbar-horizontal')),
  );
  final around = Rect.fromLTRB(
    paper.left - 24,
    paper.top - 24,
    upright.right + 5,
    flat.bottom + 5,
  );
  addTearDown(
    () => AppCanvasScrollbarSettings.settings.value =
        const AppCanvasScrollbarSettings(),
  );
  for (final (shown, name) in const [(true, 'shown'), (false, 'hidden')]) {
    AppCanvasScrollbarSettings.settings.value = AppCanvasScrollbarSettings(
      shown: shown,
    );
    await settleReal(tester, 6);
    await shot(
      tester,
      'scrollbars-$name',
      rect: around,
      ratio: 640 / around.width,
    );
  }
}

/// The window's upper left, its strips' corner, with no panel open beside
/// the canvas.
Future<Rect> _stripsCorner(WidgetTester tester) async {
  for (final id in const ['rail-L1', 'rail-L2']) {
    if (byKey('rail-group-body-$id').evaluate().isNotEmpty) {
      await tester.tap(byKey(railGroupButtonKey(id)));
      await tester.pump();
    }
  }
  await settleReal(tester, 6);
  await fitCanvas(tester);
  return const Rect.fromLTWH(0, 0, 720, 450);
}

/// The strips' buttons in their pills as the app comes (`strips.png`), then
/// the paper drawn
/// past the canvas's edges: with the strips' ground (`strips-ground.png`),
/// and with the pills alone on it (`strips-alone.png`).
/// ⚠️The pair's `strips-before.png` is the version before's own: drawn in
/// its checkout by the same corner.
Future<void> _stripPictures(WidgetTester tester) async {
  final corner = await _stripsCorner(tester);
  final ratio = 960 / corner.width;
  await shot(tester, 'strips', rect: corner, ratio: ratio);
  await tester.tap(inMainCanvas(byKey('canvas-viewport-reset')));
  await settleReal(tester, 4);
  // …and carried under both strips.
  final hand = await tester.startGesture(
    const Offset(400, 300),
    kind: PointerDeviceKind.mouse,
    buttons: kMiddleMouseButton,
  );
  for (var i = 1; i <= 4; i++) {
    await hand.moveBy(const Offset(-28, -20));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await hand.up();
  final settings = AppColors.accentSettings;
  final came = settings.value;
  addTearDown(() => settings.value = came);
  for (final (name, ground) in [
    ('strips-ground', true),
    ('strips-alone', false),
  ]) {
    settings.value = came.copyWith(stripGround: ground);
    await settleReal(tester, 6);
    await shot(tester, name, rect: corner, ratio: ratio);
  }
}

/// The ball selected, and the brush in hand again: the selection's buttons
/// still under it (`selection-pill.png`).
Future<void> _selectionPicture(WidgetTester tester) async {
  final tool = tester
      .widget<EditorTopStrip>(find.byType(EditorTopStrip))
      .brushTool!;
  final brush = tool.value;
  await fitCanvas(tester);
  tool.value = brush.copyWith(tool: CanvasTool.select);
  await settleReal(tester, 2);
  final marquee = _onPaper(const Rect.fromLTRB(0.12, 0.08, 0.42, 0.42));
  final hand = await tester.startGesture(
    marquee.topLeft,
    kind: PointerDeviceKind.mouse,
  );
  for (var i = 1; i <= 8; i++) {
    await hand.moveTo(Offset.lerp(marquee.topLeft, marquee.bottomRight, i / 8)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await hand.up();
  await settleReal(tester, 4);
  tool.value = brush;
  await settleReal(tester, 6);
  final around = marquee
      .expandToInclude(handleRect(tester, 'selection-pill'))
      .inflate(36);
  await shot(tester, 'selection-pill', rect: around, ratio: 640 / around.width);
}

/// The way the camera's corner goes over the wide cut, its move written along
/// it and an arrow at its end (`camera-path.png`).
Future<void> _cameraPicture(WidgetTester tester) async {
  final s = sessionOf(tester);
  _showCameraPath(CameraPathShow.spaceAndTime);
  s.selectCut(cut2);
  await settleReal(tester, 4);
  await fitCanvas(tester);
  s.selectFrameIndex(0);
  await settleReal(tester, 6);
  findPaper(tester);
  final pixel = paper.width / (1920 * _frameScale);
  final way = Rect.fromLTWH(
    paper.left + (300 - _setsOut.dx) * pixel,
    paper.top - (_setsOut.dy + 20) * pixel,
    1400 * pixel,
    640 * pixel,
  );
  await shot(tester, 'camera-path', rect: way, ratio: 1300 / way.width);
}

/// The second cut as it plays, its name and its times at the top right: its
/// own frame's, then the film's (`burn-in.png`).
Future<void> _burnInPicture(WidgetTester tester) async {
  sessionOf(tester).selectCut(cut2);
  await settleReal(tester, 4);
  await fitCanvas(tester);
  await _paperShot(tester, 'burn-in', 800);
}

/// The left rail's two panels, then the upper one folded to its tabs
/// (`panel-open.png` · `panel-folded.png`) — the timeline pulled down, for
/// both to stand whole.
Future<void> _foldedPictures(WidgetTester tester) async {
  await dragGrip(tester, 'bottom', const Offset(0, 300));
  if (byKey('rail-group-body-rail-L2').evaluate().isEmpty) {
    await tester.tap(byKey(railGroupButtonKey('rail-L2')));
    await settleReal(tester, 6);
  }
  final upper = tester.getRect(byKey('rail-group-body-rail-L1'));
  final lower = tester.getRect(byKey('rail-group-body-rail-L2'));
  final open = Rect.fromLTRB(
    upper.left,
    upper.top,
    upper.right,
    math.min(lower.bottom, bottomDock(tester).top - 4),
  );
  await shot(tester, 'panel-open', rect: open, ratio: 1.5);
  await tester.tap(byKey('rail-L1-collapse'));
  await settleReal(tester, 6);
  await shot(tester, 'panel-folded', rect: open, ratio: 1.5);
  await tester.tap(byKey('rail-L1-collapse'));
  await settleReal(tester, 6);
}

/// The brush's settings with the size's curves open
/// (`pressure-curve.png`).
Future<void> _curvePicture(WidgetTester tester) async {
  final panel = tester.getRect(byKey('rail-group-body-rail-L2'));
  final button = byKey('brush-tool-pressure-size');
  await tester.ensureVisible(button);
  await settleReal(tester, 4);
  await tester.tap(button);
  await settleReal(tester, 6);
  final window = openMenus(tester);
  await shot(
    tester,
    'pressure-curve',
    rect: Rect.fromLTRB(
      panel.left,
      panel.top,
      math.max(panel.right, window.right + 8),
      window.bottom + 8,
    ),
    ratio: 1.5,
  );
  await closeWindow(tester);
}

/// The kinds a new layer is of (`add-layer.png`).
Future<void> _addLayerPicture(WidgetTester tester) async {
  sessionOf(tester).selectLayer(ballLayer);
  await settleReal(tester, 4);
  await tester.tap(byKey('timeline-toolbar-add-layer-button'));
  await settleReal(tester, 6);
  await shot(
    tester,
    'add-layer',
    rect: openMenus(tester, 'timeline-toolbar-add-layer-button'),
    ratio: 2,
  );
  await closeWindow(tester);
}

/// The timeline's left end, the playback's buttons down it
/// (`playback-buttons.png`).
Future<void> _transportPicture(WidgetTester tester) async {
  final dock = bottomDock(tester);
  await shot(
    tester,
    'playback-buttons',
    rect: Rect.fromLTWH(dock.left, dock.top, 460, dock.height),
    ratio: 1.5,
  );
}

/// Two cuts' folders in the import window, a bundle each — the second by the
/// window's own button (`import-bundles.png`).
Future<void> _bundlePicture(WidgetTester tester) async {
  final [first, second] = await writeCutFolders(tester);
  await openFolder(tester, first);
  FolderPicker.debugFolderPicker = ({String? initialDirectory}) async =>
      FolderGrant.granted(path: second);
  await tester.tap(byKey('import-add-folder'));
  await settleReal(tester, 40);
  // Its list alone, past the column of where each goes and past the last file.
  final window = windowBody(tester, find.byType(AppWindow).last);
  final next = tester.getRect(find.text(AppText.strings.imBake).first);
  await shot(
    tester,
    'import-bundles',
    rect: Rect.fromLTRB(
      window.left,
      window.top,
      next.left - 8,
      window.top + window.height * 0.37,
    ),
    ratio: 2,
  );
}
