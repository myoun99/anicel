import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart'
    show
        GpuColour,
        GpuMask,
        GpuPool,
        GpuRefused,
        GpuSampling,
        GpuStampPicture,
        GpuTile,
        gpuTileSide;

import '../core/rgba_premultiply.dart' show copyRgb;
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart' show BitmapTile;
import '../models/brush_dab.dart';
import '../models/brush_frame_key.dart';
import '../models/brush_stamp_image.dart';
import '../models/brush_tip_shape.dart';
import '../models/canvas_point.dart';
import '../models/dirty_region.dart';
import '../models/tile_coord.dart';
import '../models/tiles_covering.dart';
import '../native/app_gpu_engine.dart' show appGpuEngine;
import '../native/engine_cel_pixels.dart';
import '../native/engine_stamp_pictures.dart';
import '../native/engine_tile_ledger.dart';
import 'canvas_selection.dart' show SelectionMaskOptions;
import 'canvas_selection_region.dart';
import 'resample/coverage_resample.dart' show coverageOverBlack;
import 'selection_clip.dart';

/// The bitmap-lift pair (R14-④): an erase mask dab that cuts the
/// selection's pixels out of the layer at their origin, and a stamp dab
/// carrying those exact pixels — the Move tool commits the pair (origin
/// vanishes), then drags the STAMP dab alone. Both ride the ordinary
/// stroke funnel, so undo and .anicel serialization come free, and a
/// zero-move drop is byte-identical to the original by construction
/// (hard-edged mask: full erase + source-over of the same pixels).
class SelectionLiftDabs {
  const SelectionLiftDabs({required this.eraseDab, required this.stampDab});

  final BrushDab eraseDab;
  final BrushDab stampDab;
}

/// Copies the surface's pixels under [clip] — over its box
/// ([SelectionClip.box]) — into a straight-alpha RGBA buffer the box's size,
/// each pixel it covers at all whole where [takeWholePixels], else its
/// alpha scaled by the coverage. `liftedAnything` is false when the
/// selection found nothing. The lift off the engine's grid, and the
/// reference the kernel's is held to: on the engine's a lift keeps what it
/// takes there ([_liftedStamp]).
///
/// ↩️Till 2026-11-14 it was handed the mask's bytes, which the CPU made of
/// the selection at every lift and the engine was handed up again. Till
/// 2026-11-19 it gathered on the engine's grid too, reading the kernel's
/// box back into these bytes (board
/// `lifting-a-cel-goes-gpu-cpu-gpu-and-zero-fills`).
///
/// TILE-MAJOR, and the walk order is the whole cost of a lift. Going by
/// destination rows meant asking which tile every single pixel belonged
/// to: a [TileCoord] allocation and a map lookup per pixel of the bbox —
/// 3.9 million of them for a whole-picture lift on the shipping canvas —
/// and behind that map, `surface.tiles[coord]?.pixels`, which is a copy
/// of the cel's ENTIRE tile map followed by a 256 KB defensive copy of
/// the tile. Grabbing a handle to start a transform froze for 263-283 ms
/// on a realistic character cel and about 78% of it was here. Walking the
/// tiles, and the pixels inside them, makes the question free: measured
/// 251.9 ms -> 29.6 ms in canvas, 314.2 -> 49.9 with a pasteboard
/// overhang.
///
/// The result is byte-identical by construction rather than by hope:
/// every destination pixel belongs to exactly one tile, so this writes
/// the same bytes to the same places in a different order, and
/// `liftedAnything` is an OR. Pulled out of [buildSelectionLiftDabs] so a
/// test can hold it against a per-pixel reference across bboxes that
/// straddle tile edges — the axis the rewrite changed and the one the
/// lift's existing tests do not exercise.
({Uint8List rgba, bool liftedAnything}) gatherMaskedSurfacePixels({
  required BitmapSurface surface,
  required SelectionClip clip,
  /// Whether a partially-masked pixel travels ENTIRELY. See the branch it
  /// guards — ⛔required rather than defaulted, because either answer is
  /// wrong for half the callers and a default would pick one silently.
  required bool takeWholePixels,
}) {
  final box = clip.box;
  if (box == null) {
    throw StateError('a selection that selects no pixel takes none');
  }
  final (:left, :top, :width, :height) = box;
  final mask = clip.maskFor(
    left: left,
    top: top,
    width: width,
    height: height,
  );
  final rgba = Uint8List(width * height * 4);
  final tileSize = surface.tileSize;
  final rightExclusive = left + width;
  final bottomExclusive = top + height;
  var liftedAnything = false;
  for (final covered in tilesCovering(
    surface,
    DirtyRegion(
      left: left,
      top: top,
      rightExclusive: rightExclusive,
      bottomExclusive: bottomExclusive,
    ),
  )) {
    final tileTop = covered.worldTop;
    final tileLeft = covered.worldLeft;
    final y0 = covered.top;
    final y1 = covered.bottomExclusive;
    final x0 = covered.left;
    final x1 = covered.rightExclusive;
    // `readPixels`, so the tile's bytes are read in place and the view
    // never leaves the callback — that is the lifetime rule, and the
    // `pixels` getter it replaces was the 256 KB copy.
    covered.tile.readPixels((_, pixels) {
        for (var y = y0; y < y1; y += 1) {
          final rowBase = (y - top) * width;
          final sourceRowBase = (y - tileTop) * tileSize;
          for (var x = x0; x < x1; x += 1) {
            final col = x - left;
            final maskValue = mask[rowBase + col];
            if (maskValue == 0) {
              continue;
            }
            final sourceOffset = (sourceRowBase + (x - tileLeft)) * 4;
            final sourceAlpha = pixels[sourceOffset + 3];
            if (sourceAlpha == 0) {
              continue;
            }
            final targetOffset = (rowBase + col) * 4;
            copyRgb(rgba, targetOffset, pixels, sourceOffset);
            // 🚨★★★A MOVE TAKES THE WHOLE PIXEL. The mask says WHICH pixels
            // travel, not how much of each one does.
            //
            // This used to scale alpha by coverage, and the erase removed
            // the matching fraction — arithmetically exact, and it left a
            // ghost of the drawing along the selection's edge every time
            // (유저 2026-08-27: 「aa적용 변형시, 선택의 외부에도 aa의 영향으로
            // 픽셀이 남는데, 그러지 않도록」).
            //
            // ⛔The three cannot all hold at once: leave nothing behind,
            // lose no ink, keep a soft edge on the moved copy. Scaling both
            // sides bought the last two and gave up the first. The user
            // chose to give up the third instead — a move that leaves half
            // of itself behind is not a move — and the softness comes back
            // on the PLACING side, which is carded separately.
            //
            // ⚠️FEATHER IS THE EXCEPTION, and it is not an invented one: a
            // feathered selection is softness the user ASKED for, and the
            // whole point of asking is that the edge fades. Anti-aliasing is
            // incidental — nobody feathers a selection by switching AA on —
            // so that is the one this straightens out.
            if (takeWholePixels) {
              rgba[targetOffset + 3] = sourceAlpha;
            } else {
              // Skia's mul-div-255 rounding, like the overlay pipeline.
              final product = sourceAlpha * maskValue + 128;
              rgba[targetOffset + 3] = (product + (product >> 8)) >> 8;
            }
            liftedAnything = true;
          }
        }
      });
  }
  return (rgba: rgba, liftedAnything: liftedAnything);
}

/// Test seam: the gather in Dart on the app's grid too — the reference
/// `a_selection_lifts_on_the_engine_test.dart` holds the engine's to.
@visibleForTesting
bool debugSelectionLiftInDart = false;

/// Whether [surface]'s pixels are gathered on the engine: on the engine's
/// grid, unless a test holds the engine's to the walk in Dart.
bool _gathersOnTheEngine(BitmapSurface surface) =>
    surface.tileSize == gpuTileSide && !debugSelectionLiftInDart;

/// The gather on the engine (flip lane ⓒ): the law in the kernel
/// (rust/src/kernels/cel_pixel/lift.wgsl), under the mask [clip] made there
/// over its box — asked for only where a tile lies under it —, over the tiles
/// where the pool has them, kept there as the box's picture: null where it
/// took nothing. [by] is the engine's door ([_LiftsBy]): what it answers is
/// answered, null where no tile lies under the box.
///
/// ⚠️The hold ends with the asking, whichever the door: the one that is
/// told reads the tiles off the pool's pages as they stood there
/// (rust/src/kernels/cel_pixel/abi.rs,
/// `gpu_engine_cel_pixels_lift_picture_unwaited`).
T? _gatherOnEngine<T>({
  required BitmapSurface surface,
  required SelectionClip clip,
  required bool takeWholePixels,
  required _LiftsBy<T> by,
}) {
  final (:left, :top, :width, :height) = clip.box!;
  final covered = tilesCovering(
    surface,
    DirtyRegion(
      left: left,
      top: top,
      rightExclusive: left + width,
      bottomExclusive: top + height,
    ),
  ).toList();
  if (covered.isEmpty) {
    return null;
  }
  final ledger = EngineTileLedger.instance;
  return ledger.held((hold) {
    final grid = hold.gridOf(BrushFrameKey.noCel, {
      for (final one in covered) one.coord: one.tile,
    });
    return by(
      ledger.pool,
      grid.x0,
      grid.y0,
      grid.columns,
      grid.rows,
      grid.tiles,
      mask: clip.maskOnEngine(),
      whole: takeWholePixels,
      width: width,
      height: height,
    );
  });
}

/// What [gather] takes off [surface] over its box as a stamp named [id] —
/// null where it takes nothing. Its clip selects a pixel at least: its box
/// is asked of the selection first ([_readOf]). On the engine it stays
/// there ([EngineStampPictures.lifted]): its bytes are read only by what
/// asks for them, and the next engine takes it off the same [surface]
/// again — a value, as it stood when it was taken.
BrushStampImage? _liftedStamp({
  required BitmapSurface surface,
  required _Gather gather,
  required bool takeWholePixels,
  required String id,
}) {
  final (:clip, :box) = gather;
  if (_gathersOnTheEngine(surface)) {
    final lift = _liftWaitedFor(surface, clip, takeWholePixels);
    final picture = lift();
    return picture == null ? null : _keptOnEngine(picture, box, lift, id);
  }
  final gathered = gatherMaskedSurfacePixels(
    surface: surface,
    clip: clip(),
    takeWholePixels: takeWholePixels,
  );
  if (!gathered.liftedAnything) {
    return null;
  }
  return BrushStampImage(
    id: id,
    width: box.width,
    height: box.height,
    rgba: gathered.rgba,
  );
}

/// The engine's door a gather goes by ([_gatherOnEngine]):
/// `GpuCelPixels.liftPicture`, waited for, or `lifted`, told.
typedef _LiftsBy<T> =
    T Function(
      GpuPool pool,
      int x0,
      int y0,
      int columns,
      int rows,
      List<GpuTile?> tiles, {
      required GpuMask mask,
      required bool whole,
      required int width,
      required int height,
    });

/// The gather off [surface] on the engine through what [clip] answers,
/// waited for: what takes it now, and again on the next engine
/// ([_keptOnEngine]).
///
/// [clip] is asked at each take, not held: a clip made for a lift alone
/// ([SelectionClip.whole]) is made again there, and its mask goes with it
/// once the gather is handed on — what keeps this closure (a stamp's
/// picture, a confirm's record of it) keeps no mask (H108, 브러시/렌더링
/// 2026-12-01 07:4x ㉠: the engine lets a mask go on its thread behind
/// every body handed there before — the gather this one handed —, and the
/// one handed it is a [GpuMask] argument, kept to the call's end).
GpuStampPicture? Function() _liftWaitedFor(
  BitmapSurface surface,
  SelectionClip Function() clip,
  bool takeWholePixels,
) =>
    () => _gatherOnEngine<GpuStampPicture?>(
      surface: surface,
      clip: clip(),
      takeWholePixels: takeWholePixels,
      by: EngineCelPixels.pass.liftPicture,
    );

/// [picture] — what a gather over [box] took — as the stamp named [id],
/// which stays on the engine ([EngineStampPictures.lifted]) and which
/// [lift] takes again on the next one.
BrushStampImage _keptOnEngine(
  GpuStampPicture picture,
  ({int left, int top, int width, int height}) box,
  GpuStampPicture? Function() lift,
  String id,
) {
  return EngineStampPictures.lifted(
    picture,
    id: id,
    lift: _orClear(lift, box),
  );
}

/// [lift], or — should the next engine find none — what the cel holds
/// over [box] then: clear.
GpuStampPicture Function() _orClear(
  GpuStampPicture? Function() lift,
  ({int left, int top, int width, int height}) box,
) {
  final (left: _, top: _, :width, :height) = box;
  return () =>
      lift() ??
      GpuStampPicture(
        appGpuEngine,
        Uint8List(width * height * 4),
        width,
        height,
      );
}

/// What a selection takes off a cel: the selection it read
/// ([SelectionClip.of]), the box its stamp stands over — the clip's for a
/// cut piece; a move's, the ink under it as far as a warp of it reads
/// ([_toTheInk], [liftTakingWholeTiles]) —, the straight-alpha pixels under
/// it as that stamp, and whether a partly-covered pixel travelled whole.
typedef SelectionPixels = ({
  SelectionClip clip,
  ({int left, int top, int width, int height}) box,
  BrushStampImage stamp,
  bool takeWholePixels,
});

/// The pixels [region] takes off [surface] at [options] — null when its box
/// is empty or nothing under the mask is painted.
///
/// ⛔ONE LIFT. The move's lift and the cut piece (the cut tool, 전체
/// 잘라내기, 픽셀 복사) each read the selection and gathered under it, the
/// piece citing the move's law in a comment — the same steps twice, which is
/// how one marquee comes to take two different sets of pixels. The move
/// gathers over the ink under the selection alone ([buildSelectionLiftDabs]
/// — the card asked it of the lift a box moves); a piece keeps the
/// selection's box, where it is pasted back from (`CutPiece.originLeft`).
SelectionPixels? liftSelectionPixels({
  required CanvasSelectionRegion region,
  required BitmapSurface surface,
  required SelectionMaskOptions options,
  required String stampId,
}) {
  final read = _readOf(region, surface, options);
  return read == null
      ? null
      : _lifted(surface, read, (clip: () => read.clip, box: read.box), stampId);
}

/// [liftSelectionPixels] with no wait for the GPU here: on the engine's
/// grid its gather handed to the engine's thread
/// (`GpuCelPixels.lifted`), and what it took once the GPU has said whether
/// it took any — the same pixels, kept on the engine as they are
/// ([EngineStampPictures.lifted]), null where it took none. A gather the
/// engine refused is taken the waited way, which says why; off the grid
/// the pixels' road answers at once.
///
/// 🗣️card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas ③
/// (브러시/렌더링 2026-12-10): 픽셀 복사 waited at the press for the lift
/// to say whether it took anything — 🔬24–43 ms of a copy on the
/// desktop's VM, its bytes read ahead already.
Future<SelectionPixels?> liftSelectionPixelsAhead({
  required CanvasSelectionRegion region,
  required BitmapSurface surface,
  required SelectionMaskOptions options,
  required String stampId,
}) async {
  final read = _readOf(region, surface, options);
  if (read == null) {
    return null;
  }
  final gather = (clip: () => read.clip, box: read.box);
  if (!_gathersOnTheEngine(surface)) {
    return _lifted(surface, read, gather, stampId);
  }
  final lifted = _gatherOnEngine(
    surface: surface,
    clip: read.clip,
    takeWholePixels: read.takeWholePixels,
    by: EngineCelPixels.pass.lifted,
  );
  if (lifted == null) {
    return null;
  }
  final bool took;
  try {
    took = await lifted.took;
  } on GpuRefused {
    return _lifted(surface, read, gather, stampId);
  }
  if (!took) {
    return null;
  }
  final lift = _liftWaitedFor(surface, gather.clip, read.takeWholePixels);
  final stamp = _keptOnEngine(lifted.picture, read.box, lift, stampId);
  return _taken(read, gather, stamp);
}

/// What [read] takes off [surface] through [gather], as the stamp named
/// [id] — the surface pixels under the mask, straight alpha, byte copies:
/// null where it takes nothing.
SelectionPixels? _lifted(
  BitmapSurface surface,
  _Read read,
  _Gather gather,
  String id,
) {
  final stamp = _liftedStamp(
    surface: surface,
    gather: gather,
    takeWholePixels: read.takeWholePixels,
    id: id,
  );
  return stamp == null ? null : _taken(read, gather, stamp);
}

/// [stamp] — what [read] took through [gather] — as what a selection takes
/// off a cel.
SelectionPixels _taken(_Read read, _Gather gather, BrushStampImage stamp) => (
  clip: read.clip,
  box: gather.box,
  stamp: stamp,
  takeWholePixels: read.takeWholePixels,
);

/// What a lift gathers through — asked at each take ([_liftWaitedFor]) —
/// and the box it gathers over, its stamp's.
typedef _Gather = ({
  SelectionClip Function() clip,
  ({int left, int top, int width, int height}) box,
});

/// What a move's lift of [read] off [surface] gathers: the selection over
/// the ink of the tiles under its box — as far as a warp of that ink reads
/// ([_asFarAsAWarpReads], the tiles' road's box) — through that window of
/// it ([SelectionClip.window]); over its whole box where a tile there does
/// not know its ink, or none holds any.
///
/// 🗣️H108 (a-transform-drag-reads-the-whole-selection-box, 브러시/렌더링
/// 2026-12-01 14:05 · 관제 14:10 — 「통째 길과 같은 함수」): 🔬a box at
/// rest over S5_BA cut 352 cut 1,053.4 MB of pictures ahead, each the whole
/// box a selection framed for an eye or two (Surface Pro 11, 2026-12-01).
/// Past the ink every pixel the selection takes is clear, and a resample
/// reads 0 past its picture, so the warp of the smaller picture lands the
/// larger's — as the tiles' road has it ([liftTakingWholeTiles]).
_Gather _toTheInk(BitmapSurface surface, _Read read) {
  final (:clip, :box, takeWholePixels: _) = read;
  final ink = _inkUnder(surface, box);
  final cut = ink == null ? box : _asFarAsAWarpReads(ink, box);
  return cut == box
      ? (clip: () => clip, box: box)
      : (clip: () => SelectionClip.window(clip, cut), box: cut);
}

/// What a lift reads of a selection before a pixel is taken ([_readOf]):
/// the selection, its box, and whether a partly-covered pixel travels
/// whole.
typedef _Read = ({
  SelectionClip clip,
  ({int left, int top, int width, int height}) box,
  bool takeWholePixels,
});

/// What a lift reads of [region] over [surface] at [options] ([_Read]).
/// Null when the box is empty.
_Read? _readOf(
  CanvasSelectionRegion region,
  BitmapSurface surface,
  SelectionMaskOptions options,
) {
  // Pasteboard clip, not canvas — off-canvas artwork is selectable and
  // liftable (the whole point of moving things on and off the stage).
  // R26: grow/feather/AA may write beyond the polygon's bbox — the clip's
  // box is padded for them.
  final clip = SelectionClip.of(
    region,
    wall: surface.pasteboard,
    options: options,
  );
  final box = clip.box;
  if (box == null) {
    return null;
  }
  // 🚨WHOLE PIXELS unless the softness was ASKED for. A feathered selection
  // is a soft edge on purpose; anti-aliasing is not, and splitting a pixel
  // between the moved copy and the old spot is what left a ghost along
  // every AA selection the user moved.
  return (clip: clip, box: box, takeWholePixels: options.featherPx <= 0);
}

/// What a lift takes where every inked tile it meets is taken whole
/// ([liftTakingWholeTiles]): its pair — null where it takes nothing — and
/// the very tiles it takes, by where they lie.
typedef TilesTakenWhole = ({
  SelectionLiftDabs? lift,
  Map<TileCoord, BitmapTile> taken,
});

/// [buildSelectionLiftDabs] where [region] takes every inked tile of
/// [surface] it meets WHOLE — each tile's ink ([BitmapTile.inkBounds])
/// taken by every pixel ([SelectionClip.takesWhole]): the pair, and the
/// tiles themselves, with no pixel worked and nothing asked of the GPU
/// till its stamp's picture is asked for
/// ([EngineStampPictures.liftedLater]). Null where any tile is not — or
/// does not know its ink yet, or the cel carries what is not a tile (a
/// text, a photo) — and the pixels' road answers.
///
/// 🗣️opening-a-transform-box-holds-the-ui-over-half-a-second (관제
/// 2026-11-25 15:1x): 「법은 타일 단위로: 선택이 타일을 다 덮으면 구멍 = 빈
/// 타일 · 띄움 = 그 타일 그대로 — 모든 선택에 같은 코드」. A box opened on
/// nothing selected frames the ink under it, so it is one case of this and
/// is named nowhere here. The three ways a tile meets it are the wall's
/// (`_BehindWall` in bitmap_surface_geometry.dart): no ink, untouched; taken
/// whole, the very tile; crossed, the pixels.
///
/// ⛔What the confirm lands is still the pair, and lands what this says:
/// the erase leaves a tile it takes whole no byte but zero, which the
/// commit lets go of (브러시/렌더링 2026-11-25 ⓑ2), and the stamp is these
/// tiles' pixels where they lay.
///
/// What it asks of the GPU is the selection's mask, read once for every
/// cel under it ([SelectionClip.takesWhole]) — what [selectionMaskIsHere]
/// tells, for what may wait for nothing.
///
/// ↩️Every cel was cut by the engine's doors, each waited for — 168 waits
/// over 62 rows, 478–690 ms of a transform box pressed at once (S5_BA cut
/// 352 · 36 frames, 메인 PC 테스트 VM, 2026-11-25).
TilesTakenWhole? liftTakingWholeTiles({
  required CanvasSelectionRegion region,
  required BitmapSurface surface,
  required String liftId,
  SelectionMaskOptions options = SelectionMaskOptions.none,
}) {
  if (surface.texts.isNotEmpty || surface.photos.isNotEmpty) {
    return null;
  }
  final read = _readOf(region, surface, options);
  if (read == null) {
    debugSelectionLiftsBuilt += 1;
    return (lift: null, taken: const {});
  }
  final (:clip, :box, :takeWholePixels) = read;
  final whole = _tilesTakenWhole(surface, clip, box, takeWholePixels);
  if (whole == null) {
    return null;
  }
  final (:taken, :ink) = whole;
  debugSelectionLiftsBuilt += 1;
  if (ink == null) {
    return (lift: null, taken: taken);
  }
  final cut = _asFarAsAWarpReads(ink, box);
  final id = 'lift-stamp-$liftId';
  final BrushStampImage stamp;
  if (_gathersOnTheEngine(surface)) {
    final lifted = _gatherOnEngine(
      surface: surface,
      clip: SelectionClip.whole(cut),
      takeWholePixels: takeWholePixels,
      by: EngineCelPixels.pass.lifted,
    );
    stamp = EngineStampPictures.liftedLater(
      lifted,
      id: id,
      box: cut,
      lift: _orClear(
        _liftWaitedFor(
          surface,
          () => SelectionClip.whole(cut),
          takeWholePixels,
        ),
        cut,
      ),
    );
  } else {
    stamp = BrushStampImage(
      id: id,
      width: cut.width,
      height: cut.height,
      rgba: gatherMaskedSurfacePixels(
        surface: surface,
        clip: SelectionClip.whole(cut),
        takeWholePixels: takeWholePixels,
      ).rgba,
    );
  }
  final lift = _pairOf(
    (clip: clip, box: cut, stamp: stamp, takeWholePixels: takeWholePixels),
    liftId,
  );
  return (lift: lift, taken: taken);
}

/// The box a move's lift takes — of whole tiles ([liftTakingWholeTiles]),
/// or through the selection ([_toTheInk]): the [ink] under the
/// selection's [box], grown by the farthest a warp of it reads
/// ([GpuSampling.reach] — the lift does not know the mode its box will
/// warp by), within that box.
///
/// 🗣️H108 (a-big-transform-freezes-and-the-canvas-stops-following,
/// 브러시/렌더링 2026-12-01 03:11 · 07:4x): 「통째로 든 타일 길의 스탬프는
/// 그 타일들의 픽셀이다 — 상자는 그 잉크를 휘기가 닿는 거리만큼 넓혀 선택
/// 상자 안에 둔 것」. 🔬A box opened on nothing selected framed the whole
/// picture, and every row's stamp was that box — S5_BA cut 352, 56 pictures
/// each 2848×1729 for an eye or two, 845–1,052 MB cut ahead by a box at
/// rest (Surface Pro 11, 2026-12-01). Past the ink every pixel of the
/// selection's box is clear, and a resample reads 0 past its picture, so
/// the warp of the smaller picture lands the larger's; grown by the reach,
/// the box a warp lands into ([selectionWarpOutputRect]) still holds every
/// pixel a read of the ink reaches.
///
/// ⛔Not the erase's box: the erase is the selection's own
/// ([selectionEraseDab]), as are the box, its pivot and its ants.
({int left, int top, int width, int height}) _asFarAsAWarpReads(
  DirtyRegion ink,
  ({int left, int top, int width, int height}) box,
) {
  final reach = GpuSampling.values
      .map((sampling) => sampling.reach)
      .reduce(math.max);
  final cut = DirtyRegion(
    left: ink.left - reach,
    top: ink.top - reach,
    rightExclusive: ink.rightExclusive + reach,
    bottomExclusive: ink.bottomExclusive + reach,
  ).intersection(
    DirtyRegion(
      left: box.left,
      top: box.top,
      rightExclusive: box.left + box.width,
      bottomExclusive: box.top + box.height,
    ),
  )!;
  return (
    left: cut.left,
    top: cut.top,
    width: cut.rightExclusive - cut.left,
    height: cut.bottomExclusive - cut.top,
  );
}

/// Whether what [liftTakingWholeTiles] asks of the GPU through [region] at
/// [options] over [surface] — the selection's mask — is read here already:
/// what asks it may wait for nothing (a box at rest cutting ahead, whose
/// turns wait for none — 브러시/렌더링 2026-11-20, b7aba1ce1).
bool selectionMaskIsHere(
  CanvasSelectionRegion region,
  BitmapSurface surface,
  SelectionMaskOptions options,
) => SelectionClip.of(
  region,
  wall: surface.pasteboard,
  options: options,
).readsHere;

/// The tiles of [surface] whose ink [clip] takes whole over [box], by where
/// they lie, and the box of all their ink on the canvas — null where a tile
/// with ink there is not taken whole, or does not know its ink.
({Map<TileCoord, BitmapTile> taken, DirtyRegion? ink})? _tilesTakenWhole(
  BitmapSurface surface,
  SelectionClip clip,
  ({int left, int top, int width, int height}) box,
  bool takeWholePixels,
) {
  final inkedTiles = _inkedTilesUnder(surface, box);
  if (inkedTiles == null) {
    return null;
  }
  final taken = <TileCoord, BitmapTile>{};
  DirtyRegion? all;
  for (final (:covered, :inked) in inkedTiles) {
    if (!_takesTheInkWhole(clip, covered, inked, anyByte: takeWholePixels)) {
      return null;
    }
    taken[covered.coord] = covered.tile;
    all = all?.union(inked) ?? inked;
  }
  return (taken: taken, ink: all);
}

/// Where the ink of [surface]'s tiles under [box] lies within it — null
/// where none of it does, or a tile there does not know its ink.
DirtyRegion? _inkUnder(
  BitmapSurface surface,
  ({int left, int top, int width, int height}) box,
) {
  final inkedTiles = _inkedTilesUnder(surface, box);
  if (inkedTiles == null) {
    return null;
  }
  final over = _regionOf(box);
  DirtyRegion? all;
  for (final (covered: _, :inked) in inkedTiles) {
    if (inked.intersection(over) case final under?) {
      all = all?.union(under) ?? under;
    }
  }
  return all;
}

/// Each tile of [surface] under [box] that holds ink, and where its ink
/// lies on the canvas — null where one there does not know its ink.
List<({CoveredTile covered, DirtyRegion inked})>? _inkedTilesUnder(
  BitmapSurface surface,
  ({int left, int top, int width, int height}) box,
) {
  final inkedTiles = <({CoveredTile covered, DirtyRegion inked})>[];
  for (final covered in tilesCovering(surface, _regionOf(box))) {
    final tile = covered.tile;
    if (!tile.inkBoundsKnown) {
      return null;
    }
    final ink = tile.inkBounds;
    if (ink == null) {
      continue;
    }
    inkedTiles.add((
      covered: covered,
      inked: DirtyRegion(
        left: covered.worldLeft + ink.left,
        top: covered.worldTop + ink.top,
        rightExclusive: covered.worldLeft + ink.rightExclusive,
        bottomExclusive: covered.worldTop + ink.bottomExclusive,
      ),
    ));
  }
  return inkedTiles;
}

/// [box] as the region it covers.
DirtyRegion _regionOf(({int left, int top, int width, int height}) box) =>
    DirtyRegion.fromXYWH(
      x: box.left,
      y: box.top,
      width: box.width,
      height: box.height,
    );

/// Whether [clip] takes whole every pixel of [inked] — the ink of
/// [covered]'s tile. Where it takes every pixel of the tile its box meets,
/// it takes them all — asked of the clip once a tile
/// ([_tilesTakenWholeOf]): every cel under one selection lays its tiles on
/// the same grid. Else [inked] itself is asked: the box reaches half a
/// pixel past the outline, so a tile at its edge takes part of the box
/// whatever its ink.
bool _takesTheInkWhole(
  SelectionClip clip,
  CoveredTile covered,
  DirtyRegion inked, {
  required bool anyByte,
}) {
  final known = _tilesTakenWholeOf[clip] ??= {};
  final wholeTile = known[(covered.coord, anyByte)] ??= clip.takesWhole(
    DirtyRegion(
      left: covered.left,
      top: covered.top,
      rightExclusive: covered.rightExclusive,
      bottomExclusive: covered.bottomExclusive,
    ),
    anyByte: anyByte,
  );
  final inside =
      inked.left >= covered.left &&
      inked.top >= covered.top &&
      inked.rightExclusive <= covered.rightExclusive &&
      inked.bottomExclusive <= covered.bottomExclusive;
  return inside && (wholeTile || clip.takesWhole(inked, anyByte: anyByte));
}

/// What each clip was asked of its tiles ([_takesTheTileWhole]), kept as
/// long as the clip: a clip does not change.
final _tilesTakenWholeOf = Expando<Map<(TileCoord, bool), bool>>();

/// How many lift pairs [buildSelectionLiftDabs] has built — and
/// [liftTakingWholeTiles], where it answers: what a test counts the cels a
/// press cut by.
@visibleForTesting
int debugSelectionLiftsBuilt = 0;

/// How many of them [buildSelectionLiftDabs] built, its caller waiting for
/// the GPU — what a test counts where a lift is to be told of ahead
/// ([buildSelectionLiftDabsOnceTold]).
@visibleForTesting
int debugSelectionLiftsWaited = 0;

/// How a lift pair is asked for, whatever its answer comes as: at once, the
/// GPU waited for ([buildSelectionLiftDabs]), or told later
/// ([buildSelectionLiftDabsOnceTold]). Who lifts ahead of a step as the
/// step itself would asks both through one of these.
typedef SelectionLiftDoor<T> =
    T Function({
      required CanvasSelectionRegion region,
      required BitmapSurface surface,
      required String liftId,
      SelectionMaskOptions options,
    });

/// The lift pair for [region] over [surface]: the erase that takes what
/// the selection takes ([selectionEraseDab]), and the stamp carrying it —
/// gathered over the ink under it ([_toTheInk]). Null when the selection
/// takes nothing.
SelectionLiftDabs? buildSelectionLiftDabs({
  required CanvasSelectionRegion region,
  required BitmapSurface surface,
  required String liftId,
  SelectionMaskOptions options = SelectionMaskOptions.none,
}) {
  debugSelectionLiftsBuilt += 1;
  debugSelectionLiftsWaited += 1;
  final read = _readOf(region, surface, options);
  final lifted = read == null
      ? null
      : _lifted(surface, read, _toTheInk(surface, read), 'lift-stamp-$liftId');
  return lifted == null ? null : _pairOf(lifted, liftId);
}

/// [buildSelectionLiftDabs] with no wait for the GPU: the gather asked
/// now, of [surface]'s tiles as the engine holds them now, and the pair
/// answered once the GPU has said whether it took any
/// (`GpuCelPixels.lifted`). Where the gather is Dart's — a test's
/// reference ([debugSelectionLiftInDart]) — there is no GPU to wait for,
/// and the waited one answers.
///
/// 🗣️opening-a-transform-box-holds-the-ui-over-half-a-second (브러시/렌더링
/// 2026-11-20): what a box at rest lifts ahead of the press; a press lifts
/// through [buildSelectionLiftDabs]. One reading of the selection
/// ([_readOf]), one gather ([_gatherOnEngine]) and one pair ([_pairOf])
/// between the two — the engine's door alone differs.
Future<SelectionLiftDabs?> buildSelectionLiftDabsOnceTold({
  required CanvasSelectionRegion region,
  required BitmapSurface surface,
  required String liftId,
  SelectionMaskOptions options = SelectionMaskOptions.none,
}) async {
  if (!_gathersOnTheEngine(surface)) {
    return buildSelectionLiftDabs(
      region: region,
      surface: surface,
      liftId: liftId,
      options: options,
    );
  }
  debugSelectionLiftsBuilt += 1;
  final read = _readOf(region, surface, options);
  if (read == null) {
    return null;
  }
  final (:clip, box: _, :takeWholePixels) = read;
  final (clip: over, :box) = _toTheInk(surface, read);
  final lifted = _gatherOnEngine(
    surface: surface,
    clip: over(),
    takeWholePixels: takeWholePixels,
    by: EngineCelPixels.pass.lifted,
  );
  if (lifted == null) {
    return null;
  }
  // 🗣️H108 (브러시/렌더링 2026-12-01 11:36): MADE BEFORE THE GPU'S WORD, on
  // the engine the gather ran on, as the whole tiles' lift is
  // ([liftTakingWholeTiles]): the app may let that engine go and open the
  // next while this waits. ↩️Made after it, its picture was put with the
  // next engine's, and what laid the stamp there was refused — a job on
  // one engine named what another made.
  final stamp = EngineStampPictures.liftedLater(
    lifted,
    id: 'lift-stamp-$liftId',
    box: box,
    lift: _orClear(_liftWaitedFor(surface, over, takeWholePixels), box),
  );
  if (!await lifted.took) {
    return null;
  }
  return _pairOf(
    (clip: clip, box: box, stamp: stamp, takeWholePixels: takeWholePixels),
    liftId,
  );
}

/// The pair [lifted] makes, named by [liftId]: the erase that takes it
/// off its cel, and the stamp carrying it at its box.
SelectionLiftDabs _pairOf(SelectionPixels lifted, String liftId) =>
    SelectionLiftDabs(
      eraseDab: selectionEraseDab(lifted, id: 'lift-erase-$liftId'),
      stampDab: selectionStampDab(lifted),
    );

/// The stamp carrying [lifted] at its box — what a lift pair lands it by
/// ([_pairOf]).
BrushDab selectionStampDab(SelectionPixels lifted) {
  final (clip: _, :box, :stamp, takeWholePixels: _) = lifted;
  final (:left, :top, :width, :height) = box;
  return BrushDab(
    center: CanvasPoint(x: left + width / 2, y: top + height / 2),
    color: 0xFF000000,
    size: math.max(width, height).toDouble(),
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.square,
    pressure: 1,
    sequence: 1,
    stamp: stamp,
  );
}

/// The erase that takes [lifted] off the cel it was read from: over the
/// selection's own box, whatever box its stamp stands over.
///
/// ⛔ONE ERASE. The move's lift leaves its spot through it, and a cut that
/// takes what it cuts (I-90) takes it through it — so what a piece took is
/// what leaves the cel, to the pixel.
///
/// A stamp made of the selection's own mask ([EngineStampPictures.ofMask]):
/// the engine lays that mask by the eraser, taken whole where the gather
/// took whole — the twin of the gather, under the same mask on the engine's
/// grid. ↩️Till 2026-11-14 it was a picture the CPU built of the mask's
/// bytes at every lift and handed up (board
/// `a-selection-mask-is-built-on-the-cpu-at-every-move` — 「한쪽만 엔진
/// 마스크로 가면 가장자리 화소가 겹치거나 사라진다」, so the two moved
/// together).
BrushDab selectionEraseDab(SelectionPixels lifted, {required String id}) {
  final (:clip, box: _, stamp: _, :takeWholePixels) = lifted;
  final (:left, :top, :width, :height) = clip.box!;
  return BrushDab(
    center: CanvasPoint(x: left + width / 2, y: top + height / 2),
    color: 0xFF000000,
    size: math.max(width, height).toDouble(),
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.square,
    pressure: 1,
    sequence: 0,
    stamp: EngineStampPictures.ofMask(
      id: id,
      width: width,
      height: height,
      coverage: clip.maskOnEngine,
      coverageKeptFor: clip,
      whole: takeWholePixels,
      // The eraser reads no colour: the mask's byte is all it takes.
      paint: const GpuColour(0xFF000000),
      rgba: () => _eraseAlpha(
        clip.maskFor(left: left, top: top, width: width, height: height),
        whole: takeWholePixels,
      ),
    ),
    erase: true,
  );
}

/// The erase's picture of [mask], for what reads its bytes off the engine.
///
/// The erase rides the STAMP path too (R15-④): destination-out from the
/// exact mask bytes — tip-mask erases resample bilinearly and left a
/// half-alpha ring at the silhouette (the fringe + origin remnant).
Uint8List _eraseAlpha(Uint8List mask, {required bool whole}) {
  if (!whole) {
    return coverageOverBlack(mask);
  }
  // FULL removal wherever the mask touches at all — the twin of the
  // gather ([liftSelectionPixels]). The piece took the whole pixel, so
  // leaving any part of it here would be the ink appearing twice.
  final touched = Uint8List(mask.length);
  for (var index = 0; index < mask.length; index += 1) {
    if (mask[index] != 0) {
      touched[index] = 255;
    }
  }
  return coverageOverBlack(touched);
}
