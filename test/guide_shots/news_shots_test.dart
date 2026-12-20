@Skip('pictures of the news, not a check: how to run them is at the head')
library;

import 'dart:collection';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/import/media_import_planner.dart'
    show ImportDestination;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';

import '../helpers/app_faces.dart';
import '../helpers/named_finders.dart';
import '../helpers/panel_finders.dart';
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
const _blue = 0xFF3C78C8;

final _root = Platform.environment['NEWS_OUT'] ?? 'build/news';

void main() {
  setUpAll(() async {
    await loadTheAppFaces();
    await loadMonospace();
    await loadIcons();
  });

  for (final language in AppLanguage.values) {
    testWidgets(
      'what the effects draw, ${language.name}',
      (tester) async {
        await _open(tester, language, _plain(sampleProject(language)));
        await _opacityPictures(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'what a blur reads past the paper, ${language.name}',
      (tester) async {
        await _open(tester, language, _plain(sampleProject(language)));
        await _borderPictures(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'the effects menu and the keys, ${language.name}',
      (tester) async {
        await _open(tester, language, _plain(sampleProject(language)));
        await _menuPicture(tester);
        await _keyPastePicture(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'the conte paper at the playhead, ${language.name}',
      (tester) async {
        await _open(tester, language, sampleProject(language));
        await _contePictures(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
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
  CameraPathSettings.settings.value = const CameraPathSettings(
    show: CameraPathShow.off,
  );
  addTearDown(
    () => CameraPathSettings.settings.value = const CameraPathSettings(),
  );
  await pumpApp(tester, project, language);
}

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

/// Drags out a filled ellipse of [color], its box given as fractions of the
/// paper.
Future<void> _ball(WidgetTester tester, Rect box, int color) async {
  final tool = tester
      .widget<EditorTopStrip>(find.byType(EditorTopStrip))
      .brushTool!;
  final before = tool.value;
  tool.value = before.copyWith(
    tool: CanvasTool.fillShape,
    fillShape: CanvasShapeKind.ellipse,
    color: color,
  );
  await settleReal(tester, 2);
  Offset at(Offset f) =>
      Offset(paper.left + f.dx * paper.width, paper.top + f.dy * paper.height);
  final gesture = await tester.startGesture(
    at(box.topLeft),
    kind: PointerDeviceKind.mouse,
  );
  for (var i = 1; i <= 8; i++) {
    await gesture.moveTo(at(Offset.lerp(box.topLeft, box.bottomRight, i / 8)!));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await settleReal(tester, 6);
  tool.value = before;
  await settleReal(tester, 2);
}

/// [box], in fractions of the paper, as a rect of the window.
Rect _onPaper(Rect box) => Rect.fromLTRB(
  paper.left + box.left * paper.width,
  paper.top + box.top * paper.height,
  paper.left + box.right * paper.width,
  paper.top + box.bottom * paper.height,
);

/// The ball layer's one blur, with [values] over its defaults.
Future<void> _blur(
  WidgetTester tester,
  EditorSessionManager s,
  Map<String, double> values,
) async {
  final layer = s.activeLayer!;
  var next = layer.effects.single;
  for (final MapEntry(:key, :value) in values.entries) {
    next = next.withParameter(key, EffectParameter(value: value));
  }
  s.effectsAndFx.updateLayerEffects(layer.id, [next]);
  await settleReal(tester, 10);
}

/// Two balls, blurred: 「Effect Opacity」 at three values
/// (`effect-opacity-<percent>.png`).
Future<void> _opacityPictures(WidgetTester tester) async {
  final s = sessionOf(tester);
  await fitCanvas(tester);
  s.selectLayer(ballLayer);
  s.selectFrameIndex(0);
  await settleReal(tester, 4);
  await _ball(tester, const Rect.fromLTRB(0.06, 0.24, 0.35, 0.76), _orange);
  await _ball(tester, const Rect.fromLTRB(0.26, 0.50, 0.42, 0.785), _blue);
  s.effectsAndFx.addEffectToActiveLayer(EffectKind.blur);
  await settleReal(tester, 4);
  // Beside the paper's middle, which the canvas marks.
  const crop = Rect.fromLTRB(0.03, 0.16, 0.45, 0.85);
  for (final percent in [100, 50, 0]) {
    await _blur(tester, s, {
      'blurriness': 60,
      'effectOpacity': percent.toDouble(),
    });
    await shot(
      tester,
      'effect-opacity-$percent',
      rect: _onPaper(crop),
      ratio: 360 / (crop.width * paper.width),
    );
  }
}

/// A background as large as the paper, blurred: each word of 「Border Type」
/// (`border-type-<word>.png`).
Future<void> _borderPictures(WidgetTester tester) async {
  final s = sessionOf(tester);
  // The paper is found by its white, so before the background lies on it.
  await fitCanvas(tester);
  final path = await _background(tester);
  s.selectLayer(ballLayer);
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
  s.effectsAndFx.addEffectToActiveLayer(EffectKind.blur);
  await settleReal(tester, 4);
  for (final (index, word) in const [
    'black',
    'replicate',
    'reflect',
    'wrap-around',
  ].indexed) {
    await _blur(tester, s, {
      'blurriness': 200,
      'effectOpacity': 100,
      'repeatEdgePixels': index.toDouble(),
    });
    // Its right edge, where each word reads something else.
    const crop = Rect.fromLTRB(0.6, 0.1, 1, 0.7);
    await shot(
      tester,
      'border-type-$word',
      rect: _onPaper(crop),
      ratio: 480 / (crop.width * paper.width),
    );
  }
}

/// A sky, 1920 × 1080, a ball just inside its right edge and a dark wall
/// along its left: what is past the right edge — nothing, the edge again, the
/// picture turned over, its far side — is another colour each time.
Future<String> _background(WidgetTester tester) async {
  final path = '${scratch.path}/BG.png';
  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(
        const Rect.fromLTWH(0, 0, 1920, 1080),
        Paint()..color = const Color(0xFF7DB9E8),
      )
      ..drawRect(
        const Rect.fromLTWH(0, 0, 400, 1080),
        Paint()..color = const Color(0xFF2B2F6B),
      )
      ..drawCircle(
        const Offset(1735, 430),
        170,
        Paint()..color = const Color(_orange),
      );
    final image = await recorder.endRecording().toImage(1920, 1080);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(data!.buffer.asUint8List());
  });
  return path;
}

/// 「Effects」, open as far as its blurs (`effects-menu.png`).
Future<void> _menuPicture(WidgetTester tester) async {
  sessionOf(tester).selectLayer(ballLayer);
  await settleReal(tester, 4);
  await openEffectsMenu(tester);
  await openTheBlurs(tester);
  await shot(
    tester,
    'effects-menu',
    rect: keyed(
      tester,
      ['timeline-effects-button', 'fx-', 'add-effect-'],
    ).inflate(12),
    ratio: 2,
  );
  await closeWindow(tester);
  await barToItsStart(tester);
}

/// The ball's position keyed at frames 1, 13 and 21, and the first key
/// pasted at 5 (`key-paste.png`).
Future<void> _keyPastePicture(WidgetTester tester) async {
  final s = sessionOf(tester);
  final layer = ballLayer.value;
  s.selectLayer(ballLayer);
  for (final (frame, at) in [(0, '500'), (12, '900'), (20, '1300')]) {
    s.laneVerbs.setLaneValueAt(
      ballLayer,
      'position',
      frame,
      '$at, 540',
      frameIsGlobal: false,
      description: 'Set Position',
      scaleLinked: false,
    );
  }
  await settleReal(tester, 4);
  await tester.tap(find.named('timeline-lane-toggle-$layer'));
  await settleReal(tester, 4);
  final twirl = find.named('timeline-lane-group-toggle-$layer-transform-group');
  await tester.ensureVisible(twirl);
  await settleReal(tester, 4);
  await tester.tap(twirl);
  await settleReal(tester, 4);
  final first = byKey('timeline-lane-key-$layer-position-0');
  await tester.ensureVisible(first);
  await settleReal(tester, 4);
  await tester.tap(first);
  await settleReal(tester, 4);
  await tester.tap(byKey('shared-copy-button'));
  await settleReal(tester, 4);
  s.selectFrameIndex(4);
  await settleReal(tester, 4);
  await tester.tap(byKey('shared-paste-independent-button'));
  await settleReal(tester, 6);
  // From the frames' numbers down to the pasted lane, past the cut's end.
  final dock = bottomDock(tester);
  final lane = tester.getRect(byKey('timeline-lane-key-$layer-position-4'));
  final end = tester.getRect(byKey('timeline-lane-key-$layer-position-20'));
  await shot(
    tester,
    'key-paste',
    rect: Rect.fromLTRB(
      dock.left,
      dock.top + 36,
      end.right + 5 * (end.center.dx - lane.center.dx) / 16,
      lane.center.dy + 14,
    ),
    ratio: 2,
  );
}

/// The conte paper turned to the playhead's cell, its cut and its seconds
/// washed (`conte-playhead.png`).
Future<void> _contePictures(WidgetTester tester) async {
  final s = sessionOf(tester);
  await drawSample(tester);
  s.selectCut(cut1);
  await settleReal(tester, 4);
  s.selectLayer(conte1);
  s.selectFrameIndex(13);
  await dragGrip(tester, 'rail-R2', const Offset(-240, 0));
  await dragGrip(tester, 'rail-R2-height', const Offset(0, 860));
  await settleReal(tester);
  final panel = tester.getRect(timesheetPanel());
  await tester.tap(byKey('timeline-mode-conte-button'));
  await settleReal(tester);
  // As wide as its panel, from the top of the page.
  final wheel = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    wheel.hover(Offset(panel.center.dx, panel.top + 190)),
  );
  for (var tick = 0; tick < 4; tick++) {
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -120)));
  }
  await tester.pump();
  await settleReal(tester);
  await shot(
    tester,
    'conte-playhead',
    rect: Rect.fromLTRB(
      panel.left + 100,
      panel.top + 48,
      panel.left + 456,
      panel.top + 300,
    ),
    ratio: 2,
  );
}
