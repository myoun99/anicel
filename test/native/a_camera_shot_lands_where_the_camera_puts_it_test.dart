import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

import '../helpers/engine_screen_pins.dart';

/// 🚨A PICTURE SHOT THROUGH THE CAMERA LANDS WHERE THE CAMERA PUTS IT, TO A
/// PART OF A PIXEL, WHERE ITS LOOK IS SMOOTH — and on the pixel grid where
/// it is fitted, as the canvas seen through no camera always lands
/// (F-652-Q1, 유저 2026-12-05: 「둘 다 — 설정으로 고른다」 · 「기본값은
/// 프로방식」). ↩️Every picture landed fitted: a camera moving slowly
/// (TU · TB) moved the picture less in a frame than the snap's half a
/// pixel, so it stood still for frames and hopped a pixel (F-652:
/// 「카메라가 떨리는데」).
void main() {
  // The letters read their faces from the bundle.
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvas = CanvasSize(width: 256, height: 128);
  const side = 128;
  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );
  final engine = EngineScreenPins(
    'a camera shot lands where the camera puts it',
  );

  /// Columns a pixel wide, each its own colour and whole: a picture a part
  /// of a pixel off the grid reads each pixel as two columns blended.
  BitmapTile stripes(int column) {
    final pixels = Uint8List(side * side * 4);
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final worldX = x + column * side;
        pixels.setAll((y * side + x) * 4, [
          (worldX * 53) & 255,
          (worldX * 29 + 40) & 255,
          (y * 7) & 255,
          255,
        ]);
      }
    }
    return BitmapTile(size: side, pixels: pixels);
  }

  final surface = BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
    tiles: {
      for (final column in [0, 1])
        TileCoord(x: column, y: 0): stripes(column),
    },
  );

  /// What the camera shows of the stripes, landed as [landing] says, at
  /// [zoom] with the canvas [panX] logical pixels on — one a device pixel.
  int shown(PictureLanding landing, {required double zoom, double panX = 0}) =>
      engine.shown(
        stackedFrameOf(
          [
            const CompositeLeaf(
              CanvasLayerImageRequest(frameKey: key, opacity: 1),
            ),
          ],
          page: (
            canvasSize: canvas,
            pasteboardReach: PasteboardReach.whole,
            paintPaper: true,
            paperBackground: const ProjectBackground.color(0xFF30A060),
            look: null,
          ),
          surfaceOf: (_) => surface,
        ),
        size: (128, 64),
        viewport: CanvasViewport(zoom: zoom, panX: -16 + panX, panY: -8),
        landing: landing,
      );

  // As it is, and magnified, where the canvas shows pixels as they are.
  const zooms = [1.0, 2.0];

  test('🚨smooth: a camera a quarter of a pixel on moves the picture a '
      'quarter of a pixel', () {
    for (final zoom in zooms) {
      final rest = shown(PictureLanding.smooth, zoom: zoom);
      final quarter = shown(PictureLanding.smooth, zoom: zoom, panX: 0.25);
      final whole = shown(PictureLanding.smooth, zoom: zoom, panX: 1);

      expect(quarter, isNot(rest), reason: 'stood still at ×$zoom');
      expect(quarter, isNot(whole), reason: 'hopped a pixel at ×$zoom');
    }
  });

  test('fitted: it stands where it stood till the camera is half a pixel '
      'on, as the canvas does', () {
    for (final zoom in zooms) {
      final rest = shown(PictureLanding.fitted, zoom: zoom);
      final whole = shown(PictureLanding.fitted, zoom: zoom, panX: 1);
      expect(whole, isNot(rest), reason: 'LIVENESS: a pixel on moves it');

      expect(
        shown(PictureLanding.fitted, zoom: zoom, panX: 0.25),
        rest,
        reason: 'a quarter on at ×$zoom',
      );
      expect(
        shown(PictureLanding.fitted, zoom: zoom, panX: 0.75),
        whole,
        reason: 'three quarters on at ×$zoom',
      );
    }
  });

  /// The paper alone — one colour at every pixel the camera shows — laid
  /// within the canvas's [cut], the picture and the cut each landed as
  /// [landing] says, with the canvas [panX] logical pixels on: where the
  /// picture moving changes no pixel, the cut moving is all that does.
  int cutShown(PictureLanding landing, {double panX = 0}) {
    final viewport = CanvasViewport(panX: -16 + panX, panY: -8);
    return engine.shownStack(
      stackedFrameOf(
        const [],
        page: (
          canvasSize: canvas,
          pasteboardReach: PasteboardReach.whole,
          paintPaper: true,
          paperBackground: const ProjectBackground.color(0xFF30A060),
          look: null,
        ),
        surfaceOf: (_) => null,
      ),
      size: (128, 64),
      parts: (screen) => [
        StackedGroup(
          [StackedScreen(screen, viewport: viewport, landing: landing)],
          within: [
            StackedOutline(
              stackCornersOf(const Rect.fromLTWH(40, 20, 50, 30)),
              viewport: viewport,
              landing: landing,
            ),
          ],
        ),
      ],
    );
  }

  // A shot is cut where the camera cuts the canvas (`shotOutlines`), and
  // the cut lands as the shot's picture does: a picture moved a part of a
  // pixel inside a cut that stood would slide under its own edge.
  test('🚨smooth: what cuts a shot moves with it a quarter of a pixel — '
      'fitted, it stands till half a pixel, as the picture does', () {
    final rest = cutShown(PictureLanding.smooth);
    final quarter = cutShown(PictureLanding.smooth, panX: 0.25);
    final whole = cutShown(PictureLanding.smooth, panX: 1);
    expect(quarter, isNot(rest), reason: 'the cut stood still');
    expect(quarter, isNot(whole), reason: 'the cut hopped a pixel');
    expect(
      cutShown(PictureLanding.fitted, panX: 0.25),
      cutShown(PictureLanding.fitted),
      reason: 'fitted, a quarter on',
    );
  });

  // What the smooth look costs a camera standing on the grid at 100%:
  // nothing — every device pixel's middle is a canvas pixel's.
  test('on the grid at 100% the two looks land one picture', () {
    expect(
      shown(PictureLanding.smooth, zoom: 1),
      shown(PictureLanding.fitted, zoom: 1),
    );
  });
}
