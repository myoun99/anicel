import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show VoidCallback, visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../../core/laid_whole.dart';
import '../../core/screens_turn.dart';
import '../../core/sync_image_upload.dart' show StraightRgbaRows, pictureOf;
import '../../models/bitmap_surface.dart';
import '../../models/bitmap_tile.dart';
import '../../models/brush_dab.dart';
import '../../models/brush_stamp_image.dart';
import '../../models/canvas_point.dart';
import '../../models/dirty_region.dart';
import '../../models/tile_coord.dart';
import '../../native/lost_screen.dart' show ScreenStandsSeen;
import '../../services/canvas_selection.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/resample/resample_kernel.dart';
import '../../services/resample/selection_resample.dart' show resampleSampling;
import '../../services/stamp_carry.dart';
import '../brush/transform_tool_options.dart';
import 'after_frame_once.dart';
import 'deferred_image_disposal.dart';
import 'transform_box.dart';

// ---------------------------------------------------------------
// The transform preview (P3a).
//
// What is on screen while a box is open is the RESAMPLED float —
// literally the bytes Enter will write — drawn at the rect it will
// land in, with no filtering. It used to be a Skia transform of the
// UNtransformed float: the affine and quad previews were a widget
// `Transform` over tiles drawn at FilterQuality.none, and the mesh
// preview was drawVertices through an ImageShader at
// FilterQuality.medium. So the picture on screen was nearest where
// the commit was bicubic, and smooth where the commit was hard.
//
// With a resampler that can elect to preserve colours exactly, that
// gap stops being cosmetic: the whole reason to turn AA off is to
// SEE what you are going to get, and a preview that shows something
// else defeats the feature it is previewing.
//
// Byte identity is made structural rather than numerical. The commit
// does not recompute — it reuses this exact dab when the key still
// matches. Two computations that ought to agree is a weaker promise,
// and its failure mode (native on one side, Dart on the other; two
// radius floors) is silent.

/// The open box laid over what floats: where the box's points sit on the
/// canvas, the rect a float lands in through it, and a float resampled
/// through it.
///
/// A view of the selection layer's state at one moment — built on demand
/// from the box, the pending lift stamps and the tool's knobs, owning none
/// of them. The box's warp and its LAW live on [BoxWarp]; this is where
/// that warp puts a float.
class FloatWarp {
  const FloatWarp({
    required this.box,
    required this.float,
    required this.options,
    required this.pasteboard,
    this.ink,
  });

  /// The open box, or null when no box is up.
  final TransformBox? box;

  /// The rect the box stands on — the box's own ([TransformBox.baseRect]),
  /// in every mode. The quad's corners and the mesh's grid are laid over
  /// it, so every float rides the one mapping of the canvas ([carry]),
  /// a folder's and a range's alike (I-37 · F-329). Null when no box is up.
  ///
  /// 🚨★★★**THE BOX 일반 DRAWS, NOT THE PIXELS UNDER IT** (F-570, 유저
  /// 2026-11-06: 「선택도구 사용 후 변형도구의 자유변형시 제대로 왼쪽 중앙
  /// 꼭짓점 사각형 클릭했는데 안쪽 클릭한것처럼 그림 자체가 이동하는 동작
  /// 실행됨 … 자유변형만 뭔가 법이 다른가? 확인하고 통일」; F-570-Q1
  /// 「퍼스 · 메쉬도 선택 사각형 위에 세운다」).
  ///
  /// ↩️It was the rect holding every float, and a float is the lifted
  /// pixels' box: the selection's bounds rounded out to whole pixels and
  /// widened by a grow or a feather. 일반 stood on the selection's bounds,
  /// so pressing a 퍼스 grip opened the box onto a wider rect and the same
  /// press, asked again of the opened box, landed off the grip that had
  /// moved — inside, which is the move. What a float holds past the box
  /// follows the mapping on past its edge, as another cel's picture does
  /// (H41, [StampCarry]).
  StampRect? get base => box?.baseRect;

  /// The float THIS warp resamples — one of the session's — or null when
  /// only the box is asked about (its chrome, its carry).
  final BrushDab? float;

  /// Where [float]'s picture holds anything, on the canvas — its ink —, or
  /// null where that is not known: then all of the picture is resampled.
  final StampRect? ink;

  /// Which of 일반/퍼스/메쉬 is armed, and how pixels are resampled.
  final TransformToolOptions options;

  /// The pasteboard wall: nothing lands past it, so nothing is resampled
  /// past it either ([_withinPasteboard]).
  final DirtyRegion pasteboard;

  /// The open box's affine; null when no box is up.
  SelectionAffine? get _affine => box?.affine;

  /// The [base]'s corners (TL/TR/BR/BL) — the quad's BASE. Initializing
  /// corners as affine(base) makes an untouched quad exactly identity for
  /// [transformStampDabQuad].
  List<CanvasPoint>? baseCorners() {
    final rect = base;
    return rect == null ? null : cornersOfStampRect(rect);
  }

  /// The mesh grid's BASE points over the [base], row-major — the mesh's
  /// equivalent of [baseCorners].
  List<CanvasPoint>? meshBasePoints({
    required int columns,
    required int rows,
  }) {
    final rect = base;
    return rect == null
        ? null
        : meshRestGrid(rect, columns: columns, rows: rows);
  }

  /// Base points + offsets through the affine — the control points as they
  /// sit on the canvas. Used for the chrome and hit-testing, which have to
  /// show handles even when every offset is still zero.
  List<CanvasPoint>? _placedPoints(
    List<CanvasPoint>? base,
    List<CanvasPoint>? offsets,
  ) {
    final affine = _affine;
    if (affine == null || base == null) {
      return null;
    }
    return [
      for (var i = 0; i < base.length; i += 1)
        affine.apply(
          offsets == null || i >= offsets.length
              ? base[i]
              : CanvasPoint(
                  x: base[i].x + offsets[i].x,
                  y: base[i].y + offsets[i].y,
                ),
        ),
    ];
  }

  /// The four quad corners as drawn — present whenever 퍼스 is armed over
  /// an open box, warped or not.
  List<CanvasPoint>? get placedCorners {
    final corners = box?.warp.corners;
    return options.mode != TransformMode.perspective || corners == null
        ? null
        : _placedPoints(baseCorners(), corners);
  }

  /// The mesh control points as drawn.
  List<CanvasPoint>? get placedMeshPoints {
    final warp = box?.warp;
    final mesh = warp?.mesh;
    return options.mode != TransformMode.mesh || warp == null || mesh == null
        ? null
        : _placedPoints(
            meshBasePoints(columns: warp.meshColumns, rows: warp.meshRows),
            mesh,
          );
  }

  /// The quad the RESAMPLE runs through, or null when the offsets are all
  /// zero and the affine path is exactly equivalent — see [BoxWarp] on why
  /// an untouched perspective box must not take the quad path.
  List<CanvasPoint>? get warpCorners =>
      BoxWarp.offsetsAreZero(box?.warp.corners) ? null : placedCorners;

  /// The mesh the RESAMPLE runs through; null on all-zero offsets, same
  /// reasoning as [warpCorners].
  List<CanvasPoint>? get meshPoints =>
      BoxWarp.offsetsAreZero(box?.warp.mesh) ? null : placedMeshPoints;

  /// The output rect the open warp makes of the box ([base]) — the rect
  /// the three transform functions compute for a float that stands on it.
  ///
  /// The layer needs it to answer one question before resampling: would a
  /// window actually be smaller than the whole? If not, it asks for NO
  /// window, and then the cache entry is one the commit can reuse. Most
  /// selections are that case, and losing the reuse for all of them
  /// would have traded a big win on the whole picture for a second full
  /// resample on every ordinary Enter.
  ///
  /// ⚠️A float reaching past the box (F-570 — the whole pixels its edge
  /// rounds out to, a grow, a feather) lands a little past this rect. That
  /// only ever answers 「no window」 for a picture whose last pixels are
  /// just off screen, and resamples it whole: the transform functions cut
  /// their own window from their own rect, so nothing shown is cut.
  ({int left, int top, int width, int height})? outputRect() {
    final mesh = placedMeshPoints;
    if (mesh != null) {
      return selectionWarpOutputRect(mesh);
    }
    final quad = placedCorners;
    if (quad != null && !BoxWarp.offsetsAreZero(box?.warp.corners)) {
      return selectionWarpOutputRect(quad);
    }
    final affine = _affine;
    final base = baseCorners();
    if (affine == null || base == null || affine.isIdentity) {
      return null;
    }
    return selectionWarpOutputRect([
      for (final corner in base) affine.apply(corner),
    ]);
  }

  /// What a resample of the open warp belongs to — null when there is
  /// nothing to resample (identity, or no box at all).
  _ResampleKey? _resampleKey({SelectionVisibleRect? visible}) {
    final stamp = float?.stamp;
    if (stamp == null) {
      return null;
    }
    final mesh = meshPoints;
    final quad = warpCorners;
    final affine = _affine;
    final shape = StringBuffer();
    if (mesh != null) {
      final warp = box!.warp;
      shape.write('m${warp.meshColumns},${warp.meshRows}');
      for (final point in mesh) {
        shape.write(':${point.x},${point.y}');
      }
    } else if (quad != null) {
      shape.write('q');
      for (final point in quad) {
        shape.write(':${point.x},${point.y}');
      }
    } else if (affine != null && !affine.isIdentity) {
      // ⛔THE AFFINE SPELLS ITSELF. This used to list its fields here, and
      // the list went stale the day the class grew an anchor — see
      // [SelectionAffine.cacheKey].
      shape.write('a${affine.cacheKey}');
    } else {
      // Identity, or no box at all: the untransformed float is already
      // the right picture and the resampler has nothing to do.
      return null;
    }
    // The window is PART of the key. A preview asks for the screen's and a
    // commit does not, so the commit can never be handed the preview's
    // window by a cache hit — which matters, because the screen's window
    // holds only the pixels on screen and landing it would drop the rest
    // of the picture. Where the ink lands ([_narrowed]) is in both.
    final within = _narrowed(visible);
    if (within != null) {
      shape.write(
        '|v${within.left},${within.top},${within.right},${within.bottom}',
      );
    }
    return _ResampleKey(options.resampleMode, stamp, shape.toString());
  }

  /// [visible] — what a preview shows of the canvas, or null for all of
  /// it — narrowed to where [ink] lands through the open warp, grown first
  /// by the farthest a read reaches (`GpuSampling.reach` — the screen's own
  /// law for what a pixel changed can change, `_texelsReading`): what of
  /// the warp's output can hold anything at all
  /// ([StampCarry.landsWithin]). [visible] as it is where the ink is not
  /// known, or the warp cannot bound where it lands.
  ///
  /// 🗣️H108 (a-big-transform-freezes-and-the-canvas-stops-following,
  /// 2026-12-01 — 「원인은 찾는 대로 고친다」): a box opened on nothing
  /// selected frames every row's ink, and each row's float is that whole
  /// box — S5_BA cut 352, 56 floats each 2848×1729 for an eye or two: 11.5%
  /// of the tiles a turn landed held any ink, and its resamples held 4.5–
  /// 5.7 GB of pictures at once (Surface Pro 11). The window keeps the
  /// whole output's grid and its matrix ([_carriedOnEngine]), so what it
  /// holds is the whole's to the byte; past it every tap reads nothing —
  /// the lift writes 0 where it took no ink (cel_pixel/lift.wgsl) and a
  /// resample reads 0 past its picture (shared/resample.wgsl
  /// `resample_texel`) — so the whole holds nothing there either, and a
  /// commit landing the window lands all of it.
  ///
  /// ⛔Not the float's picture cut to its ink — not yet: that moves its
  /// corner, and a box that only moves lands every float's corner rounded
  /// on its own (`BrushStampImage.landingRect`, a half away from 0) — a
  /// typed half-pixel move would split a picture's floats by a pixel
  /// wherever their corners stood either side of 0. A hand's move is whole
  /// pixels already (`TransformBoxLaw.wholePixels`). 브러시/렌더링
  /// 2026-12-01 03:16: the landing's rounding is fixed first, carded.
  SelectionVisibleRect? _narrowed(SelectionVisibleRect? visible) {
    final ink = this.ink;
    final carry = ink == null ? null : this.carry;
    if (ink == null || carry == null) {
      return visible;
    }
    final reach = resampleSampling(options.resampleMode).reach;
    final lands = carry.landsWithin((
      left: ink.left - reach,
      top: ink.top - reach,
      width: ink.width + 2 * reach,
      height: ink.height + 2 * reach,
    ));
    if (lands == null || visible == null) {
      return lands ?? visible;
    }
    return _meet(lands, visible);
  }

  /// What the open warp does, as a mapping any stamp on the canvas can be
  /// carried through ([StampCarry]): every float, and the picture of every
  /// other cel a confirm over a frame range reaches. Null when there is
  /// nothing to resample — the identity, or no box at all.
  StampCarry? get carry {
    final rect = base;
    if (rect == null) {
      return null;
    }
    // 🚨Nothing is resampled past the pasteboard wall, because nothing
    // lands past it (C-ipad-crash, 2026-09-11). The landing clips at the
    // wall (`bitmap_surface_brush_commit`), but the resample covered the
    // WHOLE transformed box: a picture scaled past the stage built,
    // uploaded and decoded pixels the commit then threw away — 1.9× of a
    // pasteboard-wide lift was a 13338×9428 buffer, 503MB, and every
    // larger scale a larger one. A preview's window is cut to it as well.
    final wall = _withinPasteboard(null);
    final mode = options.resampleMode;
    final mesh = meshPoints;
    if (mesh != null) {
      return MeshCarry(
        (
          base: rect,
          columns: box!.warp.meshColumns,
          rows: box!.warp.meshRows,
          points: mesh,
        ),
        mode: mode,
        within: wall,
      );
    }
    final quad = warpCorners;
    if (quad != null) {
      return QuadCarry(
        base: cornersOfStampRect(rect),
        corners: quad,
        mode: mode,
        within: wall,
      );
    }
    final affine = _affine;
    if (affine != null && !affine.isIdentity) {
      return AffineCarry(affine, mode: mode, within: wall);
    }
    return null;
  }

  /// The float through whatever warp is open — through [carry], the one
  /// place the three warp functions are called from, for every float and
  /// for every other stamp alike.
  BrushDab? _resample({SelectionVisibleRect? visible}) =>
      _resampleAsItStands(visible: visible)?.call();

  /// [_resample] of the box as it stands now, made when called — however
  /// the box moves meanwhile: the carry and the window it reads are taken
  /// now. A round's floats are begun a turn apart, and are all of the one
  /// box the round was asked of ([BoxResamples._lay]).
  BrushDab Function()? _resampleAsItStands({SelectionVisibleRect? visible}) {
    final pending = float;
    final carry = this.carry;
    if (pending == null || carry == null) {
      return null;
    }
    final within = _withinPasteboard(_narrowed(visible));
    return () => carry.through(pending, visible: within);
  }

  /// [visible] cut down to the pasteboard, or the whole pasteboard when
  /// the caller wants everything.
  SelectionVisibleRect _withinPasteboard(SelectionVisibleRect? visible) {
    final wall = pasteboard;
    final whole = (
      left: wall.left.toDouble(),
      top: wall.top.toDouble(),
      right: wall.rightExclusive.toDouble(),
      bottom: wall.bottomExclusive.toDouble(),
    );
    return visible == null ? whole : _meet(visible, whole);
  }

  /// The mesh's outer boundary ring (top row → right column → bottom row
  /// reversed → left column reversed) — the box's outline as it stands
  /// (`BoxOnScreen`), not the selection: that goes where its pixels go
  /// (`StampCarry.regionThrough`).
  ///
  /// Reads the grid the POINTS were built for, not the current setting:
  /// changing the grid size rebuilds the points, and until it does the two
  /// disagree by exactly enough to index out of the list.
  List<CanvasPoint> meshBoundary(List<CanvasPoint> points) {
    final columns = box!.warp.meshColumns;
    final rows = box!.warp.meshRows;
    CanvasPoint at(int column, int row) => points[row * (columns + 1) + column];
    return [
      for (var column = 0; column <= columns; column += 1) at(column, 0),
      for (var row = 1; row <= rows; row += 1) at(columns, row),
      for (var column = columns - 1; column >= 0; column -= 1) at(column, rows),
      for (var row = rows - 1; row >= 1; row -= 1) at(0, row),
    ];
  }
}

/// What [a] and [b] both cover.
SelectionVisibleRect _meet(SelectionVisibleRect a, SelectionVisibleRect b) => (
  left: math.max(a.left, b.left),
  top: math.max(a.top, b.top),
  right: math.min(a.right, b.right),
  bottom: math.min(a.bottom, b.bottom),
);

/// The float the transform preview last resampled.
///
/// A test hook. It exists because the contract P3a is built around — "what
/// the preview showed is what Enter writes" — is otherwise unobservable
/// from outside: the preview holds a decoded image and the commit writes
/// bytes, and only the layer sees that both came from one buffer.
///
/// Written and cleared inside `assert(() { ... }())`, which is stripped in
/// release. `@visibleForTesting` is an analyzer annotation and removes
/// nothing from a build, so an unguarded assignment here would pin the
/// last transform's straight-alpha buffer — tens of megabytes for a
/// whole-picture Ctrl+T — for the rest of the process, in every shipped
/// app, released by nothing.
@visibleForTesting
BrushDab? debugLastResampledFloat;

/// Records [dab] for the test hook and returns true, so it can sit inside
/// an assert and vanish from release builds.
bool _recordResampledFloat(BrushDab? dab) {
  debugLastResampledFloat = dab;
  return true;
}

/// What the box asks of a float as a round is asked
/// ([BoxResamples._runIfIdle]): what the resample belongs to, and the
/// resample of the box as it stood then, made as the float is begun
/// ([FloatWarp._resampleAsItStands]).
typedef _Asked = ({
  FloatResamplePreview float,
  _ResampleKey key,
  BrushDab Function() resample,
});

/// What a round of a box's resamples is of ([BoxResamples._layings]): each
/// float the box asks a resample of, and what that resample belongs to —
/// the float by identity, its resample by its key.
final class _Round {
  _Round(this.asked);

  final List<_Asked> asked;

  @override
  bool operator ==(Object other) {
    if (other is! _Round || other.asked.length != asked.length) {
      return false;
    }
    for (var at = 0; at < asked.length; at += 1) {
      if (!identical(other.asked[at].float, asked[at].float) ||
          other.asked[at].key != asked[at].key) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
    for (final (:float, :key, resample: _) in asked)
      Object.hash(identityHashCode(float), key),
  ]);
}

/// A float's resample in a round being laid: the float, the resample, and
/// the engine's word on its tiles.
typedef _Piece = ({
  FloatResamplePreview float,
  BrushDab dab,
  Future<BitmapSurface> laid,
});

/// A round being laid for the screen ([BoxResamples._layings]): what it is
/// of, and each float's resample in it.
///
/// 🚨AN OBJECT, BECAUSE WHICH LAYING IS ON ITS WAY IS ASKED BY IDENTITY
/// ([BoxResamples._lay]). ↩️It was a record, and a record has no
/// identity to ask: an AOT build unboxes it, and `identical` of a laying
/// with itself said no — every turn of a box laid one resample and showed
/// none, the one on its way never let go of (H108, measured on the
/// Surface in profile, 2026-11-30; the JIT the tests run in said yes).
final class _RoundLaying {
  _RoundLaying(this.round);

  final _Round round;

  /// Each float's resample, as it is begun ([BoxResamples._lay]).
  final List<_Piece> pieces = [];

  /// Whether [dab] is one of this round's resamples.
  bool lays(BrushDab dab) => pieces.any((piece) => identical(piece.dab, dab));
}

/// What a cached resample belongs to: the mode, the source stamp, and the
/// warp's numbers.
///
/// The source is compared by IDENTITY. A lift stamp's bytes never change
/// in place — a new lift means a new stamp — so identity is the exact
/// question, and comparing multi-megabyte cels by value on every drag
/// frame would cost more than the resample this is guarding.
///
/// ↩️The stamp's bytes stood here, for their identity alone — and a stamp
/// the engine carried onto the canvas (a posed row's lift,
/// `EngineStampPictures.carried`) was read back from it at the first move
/// of the hand to be asked which one it was (2026-11-11).
class _ResampleKey {
  const _ResampleKey(this.mode, this.source, this.shape);

  final ResampleMode mode;
  final BrushStampImage source;
  final String shape;

  @override
  bool operator ==(Object other) =>
      other is _ResampleKey &&
      other.mode == mode &&
      identical(other.source, source) &&
      other.shape == shape;

  @override
  int get hashCode => Object.hash(mode, identityHashCode(source), shape);
}

/// What the resample preview asks of the layer: the window a drag clips it
/// to, and a way to say the picture changed.
abstract interface class FloatWarpHost {
  /// The visible rect the PREVIEW clips to mid-drag; null means all of it.
  SelectionVisibleRect? previewVisibleRect();

  /// The resample shown changed — repaint.
  void previewChanged();

  /// [resampled] laid on a surface of its own as the layer lays a float,
  /// with no wait for the GPU (`floatSurfaceOnceTold`); [unput] is called
  /// where its tiles were not put after all.
  Future<BitmapSurface> laidOnceTold(
    BrushDab resampled, {
    required void Function() unput,
  });

  /// The selection where the box as it stands takes it, its runs asked
  /// ahead — null where the box carries no selection. Asked with each
  /// resample laid for the screen ([FloatResampleShown.selection]).
  SelectionAskedAhead? selectionAskedAhead();
}

/// A selection whose runs are asked ahead: [told] is done once they are
/// told — or refused.
typedef SelectionAskedAhead = ({
  CanvasSelectionRegion region,
  Future<void> told,
});

/// A resample as the screen shows it ([FloatResamplePreview.shown]): the
/// [dab] it is, the rect it lands on ([BrushStampImage.landingRect]), its
/// pixels as tiles there — what the engine lays — and their [picture],
/// made only for a canvas that asks.
///
/// 🧭관제 2026-11-11 18:47 (a-float-premultiplies-in-the-c-each-step):
/// 「플로트를 엔진에 놓아(`EngineHeld` 길) Flutter 표시용 디코드 자체를
/// 없애는 쪽이다」. The canvas lays [tiles] and draws no picture, so none
/// is made for it — as a text in hand stands (`CelTextLanding.standing`).
/// ↩️Every resample was premultiplied by the C and uploaded whole for the
/// screen (`decodeStraightRgbaImage`), each step of the hand, while the
/// canvas laid its tiles and drew that picture nowhere.
final class FloatResampleShown {
  /// [dab] as the screen shows it: [tiles], its pixels laid where its
  /// stamp lands.
  FloatResampleShown.laid(this.dab, this.tiles, {this.selection})
    : landing = dab.stamp!.landingRect(dab.center);

  final BrushDab dab;
  final DirtyRegion landing;
  final Map<TileCoord, BitmapTile> tiles;

  /// The selection where the box took it as [dab] was resampled, its runs
  /// told with [dab]'s laying — what the ants go round while these pixels
  /// are shown (`AntsWithThePixels`); null where the box carries none.
  final CanvasSelectionRegion? selection;

  ui.Image? _picture;

  /// [tiles]' picture through the door every tile takes ([pictureOf]),
  /// made the first time a canvas that draws pictures asks: a host with no
  /// composite behind it.
  ///
  /// 🚨THE SCREEN STOOD AGAIN IN A CONTEXT MADE ANEW (board
  /// the-screen-stands-again-but-the-apps-own-pictures-do-not, 검증
  /// 2026-11-26): one made before draws empty after,
  /// and is made again.
  ui.Image get picture {
    if (_picture case final made? when _stands.stoodSince) {
      DeferredImageDisposer.instance.retire(made);
      _picture = null;
    }
    return _picture ??= pictureOf(
      StraightRgbaRows(dab.stamp!.rgba, landing.width, landing.height),
    );
  }

  /// What this has seen of the screen standing again.
  final _stands = ScreenStandsSeen();

  /// Test seam: whether [picture] has been made.
  @visibleForTesting
  bool get debugPictured => _picture != null;

  /// Lets [picture] go, past the frames that may still draw it
  /// ([DeferredImageDisposer]).
  void _letGo() {
    if (_picture case final made?) {
      DeferredImageDisposer.instance.retire(made);
    }
  }
}
/// A float's RESAMPLED preview while a warp is open (Ctrl+T, a quad, a
/// mesh): the newest resample of its pending stamp through the warp, as
/// the screen shows it.
///
/// One per float, owned by the float for the session's lifetime, and
/// EMPTY outside a warp: every session end calls [discard], which is also
/// what lets go of a whole-picture resample (tens of megabytes on a big
/// cel). The layer keeps the warp's geometry and answers for it ([_warp],
/// and the window through [FloatWarpHost]); this keeps the resamples, and
/// its box's rounds ([BoxResamples]) the coalescing that makes them.
class FloatResamplePreview {
  FloatResamplePreview(this._box, this._warp) {
    _box._floats.add(this);
  }

  /// The rounds this float's resamples are laid in, with every other
  /// float under the box — and the window they are laid through.
  final BoxResamples _box;

  /// The open box over THIS float, as the layer holds it right now.
  final FloatWarp Function() _warp;

  /// The newest resample, keyed by what it belongs to — begun, whether or
  /// not the engine has said what its tiles are: what the confirm lands
  /// ([warped]).
  ({_ResampleKey key, BrushDab dab})? _resampled;

  /// The resample a confirm lands, of the box as it stands — the one
  /// [warped] handed out, kept so every ask of the same box is these very
  /// pixels.
  ///
  /// 🚨APART FROM [_resampled], which is what the SCREEN last began, keyed
  /// by its window too: one field answered both, and a round the screen
  /// began after a confirm's work ahead put another resample of the box in
  /// its place — the step met other stamps than the work ahead landed, and
  /// made its rows' landings again, waited (a turned box over a folder's
  /// rows, `a_folder_lift_lands_every_cel_test.dart`).
  ({_ResampleKey key, BrushDab dab})? _landing;

  /// The newest resample whose tiles the engine has said it laid, as the
  /// screen shows it — what the engine lays
  /// (`SelectionFloatPaint.heldTiles`): one field, so its dab, its landing
  /// and its tiles cannot belong to two resamples. Null where the float's
  /// own pixels show it: a move ([_asked]).
  ///
  /// It stays shown while the next round is being laid
  /// ([BoxResamples._layings]), a step behind [_resampled]: a guard
  /// demanding the two agree would hide the preview the whole time a
  /// laying is on its way — as it hid it, a decode at a time, when the
  /// screen was handed a picture.
  FloatResampleShown? _shown;

  /// What the screen shows of the warp — the newest resample — or null
  /// while it shows none.
  FloatResampleShown? get shown => _shown;

  /// Whether what is shown is what the box asks for now
  /// ([BoxResamples.caughtUp]).
  bool get caughtUp => _box.caughtUp;

  /// Ask for the preview to catch up — the box's, with every float under
  /// it ([BoxResamples.schedule]).
  ///
  /// Safe to call from inside a setState: it never calls setState itself.
  void schedule() => _box.schedule();

  /// What the box asks of this float now, through [visible]: the resample
  /// it asks for, or null where it asks none — the box carries it whole, or
  /// carries nothing.
  _Asked? _asked(SelectionVisibleRect? visible) {
    final warp = _warp();
    final key = warp._resampleKey(visible: visible);
    if (key == null) {
      _landing = null;
      if (_resampled != null || _shown != null) {
        _unshow();
        _resampled = null;
        assert(_recordResampledFloat(null));
      }
      return null;
    }
    // 🚨A MOVE IS NOT UPLOADED (a-drag-in-an-open-box-resamples-a-move,
    // 2026-10-16). A warp that only moves the float — a translation, or a
    // quad or grid dragged whole — hands back the float's own picture at
    // another centre (`transformStampDab`, `stampDabMovedWholesale`), and
    // the float's own pixels already draw that, at that place. Uploading
    // it again cost a decode of the whole picture per move of the hand, and
    // on a row that keys a colour away it made every move a new landing.
    // ↩️Only the drag that OPENS a box knew this (`MoveDrag` skipped the
    // schedule); a drag inside an open box, and a typed X/Y, uploaded.
    // The resample is kept: it is what the confirm lands ([warped]).
    // Asked of the carry before anything is begun: a move asks the GPU
    // for nothing, and a laying on its way is let go of
    // ([BoxResamples._runIfIdle]).
    final float = warp.float;
    final moved = float == null ? null : warp.carry?.movedWholesale(float);
    if (moved != null) {
      _resampled = (key: key, dab: moved);
      assert(_recordResampledFloat(moved));
      _unshow();
      return null;
    }
    return (
      float: this,
      key: key,
      resample: warp._resampleAsItStands(visible: visible)!,
    );
  }

  /// Whether [key] is what was last begun of this float — up already, on
  /// its way, or refused: not begun again till the box asks for something
  /// else.
  bool _begunAs(_ResampleKey key) => _resampled?.key == key;

  /// [asked]'s resample — begun on the engine, and asked to be laid for
  /// the screen ([FloatWarpHost.laidOnceTold]) with no wait for the GPU.
  ///
  /// 🗣️a-rotated-transform-drags-slower-than-an-unrotated-one (H84, 유저
  /// 2026-11-25 「회전하면 사각ui조차도 프레임 떨어져서 느림. 즉 회전한
  /// 상태는 사본인거같은데 싹다통일」): the float's own surface is laid so
  /// already, ahead of the press. ↩️The preview cut the resample's bytes
  /// into tiles here (`tilesOfRegion` of `stamp.rgba`): every step of the
  /// hand once it rotated or scaled waited on the UI's thread for the GPU
  /// to make the resample, read it back, and handed the same pixels up
  /// again — a move asked none of it.
  _Piece _begin(_Asked asked) {
    final dab = asked.resample();
    _resampled = (key: asked.key, dab: dab);
    assert(_recordResampledFloat(dab));
    return (
      float: this,
      dab: dab,
      laid: _box._host.laidOnceTold(dab, unput: () => _box._unput(this, dab)),
    );
  }

  /// [laid] shown in place of what stood.
  void _show(FloatResampleShown laid) {
    _shown?._letGo();
    _shown = laid;
  }

  /// Lets go of everything: the cache and what is shown, and its box's
  /// round. Every session end, and the layer's dispose — a resample is the
  /// size of the selection.
  void discard() {
    _resampled = null;
    _landing = null;
    _box.drop();
    _letGoOfTheShown();
    // The hook holds a whole resampled cel. Letting it outlive the session
    // that made it would keep that buffer resident for as long as the app
    // runs, which is the same defect in a debug build that the assert
    // guard prevents in a release one.
    assert(_recordResampledFloat(null));
  }

  /// Lets go of what is shown as the box stops resampling this float, and
  /// asks the screen to show what it shows now — the float's own pixels.
  ///
  /// ↩️Till 2026-11-26 nothing was asked: a turn typed back to a move kept
  /// the turn's pixels on the screen, and its ants with them, till
  /// something else built — and a host drawing the picture drew one let
  /// go of (found by the -Q5 pins, `a_moved_selections_ants_go_where_its_
  /// pixels_go_test.dart`).
  void _unshow() {
    if (_shown == null) {
      return;
    }
    _letGoOfTheShown();
    _box._host.previewChanged();
  }

  /// Lets go of what is shown, and of its picture if one was made.
  void _letGoOfTheShown() {
    _shown?._letGo();
    _shown = null;
  }

  /// The cached resample, or a fresh one — what every COMMIT path calls.
  ///
  /// Deliberately asks for no window of the screen's. The preview clips to
  /// the viewport and its cache entry is keyed on that, so this hits it
  /// only where the window held the whole float: the commit gets the whole
  /// picture or computes it, and never lands a rectangle of one. Where the
  /// float's ink lands is asked of both ([FloatWarp._narrowed]) — that
  /// rectangle holds all of the picture.
  ///
  /// 🚨WHAT IT HANDS OUT IS KEPT ([_landing]), so the landing asked again
  /// of the same box is these very pixels: a confirm works its landings
  /// out ahead of its step with the stamps this hands it, and the step
  /// takes them only where its own are the same
  /// (`_CanvasPanelLift.confirmAhead`). ↩️Each ask resampled anew.
  BrushDab? warped() {
    final warp = _warp();
    final key = warp._resampleKey();
    if (key == null) {
      return null;
    }
    final kept = _landing;
    if (kept != null && kept.key == key) {
      return kept.dab;
    }
    final begun = _resampled;
    final dab = begun != null && begun.key == key
        ? begun.dab
        : warp._resample();
    if (dab != null) {
      _landing = (key: key, dab: dab);
      assert(_recordResampledFloat(dab));
    }
    return dab;
  }
}

/// The resamples of the floats under one box, laid in ROUNDS: every float's
/// newest begun together, and all shown together once the engine has said
/// what every one's tiles are — the screen composited once a round, not
/// once a float.
///
/// 🗣️관제 2026-11-30 (H108, a-big-transform-freezes-and-the-canvas-stops-
/// following): 「플로트 여럿의 리샘플을 한 번에」 — under the user's law
/// 「원인은 찾는 대로 고친다」. ↩️Each float laid its own, one on its way
/// at a time: the floats under one box were told at as many moments, and
/// the screen was composited at each. 🔬Surface, profile, S5_BA cut 352
/// with all 68 eyes, a box turned (56 floats): 3,444 of the engine
/// thread's 4,704 ms in 56 screen composites, about 3,300 of the GPU's
/// 4,018 ms compositing, the resamples themselves 507 ms.
final class BoxResamples {
  BoxResamples(this._host);

  final FloatWarpHost _host;

  /// The floats under the box, each a preview of its own
  /// ([FloatResamplePreview]).
  final List<FloatResamplePreview> _floats = [];

  /// 🚨★★★THE NEWEST ROUND ASKED FOR, LAID WHOLE, ONE ON ITS WAY AT A
  /// TIME — the one law a screen's frames, a shape, a stroke and a text in
  /// hand are laid by ([LaidWhole]): asked for while one is being laid, a
  /// round is not begun, and the newest asked is begun once that one is
  /// told — the GPU's pace, whatever the hand's.
  ///
  /// 🗣️H108 (유저 2026-11-30, a-big-transform-freezes-and-the-canvas-stops-
  /// following): 「변형중 소재 안왔을때 그냥 이동하면 하던거 취소하도록? 이미
  /// 원래 그렇게 되있긴할텐데 즉 확실히 백그라운드에서 작동하게?」. ↩️Every
  /// frame the hand moved in began a resample and its laying on the engine,
  /// and one told after a newer was begun was let go of unseen — once the
  /// GPU had made it: what was asked was never given up, so a box over a big
  /// picture queued a frame's work for each frame of the hand, and the
  /// canvas's own frames — a zoom's — stood behind them all.
  late final LaidWhole<_Round, _RoundLaying> _layings = LaidWhole(
    begin: _begin,
    holds: (laying, round) => laying.round == round,
  );

  bool _dirty = false;

  /// The frame [_runIfIdle] waits on.
  final AfterFrameOnce _frame = AfterFrameOnce();

  /// Whether what is shown is what the box asks for now: none asked for
  /// since ([schedule]), and no round on its way to the screen
  /// ([_layings]) — one told while a newer was asked asks again ([_lay]),
  /// and one given up is not begun again till it is asked for again.
  bool get caughtUp => !_dirty && _layings.laying == null;

  /// Ask for the floats' preview to catch up.
  ///
  /// Safe to call from inside a setState: it never calls setState itself.
  /// The frame's job does, after the frame.
  void schedule() {
    _dirty = true;
    _frame.ask(_runIfIdle);
  }

  /// Coalescing is the whole design. One ask a frame ([_frame]): every
  /// pointer move before it ends only sets the dirty flag, and the job asks
  /// for the LAST state rather than each intermediate one — begun at once
  /// where none is on its way, else once the one on its way is told
  /// ([_layings]). Without it a drag would run one full-canvas resample per
  /// pointer event and fall further behind with every frame.
  ///
  /// ↩️One upload at a time was the gate — the resample shown waited on
  /// its decode, and the next ran when that ended — until the screen took
  /// the resample's tiles (2026-11-12): nothing was decoded for it then, and
  /// nothing paced the hand but the frame — nor the GPU, which was handed a
  /// frame's resample and laying at every frame however long each took
  /// (H108, [_layings]). 「THE GATE IS EXACTLY THE UPLOAD'S LIFETIME, and
  /// it is released structurally」 — a refused decode had left it closed
  /// for ever, the handles and ants at 60 fps over pixels that stopped: a
  /// laying refused, or whose tiles were not put, is given up
  /// ([LaidWhole.layingGivenUp]).
  ///
  /// It also degrades honestly. On a machine with no native engine the
  /// Dart reference is roughly fifteen times slower, so the preview
  /// updates a few times a second while the handles and the ants stay at
  /// 60 fps — and the state just before Enter is always the exact one,
  /// because the last scheduling always runs.
  void _runIfIdle() {
    if (!_dirty) {
      return;
    }
    _dirty = false;
    // The PREVIEW clips to the viewport (ABI 26). A whole-picture
    // transform is millions of pixels and the screen holds under one, so
    // most of every pointer move used to go into pixels nobody could see.
    // The window keeps the whole rect's pixel grid, so what is drawn is
    // exactly what the commit will land there — measured byte for byte
    // over 70 transforms in `resample_clip_parity_test.dart`.
    //
    // A selection that already fits gets no window at all, and stays on
    // the path where the commit reuses this very buffer.
    final visible = _host.previewVisibleRect();
    final asked = [for (final float in _floats) ?float._asked(visible)];
    final letGoOfOneOnItsWay = _letGoOfWhatHoldsAFloatAskedNone(asked);
    // What was last begun of each, and no round on its way: up already, or
    // refused — not begun again till the box asks for something else.
    if (!letGoOfOneOnItsWay &&
        _layings.laying == null &&
        asked.every((asking) => asking.float._begunAs(asking.key))) {
      return;
    }
    _layings.ask(_Round(asked));
  }

  /// A round on its way, or up, that holds a float the box now asks no
  /// resample of — a move, or the box gone — is let go of: up, its piece
  /// of that float would show what the box no longer asks, and a round
  /// that stood would be taken for one the box asks again. Answers whether
  /// one on its way was: what it began of the floats still asked will never
  /// be shown, so it is begun again though nothing they ask changed.
  bool _letGoOfWhatHoldsAFloatAskedNone(List<_Asked> asked) {
    if (asked.length == _floats.length) {
      return false;
    }
    bool askedOf(FloatResamplePreview float) =>
        asked.any((asking) => identical(asking.float, float));
    bool holdsOneAskedNone(_RoundLaying? laying) =>
        laying != null &&
        laying.round.asked.any((piece) => !askedOf(piece.float));
    final onItsWay = holdsOneAskedNone(_layings.laying);
    if (onItsWay || holdsOneAskedNone(_layings.shown)) {
      _layings.drop();
    }
    return onItsWay;
  }

  /// The round [round], begun in the ask that begins it — the selection
  /// where the box takes it asked ahead there and then — and laid for the
  /// screen ([_lay]).
  _RoundLaying _begin(_Round round) {
    final laying = _RoundLaying(round);
    unawaited(_lay(laying, _host.selectionAskedAhead()));
    return laying;
  }

  /// [laying]'s resamples begun on the engine a float a turn — the
  /// screen's turn between two ([_aTurn]), every one of the box the round
  /// was asked of ([_Asked.resample]) — and laid for the screen as
  /// the layer lays a float — each on a surface of its own, by the engine,
  /// with no wait for the GPU ([FloatWarpHost.laidOnceTold]) — and ALL
  /// shown once the engine says what every one's tiles are, unless the
  /// round was let go of meanwhile: then no more of it is begun, and the
  /// newest asked for since is ([LaidWhole]). Where a resample's tiles are
  /// not put after all, its float is resampled again ([_unput]).
  ///
  /// 🗣️유저 2026-11-26 (card the-ui-isolate-still-waits-for-the-gpu-in-
  /// places-Q5 = 「픽셀을 따른다(같이 세움)」): the selection where the box
  /// took it as [laying] was asked is shown with it — [selection], its runs
  /// asked as the round was begun — so the ants go round it in the frame
  /// these pixels are shown, and wait for no GPU. One selection a round: the
  /// box carries one.
  ///
  /// 🗣️H108 (관제 2026-12-01 13:35, a-big-transform-freezes-and-the-canvas-
  /// stops-following — 「원인은 찾는 대로 고친다」): a round's floats are a
  /// walk on the UI isolate, and take its turns as every such walk does.
  /// ↩️All were begun in the one turn — after the frame that put up the
  /// round before: 🔬8–18 ms of resamples a round on top of that frame's
  /// 7–16, the UI isolate stopped 15–47 ms 3–7 times a box turned (S5_BA
  /// cut 352, 56 floats, Surface Pro 11, profile, 13:37–14:02).
  Future<void> _lay(
    _RoundLaying laying,
    SelectionAskedAhead? selection,
  ) async {
    final List<BitmapSurface> laid;
    try {
      for (final (at, asked) in laying.round.asked.indexed) {
        if (at > 0) {
          await _aTurn();
          if (!identical(_layings.laying, laying)) {
            return;
          }
        }
        final piece = asked.float._begin(asked);
        // A refusal of it is no one's error once the round is let go of —
        // between two floats, or with a turn withdrawn ([drop]), the walk
        // never comes back to hear it; below, it is heard as ever.
        piece.laid.ignore();
        laying.pieces.add(piece);
      }
      laid = await Future.wait([for (final piece in laying.pieces) piece.laid]);
    } on GpuRefused {
      if (identical(_layings.laying, laying) && _layings.layingGivenUp()) {
        schedule();
      }
      return;
    }
    await selection?.told;
    if (!identical(_layings.laying, laying)) {
      return;
    }
    if (_layings.laid() != null) {
      for (final (at, piece) in laying.pieces.indexed) {
        piece.float._show(
          FloatResampleShown.laid(
            piece.dab,
            laid[at].tiles,
            selection: selection?.region,
          ),
        );
      }
      _host.previewChanged();
    }
    if (_layings.behind) {
      schedule();
    }
  }

  /// What [_lay] does where [float]'s [dab]'s tiles were not put after
  /// all: what was made of them is forgotten, and the box's values
  /// resampled again.
  void _unput(FloatResamplePreview float, BrushDab dab) {
    if (_layings.laying case final laying? when laying.lays(dab)) {
      _layings.layingGivenUp();
    } else if (identical(float._shown?.dab, dab)) {
      _layings.drop();
      float._letGoOfTheShown();
    } else {
      return;
    }
    float._resampled = null;
    schedule();
  }

  /// The screen's turn between two floats a round begins ([_lay]) —
  /// withdrawn when everything is let go of ([drop]), so a box gone leaves
  /// no turn behind; null with none.
  VoidCallback? _withdrawTurn;

  Future<void> _aTurn() {
    final (:turn, :withdraw) = aScreensTurnToWithdraw();
    _withdrawTurn = withdraw;
    return turn;
  }

  /// Nothing asked for, on its way or standing any more: every session
  /// end, through each float's [FloatResamplePreview.discard].
  void drop() {
    _dirty = false;
    _layings.drop();
    _withdrawTurn?.call();
    _withdrawTurn = null;
  }
}
