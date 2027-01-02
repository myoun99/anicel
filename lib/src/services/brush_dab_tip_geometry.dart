import 'dart:math' as math;

import '../core/turn_trig.dart';
import '../models/brush_anti_alias.dart';
import '../models/brush_dab.dart';
import '../models/brush_tip_falloff.dart';
import '../models/brush_tip_mask.dart';
import '../models/brush_tip_shape.dart';

import 'round_tip_profile.dart';

/// The per-dab tip constants the engine's plan (`BrushDabPlan`) derives
/// once for its kernel's pixel loop (dab.wgsl `dab_source`): the radii,
/// which shape branch applies, and the rotation terms. [reach] is how far
/// from the centre the tip lays anything; [profile] is an analytic round
/// tip's ([RoundTipProfile]); [boxAcross] and [boxDown] a picture tip's box
/// (dab.wgsl `dab_tip_boxed`), in texels along its rows and down its
/// columns — 0 for none.
typedef BrushDabTipGeometry = ({
  double radius,
  double minorRadius,
  double reach,
  RoundTipProfile? profile,
  bool isRound,
  BrushTipMask? tipMask,
  double boxAcross,
  double boxDown,
  double ramp,
  bool isEllipse,
  double tipCos,
  double tipSin,
  double inverseRoundness,
});

/// The numbers a tip is made of, however the caller came by them: a dab
/// carries them as fields, the stamp cache as a quantized cache key.
/// [edge] is the anti-alias step's ([BrushAntiAlias.edge]); [threshold],
/// whether 없음's cut follows the sampling ([brushDabEdgeLaw]).
typedef BrushTipNumbers = ({
  double size,
  double hardness,
  BrushTipFalloff falloff,
  double roundness,
  double angleDegrees,
  BrushTipShape tipShape,
  BrushTipMask? tipMask,
  BrushTipEdge edge,
  bool threshold,
});

/// 🚨ONE derivation for the coverage list, the kernel plan and the stamp
/// cache (the audit's clone scan, 2026-09-03).
///
/// An analytic round tip is its [RoundTipProfile] — two ramps and a pixel's
/// square, read along its radius, the law and its reasons written there.
///
/// A picture tip is its picture, the one of its sizes a dab this large reads
/// ([BrushTipMask.readAt]), under the step's box ([_pictureBox]).
BrushDabTipGeometry brushTipGeometry(BrushTipNumbers tip) {
  final radius = tip.size / 2.0;
  final isRound = tip.tipShape == BrushTipShape.round;
  final tipMask = tip.tipMask?.readAt(tip.size);
  final box = _pictureBox(tip, tipMask, radius);
  final isEllipse = tipMask == null && isRound && tip.roundness < 1.0;
  final profile = switch (roundTipAskOf(tip)) {
    final ask? => RoundTipProfile.of(
      radius: ask.radius,
      hardness: ask.hardness,
      falloff: ask.falloff,
      edge: ask.edge,
      antiAliasedCircle: ask.antiAliasedCircle,
    ),
    null => null,
  };
  // A circle and a square do not turn; the others take their cosine and
  // sine from the one table, exact at the quarter turns ([turnCos]).
  final turns = isEllipse || tipMask != null;
  final degrees = turns ? tip.angleDegrees : 0.0;
  return (
    radius: radius,
    minorRadius: radius * tip.roundness,
    reach: profile?.reach ?? radius,
    profile: profile,
    isRound: isRound,
    tipMask: tipMask,
    boxAcross: box.across,
    boxDown: box.down,
    ramp: _pilesFlat(tip) ? tip.edge.piling : 0.0,
    isEllipse: isEllipse,
    tipCos: turnCos(degrees),
    tipSin: turnSin(degrees),
    inverseRoundness: turns ? 1.0 / tip.roundness : 1.0,
  );
}

/// What [tip] asks [RoundTipProfile.of] for — an analytic round tip is its
/// profile — or null for any other tip: the one place a tip's numbers
/// become the profile's, for [brushTipGeometry] and for the profiles made
/// ahead of a pen (`penTipsMadeAhead`).
RoundTipAsk? roundTipAskOf(BrushTipNumbers tip) {
  if (tip.tipShape != BrushTipShape.round || tip.tipMask != null) {
    return null;
  }
  return (
    radius: tip.size / 2.0,
    hardness: tip.hardness,
    falloff: tip.falloff,
    edge: _pilesFlat(tip) ? _withoutItsRamp(tip.edge) : tip.edge,
    antiAliasedCircle: tip.roundness >= 1.0 && !tip.threshold,
  );
}

/// Whether [tip]'s edge piles and it is flat: the step's ramp then runs along
/// its rows, not its radius, and is laid beside its profile
/// ([BrushDabTipGeometry]'s ramp, dab.wgsl `dab_ramp`).
bool _pilesFlat(BrushTipNumbers tip) =>
    tip.tipShape == BrushTipShape.round &&
    tip.tipMask == null &&
    tip.falloff == BrushTipFalloff.soft &&
    tip.roundness < 1.0;

/// [edge] without its ramp ([BrushTipEdge.piling]).
BrushTipEdge _withoutItsRamp(BrushTipEdge edge) => (
  piling: 0.0,
  width: edge.width,
  widthPerRadius: edge.widthPerRadius,
  widthReach: edge.widthReach,
  inset: edge.inset,
  insetReach: edge.insetReach,
);

/// The box a dab of [radius] reads [tip]'s picture under — the width a
/// round tip's ramp is ([brushTipEdgeWidth]), in canvas pixels, so across
/// a texel's share of them on each of the picture's axes, the minor's
/// pressed by the roundness; none at 없음, and none for any other tip.
///
/// 🚨★★★H60 (유저 I-86 2026-11-15 「팁이 소재면 aa off하면 소재 팁
/// 그대로인거고 거기서 aa추가하면 추가로 aa 적용되는거고」 · H60-Q2 (a)
/// 「연산은 하나, 자리는 클튜대로」): the box sits about the picture's own
/// contour, as in the user's Clip Studio samples of a picture tip
/// (`reference/formats/clip-studio/1115_tipAA`) — its area holds, it
/// spreads out as far as in, and the grain within is smoothed too. A round
/// tip's ramp of the same width ends at its rim instead (I-50,
/// `RoundTipProfile`).
/// ⚠️What would spread past the square is cut there: a dab reaches its
/// square (`dirtyRegionForBrushDab`) — a tip drawn to its square's edge
/// keeps half its smoothing there.
///
/// 🚨★★A TIP KEPT AT TWO SIZES IS SMOOTHED BY AS MANY CANVAS PIXELS READ OFF
/// EITHER (card a-big-tip-picture-is-kept-at-256-and-lays-blurred-at-its-own-
/// size). Off the one read down, a pixel of a dab as large as it is one of
/// its texels, itself an average, read between four of them: a texel's
/// square three times over, beside what the step asks — and off the picture
/// itself laid at its own size the same. Between the two its texels are
/// smaller than a pixel, so the box takes what they leave (the squares'
/// variances add up), at 없음 too, and no size stands out from the next.
/// ↩️2026-12-27 it was read off one of three sizes, four texels a pixel at
/// 없음 whatever a pixel spanned: 🔬검증/서피스 12-28, a tip of fine lines
/// growing under the pen past 512 px turned from grey to black lines within a
/// few dabs.
///
/// 🚨★★★THE BOX IS READ, NOT BAKED (board
/// a-stroke-end-stalls-half-a-second-on-ipad, 유저 2026-12-14 「근본/구조적으로
/// 해결. 급하게 땜빵하지않고」 · 「cpu로하는거 최대한 전부 싹 다 gpu로」):
/// every pixel takes its average of the one summed table a tip has, on the
/// engine and here alike, at whatever width its dab asks. ↩️Till then the
/// CPU baked the picture smoothed at each width, an eighth of an octave
/// apart and 16 kept a tip (`brushTipMaskSmoothedCached`), and the engine
/// took each bake as a texture of its own: a pressure stroke of a pencil
/// met 80 widths a stroke, every one a bake, and the iPad stalled half a
/// second at the end of every stroke.
({double across, double down}) _pictureBox(
  BrushTipNumbers tip,
  BrushTipMask? mask,
  double radius,
) {
  if (!tipIsAPicture(mask, tip.tipShape)) {
    return (across: 0.0, down: 0.0);
  }
  final width = brushTipEdgeWidth(tip.edge, radius);
  final (side, size, roundness) = (mask!.size, 2.0 * radius, tip.roundness);
  // What the three squares leave, in canvas pixels squared.
  final left = mask.lesser == null || size >= side
      ? 0.0
      : 3.0 * (1.0 - (size * size) / (side * side));
  double box(double left) => math.sqrt(width * width + left) * side / size;
  return (
    across: box(left),
    down: box(left * roundness * roundness) / roundness,
  );
}

/// Whether a tip of [mask] and [shape] is a picture — not a square baked
/// into one (`BrushTipStampCache`): its greys are what it holds, not an
/// edge ([brushDabEdgeLaw]).
bool tipIsAPicture(BrushTipMask? mask, BrushTipShape shape) =>
    mask != null && shape != BrushTipShape.square;

BrushDabTipGeometry brushDabTipGeometry(BrushDab dab) =>
    brushTipGeometry(brushDabTipNumbers(dab));

/// The numbers [dab] carries its tip in.
BrushTipNumbers brushDabTipNumbers(BrushDab dab) => (
  size: dab.size,
  hardness: dab.hardness,
  falloff: dab.falloff,
  roundness: dab.roundness,
  angleDegrees: dab.angleDegrees,
  tipShape: dab.tipShape,
  tipMask: dab.tipMask,
  edge: dab.antiAlias.edge,
  threshold: brushDabEdgeLaw(dab).threshold,
);

/// Whether [dab]'s is a round tip that softens by the curve
/// ([BrushTipFalloff.soft]).
bool _isSoft(BrushDab dab) =>
    dab.tipMask == null &&
    dab.tipShape == BrushTipShape.round &&
    dab.falloff.isSoftAt(dab.hardness);

/// What a dab's coverage goes through AFTER its tip is sampled — the
/// anti-alias step's last word.
typedef BrushEdgeLaw = ({bool threshold, double contrast});

//// 🚨★★★ONE answer for the engine's plan (`BrushDabPlan`) and the tip's
/// geometry ([brushDabTipGeometry]) (I-50).
///
/// A raster tip — a picture, not a square baked into one — takes its
/// coverage as it is at EVERY step, 없음 too: its greys are its picture,
/// not an edge. 없음 cuts an ANALYTIC tip alone, round or square, at half
/// coverage — but one that softens by Clip Studio's curve
/// ([BrushTipFalloff.soft]), which lays as soft at 없음 there as at any step
/// (검증/메인PC 2026-12-31, card
/// every-column-of-a-clip-studio-brush-is-measured-or-guessed). Any other step: a round tip already carries its edge in its
/// profile ([RoundTipProfile]) and takes its coverage as it is; only a
/// square keeps the contrast ladder ([BrushAntiAlias.contrast]) — its edge
/// was never made wider by the step.
///
/// 🚨★★★A RASTER TIP AT 없음 IS ITS PICTURE (유저, three times: H39
/// 2026-09-11 「팁 이미지인 브러시는 aa off시 팁 이미지 그대로 되는거
/// 문제없는데 … 원형인것들 … aa off시엔 진짜 안티앨리어싱 완전없었으면」 · I-174
/// 11-14 「aa off일때 팁이 소재일때는 aa있어도되는거 잊지말고」 · I-86 11-15
/// 「팁이 소재면 aa off하면 소재 팁 그대로인거고 거기서 aa추가하면 추가로 aa
/// 적용되는거고」 — every brush, an imported one too). ↩️None cut every tip
/// from the ladder's first day (`f28307f54`, 09-08), and I-50 wrote that
/// down as the law (`818b07027`) after the user had said a picture is left
/// alone. 1~3단계 add their smoothing as the picture is read — its box
/// ([brushTipGeometry], H60-Q2) —, so the coverage the read gives is laid
/// as it is at every step here.
/// ↩️Till 2026-11-15 1~3단계 laid the picture as 없음 did: what they add was
/// H60-Q1's, unanswered.
///
/// 🚨★★★A RASTER TIP LEFT THE LADDER (board
/// imported-water-blend-lays-almost-nothing, 2026-10-30, 유저 「표본을
/// 넣는다」). The ladder pivots on half coverage, so 1단계 wiped every grey
/// under 0.375: Clip Studio's 수채 섞기, at 1단계 with a tip that peaks at
/// 0.63 and averages 0.05, drew next to nothing. The user's stroke of that
/// brush holds the tip's coverage as it is, row for row.
/// ↩️I-50 left raster tips on the ladder for want of a distance to widen;
/// nothing measured had put them there (`f28307f54`: 4 and 2 are 「a
/// geometric placing, not a measurement」).
BrushEdgeLaw brushDabEdgeLaw(BrushDab dab) {
  final isSquare = dab.tipShape == BrushTipShape.square;
  final contrast = dab.antiAlias.contrast;
  if (tipIsAPicture(dab.tipMask, dab.tipShape) || _isSoft(dab)) {
    return (threshold: false, contrast: 1.0);
  }
  if (contrast == null) {
    return (threshold: true, contrast: 1.0);
  }
  return (threshold: false, contrast: isSquare ? contrast : 1.0);
}

/// Whether [tip] holds an EDGE that does not pile under [law] — an analytic
/// round tip ([RoundTipProfile.holdsAnEdge]); 없음's cut leaves none. The
/// engine's plan asks it here (`BrushDabPlan`).
bool tipHoldsAnEdge(BrushDabTipGeometry tip, BrushEdgeLaw law) =>
    !law.threshold && (tip.profile?.holdsAnEdge ?? false);
