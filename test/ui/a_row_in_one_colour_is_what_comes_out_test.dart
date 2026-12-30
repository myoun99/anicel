import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuShown;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_spec.dart' show ExportLayerFx;
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart' show createFolderLayer;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/import/raster_cel_import.dart'
    show bakeCelSurface;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/no_guides_laid.dart';

/// 🗣️a-row-shows-in-one-colour (유저 2026-12-20 「판단 알아서 클튜기준으로
/// 해줘」): what is shown is what is put out — read off the engine's own
/// picture of the frame.
void main() {
  opensTheEnginesScreens();

  const paper = CanvasSize(width: 64, height: 48);
  const cutId = CutId('cut');
  const a = LayerId('a');
  const color = LayerColor(main: 0xFF3E8CEC, sub: 0xFFFFF000);

  /// Four squares side by side, 8 pixels each: black, white, mid grey and
  /// a black half there — on the row's one cel.
  BitmapSurface ink() {
    const side = defaultCelTileSize;
    final pixels = Uint8List(side * side * 4);
    for (final (at, rgba) in const [
      [0, 0, 0, 255],
      [255, 255, 255, 255],
      [51, 51, 51, 255],
      [0, 0, 0, 128],
    ].indexed) {
      for (var y = 0; y < 8; y += 1) {
        for (var x = at * 8; x < at * 8 + 8; x += 1) {
          pixels.setAll((y * side + x) * 4, rgba);
        }
      }
    }
    return BitmapSurface(
      canvasSize: paper,
      tileSize: side,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
    );
  }

  Layer row({
    LayerColor? shownIn,
    List<LayerEffect> effects = const [],
    LayerId? folder,
  }) => Layer(
    id: a,
    name: 'A',
    frames: [Frame(id: const FrameId('a-1'), duration: 3, name: '1')],
    timeline: {0: const TimelineExposure.drawing(FrameId('a-1'), length: 3)},
    layerColor: shownIn,
    effects: effects,
    folderId: folder,
  );

  EditorSessionManager sessionOf(List<Layer> layers) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraSize: paper,
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [
              Cut(
                id: cutId,
                name: 'Cut',
                duration: 3,
                canvasSize: paper,
                layers: [...layers, createCameraLayer(cutId: cutId)],
              ),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      ),
    );
    addTearDown(session.dispose);
    bakeCelSurface(
      session.renderCaches.brushFrameStore,
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        a,
        const PictureId.first(FrameId('a-1')),
      ),
      ink(),
    );
    session.selectLayer(a);
    return session;
  }

  /// [rgba], [width] pixels to a row, at the middle of each square.
  List<List<int>> squaresIn(List<int> rgba, int width) => [
    for (final x in const [4, 12, 20, 28])
      rgba.sublist((4 * width + x) * 4, (4 * width + x) * 4 + 4),
  ];

  /// [picture] at the middle of each square, straight RGBA.
  Future<List<List<int>>> squaresOf(GpuShown picture) async => squaresIn(
    await picture.export
        .straight(picture, picture.width, picture.height)
        .take(),
    picture.width,
  );

  /// What [session]'s frame puts out at the middle of each square, straight
  /// RGBA — written with [layerFx], as the screen shows it where null. The
  /// film's own frame, which is what an output's fx switch is of: a bake
  /// draws a row as it stands and takes none.
  Future<List<List<int>>> shown(
    WidgetTester tester,
    EditorSessionManager session, {
    ExportLayerFx? layerFx,
  }) async => (await tester.runAsync(() async {
    final renderer = ExportFrameRenderer(
      session: session,
      ground: const ui.Color(0x00000000),
      layerFx: layerFx,
    );
    try {
      final picture = await renderer.renderComposite(
        ExportFrameTask(cut: session.requireActiveCut, frameIndex: 0),
        ExportSizeMode.canvas,
      );
      try {
        final bytes = await picture.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        return squaresIn(bytes!.buffer.asUint8List(), picture.width);
      } finally {
        picture.dispose();
      }
    } finally {
      renderer.dispose();
    }
  }))!;

  const asDrawn = [
    [0, 0, 0, 255],
    [255, 255, 255, 255],
    [51, 51, 51, 255],
    [0, 0, 0, 128],
  ];
  const inColor = [
    [62, 140, 236, 255],
    [255, 240, 0, 255],
    [101, 160, 189, 255],
    [62, 140, 236, 128],
  ];

  void expectClose(List<List<int>> was, List<List<int>> wanted) {
    for (final (at, pixel) in was.indexed) {
      for (final (channel, value) in pixel.indexed) {
        expect(
          value,
          closeTo(wanted[at][channel], 1),
          reason: 'square $at, channel $channel of $was',
        );
      }
    }
  }

  testWidgets('🎯black comes out in the layer colour, white in the sub, '
      'grey between, a faint line as faint — and off, as drawn', (
    tester,
  ) async {
    expectClose(await shown(tester, sessionOf([row()])), asDrawn);
    expectClose(
      await shown(tester, sessionOf([row(shownIn: color)])),
      inColor,
    );
    expectClose(
      await shown(
        tester,
        sessionOf([row(shownIn: color.copyWith(isOn: false))]),
      ),
      asDrawn,
    );
  });

  testWidgets('🎯a folder shows what it holds in its colour', (tester) async {
    const f = LayerId('f');
    expectClose(
      await shown(
        tester,
        sessionOf([
          row(folder: f),
          createFolderLayer(id: f, name: 'F').copyWith(layerColor: color),
        ]),
      ),
      inColor,
    );
  });

  testWidgets('🎯an output written with every fx off still wears it: it is '
      'how the row is laid, as its opacity is', (tester) async {
    final dark = LayerEffect(
      id: const EffectId('fx'),
      kind: EffectKind.brightnessContrast,
      parameters: {'brightness': EffectParameter(value: -100)},
    );
    final session = sessionOf([row(shownIn: color, effects: [dark])]);
    expectClose(await shown(tester, session, layerFx: ExportLayerFx.off), [
      ...inColor,
    ]);
    final on = await shown(tester, session, layerFx: ExportLayerFx.on);
    expectClose([on[1]], [inColor[0]]);
  });

  testWidgets('🎯a cel written by itself wears it, with every fx off too', (
    tester,
  ) async {
    final session = sessionOf([row(shownIn: color)]);
    final cut = session.requireActiveCut;
    final layer = cut.layers.first;
    for (final layerFx in ExportLayerFx.values) {
      final cel = await tester.runAsync(() async {
        final renderer = ExportFrameRenderer(
          session: session,
          ground: const ui.Color(0x00000000),
          layerFx: layerFx,
        );
        try {
          return await squaresOf(
            (await renderer.celGroupFrame(
              ExportCelGroupTask(
                cut: cut,
                baseLayer: layer,
                members: [layer],
                memberFrames: [layer.frames.single],
                baseFrame: layer.frames.single,
                celName: '1',
                fileName: 'A1.png',
              ),
              ExportSizeMode.canvas,
              guideColor: noGuidesLaid,
            ))!,
          );
        } finally {
          renderer.dispose();
        }
      });
      expectClose(cel!, inColor);
    }
  });

  testWidgets('🚨a brightening past white under it is cut to white first: '
      'it comes out in the sub colour, not past it', (tester) async {
    final bright = LayerEffect(
      id: const EffectId('fx'),
      kind: EffectKind.brightnessContrast,
      parameters: {'brightness': EffectParameter(value: 60)},
    );
    const brown = LayerColor(main: 0xFF0000FF, sub: 0xFF804020);
    final [_, white, _, _] = await shown(
      tester,
      sessionOf([
        row(shownIn: brown, effects: [bright]),
      ]),
    );
    expectClose([white], [
      [0x80, 0x40, 0x20, 255],
    ]);
  });
}
