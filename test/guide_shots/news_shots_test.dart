@Skip('pictures of the news, not a check: how to run them is at the head')
library;

import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/export_spec.dart' show ExportTimesheetFormat;
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/import/media_import_planner.dart'
    show ImportDestination;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/export/export_settings_modules.dart';
import 'package:anicel/src/ui/playback/transport_column.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppTypography;
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart' show PropertyLaneRow;
import 'package:anicel/src/ui/timeline/session_lane_callbacks.dart';
import 'package:anicel/src/ui/widgets/app_window.dart' show AppWindow;

import '../helpers/app_faces.dart';
import '../helpers/export_format_pick.dart';
import '../helpers/named_finders.dart';
import '../helpers/panel_finders.dart';
import '../helpers/rail_group_button.dart';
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
      "a mask, and another row's shape, ${language.name}",
      (tester) async {
        await _open(tester, language, _plain(sampleProject(language)));
        await _maskPictures(tester);
        await _mattePictures(tester);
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
      'a range pasted with all it holds, ${language.name}',
      (tester) async {
        await _open(tester, language, _aShortStart(sampleProject(language)));
        await _bandPastePicture(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'the windows and menus that are new, ${language.name}',
      (tester) async {
        await _open(tester, language, _withADirection(sampleProject(language)));
        await _cutMenuPicture(tester);
        await _strengthPicture(tester);
        await _modifierPicture(tester);
        await _timesheetExportPicture(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'the panels on the left, ${language.name}',
      (tester) async {
        await _open(tester, language, sampleProject(language));
        await _railPicture(tester);
        await aloneOnRail(
          tester,
          'rail-L2',
          () => _toolSettingsPicture(tester),
        );
        await _narrowLibraryPictures(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      "a sound's offset, ${language.name}",
      (tester) async {
        await _open(tester, language, sampleProject(language));
        await _soundOffsetPicture(tester, wordsFor(language));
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
  s.selectLayer(ballLayer);
  await _lay(tester, 'BG', _background);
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

/// A sky, a ball just inside its right edge and a dark wall along its left:
/// what is past the right edge — nothing, the edge again, the picture turned
/// over, its far side — is another colour each time.
void _background(Canvas canvas) => canvas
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

/// An evening sky, its colours in bands.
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
}

/// The app's name, as large as the paper is wide.
void _word(Canvas canvas) {
  final word = TextPainter(
    text: const TextSpan(
      text: 'Anicel',
      style: TextStyle(
        fontFamily: AppTypography.bundledFamily,
        fontWeight: FontWeight.w700,
        fontSize: 480,
        color: Color(0xFF1F1F1F),
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  word.paint(
    canvas,
    Offset((1920 - word.width) / 2, (1080 - word.height) / 2),
  );
}

const _wholePaper = Rect.fromLTRB(0, 0, 1, 1);

Future<void> _paperShot(WidgetTester tester, String name) => shot(
  tester,
  name,
  rect: _onPaper(_wholePaper),
  ratio: 640 / paper.width,
);

/// A picture, and the ellipse drawn on it, its edge faded
/// (`mask-before.png` · `mask.png`).
Future<void> _maskPictures(WidgetTester tester) async {
  final s = sessionOf(tester);
  await fitCanvas(tester);
  await _lay(tester, 'SKY', _bands);
  await _paperShot(tester, 'mask-before');
  s.effectsAndFx.addEffectToActiveLayer(EffectKind.mask);
  await settleReal(tester, 4);
  PropertyLaneRow laneOf(String id) {
    final mask = s.activeLayer!.effects.single;
    return effectPropertyLanes(
      s.activeLayer!.effects,
      isExpanded: (_) => true,
    ).singleWhere((lane) => lane.laneId == effectLaneId(mask.id, id));
  }

  final shape = laneOf(maskShapeId);
  s.laneVerbs.setLaneValueAt(
    s.activeLayer!.id,
    shape.laneId,
    0,
    shape.choices[MaskShape.ellipse.index],
    frameIsGlobal: false,
    description: 'Shape',
    scaleLinked: false,
  );
  sessionLaneEditCallbacks(
    s,
    frameIsGlobal: false,
    transformOptions: null,
  ).command!.toggle(s.activeLayer!, laneOf(maskDrawId));
  await settleReal(tester, 4);
  const box = Rect.fromLTRB(0.2, 0.14, 0.8, 0.86);
  final on = _onPaper(box);
  final hand = await tester.startGesture(
    on.topLeft,
    kind: PointerDeviceKind.mouse,
  );
  for (var i = 1; i <= 8; i++) {
    await hand.moveTo(Offset.lerp(on.topLeft, on.bottomRight, i / 8)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await hand.up();
  await settleReal(tester, 6);
  s.effectsAndFx.updateLayerEffects(s.activeLayer!.id, [
    s.activeLayer!.effects.single.withParameter(
      maskFeatherId,
      EffectParameter(value: 90),
    ),
  ]);
  await settleReal(tester, 10);
  await _paperShot(tester, 'mask');
}

/// A word, a picture over it, and the picture in the word's shape
/// (`matte-shape.png` · `matte-picture.png` · `matte.png`).
Future<void> _mattePictures(WidgetTester tester) async {
  final s = sessionOf(tester);
  s.layerSwitches.toggleLayerVisibility(s.activeLayer!.id);
  await _lay(tester, 'TITLE', _word);
  final word = s.activeLayer!.id;
  await _paperShot(tester, 'matte-shape');
  await _lay(tester, 'SKY', _bands);
  await _paperShot(tester, 'matte-picture');
  s.layerSwitches.setLayerMatteRow(s.activeLayer!.id, word);
  await settleReal(tester, 10);
  await _paperShot(tester, 'matte');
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
  await tester.ensureVisible(byKey('shared-copy-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('shared-copy-button'));
  await settleReal(tester, 4);
  s.selectFrameIndex(4);
  await settleReal(tester, 4);
  await tester.ensureVisible(byKey('shared-paste-independent-button'));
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
      tester.getRect(find.byType(TransportColumn)).right,
      dock.top + 36,
      end.right + 5 * (end.center.dx - lane.center.dx) / 16,
      lane.center.dy + 14,
    ),
    ratio: 2,
  );
}

/// [sample]'s first cut, longer than what it holds: three of the ball's
/// drawings, the camera moving under them and a fade in, all in its first
/// nine frames.
Project _aShortStart(Project sample) {
  final track = sample.tracks.single;
  final cut = track.cuts.first;
  final ball = cut.layers.firstWhere((it) => it.id == ballLayer);
  return sample.copyWith(
    tracks: [
      track.copyWith(
        cuts: [
          cut.copyWith(
            duration: 36,
            camera: CutCamera(
              keyframes: {
                0: CameraPose(center: CanvasPoint(x: 960, y: 540)),
                8: CameraPose(center: CanvasPoint(x: 960, y: 540), scale: 0.8),
              },
            ),
            layers: [
              for (final layer in cut.layers)
                if (layer.id == ballLayer)
                  ball.copyWith(
                    timeline: {
                      for (var i = 0; i < 3; i++)
                        i * 3: TimelineExposure.drawing(
                          ball.frames[i].id,
                          length: 3,
                        ),
                    },
                  )
                else if (layer.id != shadowLayer && layer.id != conte1)
                  layer,
            ],
          ),
        ],
        transitionLayer: track.transitionLayer.copyWith(
          instructions: SplayTreeMap.of({
            0: const InstructionEvent(instructionId: 'fi', length: 6),
          }),
        ),
        seLayers: [
          for (final row in track.seLayers)
            row.copyWith(frames: const [], timeline: const {}),
        ],
      ),
    ],
  );
}

/// The cut's first nine frames taken over every row, from the camera's down
/// to the ball's, and pasted at 14 (`range-paste.png`).
Future<void> _bandPastePicture(WidgetTester tester) async {
  final s = sessionOf(tester);
  final layers = s.activeCutOrNull!.layers;
  LayerRowAddress row(LayerKind kind) =>
      LayerRowAddress(layers.firstWhere((it) => it.kind == kind).id);
  await fitCanvas(tester);
  s.selectLayer(ballLayer);
  for (var i = 0; i < 3; i++) {
    s.selectFrameIndex(i * 3);
    await settle(tester, 3);
    await penStroke(tester, ellipse(ballPath[i], 0.045, 0.08));
    await settleReal(tester, 3);
  }
  Future<void> press(String button) async {
    await bringIn(tester, byKey(button));
    await settleReal(tester, 2);
    await tester.tap(byKey(button));
    await settleReal(tester, 4);
  }
  s.standOnRow(const LayerRowAddress(ballLayer), frameIndex: 0);
  s.updateFrameRangeSelectionDrag(
    layerId: ballLayer,
    anchorIndex: 0,
    headIndex: 8,
    spanRows: [
      row(LayerKind.camera),
      LayerRowAddress(s.activeTrack.transitionLayer.id),
      row(LayerKind.instruction),
      for (final sound in s.activeTrack.seLayers.reversed)
        LayerRowAddress(sound.id),
      const LayerRowAddress(ballLayer),
    ],
  );
  await settleReal(tester, 4);
  await press('shared-copy-button');
  s.clearFrameRangeSelection();
  // The range's own top row that holds cels: a paste lays the clip's rows
  // from the row stood on down.
  s.standOnRow(row(LayerKind.instruction), frameIndex: 13);
  await settleReal(tester, 4);
  await press('shared-paste-independent-button');
  final cut = s.requireActiveCut;
  final ball = cut.layers.firstWhere((it) => it.id == ballLayer);
  if (!s.activeTrack.transitionLayer.instructions.containsKey(13) ||
      !cut.camera.keyframes.containsKey(21) ||
      !ball.timeline.containsKey(19)) {
    throw StateError('the paste left a part of the range behind');
  }
  await barToItsStart(tester);
  // The rows alone, under the frames' numbers.
  final rows = timelineRows(tester);
  await shot(
    tester,
    'range-paste',
    rect: Rect.fromLTRB(rows.left, rows.top + 36, rows.right, rows.bottom),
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

/// [sample] with two directions on its first cut: a weak fog, then a strong
/// diffusion.
Project _withADirection(Project sample) {
  final track = sample.tracks.single;
  final cut = track.cuts.first;
  return sample.copyWith(
    tracks: [
      track.copyWith(
        cuts: [
          cut.copyWith(
            layers: [
              for (final layer in cut.layers)
                if (layer.kind == LayerKind.instruction)
                  Layer(
                    id: layer.id,
                    name: layer.name,
                    kind: LayerKind.instruction,
                    frames: const [],
                    timeline: const {},
                    instructions: const {
                      0: InstructionEvent(
                        instructionId: 'fog',
                        length: 12,
                        strength: InstructionStrength.weak,
                      ),
                      12: InstructionEvent(
                        instructionId: 'df',
                        length: 12,
                        strength: InstructionStrength.strong,
                      ),
                    },
                  )
                else
                  layer,
            ],
          ),
          ...track.cuts.skip(1),
        ],
      ),
    ],
  );
}

/// The cut menu down to the two rows that take cuts out into projects of
/// their own.
Future<void> _cutMenuPicture(WidgetTester tester) async {
  await tester.tap(byKey('cut-menu-button'));
  await settleReal(tester, 4);
  await shot(
    tester,
    'cut-split',
    rect: keyed(tester, [
      'add-cut-create-linked',
      'convert-cut-to-linked-button',
      'cut-split-into-one-project-button',
      'cut-split-each-into-a-project-button',
    ]).inflate(6),
    ratio: 2,
  );
  await closeWindow(tester);
}

/// A direction's window at 「strong」.
Future<void> _strengthPicture(WidgetTester tester) async {
  final s = sessionOf(tester);
  final row = s.activeCutOrNull!.layers.firstWhere(
    (it) => it.kind == LayerKind.instruction,
  );
  s.selectLayer(row.id);
  s.selectFrameIndex(13);
  await settleReal(tester, 4);
  await tester.tap(byKey('shared-edit-button'));
  await settle(tester, 10);
  await settleReal(tester, 4);
  await shot(
    tester,
    'direction-strength',
    rect: windowBody(tester, find.byType(AppWindow).last),
    ratio: 2,
  );
  await closeWindow(tester);
}

/// The rows of the shortcut window's list.
final _shortcutRows = find.byWidgetPredicate(
  (widget) => switch (widget.key) {
    ValueKey<String>(:final value) => value.startsWith('shortcut-row-'),
    _ => false,
  },
);

/// The shortcut window at the tools' modifiers.
Future<void> _modifierPicture(WidgetTester tester) async {
  await tester.tap(byKey('top-strip-settings-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('menu-edit-keyboard-shortcuts'));
  await settle(tester, 10);
  await settleReal(tester, 4);
  await tester.tap(byKey('shortcut-shelf-pick-tools'));
  await settleReal(tester, 4);
  final list = byKey('shortcut-action-list');
  final last = byKey('shortcut-row-${EditorActionIds.grabTextBoxModifier}');
  // They close their shelf's list, which knows its length as it is built.
  final scrolled = tester
      .state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      )
      .position;
  while (scrolled.pixels < scrolled.maxScrollExtent) {
    scrolled.jumpTo(scrolled.maxScrollExtent);
    await settleReal(tester, 2);
  }
  final shown = tester.getRect(list);
  await shot(
    tester,
    'tool-modifiers',
    rect: Rect.fromLTRB(
      shown.left,
      // The shelf's own heading, where the list is tall enough for it.
      // The first row that is whole, where it is not.
      byKey('shortcut-shelf-toolModifiers').evaluate().isEmpty
          ? [
              for (final row in find
                  .descendant(of: list, matching: _shortcutRows)
                  .evaluate())
                tester.getRect(find.byWidget(row.widget)).top,
            ].where((top) => top >= shown.top).reduce(math.min)
          : tester.getRect(byKey('shortcut-shelf-toolModifiers')).top - 4,
      shown.right,
      tester.getRect(last).bottom + 4,
    ),
    ratio: 2,
  );
  await closeWindow(tester);
}

/// The window of a block of sound, its offset a number.
Future<void> _soundOffsetPicture(WidgetTester tester, Words words) async {
  await placeMedia(tester, words);
  final s = sessionOf(tester);
  s.selectLayer(bounceRow);
  s.selectFrameIndex(bounceFrame);
  await settleReal(tester, 6);
  await tester.tap(byKey('shared-edit-button'));
  await settle(tester, 10);
  await settleReal(tester, 6);
  final window = windowBody(tester, byKey('instance-edit-dialog'));
  await shot(
    tester,
    'sound-offset',
    rect: Rect.fromLTRB(
      window.left,
      keyed(tester, ['se-unlink-audio-']).top - 6,
      window.right,
      keyed(tester, ['se-offset-']).bottom + 2,
    ),
    ratio: 2,
  );
  await closeWindow(tester);
}

/// The export window's cels tab, its timesheet to go out as TDTS.
Future<void> _timesheetExportPicture(WidgetTester tester) async {
  await tester.tap(byKey('top-strip-project-button'));
  await settleReal(tester, 4);
  await tester.tap(byKey('menu-file-export'));
  await settleReal(tester, 10);
  await tester.tap(byKey('export-tab-cels'));
  await settleReal(tester, 10);
  final window = windowBody(tester, find.byType(AppWindow).last);
  final tabs = keyed(tester, ['export-tab-']);
  await shot(
    tester,
    'export-tabs',
    rect: Rect.fromLTRB(
      window.left,
      window.top,
      tabs.right + 12,
      tabs.bottom + 1,
    ),
    ratio: 2,
  );
  final format = find.byWidgetPredicate(
    (widget) =>
        widget is ExportAccordion &&
        widget.title == AppText.strings.exTimesheetFormat,
  );
  if (byKey('export-tsformat-file').evaluate().isEmpty) {
    await tester.ensureVisible(format);
    await tester.tapAt(tester.getTopLeft(format) + const Offset(20, 10));
    await settleReal(tester, 6);
  }
  await pickPaperFormat(
    tester,
    'export-tsformat',
    ExportTimesheetFormat.tdts.jsonValue,
  );
  await settleReal(tester, 4);
  // The pick brought its own row up, and the section's name went past the top.
  await tester.ensureVisible(format);
  await settleReal(tester, 6);
  await shot(
    tester,
    'export-tdts',
    rect: tester.getRect(format).inflate(6),
    ratio: 2,
  );
  await closeWindow(tester);
}

/// The left strip's buttons, the effects and the finish with one each.
Future<void> _railPicture(WidgetTester tester) async {
  await shot(
    tester,
    'left-rail',
    rect: keyed(tester, [
      for (final id in ['rail-L3', 'rail-L4', 'rail-L5']) railGroupButtonKey(id),
    ]).inflate(6).intersect(Offset.zero & window),
    ratio: 3,
  );
}

/// The tool library beside the colours, and pulled in as far as it goes —
/// off the rail of the tool settings, which hold theirs as wide as they
/// need.
Future<void> _narrowLibraryPictures(WidgetTester tester) async {
  final grip = find.descendant(
    of: byKey('panel-tab-brushes'),
    matching: find.byWidgetPredicate(
      (widget) => switch (widget.key) {
        ValueKey<String>(:final value) => value.startsWith('panel-grip-'),
        _ => false,
      },
    ),
  );
  await tester.tap(byKey(railGroupButtonKey('rail-R1')));
  await settleReal(tester, 4);
  final hand = await tester.startGesture(
    tester.getCenter(grip),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump(const Duration(milliseconds: 20));
  await hand.moveBy(const Offset(30, 0));
  await tester.pump();
  final beside = tester.getRect(byKey('panel-tab-color-palette'));
  for (final at in [beside.centerRight, beside.centerRight, beside.center]) {
    await hand.moveTo(at + const Offset(6, 0));
    await tester.pump();
  }
  await hand.up();
  await settleReal(tester, 6);
  Rect body() => tester.getRect(byKey('rail-group-body-rail-R1'));
  Rect shown() {
    final it = body();
    return Rect.fromLTRB(it.left, it.top, it.right, math.min(it.bottom, 420));
  }

  await shot(tester, 'library-wide', rect: shown(), ratio: 2);
  await dragGrip(tester, 'rail-R1', const Offset(400, 0));
  await settleReal(tester, 4);
  await shot(tester, 'library-narrow', rect: shown(), ratio: 2);
}

/// The brush's settings down to the two buttons under them.
Future<void> _toolSettingsPicture(WidgetTester tester) async {
  final body = tester.getRect(byKey('rail-group-body-rail-L2'));
  await tester.ensureVisible(byKey('brush-detail-button'));
  await settleReal(tester, 4);
  final buttons = keyed(tester, ['brush-reset-button', 'brush-detail-button']);
  await shot(
    tester,
    'tool-settings-buttons',
    rect: Rect.fromLTRB(
      body.left,
      buttons.top - 72,
      body.right,
      buttons.bottom + 10,
    ),
    ratio: 2,
  );
}
