import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';
import 'package:anicel/src/ui/shiage/shiage_view.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_fill_on_the_engine.dart';

/// 🗣️I-213 ① (유저 2026-12-10, 「시아게 기능용 패널」 — Q1 a, the views
/// first): 「그림을 한 색으로」 shows every pixel a row the view looks at
/// draws in the view's colour, its alpha kept — on the screen alone: the
/// rows the eyedropper's 「참조」 names (Q2 「스포이트같은거랑 통일」), an
/// onion ghost in its peg's colour still, and a page with no look the rows'
/// own colours.
void main() {
  opensTheEnginesScreens();

  const canvas = CanvasSize(width: 8, height: 4);
  const blue = 0xFF0000FF;
  BrushFrameKey keyOf(String row) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(row),
    pictureId: const PictureId.first(FrameId('f')),
  );
  final under = keyOf('under');
  final over = keyOf('over');
  // The row under draws an opaque red at (1, 1) and a half green at
  // (2, 1); the row over an opaque yellow at (5, 1).
  final cels = {
    under: celOfPixels(canvas, {
      (1, 1): [255, 0, 0, 255],
      (2, 1): [0, 255, 0, 128],
    }),
    over: celOfPixels(canvas, {
      (5, 1): [255, 255, 0, 255],
    }),
  };

  /// The premultiplied RGBA of [rows] shown under [look], on a page that
  /// paints no paper.
  Uint8List shown(List<CanvasStackRow> rows, ShiageLook? look) =>
      pixelsOfFrame(
        stackedFrameOf(
          [for (final row in rows) CompositeLeaf(row)],
          page: (
            canvasSize: canvas,
            pasteboardReach: PasteboardReach.whole,
            paintPaper: false,
            paperBackground: ProjectBackground.defaultBackground,
            look: look,
          ),
          surfaceOf: (cel) => cels[cel],
        ),
        ui.Rect.fromLTWH(0, 0, canvas.width.toDouble(), 4),
      );

  List<int> at(Uint8List pixels, int x, int y) {
    final from = (y * canvas.width + x) * 4;
    return pixels.sublist(from, from + 4);
  }

  ShiageLook lookOf(CanvasReadSource source, {LayerId? standingOn}) =>
      ShiageView(
        oneColour: true,
        oneColourArgb: blue,
        source: source,
      ).lookOver(standingOn)!;

  final both = [
    CanvasLayerImageRequest(frameKey: under, opacity: 1),
    CanvasLayerImageRequest(frameKey: over, opacity: 1),
  ];

  test('looking at all that shows, every row draws in the one colour, '
      'its alpha kept', () {
    final pixels = shown(both, lookOf(CanvasReadSource.display));

    expect(at(pixels, 1, 1), [0, 0, 255, 255]);
    final half = at(pixels, 2, 1);
    expect(half.take(2), [0, 0]);
    expect(half[2], closeTo(128, 1));
    expect(half[3], closeTo(128, 1));
    expect(at(pixels, 5, 1), [0, 0, 255, 255]);
    expect(at(pixels, 3, 1), [0, 0, 0, 0]);
  });

  test('looking at the layer stood on, that row alone draws in it', () {
    final pixels = shown(
      both,
      lookOf(CanvasReadSource.layer, standingOn: over.layerId),
    );

    expect(at(pixels, 1, 1), [255, 0, 0, 255]);
    expect(at(pixels, 5, 1), [0, 0, 255, 255]);
  });

  test('with no look the rows draw their own colours', () {
    final pixels = shown(both, null);

    expect(at(pixels, 1, 1), [255, 0, 0, 255]);
    expect(at(pixels, 5, 1), [255, 255, 0, 255]);
  });

  test('an onion ghost keeps its peg colour under the look', () {
    final ghost = [
      CanvasGhostImageRequest(frameKey: under, opacity: 1, tint: 0xFF00FF00),
    ];

    expect(
      at(shown(ghost, lookOf(CanvasReadSource.display)), 1, 1),
      at(shown(ghost, null), 1, 1),
    );
    expect(at(shown(ghost, null), 1, 1), [0, 255, 0, 255]);
  });

  test('no view of the rows on is no look, so a page keys the picture it '
      'always has', () {
    expect(const ShiageView().lookOver(over.layerId), isNull);
    expect(
      const ShiageView(paper: true).lookOver(over.layerId),
      isNull,
      reason: 'the paper is the page\'s own, not a look of its rows',
    );
    expect(
      const ShiageView(
        oneColour: true,
        source: CanvasReadSource.display,
      ).lookOver(under.layerId),
      const ShiageView(
        oneColour: true,
        source: CanvasReadSource.display,
      ).lookOver(over.layerId),
      reason: 'looking at all that shows, the row stood on is no part of it',
    );
  });
}
