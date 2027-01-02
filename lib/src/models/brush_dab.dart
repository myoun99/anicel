import 'dart:math' as math;

import 'brush_anti_alias.dart';
import 'brush_blend_mode.dart';
import 'brush_stamp_image.dart';
import 'brush_texture_mode.dart';
import 'brush_tip_falloff.dart';
import 'brush_tip_mask.dart';
import 'brush_tip_shape.dart';
import 'canvas_point.dart';
import 'separable_blend_mode.dart';

/// A mixing brush's step, as its dab was made (`BrushGroundColorMixer`):
/// where the canvas under it is read — [center], [radius] —, the drawing
/// colour, and what the brush's curves and dice made of its paint. The
/// engine walks the steps in [step]'s order, what the brush carries their
/// chain, and resolves each one's colour (gpu_engine `GpuMixStep`).
final class BrushDabMix {
  const BrushDabMix({
    required this.step,
    required this.center,
    required this.radius,
    required this.color,
    required this.paint,
    required this.pull,
    required this.density,
  });

  /// Its place in the stroke's chain, from 0.
  final int step;
  final CanvasPoint center;
  final double radius;

  /// The drawing colour, ARGB.
  final int color;

  /// The share of the drawing colour in what it lays, from 0 to 1 — the
  /// rest is what the brush carries, as much of it as there is.
  final double paint;

  /// How far what the brush carries moves toward the canvas under the dab.
  final double pull;

  /// How thick it lays whatever it holds, from 0 to 1.
  final double density;
}

/// The stretch of a stroke a dab sweeps ([BrushDab.sweep]): its tip laid at
/// each step of the spacing from where the stretch starts to the dab's
/// centre, the last of them there.
final class BrushDabSweep {
  const BrushDabSweep({
    required this.backX,
    required this.backY,
    required this.stamps,
    this.startSize = 1.0,
  });

  factory BrushDabSweep.fromJson(Map<String, dynamic> json) => BrushDabSweep(
    backX: (json['backX'] as num).toDouble(),
    backY: (json['backY'] as num).toDouble(),
    stamps: json['stamps'] as int,
    startSize: (json['startSize'] as num?)?.toDouble() ?? 1.0,
  );

  /// Where the stretch starts, from the dab's centre, in canvas pixels.
  final double backX;
  final double backY;

  /// How many times the spacing lays the tip along it: two or more.
  final int stamps;

  /// The size the tip starts the stretch at, as a share of the dab's: it
  /// grows evenly to it.
  final double startSize;

  /// The stretch grown from a tip [size] across to one [to] across.
  ///
  /// The engine takes a start of twice the dab's size at most, and of a
  /// 32nd of it at least: past either, a line tapering to nothing inside
  /// one stretch is drawn from there.
  BrushDabSweep grownFrom(double size, {required double to}) => BrushDabSweep(
    backX: backX,
    backY: backY,
    stamps: stamps,
    startSize: to > 0.0 ? (size / to).clamp(1 / 32, 2.0) : 1.0,
  );

  /// This stretch of a dab whose centre is [center], where [map] lays it.
  BrushDabSweep mapped(
    CanvasPoint Function(CanvasPoint point) map, {
    required CanvasPoint center,
  }) {
    final start = map(CanvasPoint(x: center.x + backX, y: center.y + backY));
    final end = map(center);
    return BrushDabSweep(
      backX: start.x - end.x,
      backY: start.y - end.y,
      stamps: stamps,
      startSize: startSize,
    );
  }

  /// Every one of its stamps laid where the dab stands.
  BrushDabSweep get inPlace =>
      BrushDabSweep(backX: 0, backY: 0, stamps: stamps);

  /// How far apart its ends lie.
  double get length => math.sqrt(backX * backX + backY * backY);

  Map<String, dynamic> toJson() => {
    'backX': backX,
    'backY': backY,
    'stamps': stamps,
    if (startSize != 1.0) 'startSize': startSize,
  };

  @override
  bool operator ==(Object other) =>
      other is BrushDabSweep &&
      other.backX == backX &&
      other.backY == backY &&
      other.stamps == stamps &&
      other.startSize == startSize;

  @override
  int get hashCode => Object.hash(backX, backY, stamps, startSize);

  @override
  String toString() =>
      'BrushDabSweep($stamps from ($backX, $backY), startSize: $startSize)';
}

class BrushDab {
  BrushDab({
    required this.center,
    required this.color,
    required this.size,
    required this.opacity,
    required this.flow,
    required this.hardness,
    this.falloff = BrushTipFalloff.ramp,
    this.tipShape = BrushTipShape.round,
    required this.pressure,
    required this.sequence,
    this.tiltAzimuthDegrees = 0.0,
    this.tiltAltitude,
    this.twistDegrees,
    this.speed = 0.0,
    this.roundness = 1.0,
    this.angleDegrees = 0.0,
    this.tipMask,
    this.dual,
    this.second = false,
    this.keepsDarkest = false,
    this.textureMask,
    this.textureScale = 1.0,
    this.textureOnStroke = false,
    this.textureDensity = 1.0,
    this.textureMode = BrushTextureMode.multiply,
    this.antiAlias = BrushAntiAlias.high,
    this.erase = false,
    this.blurs = false,
    this.mixes = false,
    this.opens = false,
    this.stamp,
    this.pathStep,
    this.sweep,
    this.mix,
  }) {
    if (!textureScale.isFinite || textureScale <= 0.0) {
      throw ArgumentError.value(
        textureScale,
        'textureScale',
        'BrushDab.textureScale must be finite and greater than 0.',
      );
    }
    _validateUnitIntervalFinite(textureDensity, 'textureDensity');
    if (dual case final dual?) {
      _validateUnitIntervalFinite(dual.density, 'dual.density');
    }
    if (second && dual == null) {
      throw ArgumentError.value(
        second,
        'second',
        'A second tip\'s dab belongs to a stroke with a second tip — give it '
            'the stroke\'s view.',
      );
    }
    _validateColor(color);
    _validateNonNegativeFinite(size, 'size');
    _validateUnitIntervalFinite(opacity, 'opacity');
    _validateUnitIntervalFinite(flow, 'flow');
    _validateUnitIntervalFinite(hardness, 'hardness');
    _validateUnitIntervalFinite(pressure, 'pressure');
    _validateFinite(tiltAzimuthDegrees, 'tiltAzimuthDegrees');
    _validateTilt(tiltAltitude, tiltAzimuthDegrees);
    _validateTwist(twistDegrees);
    _validateUnitIntervalFinite(speed, 'speed');
    _validateRoundness(roundness);
    _validateFinite(angleDegrees, 'angleDegrees');
    _validateSquareIsAxisAligned(tipShape, tipMask, roundness, angleDegrees);
    _validateSequence(sequence);
    _validatePathStep(pathStep);
  }

  final CanvasPoint center;
  final int color;
  final double size;
  final double opacity;
  final double flow;
  final double hardness;

  /// How it softens under a [hardness] of one ([BrushShape.falloff]).
  final BrushTipFalloff falloff;
  final BrushTipShape tipShape;
  final double pressure;

  /// How fast the pen was travelling when this dab was laid, normalized to
  /// 0..1 against `AppInputSettings.speedReferencePixelsPerSecond`.
  ///
  /// 🚨**NORMALIZED AT THE DOOR, like pressure and tilt.** The raw px/s never
  /// reaches a dab, because a reader holding raw pixels would have to divide
  /// by the ceiling itself to mean anything — sixteen readers, sixteen
  /// chances to divide by a different one. The pen door divides once
  /// (`AppInput.normalizedSpeed`) and everything downstream reads a plain
  /// 0..1, exactly as it does for the other two.
  ///
  /// ⚠️Speed is a property of the MOVE, not of the point: every dab placed
  /// along one segment carries that segment's speed. 0.0 is a pen that has
  /// just landed and has no move behind it yet.
  /// ↩️This lived on `BrushInputSample.speed` until that model went with the
  /// offline path that built it — nothing in the app ever did.
  final double speed;

  /// Which way the pen's top leaned, in degrees clockwise from +x — the
  /// convention every source is converted into (`PenLean`). Meaningless
  /// while [tiltAltitude] is 1.0 — an upright pen leans nowhere — and
  /// REQUIRED to be 0 when it is null, so "the device said nothing" has
  /// exactly one spelling (the constructor checks).
  final double tiltAzimuthDegrees;

  /// How upright the pen was: 1.0 vertical, 0.0 flat on the surface — or
  /// NULL when the device reported no tilt at all.
  ///
  /// 🚨NULL IS NOT 1.0, and telling them apart is the whole point (유저
  /// 2026-09-09, `brush-tilt-no-device-Q1` 답 1: 「기울기 못 재는 기기에서는
  /// 傾き 소스를 건너뛴다」, 「1번이 구조적으로 맞아보여서」). A mouse and an
  /// upright pen used to arrive as the same number, so an imported brush with
  /// a 0% tilt minimum drew nothing at all on a mouse and the screen could
  /// not say why. Absence makes `brushInputValue` answer null, and
  /// `brushInputFactor` skips a source it cannot answer for — the
  /// contribution is exactly 1.0 and the brush draws at its base.
  final double? tiltAltitude;

  /// How far the pen was turned about its own barrel, in degrees 0..360
  /// clockwise — the roll a Wacom Art Pen reports (F-176-Q9, Clip Studio's
  /// ペン軸の回転) — or NULL when the device reported none, which is every
  /// pen whose barrel does not turn. Null is not 0°, as [tiltAltitude]'s
  /// null is not upright.
  final double? twistDegrees;

  final int sequence;

  /// Minor-to-major axis ratio of the tip in (0, 1]: 1.0 keeps the classic
  /// circle/square, smaller values flatten it into an ellipse/rectangle.
  final double roundness;

  /// Visual counterclockwise rotation of the tip's major axis from the
  /// horizontal, in degrees. Meaningless for a full-round circle.
  final double angleDegrees;

  /// Sampled (bitmap) tip; when set it overrides [tipShape] and [hardness]
  /// and coverage comes from bilinear-sampling the mask in tip space.
  final BrushTipMask? tipMask;

  /// How the stroke shows its second tip — carried by EVERY dab of a stroke
  /// that has one, the first tip's and the second's alike, null on every
  /// dab of a stroke that has none. The law is beside `dualViewAlpha` (ABI
  /// 60): the second tip is a second stroke along the same path, piling on
  /// a plane of its own ([second]), and what the stroke shows is the two
  /// planes through this view.
  final BrushDualView? dual;

  /// Whether this is a dab of the second tip's stroke: its [tipMask] is the
  /// second tip, and it piles on the stroke's second plane — over, as any
  /// dab piles over its alpha — and paints no colour of its own.
  final bool second;

  /// Whether the stroke keeps the darkest of its dabs at each pixel instead
  /// of piling them up ([BrushShape.keepsDarkestDab]): one of them raises it
  /// to its own height and no further, so however close they lie and however
  /// often the stroke crosses itself it stands no higher than one.
  final bool keepsDarkest;

  /// Paper texture: a mask tiled in CANVAS space (anchored to the canvas,
  /// no per-dab phase) whose sample darkens coverage by [textureDensity]:
  /// `coverage *= (1 - density) + density * sample`. Tile period =
  /// `textureMask.width * textureScale` canvas pixels, down by its height.
  final BrushTipMask? textureMask;
  final double textureScale;

  /// Whether the whole stroke takes its paper once ([BrushShape.
  /// textureOnStroke]), not each dab: every dab of the stroke says so, at one
  /// [textureDensity].
  final bool textureOnStroke;
  final double textureDensity;

  /// How [textureMask] meets the coverage — the multiply above, or the
  /// paper's height cutting the silhouette (F-451) — see
  /// [BrushTextureMode].
  final BrushTextureMode textureMode;

  /// How hard this dab's edge lands — see [BrushAntiAlias]. Resolved at
  /// placement from the brush, so the rasterizers never look it up.
  final BrushAntiAlias antiAlias;

  /// Erase mode: the dab's coverage REMOVES destination alpha
  /// (destination-out) instead of painting color over it. The color still
  /// supplies the source alpha; RGB is ignored.
  final bool erase;

  /// Blur mode (I-75 흐리기): the dab lays no colour — it moves the picture
  /// under it toward that picture blurred, by what it would have laid as
  /// paint ([color] is ignored). It rides the dab as [erase] does, so a
  /// stroke re-derived from its dabs — the commit after the cel moved, 확정
  /// on another cel — knows what it was. Never set together with [erase]:
  /// the eraser's law wins (`BrushEditCanvasInputSettings.blurs`). The law
  /// is beside `BrushBlurPicture`.
  final bool blurs;

  /// A mixing brush's dab: it MOVES the canvas under it toward [color] —
  /// as thick as that colour's alpha says — by what it would have laid as
  /// paint, where another lies over it. A thin one thins the ink it meets
  /// (card a-mixing-brush-mixes-as-clip-studio-does, 2027-01-01: Clip
  /// Studio's does). It rides the dab as [blurs] does, and is kept with it:
  /// a dab stored before there was one lies over the cel as it did.
  final bool mixes;

  /// Whether it is the first its mixing brush's stroke laid: that one picks
  /// up what it lays from under itself, and lays bare canvas as thick as the
  /// paint is, where each after it moves the canvas half way (Clip Studio's,
  /// dab.wgsl `dab_moved`).
  final bool opens;

  /// Whether a stroke of such dabs rewrites the cel it is drawn on, a
  /// picture made of that its own, where another's ink lies over it.
  bool get rewritesTheCel => blurs || mixes;

  /// RGBA stamp (R14-④ bitmap lift): when set, the dab draws the stamp's
  /// pixels 1:1 source-over centered on [center] (no resampling; [opacity]
  /// still modulates, [erase] still clears) and every tip and texture field
  /// is ignored. [size] is max(stamp.width, stamp.height) by convention;
  /// the dab's reach is the stamp's landing rect (`dirtyRegionForBrushDab`).
  final BrushStampImage? stamp;

  /// Whether this lands as [other] does where both are a float's stamp: the
  /// very pixels ([stamp]) at the same place ([center]) — what a landing
  /// made of one is a landing of the other. The float's preview, a lifted
  /// cel's landing shown and a confirm's landing worked out ahead all ask
  /// it so.
  bool landsAs(BrushDab other) =>
      identical(stamp, other.stamp) && center == other.center;

  /// How long a stretch of the stroke this dab stands for, in canvas
  /// pixels — the step the interpolator laid it at. NULL for the dab that
  /// opens a stroke (a tap is only that), for a dab not laid along a path,
  /// and for every dab of a brush that lays its stamps whole
  /// (`BrushShape.flowBySpacing`).
  ///
  /// 🚨★★★EVERY DAB LAYS WHAT THIS STEP IS WORTH (유저 2026-10-01
  /// `one-pixel-steps-change-a-brush-with-its-size` A: 「엔진이 쌓임을 환산 —
  /// 크기와 무관하게(클튜처럼)」, Q2 「환산은 커널에서 — 모든 브러시」): the
  /// steps floor at one pixel, so a big brush lays far more stamps per width
  /// than a small one and piled up darker and harder-edged for it. The
  /// kernels even that out on the laid alpha (`stampShareOf`).
  final double? pathStep;

  /// The stretch this dab sweeps, its tip laid at every step of the spacing
  /// along it — null for a dab that is one stamp, where it stands.
  ///
  /// 🚨★★★A DAB IS NOT A STAMP (F-725, 유저 2026-12-19: 「지금 5%고정이라
  /// 너무 점끼리 끊김」 · 「1%도 업계표준 1%가 아닐 가능성이 있다는점」). What
  /// changes along a stroke — its pressure, its way, the ground a mixing
  /// brush picks up — is read a dab ([BrushDabWalk]), and the tip is
  /// laid between two of them as close as the spacing says, by the engine
  /// (dab.wgsl `dab_source`). A brush that deals each dab its own tip or
  /// place has none: each of its dabs is one throw
  /// ([BrushShape.dealsEachDab]).
  final BrushDabSweep? sweep;

  /// A mixing brush's dab whose colour the engine resolves as the stroke
  /// goes: it lays the colour of this step of the stroke's chain, not
  /// [color] — the drawing colour it was made with. A symmetry's copies
  /// share their dab's. Pen-up bakes the colour, and how thick it lay, in and lets this go
  /// ([mixedAs]): a dab kept, stored or laid again holds its colour, and
  /// this is never stored.
  final BrushDabMix? mix;

  /// This dab laying [argb], the colour its [mix] step resolved, as its
  /// own.
  BrushDab mixedAs(int argb) => copyWith(color: argb, mix: null);

  /// This dab as a tool set to [blend] lays it.
  ///
  /// 🚨ERASE rides a flag on the DAB, not the blend mode — the materializer
  /// reads [erase] per dab and the erase blend takes the plain path, so a
  /// dab handed over with the mode alone paints where it should clear. A
  /// stamp is built with no opinion about erasing (a fill's pieces, a cut
  /// piece), so every road that lands one asks here: the bucket's tap, an
  /// area ([BrushBlendMode.erase] is what makes 사각형/올가미 지우개 out of
  /// the fill tool) and the stamp tool's door. The trap was hit three
  /// times, a caller each, while each wrote this line for itself.
  BrushDab underBlend(BrushBlendMode blend) =>
      blend == BrushBlendMode.erase ? copyWith(erase: true) : this;

  BrushDab copyWith({
    CanvasPoint? center,
    int? color,
    double? size,
    double? opacity,
    double? flow,
    double? hardness,
    BrushTipFalloff? falloff,
    BrushTipShape? tipShape,
    double? pressure,
    int? sequence,
    double? tiltAzimuthDegrees,
    double? tiltAltitude,
    double? twistDegrees,
    double? speed,
    double? roundness,
    double? angleDegrees,
    BrushTipMask? tipMask,
    BrushDualView? dual,
    bool? second,
    bool? keepsDarkest,
    BrushTipMask? textureMask,
    double? textureScale,
    bool? textureOnStroke,
    double? textureDensity,
    BrushTextureMode? textureMode,
    BrushAntiAlias? antiAlias,
    bool? erase,
    bool? blurs,
    bool? mixes,
    bool? opens,
    BrushStampImage? stamp,
    double? pathStep,
    Object? sweep = _same,
    Object? mix = _same,
  }) {
    return BrushDab(
      center: center ?? this.center,
      color: color ?? this.color,
      size: size ?? this.size,
      opacity: opacity ?? this.opacity,
      flow: flow ?? this.flow,
      hardness: hardness ?? this.hardness,
      falloff: falloff ?? this.falloff,
      tipShape: tipShape ?? this.tipShape,
      pressure: pressure ?? this.pressure,
      sequence: sequence ?? this.sequence,
      tiltAzimuthDegrees: tiltAzimuthDegrees ?? this.tiltAzimuthDegrees,
      tiltAltitude: tiltAltitude ?? this.tiltAltitude,
      twistDegrees: twistDegrees ?? this.twistDegrees,
      speed: speed ?? this.speed,
      roundness: roundness ?? this.roundness,
      angleDegrees: angleDegrees ?? this.angleDegrees,
      tipMask: tipMask ?? this.tipMask,
      dual: dual ?? this.dual,
      second: second ?? this.second,
      keepsDarkest: keepsDarkest ?? this.keepsDarkest,
      textureMask: textureMask ?? this.textureMask,
      textureScale: textureScale ?? this.textureScale,
      textureOnStroke: textureOnStroke ?? this.textureOnStroke,
      textureDensity: textureDensity ?? this.textureDensity,
      textureMode: textureMode ?? this.textureMode,
      antiAlias: antiAlias ?? this.antiAlias,
      erase: erase ?? this.erase,
      blurs: blurs ?? this.blurs,
      mixes: mixes ?? this.mixes,
      opens: opens ?? this.opens,
      stamp: stamp ?? this.stamp,
      pathStep: pathStep ?? this.pathStep,
      sweep: identical(sweep, _same) ? this.sweep : sweep as BrushDabSweep?,
      mix: identical(mix, _same) ? this.mix : mix as BrushDabMix?,
    );
  }

  /// [copyWith]'s [mix] or [sweep] left as it is — null lets it go.
  static const Object _same = Object();

  Map<String, dynamic> toJson() => {
    'center': center.toJson(),
    'color': color,
    'size': size,
    'opacity': opacity,
    'flow': flow,
    'hardness': hardness,
    ...falloff.toJson(),
    // ⛔Omitted at the resting value: a brush dab is never square now, so
    // every stroke a brush records is byte-identical without this key. The
    // FILL, selection-lift and cut-stamp verbs still write it.
    if (tipShape != BrushTipShape.round) 'tipShape': tipShape.toJson(),
    'pressure': pressure,
    'sequence': sequence,
    // ⚠️Absent when the device reported none, which is also how a stroke
    // recorded before tilt existed reads back — the key is simply not there.
    if (tiltAltitude != null) 'tiltAltitude': tiltAltitude,
    if (tiltAzimuthDegrees != 0.0) 'tiltAzimuthDegrees': tiltAzimuthDegrees,
    if (twistDegrees != null) 'twistDegrees': twistDegrees,
    if (speed != 0.0) 'speed': speed,
    'roundness': roundness,
    'angleDegrees': angleDegrees,
    if (tipMask != null) 'tipMask': tipMask!.toJson(),
    if (dual != null) 'dual': dual!.toJson(),
    if (second) 'second': true,
    if (keepsDarkest) 'keepsDarkest': true,
    if (textureMask != null) 'textureMask': textureMask!.toJson(),
    'textureScale': textureScale,
    if (textureOnStroke) 'textureOnStroke': true,
    'textureDensity': textureDensity,
    if (textureMode != BrushTextureMode.multiply)
      'textureMode': textureMode.name,
    if (antiAlias != BrushAntiAlias.high) 'antiAlias': antiAlias.name,
    if (erase) 'erase': true,
    if (blurs) 'blurs': true,
    if (mixes) 'mixes': true,
    if (opens) 'opens': true,
    if (stamp != null) 'stamp': stamp!.toJson(),
    if (pathStep != null) 'pathStep': pathStep,
    if (sweep != null) 'sweep': sweep!.toJson(),
  };

  factory BrushDab.fromJson(Map<String, dynamic> json) {
    return BrushDab(
      center: CanvasPoint.fromJson(json['center'] as Map<String, dynamic>),
      color: json['color'] as int? ?? 0xFF000000,
      size: (json['size'] as num).toDouble(),
      opacity: (json['opacity'] as num).toDouble(),
      flow: (json['flow'] as num).toDouble(),
      hardness: (json['hardness'] as num).toDouble(),
      falloff: BrushTipFalloff.fromJson(json),
      tipShape: BrushTipShape.fromJson(json['tipShape']),
      pressure: (json['pressure'] as num).toDouble(),
      sequence: json['sequence'] as int,
      tiltAzimuthDegrees:
          (json['tiltAzimuthDegrees'] as num?)?.toDouble() ?? 0.0,
      tiltAltitude: (json['tiltAltitude'] as num?)?.toDouble(),
      twistDegrees: (json['twistDegrees'] as num?)?.toDouble(),
      speed: (json['speed'] as num?)?.toDouble() ?? 0.0,
      roundness: (json['roundness'] as num?)?.toDouble() ?? 1.0,
      angleDegrees: (json['angleDegrees'] as num?)?.toDouble() ?? 0.0,
      tipMask: json['tipMask'] == null
          ? null
          : BrushTipMask.fromJson(json['tipMask'] as Map<String, dynamic>),
      dual: json['dual'] == null
          ? null
          : BrushDualView.fromJson(json['dual'] as Map<String, dynamic>),
      second: json['second'] as bool? ?? false,
      keepsDarkest: json['keepsDarkest'] as bool? ?? false,
      textureMask: json['textureMask'] == null
          ? null
          : BrushTipMask.fromJson(json['textureMask'] as Map<String, dynamic>),
      textureScale: (json['textureScale'] as num?)?.toDouble() ?? 1.0,
      textureOnStroke: json['textureOnStroke'] as bool? ?? false,
      textureDensity: (json['textureDensity'] as num?)?.toDouble() ?? 1.0,
      textureMode: BrushTextureMode.fromName(json['textureMode']),
      antiAlias:
          BrushAntiAlias.named(json['antiAlias'] as String?) ??
          BrushAntiAlias.high,
      erase: json['erase'] as bool? ?? false,
      blurs: json['blurs'] as bool? ?? false,
      mixes: json['mixes'] as bool? ?? false,
      opens: json['opens'] as bool? ?? false,
      stamp: json['stamp'] == null
          ? null
          : BrushStampImage.fromJson(json['stamp'] as Map<String, dynamic>),
      pathStep: (json['pathStep'] as num?)?.toDouble(),
      sweep: json['sweep'] == null
          ? null
          : BrushDabSweep.fromJson(json['sweep'] as Map<String, dynamic>),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BrushDab &&
          other.center == center &&
          other.color == color &&
          other.size == size &&
          other.opacity == opacity &&
          other.flow == flow &&
          other.hardness == hardness &&
          other.falloff == falloff &&
          other.tipShape == tipShape &&
          other.pressure == pressure &&
          other.sequence == sequence &&
          other.tiltAzimuthDegrees == tiltAzimuthDegrees &&
          other.tiltAltitude == tiltAltitude &&
          other.twistDegrees == twistDegrees &&
          other.speed == speed &&
          other.roundness == roundness &&
          other.angleDegrees == angleDegrees &&
          other.tipMask == tipMask &&
          other.dual == dual &&
          other.second == second &&
          other.keepsDarkest == keepsDarkest &&
          other.textureMask == textureMask &&
          other.textureScale == textureScale &&
          other.textureOnStroke == textureOnStroke &&
          other.textureDensity == textureDensity &&
          other.textureMode == textureMode &&
          other.antiAlias == antiAlias &&
          other.erase == erase &&
          other.blurs == blurs &&
          other.mixes == mixes &&
          other.opens == opens &&
          other.stamp == stamp &&
          other.pathStep == pathStep &&
          other.sweep == sweep &&
          other.mix == mix;

  @override
  int get hashCode => Object.hashAll([
    center,
    color,
    size,
    opacity,
    flow,
    hardness,
    falloff,
    tipShape,
    pressure,
    sequence,
    tiltAzimuthDegrees,
    tiltAltitude,
    twistDegrees,
    speed,
    roundness,
    angleDegrees,
    tipMask,
    dual,
    second,
    keepsDarkest,
    textureMask,
    textureScale,
    textureOnStroke,
    textureDensity,
    textureMode,
    antiAlias,
    erase,
    blurs,
    mixes,
    opens,
    stamp,
    pathStep,
    sweep,
    mix,
  ]);

  @override
  String toString() =>
      'BrushDab(center: $center, color: $color, size: $size, '
      'opacity: $opacity, flow: $flow, hardness: $hardness, '
      'falloff: $falloff, '
      'tipShape: $tipShape, pressure: $pressure, sequence: $sequence, '
      'roundness: $roundness, angleDegrees: $angleDegrees, '
      'tipMask: $tipMask)';
}

void _validateColor(int value) {
  if (value < 0 || value > 0xFFFFFFFF) {
    throw ArgumentError.value(
      value,
      'color',
      'BrushDab.color must be between 0 and 0xFFFFFFFF inclusive.',
    );
  }
}

void _validateNonNegativeFinite(double value, String fieldName) {
  if (!value.isFinite || value < 0.0) {
    throw ArgumentError.value(
      value,
      fieldName,
      'BrushDab.$fieldName must be finite and greater than or equal to 0.0.',
    );
  }
}

/// Tilt is ONE reading of two numbers, so it has ONE way to be absent.
///
/// ⛔Without this check a dab could carry an azimuth with no altitude —
/// a lean in a direction the pen never reported — and "the device said
/// nothing" would have two spellings. Two fields sharing one fact is how a
/// mutation walked out of the speed round untouched.
void _validateTilt(double? altitude, double azimuthDegrees) {
  if (altitude == null) {
    if (azimuthDegrees != 0.0) {
      throw ArgumentError.value(
        azimuthDegrees,
        'tiltAzimuthDegrees',
        'BrushDab.tiltAzimuthDegrees must be 0 when no tilt was reported.',
      );
    }
    return;
  }
  _validateUnitIntervalFinite(altitude, 'tiltAltitude');
}

/// A twist is once round, so it has one spelling of each turn.
void _validateTwist(double? degrees) {
  if (degrees != null &&
      (!degrees.isFinite || degrees < 0.0 || degrees >= 360.0)) {
    throw ArgumentError.value(
      degrees,
      'twistDegrees',
      'BrushDab.twistDegrees must be within [0, 360).',
    );
  }
}

void _validateUnitIntervalFinite(double value, String fieldName) {
  if (!value.isFinite || value < 0.0 || value > 1.0) {
    throw ArgumentError.value(
      value,
      fieldName,
      'BrushDab.$fieldName must be finite and between 0.0 and 1.0 inclusive.',
    );
  }
}

/// A SQUARE dab is always axis-aligned, and this is what makes that true
/// rather than merely observed.
///
/// 🚨A square dab is not a brush mark any more (유저 2026-09-09: 「포토샵이나
/// 클튜처럼 가자. 원이나 이미지」) — the only things that build one are the
/// FILL, the selection lift and the cut stamp, and each means "cover exactly
/// this rect". None of them squashes or rotates, and none goes through
/// `BrushStrokeDynamics`, so none can pick up roundness or angle jitter.
///
/// ⇒ The rotated-rect coverage path had no way to be reached. It existed in
/// THREE transcriptions — the Dart reference, the Dart kernel and the C
/// kernel's `QA_DAB_FLAG_ROTATED_RECT` — with a parity case keeping them in
/// step, which is a lot of machinery for a shape nothing can ask for. This
/// check is what lets it be DELETED rather than left unused: the state is
/// unrepresentable now, so a future caller finds out here instead of finding
/// a silently axis-aligned rectangle.
/// ⚠️MASKLESS squares only, which is exactly what the deleted path was gated
/// on (`tipMask == null && !isRound && …`). With a tip MASK the shape flag is
/// ignored entirely — the mask carries the footprint and the sampler squashes
/// and rotates it — so a masked dab may carry any roundness and angle, and a
/// rotated raster tip is a real brush (Graphite Stick is one).
void _validateSquareIsAxisAligned(
  BrushTipShape tipShape,
  BrushTipMask? tipMask,
  double roundness,
  double angleDegrees,
) {
  if (tipShape == BrushTipShape.round || tipMask != null) {
    return;
  }
  if (roundness != 1.0 || angleDegrees != 0.0) {
    throw ArgumentError.value(
      '$roundness/$angleDegrees',
      'roundness/angleDegrees',
      'A square BrushDab is the fill and stamp verbs\' "cover exactly this '
          'rect", so it must stay axis-aligned: roundness 1.0, angle 0.',
    );
  }
}

void _validateRoundness(double value) {
  if (!value.isFinite || value <= 0.0 || value > 1.0) {
    throw ArgumentError.value(
      value,
      'roundness',
      'BrushDab.roundness must be finite and in (0.0, 1.0].',
    );
  }
}

void _validateFinite(double value, String fieldName) {
  if (!value.isFinite) {
    throw ArgumentError.value(
      value,
      fieldName,
      'BrushDab.$fieldName must be finite.',
    );
  }
}

void _validatePathStep(double? value) {
  if (value != null && (!value.isFinite || value <= 0.0)) {
    throw ArgumentError.value(
      value,
      'pathStep',
      'BrushDab.pathStep must be finite and greater than 0, or null.',
    );
  }
}

void _validateSequence(int value) {
  if (value < 0) {
    throw ArgumentError.value(
      value,
      'sequence',
      'BrushDab.sequence must be greater than or equal to 0.',
    );
  }
}

/// How a stroke with a second tip shows its two planes — the first tip's
/// alpha combined with the second tip's through [compositeMode] at
/// [density] (`dualViewAlpha`, and [BrushDab.dual]).
///
/// 🚨Both formats say a second tip has a mode and ours had none. Clip
/// Studio writes `DualBrushCompositeMode` (the 合成モード menu index — 1 and
/// 12 found in the user's own files) and Photoshop writes `dualBrush.BlnM`
/// (eight four-char codes across 765 brushes). We multiplied and only
/// multiplied, so both were cut off at the same place.
///
/// ⛔[SeparableBlendMode], not [BrushBlendMode]: this combines two
/// COVERAGES, and the porter-duff heads (`color`/`behind`/`erase`) answer a
/// question about pixels and alpha that a pair of coverages does not ask.
/// The importers already map their formats to [BrushBlendMode] and take
/// `.separable` from there, so nothing new decodes anything.
///
/// ⚠️[SeparableBlendMode.multiply] is the default AND its own line in every
/// transcription of the view — the general form is the same NUMBER and not
/// the same BYTES.
class BrushDualView {
  const BrushDualView({
    this.compositeMode = SeparableBlendMode.multiply,
    this.density = 1.0,
  });

  factory BrushDualView.fromJson(Map<String, dynamic> json) => BrushDualView(
    compositeMode:
        SeparableBlendMode.forName((json['compositeMode'] as String?) ?? '') ??
        SeparableBlendMode.multiply,
    density: (json['density'] as num?)?.toDouble() ?? 1.0,
  );

  final SeparableBlendMode compositeMode;

  /// How hard the second tip bites: at 0 the stroke shows its first tip
  /// alone, at 1 the combination whole.
  final double density;

  Map<String, dynamic> toJson() => {
    if (compositeMode != SeparableBlendMode.multiply)
      'compositeMode': compositeMode.name,
    if (density != 1.0) 'density': density,
  };

  @override
  bool operator ==(Object other) =>
      other is BrushDualView &&
      other.compositeMode == compositeMode &&
      other.density == density;

  @override
  int get hashCode => Object.hash(compositeMode, density);

  @override
  String toString() => 'BrushDualView($compositeMode, density: $density)';
}
