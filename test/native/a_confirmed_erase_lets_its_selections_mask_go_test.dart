// Each engine compiles the selection's and the stamp landing's kernels
// where it first makes one: 40 s apiece on a machine this busy.
@Timeout(Duration(minutes: 5))
library;

import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/native/engine_selection_masks.dart';
import 'package:anicel/src/native/engine_stamp_pictures.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/canvas_selection.dart'
    show SelectionMaskOptions;
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/services/selection_lift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show gpuTileSide;

import '../helpers/the_apps_engine_let_go.dart';

/// 🎯WHAT A CONFIRMED BOX'S ERASE WAS LAID UNDER — the selection's mask on
/// the engine — GOES AS ITS PICTURES WENT (ⓑ), and the clip keeps how to
/// make it again (a-transform-box-that-ended-keeps-its-mask-and-pictures-
/// alive, 관제 2026-12-01 09:39 · 브러시/렌더링 11:36).
///
/// 🔬A confirm kept one a cel: +76 MB of masks a confirm on S5_BA cut 352
/// (218 cels, Surface Pro 11, 08:42 · 08:45) — 436 masks after two, each
/// held by its cel's clip, which the records of the tiles it landed hold
/// through the lift's making (11:41).
///
/// ⛔Only what nothing lays again on that engine (브러시/렌더링 11:36): on
/// the next one the record of every tile an erase landed lays its mask
/// again.
///
/// 🎯AND ON THE NEXT ONE, WHAT LAYING THEM AGAIN MADE GOES once they are
/// laid (masks-made-again-after-a-loss-stay-with-the-historys-region):
/// 🔬kept with a clip the history keeps, 154.1 MB of masks after a loss on
/// the same scene (12:53).
void main() {
  const canvas = CanvasSize(width: 8, height: 8);

  /// The left half of the canvas, as a selection reads at no softness.
  SelectionClip theLeftHalf() => SelectionClip.of(
    CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 0, top: 0, right: 4, bottom: 8),
    ),
    wall: canvas.pasteboardAt(PasteboardReach.none),
    options: SelectionMaskOptions.none,
  );

  /// The erase a lift under [clip] lands ([selectionEraseDab]).
  BrushDab theEraseOf(SelectionClip clip) => selectionEraseDab((
    clip: clip,
    box: clip.box!,
    stamp: BrushStampImage(
      id: 'lifted',
      width: 1,
      height: 1,
      rgba: Uint8List(4),
    ),
    takeWholePixels: true,
  ), id: 'erase');

  test('🎯an erase let go of lets go of the mask its selection keeps on the '
      'engine — made again, as it was, where it is asked for', () {
    final clip = theLeftHalf();
    final erase = theEraseOf(clip).stamp!;
    final mask = clip.maskOnEngine();
    final asItWas = mask.read();
    expect(
      identical(clip.maskOnEngine(), mask),
      isTrue,
      reason: '⛔premise: the clip keeps the one it made',
    );
    final made = EngineSelectionMasks.debugMade;

    EngineStampPictures.letGo(erase);

    final again = clip.maskOnEngine();
    expect(identical(again, mask), isFalse, reason: 'let go of');
    expect(EngineSelectionMasks.debugMade, made + 1);
    expect(again.read(), asItWas);
  });

  test('🎯tiles one erase landed, laid again on the next engine, are laid as '
      'they were, and the mask laying them again made there is let go of '
      'once they are laid — the selection that lives on keeps none', () {
    final clip = theLeftHalf();
    final erase = theEraseOf(clip);
    // Ink over the whole canvas, its left half erased under the selection.
    BitmapTile landed() => materializeBrushDabSequenceOnBitmapSurface(
      surface: BitmapSurface(canvasSize: canvas, tileSize: gpuTileSide),
      sequence: BrushDabSequence([
        BrushDab(
          center: CanvasPoint(x: 4, y: 4),
          color: 0xFF000000,
          size: 8,
          opacity: 1,
          flow: 1,
          hardness: 1,
          tipShape: BrushTipShape.square,
          pressure: 1,
          sequence: 0,
          stamp: BrushStampImage(
            id: 'ink',
            width: 8,
            height: 8,
            rgba: Uint8List(8 * 8 * 4)..fillRange(0, 8 * 8 * 4, 255),
          ),
        ),
        erase,
      ]),
    ).surface.tiles.values.single;
    final asItWas = landed().pixels;
    expect(asItWas.any((byte) => byte != 0), isTrue, reason: '⛔premise');
    final cels = [landed(), landed()];
    expect(
      cels.every((tile) => tile.isOnlyOnEngine),
      isTrue,
      reason: '⛔premise: no copy here',
    );

    theAppsEngineLostAndLetGo();
    final made = EngineSelectionMasks.debugMade;

    expect([for (final tile in cels) tile.pixels], [asItWas, asItWas]);
    final laidAgain = EngineSelectionMasks.debugMade;
    expect(
      laidAgain,
      greaterThan(made),
      reason: 'control: laying them again made the mask there',
    );
    clip.maskOnEngine();
    expect(
      EngineSelectionMasks.debugMade,
      laidAgain + 1,
      reason: 'none kept with the clip: asked, it is made again',
    );
  });
}
