import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';

import '../../helpers/cels_parked_cold.dart';
import '../../helpers/the_frame_as_it_stands.dart';

/// 🗣️fx-masks-and-mattes-Q1 (유저 2026-12): a row shown through another's
/// picture ([CompositeMatte]) is there as much as that one is — by its
/// alpha, or by how bright it is, or where it is not — its own colour
/// untouched.
///
/// On the frame as it stands ([StackedFrame]), as a clipped row is
/// (a_clipped_row_paints_only_where_its_base_is_test).
void main() {
  opensTheEnginesScreens();
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = defaultCelTileSize;
  const canvasSize = CanvasSize(width: side, height: side);
  const red = [220, 20, 10, 255];

  /// What cuts, along the top row: white whole, white at half, black whole,
  /// grey whole, nothing.
  const greys = {
    0: [255, 255, 255, 255],
    1: [255, 255, 255, 128],
    2: [0, 0, 0, 255],
    3: [128, 128, 128, 255],
  };

  BrushFrameKey key(String layer) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(layer),
    pictureId: PictureId.first(FrameId('$layer-1')),
  );

  BitmapSurface surface(Map<int, List<int>> row0) {
    final pixels = Uint8List(side * side * 4);
    for (final MapEntry(key: x, value: rgba) in row0.entries) {
      pixels.setAll(x * 4, rgba);
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: side,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
    );
  }

  /// The alphas along the top row of the red row — a stored cel — shown
  /// through the row being drawn on — at [matteOpacity], and drawing nothing
  /// at this frame where it is null — as [by] says, at [opacity]; every
  /// pixel of it left is the red it was.
  Future<List<int>> cut(
    WidgetTester tester,
    MatteReading by, {
    double opacity = 1,
    double? matteOpacity = 1,
    Map<int, List<int>> matte = greys,
  }) async {
    final store = BrushFrameStore();
    parkCold(store, {
      key('a'): surface({for (var x = 0; x < 5; x += 1) x: red}),
    });
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: side * 1.0,
              height: side * 1.0,
              child: TheFrameAsItStands(
                nodes: [
                  CompositeMatte<CanvasStackRow>(
                    node: CompositeLeaf<CanvasStackRow>(
                      CanvasLayerImageRequest(frameKey: key('a'), opacity: 1),
                    ),
                    matte: [
                      if (matteOpacity != null)
                        CompositeLeaf<CanvasStackRow>(
                          CanvasActiveLayerRow(opacity: matteOpacity),
                        ),
                    ],
                    by: by,
                    opacity: opacity,
                    blendMode: LayerBlendMode.normal,
                  ),
                ],
                imageCache: LayerFrameImageCache(frameStore: store),
                canvasSize: canvasSize,
                viewport: CanvasViewport(),
                activeSurfacePainter: BitmapSurfacePainter(
                  surface: surface(matte),
                  showTransparentBackground: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final painter = tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(TheFrameAsItStands),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((paint) => paint.painter)
        .whereType<CustomPainter>()
        .first;
    final bytes = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      const size = Size(side * 1.0, side * 1.0);
      painter.paint(Canvas(recorder, Offset.zero & size), size);
      final image = await recorder.endRecording().toImage(side, side);
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
    return [
      for (var x = 0; x < 5; x += 1)
        () {
          final alpha = bytes[x * 4 + 3];
          if (alpha > 8) {
            for (var c = 0; c < 3; c += 1) {
              expect(
                bytes[x * 4 + c],
                // A colour is held no finer than its alpha.
                closeTo(red[c], 1 + 128 / alpha),
                reason: 'the row\'s own colour at $x',
              );
            }
          }
          return alpha;
        }(),
    ];
  }

  Matcher about(List<int> alphas) => pairwiseCompare<int, int>(
    alphas,
    (expected, actual) => (expected - actual).abs() <= 2,
    'within 2 of',
  );

  testWidgets('by its alpha, whatever its colour', (tester) async {
    expect(
      await cut(tester, (byLuminance: false, inverted: false)),
      about([255, 128, 255, 255, 0]),
    );
  });

  testWidgets('by how bright it is — nothing where it is black, nothing '
      'where nothing is drawn, half where white is half there', (tester) async {
    expect(
      await cut(tester, (byLuminance: true, inverted: false)),
      about([255, 128, 0, 128, 0]),
    );
  });

  testWidgets('each colour as bright as Rec. 709 has it', (tester) async {
    expect(
      await cut(
        tester,
        (byLuminance: true, inverted: false),
        matte: const {
          0: [255, 0, 0, 255],
          1: [0, 255, 0, 255],
          2: [0, 0, 255, 255],
        },
      ),
      about([54, 182, 18, 0, 0]),
    );
  });

  testWidgets('where it is not, either way read', (tester) async {
    expect(
      await cut(tester, (byLuminance: false, inverted: true)),
      about([0, 127, 0, 0, 255]),
    );
    expect(
      await cut(tester, (byLuminance: true, inverted: true)),
      about([0, 127, 255, 127, 255]),
    );
  });

  testWidgets('by a row that draws nothing there: nowhere, and everywhere '
      'where it is not', (tester) async {
    expect(
      await cut(tester, (byLuminance: false, inverted: false), matteOpacity: null),
      about([0, 0, 0, 0, 0]),
    );
    expect(
      await cut(tester, (byLuminance: false, inverted: true), matteOpacity: null),
      about([255, 255, 255, 255, 255]),
    );
  });

  testWidgets('at the row\'s strength, and its matte\'s at its own', (
    tester,
  ) async {
    expect(
      await cut(tester, (byLuminance: false, inverted: false), opacity: 0.5),
      about([128, 64, 128, 128, 0]),
    );
    expect(
      await cut(
        tester,
        (byLuminance: false, inverted: false),
        matteOpacity: 0.5,
      ),
      about([128, 64, 128, 128, 0]),
    );
  });
}
