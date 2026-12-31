import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_plugin_description.dart';
import 'package:anicel/src/models/fx_plugin_run.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/fx_plugins/installed_fx_plugins.dart';
import 'package:anicel/src/services/media/still_file_writing.dart'
    show StillPixels;
import 'package:anicel/src/services/playback/frame_demand.dart'
    show standingPicturesOf;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/export/still_image_encoders.dart';

import '../../helpers/a_film_frame_on_the_engine.dart';
import '../../helpers/a_plugin_that_shifts.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/no_guides_laid.dart';
import '../../helpers/poll_until.dart' show patiently;

/// 🗣️I-132-Q32 b (유저 2026-10-30): a plugin runs where the colour keys'
/// CPU road runs, 「네 길이 저절로 같다」 — so an export runs the plugin this
/// device has installed on a cel row's chain as the canvas does: a frame of
/// the film, its rows kept apart, a cel, and its row of the cel's file. And
/// the session binds it reading each row it names as the store holds that
/// row's cel.
void main() {
  const width = 32;
  const tile = defaultCelTileSize;
  const height = 16;
  const canvas = CanvasSize(width: width, height: height);
  const red = [255, 0, 0, 255];
  const cel = LayerId('cel');
  const drawing = FrameId('cel-f');

  /// A cel with one opaque pixel, [colour] at ([x], 5) — red at 10 where
  /// none is named.
  BitmapSurface oneRed({List<int> colour = red, int x = 10}) => BitmapSurface(
    canvasSize: canvas,
    tileSize: tile,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: tile,
        pixels: Uint8List(tile * tile * 4)
          ..setAll((5 * tile + x) * 4, colour),
      ),
    },
  );

  /// A cut of one row showing [oneRed] for [frames] frames, wearing
  /// [effects] — in a folder wearing [folder] where one is named, on a
  /// track whose V row wears [track] — on a device whose installed plugins
  /// are [plugins].
  EditorSessionManager sessionOn(
    InstalledFxPlugins plugins, {
    required List<LayerEffect> effects,
    List<LayerEffect>? folder,
    List<LayerEffect> track = const [],
    int frames = 1,
    CelLayers? layers,
  }) {
    const inFolder = LayerId('folder');
    final s = EditorSessionManager(
      fxPlugins: plugins,
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraSize: canvas,
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            effects: track,
            cuts: [
              Cut(
                id: const CutId('cut'),
                name: 'Cut',
                duration: frames,
                canvasSize: canvas,
                layers: [
                  Layer(
                    id: cel,
                    name: 'cel',
                    frames: [
                      Frame(id: drawing, duration: frames, layers: layers),
                    ],
                    timeline: {
                      0: TimelineExposure.drawing(drawing, length: frames),
                    },
                    effects: effects,
                    folderId: folder == null ? null : inFolder,
                  ),
                  if (folder != null)
                    createFolderLayer(
                      id: inFolder,
                      name: 'folder',
                    ).copyWith(effects: folder),
                ],
              ),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      ),
    );
    addTearDown(s.dispose);
    parkCold(s.renderCaches.brushFrameStore, {
      s.brushFrameKeyForCut(
        s.requireActiveCut,
        cel,
        const PictureId.first(drawing),
      ): oneRed(),
    });
    return s;
  }

  ExportCelGroupTask celOf(Cut cut) {
    final row = cut.layers.single;
    return ExportCelGroupTask(
      cut: cut,
      baseLayer: row,
      members: [row],
      memberFrames: [row.frames.single],
      baseFrame: row.frames.single,
      celName: '1',
      fileName: 'cel1.png',
    );
  }

  /// Each road out, drawing the session's cut.
  final roads =
      <String, Future<StillPixels> Function(EditorSessionManager s, Cut cut)>{
        'a frame of the film': (s, cut) async => _pixelsOf(
          await pictureOfFilmFrame(
            _rendererOf(s)
                .videoRun([
                  ExportFrameTask(cut: cut, frameIndex: 0),
                ], ExportSizeMode.canvas)
                .frame(0),
          ),
        ),
        'its rows kept apart': (s, cut) => _rendererOf(s, apart: true)
            .frameRows(
              ExportFrameTask(cut: cut, frameIndex: 0),
              ExportSizeMode.canvas,
            )
            .whereType<ExportLayerRow>()
            .singleWhere((row) => row.name == 'cel')
            .draw(),
        'a cel': (s, cut) async => _pixelsOf(
          (await _rendererOf(s).renderCelGroup(
            celOf(cut),
            ExportSizeMode.canvas,
            guideColor: noGuidesLaid,
          ))!,
        ),
        'its row of the cel\'s file': (s, cut) => _rendererOf(s)
            .celGroupRows(
              celOf(cut),
              ExportSizeMode.canvas,
              guideColor: noGuidesLaid,
            )
            .cast<ExportLayerRow>()
            .single
            .draw(),
      };

  /// Where the red is, by column, on its row in what [draw] makes of the
  /// cut ([sessionOn]).
  Future<List<int>> redIn(
    Future<StillPixels> Function(EditorSessionManager s, Cut cut) draw,
    InstalledFxPlugins plugins, {
    required List<LayerEffect> effects,
    List<LayerEffect>? folder,
    List<LayerEffect> track = const [],
  }) async {
    final s = sessionOn(
      plugins,
      effects: effects,
      folder: folder,
      track: track,
    );
    return redOf(await draw(s, s.requireActiveCut));
  }

  final shift = shiftingFxPluginLayerEffect();
  final again = LayerEffect.defaults(
    id: const EffectId('again'),
    kind: EffectKind.plugin,
    plugin: shiftingFxPluginDescription,
  );

  for (final MapEntry(key: road, value: draw) in roads.entries) {
    testWidgets('🎯$road runs the plugin this device has installed', (
      tester,
    ) async {
      final plugins = await installedShiftingFxPlugin(tester);
      await tester.runAsync(() async {
        expect(
          await redIn(draw, plugins, effects: const []),
          [10],
          reason: '⛔CONTROL: with no plugin the red stands where it is drawn',
        );
        expect(
          await redIn(draw, plugins, effects: [shift]),
          [11],
          reason: 'the plugin moved it one to the right',
        );
        expect(
          await redIn(draw, plugins, effects: [shift, again]),
          [12],
          reason: '🗣️I-132-Q34 a 「어디에 걸어도 돌고」: and one past it, over '
              'what that made — the render waits for it',
        );
      });
    });
  }

  for (final MapEntry(key: road, value: draw) in roads.entries) {
    testWidgets('$road tells the row\'s header the frame its plugin could '
        'not draw — an export is a picture shown, in its file', (
      tester,
    ) async {
      final plugins = await installedShiftingFxPlugin(tester, opens: false);
      await tester.runAsync(() async {
        expect(
          await redIn(draw, plugins, effects: [shift]),
          [10],
          reason: '⛔fixture: the cel as it is, as if the effect were off',
        );
      });
      expect(plugins.outcomes.failedAt((owner: cel, effect: shift.id), 0),
          isTrue);
    });
  }

  testWidgets('a film tells the V row\'s header the frame its plugin could '
      'not draw', (tester) async {
    final plugins = await installedShiftingFxPlugin(tester, opens: false);
    final film = roads['a frame of the film']!;
    await tester.runAsync(() async {
      expect(
        await redIn(film, plugins, effects: const [], track: [shift]),
        [10],
        reason: '⛔fixture: the cut as it is, as if the effect were off',
      );
    });
    expect(
      plugins.outcomes.failedAt(
        (owner: const TrackId('track'), effect: shift.id),
        0,
      ),
      isTrue,
    );
  });

  testWidgets('🗣️I-132-Q34 a: a film runs one on a folder\'s chain and on the '
      'V row\'s', (tester) async {
    final plugins = await installedShiftingFxPlugin(tester);
    final film = roads['a frame of the film']!;
    await tester.runAsync(() async {
      expect(
        await redIn(film, plugins, effects: const [], folder: const []),
        [10],
        reason: '⛔CONTROL: in a folder with nothing on it',
      );
      expect(
        await redIn(film, plugins, effects: const [], folder: [shift]),
        [11],
        reason: 'on the folder',
      );
      expect(
        await redIn(film, plugins, effects: const [], track: [shift]),
        [11],
        reason: 'on the V row',
      );
    });
  });

  // 🗣️관제 2026-11-12 13:0x (gpu-export-path, plugin-chain `8edb2a59d`): a
  // screen stands on the last picture finished till the next one comes
  // (I-132-Q34 a); an export must not — each frame it writes is that
  // frame's own plugin result, finished, though its cels are the frame
  // before's.
  final runs = <String,
      ExportRun Function(ExportFrameRenderer renderer, List<ExportFrameTask>)>{
    'a film': (renderer, plan) =>
        renderer.videoRun(plan, ExportSizeMode.canvas),
    'a picture sequence': (renderer, plan) =>
        renderer.stillRun(plan, ExportSizeMode.canvas),
  };
  for (final MapEntry(key: road, value: runOf) in runs.entries) {
    testWidgets('🚨each frame $road writes is its own plugin\'s finished '
        'picture — none stands on the frame before', (tester) async {
      final plugins = await installedShiftingFxPlugin(
        tester,
        runner: _ShiftsByItsFrame(),
      );
      await tester.runAsync(() async {
        final s = sessionOn(plugins, effects: [shift], frames: 2);
        final cut = s.requireActiveCut;
        final run = runOf(_rendererOf(s), [
          ExportFrameTask(cut: cut, frameIndex: 0),
          ExportFrameTask(cut: cut, frameIndex: 1),
        ]);
        expect(
          redOf(await _pixelsOf(await pictureOfFilmFrame(run.frame(0)))),
          [11],
          reason: 'frame 0: its plugin moved the red one to the right',
        );
        expect(
          redOf(await _pixelsOf(await pictureOfFilmFrame(run.frame(1)))),
          [12],
          reason: 'frame 1: two — its own result, the same cel under it',
        );
      });
    });
  }

  final reading = FxPluginDescription.fromJson({
    ...shiftingFxPluginDescription.toJson(),
    'params': [
      {'id': 'map', 'kind': 'layer', 'label': 'Map'},
    ],
  })!;
  final readsItsOwnRow = LayerEffect.defaults(
    id: const EffectId('shift'),
    kind: EffectKind.plugin,
    plugin: reading,
  ).withLayer('map', cel);

  /// What the plugin of [s]'s one row runs with at the first frame.
  FxPluginRun runOf(EditorSessionManager s) {
    final cut = s.requireActiveCut;
    return s
        .fxBindingIn(cut)(
          resolveLayerEffectsAt(
            effects: cut.layers.single.effects,
            frameIndex: 0,
            blocks: null,
            worn: null,
          ),
          cut: cut,
          frameIndex: 0,
        )
        .single
        .run!;
  }

  const blue = [0, 0, 255, 255];

  /// A session whose row reads its own cel, of two layers: red at 10, and
  /// blue at 12 on the layer [over] it.
  ({EditorSessionManager s, Cut cut, BrushFrameKey over}) readingTwoLayers(
    InstalledFxPlugins plugins,
  ) {
    final s = sessionOn(
      plugins,
      effects: [readsItsOwnRow],
      layers: CelLayers(nodes: const [CelLayer.first, CelLayer(number: 2)]),
    );
    final cut = s.requireActiveCut;
    final over = s.brushFrameKeyForCut(cut, cel, PictureId.at(drawing, 2));
    // Both at once: a store restored holds what it was handed alone.
    parkCold(s.renderCaches.brushFrameStore, {
      s.brushFrameKeyForCut(cut, cel, const PictureId.first(drawing)):
          oneRed(),
      over: oneRed(colour: blue, x: 12),
    });
    return (s: s, cut: cut, over: over);
  }

  testWidgets('🚨a frame shown now, before the one picture of a row it '
      'reads is made, comes: that picture stands in no line behind it', (
    tester,
  ) async {
    final plugins = await installedShiftingFxPlugin(tester, as: reading);
    await tester.runAsync(() async {
      final (:s, :cut, over: _) = readingTwoLayers(plugins);
      final pictures = s.playbackRig.framePictures;
      final shown = standingPicturesOf(
        cut,
        0,
        s.onionSkin.settings.value.placement,
      ).frame;
      expect(
        await patiently(
          pictures.makeShown(
            pictures.stackOf(shown),
            shown,
            shouldAbort: () => false,
          ),
        ),
        isTrue,
      );
      expect(pictures.has(shown), isTrue);
    });
  });

  testWidgets('🚨a row of a cel of several layers is read as the one picture '
      'they show, and a frame waits for it', (tester) async {
    final plugins = await installedShiftingFxPlugin(tester, as: reading);
    await tester.runAsync(() async {
      final (:s, :cut, :over) = readingTwoLayers(plugins);

      final run = runOf(s);
      expect(run.toCome, isNotNull, reason: 'its layers are being laid');
      await run.toCome;
      expect(run.toCome, isNull);
      final read = run.rows[cel]!.surface!.tiles.values.single.pixels;
      List<int> at(int x) =>
          read.sublist((5 * tile + x) * 4, (5 * tile + x + 1) * 4);
      expect([at(10), at(11), at(12)], [red, [0, 0, 0, 0], blue]);
      expect(run.standsAsBound, isTrue, reason: 'nothing moved');
      expect(runOf(s), run, reason: 'bound again, the same run');

      s.renderCaches.brushFrameStore
        ..storeBakedSurface(over, oneRed(colour: blue, x: 13))
        ..markCelEdited(over);
      expect(run.standsAsBound, isFalse, reason: 'a layer of it was drawn on');

      // The frame stands at the front of the store's line as it waits.
      expect(
        redOf(await roads['a frame of the film']!(s, cut)),
        [11],
        reason: 'its plugin ran, once the row was made',
      );
    });
  });

  testWidgets('the session binds the plugin reading each row it names as '
      'the store holds that row\'s cel', (tester) async {
    final plugins = await installedShiftingFxPlugin(tester, as: reading);
    await tester.runAsync(() async {
      final run = runOf(sessionOn(plugins, effects: [readsItsOwnRow]));

      expect(run.rows.keys, [cel]);
      expect(run.rows[cel]?.surface?.tiles.keys, [TileCoord(x: 0, y: 0)]);
    });
  });
}

/// [image]'s pixels, straight, as a layered file's row hands its own over
/// ([ExportLayerRow]) — [image] let go of here.
Future<StillPixels> _pixelsOf(ui.Image image) async {
  final data = await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  );
  final (width, height) = (image.width, image.height);
  image.dispose();
  return (
    pixels: data!.buffer.asUint8List(),
    width: width,
    height: height,
    channels: 4,
  );
}

/// Where the red is, by column, on the red pixel's row (5) of [picture].
List<int> redOf(StillPixels picture) {
  final columns = picture.width;
  final bytes = picture.pixels;
  bool isRed(int x) {
    final at = (5 * columns + x) * 4;
    return bytes[at] == 255 && bytes[at + 1] == 0 && bytes[at + 3] == 255;
  }

  return [
    for (var x = 0; x < columns; x += 1)
      if (isRed(x)) x,
  ];
}

/// Moves every pixel right by one more than the frame it runs at — a
/// plugin whose picture is its frame's, where the cel under it is not.
final class _ShiftsByItsFrame implements FxPluginRunner {
  @override
  Future<void>? get toCome => null;

  @override
  bool get readsTheMoment => true;

  @override
  FxPluginReach? reach(
    Float64List values,
    FxPluginMoment moment,
    CanvasSize paper,
  ) => evenFxPluginReach(moment.frameIndex + 1);

  @override
  Future<FxPluginMade?> render({
    required FxPluginInput input,
    required Float64List values,
    required FxPluginMoment moment,
    FxPluginSince? since,
  }) => ShiftingFxPlugin(
    by: moment.frameIndex + 1,
  ).render(input: input, values: values, moment: moment);

  @override
  void close() {}

  @override
  bool get closed => false;
}

/// A renderer of [s] on no ground — [apart], one that keeps a frame's rows
/// apart — let go of when the test ends.
ExportFrameRenderer _rendererOf(
  EditorSessionManager s, {
  bool apart = false,
}) {
  final renderer = ExportFrameRenderer(
    session: s,
    ground: const ui.Color(0x00000000),
    keepsRowsApart: apart,
  );
  addTearDown(renderer.dispose);
  return renderer;
}
