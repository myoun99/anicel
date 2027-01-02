import 'dart:math' as math;
import 'dart:typed_data';

import '../core/argb_channels.dart';
import '../models/brush_dab.dart';
import '../models/brush_tip_mask.dart';
import '../models/brush_texture_mode.dart';
import '../models/dirty_region.dart';
import '../models/pasteboard_bounds.dart';
import 'brush_dab_dirty_region.dart';
import 'brush_dab_share.dart';
import 'brush_dab_tip_geometry.dart';

/// THE dab's plan — the hoists and the clipped bounds, resolved once —
/// that the engine's dab is made of (`BrushLiveStrokeRasterizer`, which
/// piles every stroke and lands every commit's).
///
/// ↩️It was the geometric dab kernel both raster routes ran in Dart: the
/// pen-up commit and the live overlay, which had each carried their own
/// copy of the hoists, the lattices and the per-pixel cascade (about three
/// hundred lines each, pinned equal by the parity suite) until they were
/// written once here. Till 2026-11-14 its tile loop (`blendDabTilesDart`)
/// still ran off the engine's grid, the oracle the engine's kernel
/// (`dab.wgsl`) was held to; that grid is refused now (board
/// `the-off-engine-cpu-commit-lives-only-for-tests`), and the laws its loop
/// held stand beside the engine's kernel. The loop's own hoists went with
/// it — the tip's and the paper's axis lattices, the round tip's cull, the
/// paper's one-minus density — which every dab made and nothing read.

/// Everything one dab needs, resolved once: the clipped bounds and the tip
/// geometry.
///
/// Pure value — no surface, no buffers, no engine. [of] returns null when
/// the dab contributes nothing (empty region, transparent colour, or a
/// clip that leaves no pixels): skip this dab.
class BrushDabPlan {
  BrushDabPlan._({
    required this.clip,
    required this.left,
    required this.top,
    required this.rightExclusive,
    required this.bottomExclusive,
    required this.tileXStart,
    required this.tileXEnd,
    required this.tileYStart,
    required this.tileYEnd,
    required this.sourceR,
    required this.sourceG,
    required this.sourceB,
    required this.sourceAlphaNorm,
    required this.centerX,
    required this.centerY,
    required this.tip,
    required this.aaThreshold,
    required this.aaContrast,
    required this.edgeHeld,
    required this.dabOpacity,
    required this.dabFlow,
    required this.erase,
    required this.second,
    required this.keepsDarkest,
    required this.opens,
    required this.dual,
    required this.textureMask,
    required this.textureDensity,
    required this.textureMode,
    required this.textureScale,
    required this.textureOnStroke,
    required this.sweep,
    required this.stamps,
    required this.evening,
  });

  /// The dab's region after the PASTEBOARD clip (canvas + one canvas size
  /// in every direction — drawing off the stage is the point), and the
  /// same four edges as ints for the per-span and per-row reads.
  final DirtyRegion clip;
  final int left;
  final int top;
  final int rightExclusive;
  final int bottomExclusive;

  /// The tile range the clipped bounds cover, inclusive.
  final int tileXStart;
  final int tileXEnd;
  final int tileYStart;
  final int tileYEnd;

  final int sourceR;
  final int sourceG;
  final int sourceB;
  final double sourceAlphaNorm;

  final double centerX;
  final double centerY;

  /// The tip's geometry ([brushDabTipGeometry]), whose numbers the
  /// engine's dab copies out (`GpuDab`).
  final BrushDabTipGeometry tip;

  /// The edge step, hoisted out of the pixel loop ([brushDabEdgeLaw]).
  /// [aaThreshold] is 없음 — a hard cut at half coverage; otherwise
  /// [aaContrast] scales the ramp about 0.5, and 1.0 leaves it alone.
  /// ⛔TWO FIELDS FOR ONE LAW ON PURPOSE: this is [BrushEdgeLaw] as the
  /// engine's kernel takes it (dab.wgsl `dab_edge`), derived once here so
  /// its loop needs no switch.
  /// ↩️It was the anti-alias step's own `applyTo` until I-50 made the answer
  /// depend on the tip as well as the step.
  final bool aaThreshold;
  final double aaContrast;

  /// Whether the tip holds an EDGE that does not pile ([tipHoldsAnEdge]):
  /// the engine's pixel loop (dab.wgsl `dab_source`) then reads what of
  /// the coverage piles and lets the rest set the level the stroke settles
  /// at.
  final bool edgeHeld;

  final double dabOpacity;
  final double dabFlow;

  /// Destination-out instead of source-over. The commit passes
  /// `dab.erase`; the live overlay passes false always — it never carries
  /// the erase flag, because erase strokes composite at display time.
  final bool erase;

  /// Whether the dab is the second tip's ([BrushDab.second]): it piles on
  /// the tile's second plane and moves no byte — the view does.
  final bool second;

  /// See [BrushDab.keepsDarkest].
  final bool keepsDarkest;

  /// See [BrushDab.opens].
  final bool opens;

  /// The stroke's view of its two planes ([BrushDab.dual]), or null for a
  /// stroke with one tip.
  final BrushDualView? dual;

  BrushTipMask? get tipMask => tip.tipMask;
  final BrushTipMask? textureMask;
  final double textureDensity;

  /// How the paper meets the coverage — see [BrushDab.textureMode].
  final BrushTextureMode textureMode;

  /// Canvas pixels a texel of the paper — see [BrushDab.textureScale].
  final double textureScale;

  /// Whether the stroke takes the paper once — see [BrushDab.textureOnStroke].
  final bool textureOnStroke;

  /// The stretch the dab sweeps ([BrushDab.sweep]), and how many stamps the
  /// engine lays for it ([stampsLaidFor]).
  final BrushDabSweep? sweep;
  final int stamps;

  /// The table each stamp lays its share through ([evenedLaid]), or null
  /// where it lays whole — the law is beside [stampShareOf].
  final Float64List? evening;

  /// Resolves [dab] against the pasteboard, or null when it paints nothing.
  ///
  /// [erase] is the caller's, not the dab's, on purpose: the two routes
  /// disagree about it by design and the disagreement should be visible at
  /// the call site rather than buried here.
  static BrushDabPlan? of(
    BrushDab dab, {
    required PasteboardWall wall,
    required int tileSize,
    required bool erase,
  }) {
    assert(
      dab.stamp == null,
      'stamp dabs take the dedicated 1:1 stamp blend, not the tip kernel',
    );
    final region = dirtyRegionForBrushDab(dab);
    if (region == null || _changesNothing(dab)) {
      return null;
    }

    final tip = brushDabTipGeometry(dab);
    final edge = brushDabEdgeLaw(dab);
    final stamps = stampsLaidFor(dab, tip);

    final clip = region.intersection(wall.region);
    if (clip == null) {
      return null;
    }
    final tiles = clip.tileRange(tileSize: tileSize);

    return BrushDabPlan._(
      clip: clip,
      left: clip.left,
      top: clip.top,
      rightExclusive: clip.rightExclusive,
      bottomExclusive: clip.bottomExclusive,
      tileXStart: tiles.firstX,
      tileXEnd: tiles.lastX,
      tileYStart: tiles.firstY,
      tileYEnd: tiles.lastY,
      sourceR: argbRed(dab.color),
      sourceG: argbGreen(dab.color),
      sourceB: argbBlue(dab.color),
      sourceAlphaNorm: argbAlpha(dab.color) / 255.0,
      centerX: dab.center.x,
      centerY: dab.center.y,
      tip: tip,
      aaThreshold: edge.threshold,
      aaContrast: edge.contrast,
      edgeHeld: tipHoldsAnEdge(tip, edge),
      dabOpacity: dab.opacity,
      dabFlow: dab.flow,
      erase: erase,
      second: dab.second,
      keepsDarkest: dab.keepsDarkest,
      opens: dab.opens,
      dual: dab.dual,
      textureMask: dab.textureMask,
      textureDensity: dab.textureDensity,
      textureMode: dab.textureMode,
      textureScale: dab.textureScale,
      textureOnStroke: dab.textureOnStroke,
      sweep: dab.sweep,
      stamps: stamps,
      evening: eveningTableOf(dab, stamps: stamps),
    );
  }
}

/// Whether [dab] leaves every pixel under it as it is. A mixing one with
/// nothing in it does not: it thins what it meets.
bool _changesNothing(BrushDab dab) =>
    argbAlpha(dab.color) == 0 && !dab.mixes ||
    dab.opacity == 0.0 ||
    dab.flow == 0.0;

/// How many stamps the engine lays for the ones the spacing lays along
/// [dab]'s sweep: each stands for as many of them as the next, at the share
/// those lay together ([stampShareOf]) — as many as it takes for a step
/// between two to be half of what the tip rises over at its edge, or a
/// hundredth of its size where that is longer, and no more than there are.
///
/// 🚨THE PICTURE IS THE SPACING'S, TO THE LAST STAMP: what is laid fewer
/// times is the same ink read off fewer points of a slope too long to tell
/// them apart — a soft 100 px tip rises over 50 px, and fifty stamps a tenth
/// of a pixel apart read one number off it fifty times.
///
/// 📏WHY HALF (2026-12-19): against a dab at every step of the finest
/// spacing, along the middle of a line of one size, 8 to 200 px, hard, soft
/// and chalk tips stand 5 levels of 255 off at the most, and 2 at a quarter
/// of the rise; a picture that is all edges 11, 8 at a quarter and 21 at the
/// whole of it — dabs 5% apart stood 27 off. Where a line swells by its
/// pressure the half and the quarter stand off alike. The rest of a
/// difference is at a line's two ends, half a step of them.
///
/// 📏AND WHY A HUNDREDTH: each stamp of a big tip is so small a part of
/// what lies on a pixel that a longer step reads the same — to a level at
/// 300 px. A dab that does not grow is five stamps then, at any size: half
/// a pixel apart a 300 px one was thirty, and a frame of its line three
/// times the Galaxy Tab's for dabs of one.
int stampsLaidFor(BrushDab dab, BrushDabTipGeometry tip) {
  final sweep = dab.sweep;
  if (sweep == null) {
    return 1;
  }
  if (dab.pathStep == null && !dab.keepsDarkest) {
    // Each lays whole: none of them is a part of another.
    return sweep.stamps;
  }
  final grown = tip.radius * (1.0 - sweep.startSize).abs();
  final step = math.min(
    math.max(_slopeOf(tip) / 2, dab.size / 100),
    stampStepFor(dab.size * math.min(1.0, sweep.startSize)),
  );
  return ((sweep.length + grown) / step).ceil().clamp(1, sweep.stamps);
}

/// Over how many canvas pixels [tip]'s coverage rises where it rises
/// fastest: a round one's ramp, a picture's texel or the box it is read
/// under — across its narrow axis, and a pixel at the least, which is what
/// shows it.
double _slopeOf(BrushDabTipGeometry tip) {
  if (tip.ramp > 0) {
    // As wide on that axis as on the other.
    return math.max(1.0, math.min(tip.ramp, tip.minorRadius));
  }
  final narrow = tip.minorRadius / tip.radius;
  final profile = tip.profile;
  final mask = tip.tipMask;
  final rise = profile != null
      ? tip.reach - math.max(profile.inner, 0.0)
      : mask == null
      ? 0.0
      : 2.0 * tip.radius / mask.size * math.max(1.0, tip.boxAcross);
  return math.max(1.0, rise * narrow);
}
