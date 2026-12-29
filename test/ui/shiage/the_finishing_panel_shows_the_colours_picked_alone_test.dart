import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_effect.dart';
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

/// 🗣️I-213 ⑦ (유저 2026-12-10, -Q4 1 「나머지는 안 보이게」): the colours
/// picked from the finishing panel's list are all the rows it looks at
/// show — every other pixel gone, the paper as it is —, keyed before the
/// row's own chain and apart from its keys, so a key of the chain gives
/// back nothing the pick took.
void main() {
  opensTheEnginesScreens();

  const canvas = CanvasSize(width: 8, height: 4);
  const none = [0, 0, 0, 0];
  const red = [255, 0, 0, 255];
  const green = [0, 255, 0, 255];
  const blue = [0, 0, 255, 255];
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
    under: celOfPixels(canvas, {
      (1, 1): red,
      (2, 1): green,
      (3, 1): blue,
      (4, 1): const [255, 0, 0, 100],
      (6, 1): const [254, 0, 0, 255],
    }),
    over: celOfPixels(canvas, {(5, 1): green}),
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

  test('the colours picked alone are shown, faint ones of them too', () {
    final pixels = shown(
      both,
      const ShiageView(
        picked: {0xFF0000, 0x0000FF},
        source: CanvasReadSource.display,
      ).lookOver(null),
    );

    for (final x in [1, 3, 4]) {
      expect(at(pixels, x), at(asTheyAre, x), reason: 'x $x');
    }
    expect(at(pixels, 2), none);
    expect(at(pixels, 5), none);
    expect(at(pixels, 6), none, reason: 'a red one off is another colour');
  });

  test('looking at the layer stood on, the rest show as they are', () {
    final pixels = shown(
      both,
      const ShiageView(picked: {0xFF0000}).lookOver(over.layerId),
    );

    expect(at(pixels, 5), none, reason: 'the row looked at keeps no green');
    expect(at(pixels, 2), at(asTheyAre, 2), reason: 'the other row is whole');
  });

  // The Color Key, Key Colors or Keep Colors, of no tolerance at all.
  ResolvedLayerEffect colourKey(int operation, int rgb) => ResolvedLayerEffect(
    kind: EffectKind.colorKey,
    values: [operation.toDouble(), (0xFF000000 | rgb).toDouble(), 0, 100],
  );

  test('a row keyed by its own chain is picked before it, and none of its '
      'keys gives back what the pick took', () {
    final keyed = [
      CanvasLayerImageRequest(
        frameKey: under,
        opacity: 1,
        // Blue out, then green given back.
        effects: [colourKey(0, 0x0000FF), colourKey(1, 0x00FF00)],
      ),
    ];

    final pixels = shown(
      keyed,
      const ShiageView(
        picked: {0xFF0000, 0x0000FF},
        source: CanvasReadSource.display,
      ).lookOver(null),
    );

    expect(at(pixels, 1), red);
    expect(at(pixels, 2), none, reason: 'the pick took green for good');
    expect(at(pixels, 3), none, reason: 'the chain took blue');
  });

  test('no colour picked is no look, and each pick another', () {
    expect(const ShiageView().lookOver(null), isNull);
    expect(
      const ShiageView(picked: {0xFF0000}).lookOver(null),
      isNot(const ShiageView(picked: {0x0000FF}).lookOver(null)),
    );
    expect(
      const ShiageView(picked: {0xFF0000, 0x0000FF}).lookOver(null),
      const ShiageView(picked: {0x0000FF, 0xFF0000}).lookOver(null),
    );
  });
}
