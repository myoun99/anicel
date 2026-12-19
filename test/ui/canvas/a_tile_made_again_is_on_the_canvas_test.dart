import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/settle_async.dart';

/// 🚨A TILE THE ENGINE REFUSED AFTER PEN-UP IS BACK ON THE CANVAS once it is
/// made again (card a-tile-refused-after-pen-up-is-not-made-again): the cel
/// is the one the canvas stands on, nothing is stepped to, and the pixels of
/// its screen say it. What the ledger and the store make of it is
/// test/services/a_tile_refused_after_pen_up_is_made_again_test.dart's.
void main() {
  opensTheEnginesScreens();
  const fill = [0x30, 0x60, 0x90];

  BrushDab dab(CanvasPoint at, int sequence, {double roundness = 1}) =>
      BrushDab(
        center: at,
        color: 0xFF306090,
        size: 60,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: sequence,
        roundness: roundness,
      );

  /// A stroke at the middle of [base] as pen-up hands it over, every tile of
  /// it refused by the engine: a dab so flat it will not lay it is piled
  /// with it.
  List<PromotedStrokeTile> refusedOn(BitmapSurface base) {
    final at = CanvasPoint(
      x: base.canvasSize.width / 2,
      y: base.canvasSize.height / 2,
    );
    final dabs = [for (var n = 0; n < 4; n += 1) dab(at, n)];
    final stroke = BrushLiveStrokeRasterizer(
      pasteboard: base.canvasSize.pasteboardAt(base.pasteboardReach),
      tileSize: base.tileSize,
    )..blendFrom([...dabs, dab(at, 4, roundness: 1e-12)], from: 0);
    final promoted = stroke.promoteStrokeTiles(
      base: base,
      mode: BrushBlendMode.color,
      erase: false,
      dabs: dabs,
    );
    stroke.clear();
    return promoted;
  }

  Future<bool> inkOnScreen(WidgetTester tester) async {
    final shot = await shotOfBox(
      tester,
      tester.renderObject<RenderBox>(
        theFrameScreenIn(theFramesPicture(within: mainCanvasPanel())),
      ),
    );
    var ink = 0;
    for (var at = 0; at < shot.rgba.length; at += 4) {
      if ([
        for (var channel = 0; channel < 3; channel += 1)
          (shot.rgba[at + channel] - fill[channel]).abs(),
      ].every((apart) => apart < 8)) {
        ink += 1;
      }
    }
    return ink > 20;
  }

  /// The default cut, its drawing row one cel a frame long.
  Project fixture() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id)
                    layer.copyWith(
                      frames: [Frame(id: const FrameId('c0'), duration: 1)],
                      timeline: {
                        0: const TimelineExposure.drawing(
                          FrameId('c0'),
                          length: 1,
                        ),
                      },
                    )
                  else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  testWidgets('it is drawn on the canvas once it is made again, nothing '
      'stepped to', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: fixture())),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    session.selectLayer(
      session.layers.firstWhere(layerAcceptsBrushInput).id,
    );
    session.selectFrameIndex(0);
    await tester.pump();
    final coordinator = session.pixelEditing.coordinator!;
    final store = session.renderCaches.brushFrameStore;
    final key = coordinator.activeFrameKey;
    final base = coordinator.currentSurfaceOf(key);

    final refused = refusedOn(base);
    expect(refused, isNotEmpty, reason: '⛔premise: handed over');
    store
      ..storeBakedSurface(
        key,
        base.putTiles([
          for (final one in refused) (coord: one.coord, tile: one.tile),
        ]),
      )
      ..markCelEdited(key);
    await tester.pump();
    expect(
      refused.any((one) => EngineTileLedger.wasNotPut(one.tile)),
      isFalse,
      reason: '⛔premise: drawn before this isolate hears of it',
    );

    // The refusal made here on purpose, as the app hears of it: at a picture
    // it puts up.
    final told = <Object>[];
    final reported = FlutterError.onError;
    FlutterError.onError = (details) => told.add(details.exception);
    final bool notPut;
    final bool shown;
    try {
      notPut = await settleAsync(
        tester,
        () => refused.every((one) => EngineTileLedger.wasNotPut(one.tile)),
      );
      shown = await settleAsync(tester, () => inkOnScreen(tester));
    } finally {
      FlutterError.onError = reported;
    }
    expect(told, everyElement(isA<GpuRefused>()));
    expect(
      notPut,
      isTrue,
      reason: '⛔premise: the engine told it put none of them',
    );
    expect(shown, isTrue, reason: 'the stroke is on the canvas');
  });
}
