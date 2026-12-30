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

/// 🗣️I-213 ④⑥ (유저 2026-12-10, 「시아게 기능용 패널」): a check marks the
/// pixels it looks for over the frame, whole, in its colour — ④ every
/// pixel neither empty nor whole in red, ⑥ every pixel of a pure trace
/// colour in sky blue — on the rows the eyedropper's 「참조」 names, an onion
/// ghost none of them.
void main() {
  opensTheEnginesScreens();

  const canvas = CanvasSize(width: 8, height: 4);
  const red = [0xFF, 0x20, 0x20, 0xFF];
  const skyBlue = [0x00, 0xB0, 0xFF, 0xFF];
  BrushFrameKey keyOf(String row) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(row),
    pictureId: const PictureId.first(FrameId('f')),
  );
  final under = keyOf('under');
  final over = keyOf('over');
  final cels = {
    // A pure red, a faint grey, a whole dark grey, a pure blue and a red
    // one short of pure.
    under: celOfPixels(canvas, {
      (1, 1): [255, 0, 0, 255],
      (2, 1): [100, 100, 100, 3],
      (3, 1): [50, 50, 50, 255],
      (4, 1): [0, 0, 255, 255],
      (5, 1): [250, 0, 0, 255],
    }),
    // A faint grey of its own.
    over: celOfPixels(canvas, {
      (6, 1): [100, 100, 100, 200],
    }),
  };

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

  List<int> at(Uint8List pixels, int x) {
    final from = (canvas.width + x) * 4;
    return pixels.sublist(from, from + 4);
  }

  final both = [
    CanvasLayerImageRequest(frameKey: under, opacity: 1),
    CanvasLayerImageRequest(frameKey: over, opacity: 1),
  ];
  late final asTheyAre = shown(both, null);

  test('④ marks every pixel neither empty nor whole, whole, in red', () {
    final pixels = shown(
      both,
      const ShiageView(
        semiTransparent: true,
        source: CanvasReadSource.display,
      ).lookOver(null),
    );

    expect(at(pixels, 2), red);
    expect(at(pixels, 6), red);
    for (final x in [1, 3, 4, 5, 0]) {
      expect(at(pixels, x), at(asTheyAre, x), reason: 'x $x');
    }
  });

  test('⑥ marks every pixel of a pure trace colour in sky blue', () {
    final pixels = shown(
      both,
      const ShiageView(
        traceColours: true,
        source: CanvasReadSource.display,
      ).lookOver(null),
    );

    expect(at(pixels, 1), skyBlue);
    expect(at(pixels, 4), skyBlue);
    for (final x in [2, 3, 5, 6, 0]) {
      expect(at(pixels, x), at(asTheyAre, x), reason: 'x $x');
    }
  });

  test('looking at the layer stood on, its pixels alone are marked', () {
    final pixels = shown(
      both,
      const ShiageView(semiTransparent: true).lookOver(over.layerId),
    );

    expect(at(pixels, 6), red);
    expect(at(pixels, 2), at(asTheyAre, 2));
  });

  test('an onion ghost is marked by no check', () {
    final ghost = [
      CanvasGhostImageRequest(frameKey: under, opacity: 1, tint: 0xFF00FF00),
    ];
    final look = const ShiageView(
      semiTransparent: true,
      traceColours: true,
      source: CanvasReadSource.display,
    ).lookOver(null);

    expect(shown(ghost, look), shown(ghost, null));
  });

  // A look is part of the page a picture is keyed by: a check switched
  // beside another is another picture.
  test('each check switched is another look', () {
    expect(const ShiageView(semiTransparent: true).lookOver(null), isNotNull);
    expect(const ShiageView(traceColours: true).lookOver(null), isNotNull);
    const both = ShiageView(semiTransparent: true, traceColours: true);
    for (final one in [
      const ShiageView(semiTransparent: true),
      const ShiageView(traceColours: true),
    ]) {
      expect(one.lookOver(null), isNot(both.lookOver(null)));
    }
  });
}
