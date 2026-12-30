import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_overrides.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/audio/audio_conform_pipeline.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/export_cels_alone.dart';
import '../../helpers/files_shared_from_an_export.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/written_wav.dart';
import '../../helpers/the_tree_goes_first.dart';

/// The AE Script tab's run, down to the files on disk: the cels the Cels
/// list picks, written as the tab writes them, and the script beside them
/// (ae-script-export). The script's comps are pinned where they are laid
/// (`ae_script_plan_test.dart`) and how they are said to After Effects
/// where they are written (`ae_script_test.dart`).
///
/// 🗣️ae-script-export-Q1 (유저 2026-10-15): 「ae 스크립트? 탭을 새로 만들어서
/// 거기서 셀부분 선택하는 동작은 셀 탭 그대로 사용하되, 용지 적용은
/// 필요없으니 그런부분 없앤다던가?」.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot, ScreensLeft.ofALay});
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    FolderPicker.debugOperatingSystem = null;
  });

  const size = CanvasSize(width: 8, height: 8);
  const cutId = CutId('cut');
  const black = (0, 0, 0, 255);
  const key = LayerMark(process: LayerProcess.key);

  Frame frame(String id, String name) =>
      Frame(id: FrameId(id), duration: 1, name: name);

  /// A (two cels, a frame each unless [timelineOfA] says), [ridingA] on it ·
  /// B (one) · a paper row · a direction row, the camera [camera].
  EditorSessionManager film({
    List<Layer> seLayers = const [],
    List<LayerEffect> effectsOfA = const [],
    LayerColor? colourOfA,
    Map<int, TimelineExposure>? timelineOfA,
    Layer? ridingA,
    AudioConformStore? sounds,
    CutCamera? camera,
    ExportCelsCutDelta? byHand,
  }) => EditorSessionManager(
    audioConformStore: sounds,
    initialProject: Project(
      id: const ProjectId('project'),
      name: 'Project',
      cameraSize: const CanvasSize(width: 32, height: 18),
      createdAt: DateTime.utc(2026),
      exportOverrides: ExportProjectOverrides(
        celsCutDeltas: {cutId: ?byHand},
      ),
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          seLayers: seLayers,
          cuts: [
            Cut(
              id: cutId,
              name: 'CUT1',
              duration: 2,
              canvasSize: size,
              camera: camera,
              layers: [
                Layer(
                  id: const LayerId('paper'),
                  name: 'Paper',
                  frames: [frame('p1', '1')],
                  mark: const LayerMark.paper(LayerProcess.key),
                ),
                Layer(
                  id: const LayerId('a'),
                  name: 'A',
                  frames: [frame('a1', '1'), frame('a2', '2')],
                  timeline: timelineOfA,
                  effects: effectsOfA,
                  layerColor: colourOfA,
                  mark: key,
                ),
                ?ridingA,
                Layer(
                  id: const LayerId('b'),
                  name: 'B',
                  frames: [frame('b1', '1')],
                  mark: key,
                ),
                Layer(
                  id: const LayerId('inst'),
                  name: 'Camera',
                  frames: const [],
                  kind: LayerKind.instruction,
                  instructions: {
                    0: const InstructionEvent(
                      instructionId: 'pan',
                      length: 2,
                      text: 'PAN',
                    ),
                  },
                ),
                createCameraLayer(cutId: cutId),
              ],
            ),
          ],
        ),
      ],
    ),
  );

  /// One pixel of [colour] at ([x], [y]) on an empty canvas — its one tile
  /// at the engine's side, past the canvas's edge.
  BitmapSurface dot((int, int, int, int) colour, int x, int y) {
    const tile = defaultCelTileSize;
    final pixels = Uint8List(tile * tile * 4);
    final i = (y * tile + x) * 4;
    pixels[i] = colour.$1;
    pixels[i + 1] = colour.$2;
    pixels[i + 2] = colour.$3;
    pixels[i + 3] = colour.$4;
    return BitmapSurface(
      canvasSize: size,
      tileSize: tile,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: tile, pixels: pixels)},
    );
  }

  /// A black dot at (1, 1) on every cel, the paper's at (5, 5).
  void draw(EditorSessionManager session) {
    final cut = session.cutById(cutId)!;
    final store = session.renderCaches.brushFrameStore;
    void put(String row, String cel, BitmapSurface pixels) =>
        store.storeBakedSurface(
          session.brushFrameKeyForCut(
            cut,
            LayerId(row),
            PictureId.first(FrameId(cel)),
          ),
          pixels,
        );
    put('a', 'a1', dot(black, 1, 1));
    put('a', 'a2', dot(black, 1, 1));
    put('b', 'b1', dot(black, 1, 1));
    put('paper', 'p1', dot(black, 5, 5));
  }

  Future<ExportDialogState> pumpAeScript(
    WidgetTester tester,
    EditorSessionManager session,
    Directory into, {
    String tab = 'aeScript',
  }) async {
    await tester.binding.setSurfaceSize(const Size(1400, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session,
            exportDirectoryPicker: () async => into.path,
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(ValueKey<String>('export-tab-$tab')));
    await tester.pump();
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  /// The pixel of the written [png] at ([x], [y]).
  Future<(int, int, int, int)> pixelOf(File png, int x, int y) async {
    final codec = await ui.instantiateImageCodec(png.readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    final bytes = (await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!;
    image.dispose();
    final at = (y * 8 + x) * 4;
    return (
      bytes.getUint8(at),
      bytes.getUint8(at + 1),
      bytes.getUint8(at + 2),
      bytes.getUint8(at + 3),
    );
  }

  /// The alpha of the written [png] at ([x], [y]).
  Future<int> alphaOf(File png, int x, int y) async =>
      (await pixelOf(png, x, y)).$4;

  testWidgets('🎯the run writes the picked cels and the script that lays '
      'them out, named after the cut', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script');
    deleteAfterSessionEnds(temp);
    final session = film();
    addTearDown(session.dispose);
    draw(session);

    final state = await pumpAeScript(tester, session, temp);
    await tester.runAsync(state.export);
    await tester.pump();

    expect(filesWrittenUnder(temp), [
      'A1.png',
      'A2.png',
      'B1.png',
      'CUT1.jsx',
    ]);
    final script = File('${temp.path}/CUT1.jsx').readAsStringSync();
    for (final cel in ['A1.png', 'A2.png', 'B1.png']) {
      expect(script, contains('footage("$cel")'));
    }
    expect(script, contains('comp("CUT1 canvas", 8, 8, 2, bin)'));
    // The direction's block has no drawing: planned, yet drawn as nothing
    // and written nowhere — and After Effects stops the whole script at a
    // file that is not there (2026-10-30).
    expect(script, isNot(contains('_Camera_PAN.png')));
    expect(script, contains('comp("CUT1", 32, 18, 2, bin)'));
  });

  final notice = find.byKey(const ValueKey<String>('export-left-out-notice'));
  Finder inNotice(String text) =>
      find.descendant(of: notice, matching: find.text(text));

  /// The AE Script tab's run over the film, row A wearing [effectsOfA] —
  /// pumped till the notice of what the files left out has stood.
  Future<void> exportWith(
    WidgetTester tester,
    List<LayerEffect> effectsOfA,
  ) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script');
    deleteAfterSessionEnds(temp);
    final session = film(effectsOfA: effectsOfA);
    addTearDown(session.dispose);
    draw(session);
    final state = await pumpAeScript(tester, session, temp);
    await tester.runAsync(state.export);
    await tester.pump();
    await tester.pump();
  }

  // 🗣️I-117-Q2: once the run is over it says what the files left out — a
  // Border Type AE has none of, taken as Repeat Edge Pixels (🗣️I-226-Q4
  // A), under the row that wears it; Replicate, AE's own, says nothing.
  testWidgets('a blur\'s Border Type AE has none of is said under its row '
      'when the run ends', (tester) async {
    LayerEffect blur(BlurEdge edge) => LayerEffect(
      id: const EffectId('blur'),
      kind: EffectKind.blur,
      parameters: {
        'blurriness': EffectParameter(value: 2),
        blurEdgeSpec.id: EffectParameter(value: edge.index.toDouble()),
      },
    );

    await exportWith(tester, [blur(BlurEdge.replicate)]);
    expect(notice, findsNothing, reason: 'AE has Replicate');

    await exportWith(tester, [blur(BlurEdge.reflect)]);
    expect(inNotice(AppText.strings.exLeftOutOfTheFile), findsOneWidget);
    expect(inNotice('A'), findsOneWidget);
  });

  // 🗣️I-117-Q2 (the-ae-export-drops-what-ae-lacks-without-a-word): an
  // effect AE has no kin of is not carried (Q2) — said under the row that
  // wears it, once however many it wears.
  testWidgets('an effect AE has no kin of is said under its row when the '
      'run ends', (tester) async {
    LayerEffect number() =>
        LayerEffect(id: const EffectId('n'), kind: EffectKind.celNumber);

    await exportWith(tester, [number(), number()]);
    expect(inNotice(AppText.strings.exLeftOutOfTheFile), findsOneWidget);
    expect(inNotice('A'), findsOneWidget);
  });
  // 검증 2026-12-23 (card
  // a-layer-colour-leaves-for-after-effects-as-it-shows): the black came
  // out of the app red already, and After Effects' Tint read that red as
  // the grey it weighs and laid the colour a second time.
  testWidgets('🎯a row in a colour goes out as it is drawn, its colour the '
      'script\'s alone', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script-colour');
    deleteAfterSessionEnds(temp);
    final session = film(colourOfA: const LayerColor(main: 0xFFFF0000));
    addTearDown(session.dispose);
    draw(session);

    final state = await pumpAeScript(tester, session, temp);
    await tester.runAsync(state.export);
    await tester.pump();

    expect(
      await tester.runAsync(() => pixelOf(File('${temp.path}/A1.png'), 1, 1)),
      black,
      reason: 'the cel holds the colour the script lays',
    );
    final script = File('${temp.path}/CUT1.jsx').readAsStringSync();
    expect('ADBE Tint-0001'.allMatches(script), hasLength(1));
  });

  testWidgets('a cel whose rows go out a file each is named in the script '
      'where its file was written', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script-rows');
    deleteAfterSessionEnds(temp);
    final session = film(
      colourOfA: const LayerColor(main: 0xFFFF0000),
      ridingA: Layer(
        id: const LayerId('s'),
        name: 'S',
        mark: key,
        frames: [frame('s1', '1'), frame('s2', '2')],
        attachedToLayerId: const LayerId('a'),
        baseFrameLinks: const {
          FrameId('a1'): FrameId('s1'),
          FrameId('a2'): FrameId('s2'),
        },
      ),
    );
    addTearDown(session.dispose);
    draw(session);
    // Its second cel is nothing yet.
    session.renderCaches.brushFrameStore.storeBakedSurface(
      session.brushFrameKeyForCut(
        session.cutById(cutId)!,
        const LayerId('s'),
        const PictureId.first(FrameId('s1')),
      ),
      dot(black, 3, 3),
    );

    final state = await pumpAeScript(tester, session, temp);
    await tester.runAsync(state.export);
    await tester.pump();

    expect(filesWrittenUnder(temp), [
      'A1.png',
      'A1_S.png',
      'A2.png',
      'B1.png',
      'CUT1.jsx',
    ]);
    final script = File('${temp.path}/CUT1.jsx').readAsStringSync();
    expect(script, contains('footage("A1_S.png")'));
    expect(script, isNot(contains('A2_S.png')));
  });

  testWidgets('a drawing of a free attach row its base\'s cel is held '
      'through goes out in a file of its own, and is named in the script', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script-free');
    deleteAfterSessionEnds(temp);
    final session = film(
      timelineOfA: const {
        0: TimelineExposure.drawing(FrameId('a1'), length: 2),
      },
      ridingA: Layer(
        id: const LayerId('s'),
        name: 'S',
        mark: key,
        frames: [frame('s1', '1'), frame('s2', '2')],
        timeline: const {
          0: TimelineExposure.drawing(FrameId('s1'), length: 1),
          1: TimelineExposure.drawing(FrameId('s2'), length: 1),
        },
        attachedToLayerId: const LayerId('a'),
        attachedMode: AttachedMode.free,
      ),
    );
    addTearDown(session.dispose);
    draw(session);
    for (final (cel, at) in [('s1', 3), ('s2', 5)]) {
      session.renderCaches.brushFrameStore.storeBakedSurface(
        session.brushFrameKeyForCut(
          session.cutById(cutId)!,
          const LayerId('s'),
          PictureId.first(FrameId(cel)),
        ),
        dot(black, at, at),
      );
    }

    final state = await pumpAeScript(tester, session, temp);
    await tester.runAsync(state.export);
    await tester.pump();

    expect(filesWrittenUnder(temp), [
      'A1.png',
      'A1_S.png',
      'A1_S_2.png',
      'B1.png',
      'CUT1.jsx',
    ]);
    await tester.runAsync(() async {
      for (final (file, ink) in [
        ('A1.png', 1),
        ('A1_S.png', 3),
        ('A1_S_2.png', 5),
      ]) {
        expect(
          {
            for (final at in [1, 3, 5])
              if (await alphaOf(File('${temp.path}/$file'), at, at) > 0) at,
          },
          {ink},
          reason: file,
        );
      }
    });
    expect(
      File('${temp.path}/CUT1.jsx').readAsStringSync(),
      contains('footage("A1_S_2.png")'),
    );
  });

  testWidgets('a cel is the drawing alone — no paper under it, its ground '
      'open', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script-paper');
    deleteAfterSessionEnds(temp);
    final session = film();
    addTearDown(session.dispose);
    draw(session);
    // The Cels tab lays its paper; the AE Script tab does not ask.
    expect(const CelsExportSpec().applyPaper, isTrue);

    final state = await pumpAeScript(tester, session, temp);
    await tester.runAsync(state.export);
    await tester.pump();

    final cel = File('${temp.path}/A1.png');
    final (dotAlpha, paperAlpha, groundAlpha) = await tester.runAsync(
      () async => (
        await alphaOf(cel, 1, 1),
        await alphaOf(cel, 5, 5),
        await alphaOf(cel, 3, 3),
      ),
    ) ?? (0, 0, 0);
    expect(dotAlpha, 255);
    expect(paperAlpha, 0, reason: 'the paper was laid into the cel');
    expect(groundAlpha, 0);
  });

  testWidgets('the tab offers the Cels list\'s picking without what a '
      'delivery cel adds', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script-rules');
    deleteAfterSessionEnds(temp);
    final session = film();
    addTearDown(session.dispose);

    await pumpAeScript(tester, session, temp);

    Finder byKey(String key) => find.byKey(ValueKey<String>(key));
    expect(byKey('export-cels-kind-cel'), findsOneWidget);
    expect(byKey('export-cels-kind-art'), findsOneWidget);
    expect(byKey('export-cels-kind-conte'), findsOneWidget);
    // ae-script-export-Q3: a direction is a guide in AE, and so is the
    // camera's path — the two switches.
    expect(byKey('export-cels-kind-direction'), findsOneWidget);
    expect(byKey('export-ae-camera-path'), findsOneWidget);
    for (final absent in [
      'export-cels-kind-timesheet',
      'export-cels-kind-envelope',
      'export-cels-apply-paper',
      'export-cels-cam',
    ]) {
      expect(byKey(absent), findsNothing, reason: absent);
    }
  });

  testWidgets('its picking is its own: a kind turned off here leaves the '
      'Cels tab\'s', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script-own');
    deleteAfterSessionEnds(temp);
    final session = film();
    addTearDown(session.dispose);

    final state = await pumpAeScript(tester, session, temp);
    await tester.tap(
      find.byKey(const ValueKey<String>('export-cels-kind-art')),
    );
    await tester.pump();

    expect(
      state.debugSpecs.aeScript.cels.kinds,
      {ExportCelKind.cel, ExportCelKind.direction},
    );
    expect(
      state.debugSpecs.cels.kinds,
      const CelsExportSpec().kinds,
      reason: 'the AE Script tab wrote the Cels tab\'s picking',
    );
  });

  /// The film with a sound on the track from the cut's second frame, its
  /// conform what [made] says of the rate asked for.
  EditorSessionManager soundingFilm(ConformResult Function(int rate) made) =>
      film(
        sounds: AudioConformStore(
          resolveConformPath: (_) => null,
          runner: (request) async => made(request.projectSampleRate),
          log: (_) {},
        ),
        seLayers: [
          Layer(
            id: const LayerId('se'),
            name: 'S1',
            kind: LayerKind.se,
            frames: [frame('se1', '1')],
            timeline: {
              1: const TimelineExposure.drawing(FrameId('se1'), length: 1),
            },
            audioClips: [
              AudioClip(filePath: 'voice.wav', frameId: const FrameId('se1')),
            ],
          ),
        ],
      );

  // 관제 2026-12-27 (card a-carried-sounds-conform-is-read-where-it-lay-
  // before-a-save-packed-the-file): silence in what goes out is said.
  testWidgets('🚨a sound the files go out without is said when the run ends, '
      'by its name', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script-unread');
    deleteAfterSessionEnds(temp);
    final session = soundingFilm(
      (_) => const ConformResult(
        outcome: ConformOutcome.undecodable,
        error: 'fixture',
      ),
    );
    addTearDown(session.dispose);
    draw(session);

    final state = await pumpAeScript(tester, session, temp);
    await tester.runAsync(state.export);
    await tester.pump();
    await tester.pump();

    expect(filesWrittenUnder(temp), isNot(contains('CUT1.wav')));
    expect(inNotice(AppText.strings.exLeftOutOfTheFile), findsOneWidget);
    expect(inNotice('voice.wav'), findsOneWidget);
  });

  testWidgets('🎯a cut that sounds is heard in AE as the app plays it: its '
      'mix a WAV by the cut\'s name, as long as its comps, laid in its '
      'camera comp', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-ae-script-sound');
    deleteAfterSessionEnds(temp);
    // ae-script-export-Q4 「넣는다 — 앱이 놓은 그대로 WAV 로」: its PCM a
    // steady half.
    final session = soundingFilm(
      (rate) => ConformResult(
        outcome: ConformOutcome.built,
        samples: Float32List(rate)..fillRange(0, rate, 0.5),
        channels: 1,
        sampleRate: rate,
        frames: rate,
      ),
    );
    addTearDown(session.dispose);
    draw(session);
    FolderPicker.debugOperatingSystem = 'android';

    final state = await pumpAeScript(tester, session, temp);
    await tester.runAsync(state.export);
    await tester.pump();

    expect(filesWrittenUnder(temp), contains('CUT1.wav'));
    expect(
      namesUnder(temp, await filesShared(tester)),
      filesWrittenUnder(temp),
      reason: 'the cels, the sound and the script are all shared',
    );
    final wav = readWrittenWav(
      File('${temp.path}/CUT1.wav').readAsBytesSync(),
    );
    // Two frames at 24 — the comps' length — at the store's rate.
    final perFrame = wav.sampleRate ~/ 24;
    expect(wav.length, perFrame * 2);
    double at(int sample) => wav.samples[sample * wav.channels];
    expect(at(perFrame ~/ 2), 0, reason: 'nothing sounds on frame 0');
    expect(at(perFrame + perFrame ~/ 2), isNot(0), reason: 'frame 1 sounds');
    final script = File('${temp.path}/CUT1.jsx').readAsStringSync();
    expect(script, contains('footage("CUT1.wav")'));
    await tester.pump();
    expect(notice, findsNothing, reason: 'nothing was left out');
  });

  testWidgets('🎯a cut whose camera moves gets its path beside its cels, '
      'a guide over the canvas comp — and none when it is switched off',
      (tester) async {
    // ae-script-export-Q3 「AE 가이드 레이어로 따로」: the path is drawn
    // once for the cut, on the canvas, not into any cel — one the Cels tab
    // lays it over too, which this tab has no pill to say.
    CameraPose at(double x) =>
        CameraPose(center: CanvasPoint(x: x, y: 4));
    final moving = CutCamera(keyframes: {0: at(2), 1: at(6)});

    final temp = Directory.systemTemp.createTempSync('qa-ae-script-path');
    deleteAfterSessionEnds(temp);
    final session = film(
      camera: moving,
      byHand: ExportCelsCutDelta(
        cameraOver: {(row: const LayerId('a'), cel: const FrameId('a1'))},
      ),
    );
    addTearDown(session.dispose);
    draw(session);
    final state = await pumpAeScript(tester, session, temp);
    await tester.runAsync(state.export);
    await tester.pump();

    expect(filesWrittenUnder(temp), contains('CUT1_camera.png'));
    final trail = await tester.runAsync(
      () => alphaOf(File('${temp.path}/CUT1_camera.png'), 4, 4),
    );
    expect(trail, greaterThan(0), reason: 'the path between the keys');
    expect(
      await tester.runAsync(() => alphaOf(File('${temp.path}/A1.png'), 4, 4)),
      0,
      reason: 'the path was stamped into a cel',
    );
    final script = File('${temp.path}/CUT1.jsx').readAsStringSync();
    expect(script, contains('footage("CUT1_camera.png")'));
    expect(script, contains('.guideLayer = true;'));

    final off = Directory.systemTemp.createTempSync('qa-ae-script-path-off');
    deleteAfterSessionEnds(off);
    final second = await pumpAeScript(tester, session, off);
    await tester.tap(
      find.byKey(const ValueKey<String>('export-ae-camera-path')),
    );
    await tester.pump();
    await tester.runAsync(second.export);
    await tester.pump();
    expect(filesWrittenUnder(off), isNot(contains('CUT1_camera.png')));
    expect(
      File('${off.path}/CUT1.jsx').readAsStringSync(),
      isNot(contains('CUT1_camera.png')),
    );
  });

  testWidgets('the camera\'s path laid over a cel in the Cels tab goes out '
      'on that tab\'s cel', (tester) async {
    AppExport.settings.value = exportSettingsWritingCelsAlone();
    final temp = Directory.systemTemp.createTempSync('qa-cels-path');
    deleteAfterSessionEnds(temp);
    CameraPose at(double x) =>
        CameraPose(center: CanvasPoint(x: x, y: 4));
    final session = film(
      camera: CutCamera(keyframes: {0: at(2), 1: at(6)}),
      byHand: ExportCelsCutDelta(
        cameraOver: {(row: const LayerId('a'), cel: const FrameId('a1'))},
      ),
    );
    addTearDown(session.dispose);
    draw(session);
    final state = await pumpAeScript(tester, session, temp, tab: 'cels');
    await tester.runAsync(state.export);
    await tester.pump();

    Future<(int, int, int, int)?> between(String cel) => tester.runAsync(
      () => pixelOf(
        File(
          '${temp.path}/'
          '${filesWrittenUnder(temp).singleWhere((path) => path.endsWith(cel))}',
        ),
        4,
        4,
      ),
    );
    expect(await between('A1.png'), isNot(await between('A2.png')));
  });
}
