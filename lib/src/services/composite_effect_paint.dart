import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter/painting.dart' show EdgeInsets;

import '../core/alike_maths.dart';
import '../core/argb_channels.dart';
import '../core/black_and_white.dart';
import '../core/channel_arithmetic.dart';
import '../core/channel_curves.dart';
import '../core/channel_shift.dart';
import '../core/channel_tables.dart';
import '../core/cell_noise.dart';
import '../core/cloud_noise.dart';
import '../core/color_change.dart';
import '../core/color_gradient.dart';
import '../core/color_matrix.dart';
import '../core/color_steps.dart';
import '../core/depth_within.dart';
import '../core/drawn_beam.dart';
import '../core/four_colors.dart';
import '../core/gradient_noise.dart' show GradientNoise;
import '../core/grey_tone.dart';
import '../core/halftone.dart';
import '../core/grain.dart';
import '../core/hls_change.dart';
import '../core/ink_fade.dart';
import '../core/laid_pattern.dart';
import '../core/let_go.dart' show Pinning;
import '../core/light_band.dart';
import '../core/lit_rim.dart';
import '../core/moved_about.dart';
import '../core/photo_filter.dart';
import '../core/picture_by_rows.dart';
import '../core/picture_cast.dart';
import '../core/pixel_law.dart';
import '../core/place_law.dart';
import '../core/placed_picture.dart';
import '../core/point_bounds.dart';
import '../core/polar_turn.dart';
import '../core/rough_edge.dart';
import '../core/round_law.dart';
import '../core/selective_color.dart';
import '../core/soft_edge.dart';
import '../core/speed_lines.dart';
import '../core/stirred_about.dart';
import '../core/tiled_wall.dart';
import '../core/told_by_a_row.dart';
import '../core/turn_trig.dart';
import '../core/unmult.dart';
import '../core/vibrance.dart';
import '../core/warp_style.dart';
import '../core/warped_patch.dart';
import '../core/wave_shape.dart';
import '../core/wipe_shape.dart';
import '../models/canvas_point.dart';
import '../models/canvas_size.dart';
import '../models/color_strip.dart';
import '../models/fx_plugin_run.dart' show FxPluginReach;
import '../models/layer_blend_mode.dart' show LayerBlendMode;
import '../models/layer_effect.dart';
import '../models/levels_channel.dart';
import '../models/layer_id.dart';
import '../models/mesh_shape.dart';
import '../models/mesh_surface.dart';
import '../models/pasteboard_bounds.dart' show PasteboardBounds;
import '../models/vignette_shape.dart';
import 'camera_lens_blur_passes.dart';
import 'canvas_selection.dart' show solveHomography;
import 'cel_source_effect_pass.dart';
import 'directional_blur_passes.dart';
import 'drop_shadow.dart';
import 'effect_operation.dart';
import 'fx_plugin_values.dart' show fxPluginRowsOf, fxPluginValuesOf;
import 'glow.dart';
import 'shaded_passes.dart';

/// How far past its own coverage a blur of [radius] paints. Used to outset
/// `saveLayer` bounds so a group's blur is not clipped at the buffer edge.
double blurSpreadForRadius(double radius) => radius;

/// An alpha-only colour: black at [opacity], which a `Paint` reads purely as
/// a multiplier over whatever it draws.
///
/// ⛔CLAMPED HERE, because `ui.Color.fromRGBO` does NOT — its constructor is
/// `a = opacity`, stored raw, so 1.5 stays 1.5 and −0.2 stays −0.2, and what
/// a backend makes of an alpha outside the unit range is its own business.
/// `Layer.opacity` is a bare `double` off the JSON with no model guard.
ui.Color alphaOnly(double opacity) =>
    ui.Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0));

/// The single folded matrix for a COLOUR-ONLY chain; null as soon as the
/// chain holds anything a matrix cannot say — a blur, which reads past the
/// pixel, or a colour key, which rides the raster — and null for a chain
/// with no colour in it at all.
///
/// STRICT on purpose: a caller that gets a matrix may paint it INSTEAD of
/// the chain, so answering "here is the colour part" for a chain with
/// anything else in it would silently drop the rest. The adjustment scope
/// relies on that to fold its MIX into the matrix
/// ([lerpColorMatrixFromIdentity]) and paint one pass. ↩️It asked after a
/// blur alone, so an adjustment's key went unpainted below full mix —
/// keyed at 100 % and gone at 99.
List<double>? resolveColorOnlyMatrix(List<ResolvedLayerEffect> effects) {
  List<double>? matrix;
  for (final effect in effects) {
    if (effect.kind.spreadsPixels) {
      return null;
    }
    switch (_paintPartOf(effect)) {
      case _ColourPart(ofWhatShows: true) when matrix != null:
        return null;
      case _ColourPart(:final next):
        matrix = matrix == null ? next : composeColorMatrices(next, matrix);
      case _NoPart():
        break;
      case _:
        return null;
    }
  }
  return matrix;
}

/// ONE straight pixel through [effects] IN THEIR ORDER — what the composite
/// draws there, as the eyedropper reads it: a colour effect's matrix, a key
/// over its run's input ([resolveCompositeEffectPlan]'s runs — the keys
/// standing together), and the spatial ones skipped: one pixel cannot
/// reach its neighbours, and dropping the colour with them would be
/// strictly worse. Its masks have cut the pixel it is handed
/// (`maskedShareAt`).
///
/// ↩️The eyedropper ran every key first and every matrix after, which read
/// a key under a colour effect as if it stood above it — and every key of
/// the chain as one run.
///
/// [on] is which pixel it is, of the paper the chain runs on: a gradient
/// colours it by where it lies, and grain throws it so.
///
/// The colour may come in between bytes — a stack an adjustment grades is
/// laid up from many rows — and the alpha comes out a byte, as a raster
/// holds it.
({double red, double green, double blue, int alpha}) pixelThroughChain(
  List<ResolvedLayerEffect> effects, {
  required num red,
  required num green,
  required num blue,
  required num alpha,
  required PixelOfPaper on,
}) {
  var (r, g, b) = (red.toDouble(), green.toDouble(), blue.toDouble());
  var a = _byte(alpha.toDouble());
  int? runInput;
  for (final effect in effects) {
    final key = CelColorKey.fromResolved(effect);
    if (key == null) {
      runInput = null;
      final part = _paintPartOf(effect);
      if (part is _ColourPart) {
        final filtered = applyColorMatrixToStraightColor(
          part.next,
          r,
          g,
          b,
          a.toDouble(),
        );
        (r, g, b) = (filtered.r, filtered.g, filtered.b);
        a = _byte(filtered.a);
      } else if (switch (part) {
        _PixelPart(:final made) => made.through,
        _SpatialPart(:final byPixel) => byPixel,
        _ => null,
      } case final through?) {
        final shown = through(
          (red: _wide(r), green: _wide(g), blue: _wide(b), alpha: a * 257),
          on,
        );
        final laid = _laidOver((r, g, b, a), shown, effect.effectOpacity);
        (r, g, b) = laid.colour;
        a = laid.alpha;
      }
    } else if (!key.isNoOp) {
      runInput ??= a;
      a = key.alphaFor(_byte(r), _byte(g), _byte(b), a, original: runInput);
    }
  }
  return (red: r, green: g, blue: b, alpha: a);
}

/// A pixel, and the paper it is of.
typedef PixelOfPaper = ({CanvasSize paper, int x, int y});

/// Whether it lies on that, and not beside it.
bool _liesOnIt(PixelOfPaper of) =>
    of.x >= 0 && of.y >= 0 && of.x < of.paper.width && of.y < of.paper.height;

int _byte(double channel) => channel.round().clamp(0, 255);

/// [channel] on the engine's 16-bit scale.
int _wide(double channel) => (channel * 257).round().clamp(0, 65535);

/// What an op [made] of [pixel], on the engine's 16-bit scale as its op runs
/// it, laid with what it was at [share] of it — each colour by how much its
/// own alpha covers, as the engine mixes the two.
({(double, double, double) colour, int alpha}) _laidOver(
  (double, double, double, int) pixel,
  WidePixel made,
  double share,
) {
  final (r, g, b, a) = pixel;
  final (kept, laid) = (a * (1 - share), made.alpha / 257 * share);
  if (kept + laid == 0) {
    return (colour: (r, g, b), alpha: 0);
  }
  double mixed(double was, int is_) =>
      (was * kept + is_ / 257 * laid) / (kept + laid);
  return (
    colour: (mixed(r, made.red), mixed(g, made.green), mixed(b, made.blue)),
    alpha: _byte(kept + laid),
  );
}

/// What ONE sampled effect is to a paint — the one place each kind's paint
/// is written (I-132 「fx 하나 = 한 곳」): a colour matrix, a spatial filter, or
/// nothing a paint can carry. Every reader of a chain — the plan
/// ([paintedEffectsOf]), an adjustment's one pass
/// ([resolveColorOnlyMatrix]) and the eyedropper ([pixelThroughChain]) —
/// asks it, so a colour kind's matrix is spelled once. ↩️Each wrote its own
/// switch, the matrices twice.
sealed class _PaintPart {
  const _PaintPart();
}

final class _ColourPart extends _PaintPart {
  const _ColourPart(this.next, {this.ofWhatShows = false});

  final List<double> next;

  /// Whether it recolours the pixels as they SHOW — what the effects before
  /// it made, cut to what a pixel holds. Such a colour is never folded onto
  /// the one before: the fold carries a brightening past white, and white
  /// itself came out past the sub colour ([EffectKind.layerColor], a
  /// [EffectKind.tint] or [EffectKind.fill] at part of its strength).
  final bool ofWhatShows;
}

/// Each pixel made another by itself and where it lies, as no matrix makes
/// it: an op of its own ([PaintedByPixel]).
final class _PixelPart extends _PaintPart {
  const _PixelPart(this.made);

  /// One whose pixel's colour alone is made another, by [law].
  _PixelPart.of(PixelLaw law) : made = PaintedLaw(law);

  final PaintedByPixel made;
}

/// The part a paint carries past colour, one op after another: a Gaussian —
/// or a glow's three, its bright part, that blurred, and the light laid
/// with its picture.
final class _SpatialPart extends _PaintPart {
  const _SpatialPart(this.made, {this.byPixel});

  final List<PaintedEffect> made;

  /// What the eyedropper's one pixel is through it, where that is told by
  /// the pixel alone ([pixelThroughChain]): a tritone's, and a matte's
  /// ([_mattePart]).
  final WidePixel Function(WidePixel pixel, PixelOfPaper on)? byPixel;
}

/// A sample that changes no pixel though its values are not its defaults.
final class _NoPart extends _PaintPart {
  const _NoPart();
}

/// A kind a fragment shader draws over a whole raster, in [passes], because
/// it reads past the pixel and no `ui.ImageFilter` carries it — a step of
/// its own ([ShadedEffect]).
final class _StepPart extends _PaintPart {
  const _StepPart(this.passes);

  final List<ShadedPass> passes;
}

/// A blur that reads past the paper's edge as its [BlurEdge] has it and
/// paints no further than it — AE's Repeat Edge Pixels, Resolve's Border
/// Type ([PaperEdgeEffect]): its filter reads past the edge of the image
/// it is drawn with, so it is drawn over the paper cut out alone, a step of
/// its own.
final class _PaperEdgePart extends _PaintPart {
  const _PaperEdgePart(this.made);

  /// The blur, or blurs, and what is laid of each.
  final List<PaintedEffect> made;
}

/// A mosaic: a step of its own, its blocks counted from the paper
/// ([MosaicEffect]).
final class _MosaicPart extends _PaintPart {
  const _MosaicPart();
}

/// A median: a step of its own, its squares cut at the paper's edge
/// ([MedianEffect]).
final class _MedianPart extends _PaintPart {
  const _MedianPart();
}

/// What reads each pixel from another place, by where on the paper it lies: a
/// step of its own ([MovedEffect]) — no [law] where it is asked with no
/// paper, by a reader that does no spatial work and skips it.
final class _MovedPart extends _PaintPart {
  const _MovedPart(this.law, {this.laid = 1, this.over});

  final PlaceLaw? law;

  /// How much of what the law makes is laid over what it was handed, 0…1.
  final double laid;

  /// What a lens is laid over the picture by ([MovedEffect.over]).
  final EffectOperation? over;
}

/// What another row's picture tells each pixel of: a step of its own
/// ([ToldEffect]) — no [law] where it is asked with no paper, as
/// [_MovedPart]'s.
final class _ToldPart extends _PaintPart {
  const _ToldPart(this.law);

  final ToldByARow? law;
}

/// A plugin's effect: a step of its own over the picture before it, read
/// back from the GPU ([PluginEffect]), [reach] past its input.
final class _PluginPart extends _PaintPart {
  const _PluginPart({required this.reach});

  /// How far past itself it reads to each side, as its plugin says.
  final EdgeInsets reach;
}

/// A kind no paint carries: the chain is split before a paint is resolved.
final class _SplitPart extends _PaintPart {
  const _SplitPart(this.splitBy);

  /// What takes it out of the chain — the assert's word to a route that
  /// resolved a chain without splitting it.
  final String splitBy;
}

/// [paper] is where the paper lies — what a radial blur's centre stands on
/// ([_radialBlurPart]); a reader that does no spatial work at all, the
/// eyedropper's, asks without one.
///
/// 🚨IN CANVAS PIXELS, a canvas pixel a pixel: the engine runs a chain at
/// the canvas's own. ↩️A draw space scaled what reaches past the pixel
/// (`DrawSpace`, 유저 2026-08-28 「남은 개선안까지 깔끔하게가자」): Skia mapped a
/// sigma through a canvas-space CTM, and the playback cache rastered pre-
/// scaled with none, till every row stood on the engine and the Flutter
/// chain went (the-flutter-fx-chain-is-a-second-chain).
_PaintPart _paintPartOf(ResolvedLayerEffect effect, {ui.Rect? paper}) {
  // An effect that changes no pixel is no part, whatever its kind
  // ([ResolvedLayerEffect.isNoOp]: its defaults, or its strength of nothing).
  if (effect.isNoOp) {
    return const _NoPart();
  }
  return switch (effect.kind) {
    EffectKind.brightnessContrast => _colourPart(
      effect,
      brightnessContrastMatrix(
        brightness: effect.parameter('brightness'),
        contrast: effect.parameter('contrast'),
      ),
    ),
    EffectKind.hueSaturation => _colourPart(
      effect,
      hueSaturationMatrix(
        hueDegrees: effect.parameter('hue'),
        saturation: effect.parameter('saturation'),
        lightness: effect.parameter('lightness'),
      ),
    ),
    EffectKind.changeColor => _changePart(
      ColorChange.by(
        chosen: effect.color('colorToChange'),
        // The words of Match Colors, in order.
        choice: ColorChoice.values[effect.parameter('matchColors').round()],
        tolerance: effect.parameter('matchingTolerance') / 100,
        softness: effect.parameter('matchingSoftness') / 100,
        hueDegrees: effect.parameter('hueTransform'),
        lightness: effect.parameter('lightnessTransform') / 100,
        saturation: effect.parameter('saturationTransform') / 100,
        inverted: effect.flag('invertColorCorrectionMask'),
        // The words of View, in order: the picture, the mask.
        showsTheChoice: effect.parameter('changeColorView').round() == 1,
      ),
    ),
    EffectKind.changeToColor => _changePart(_changeToColor(effect)),
    EffectKind.leaveColor => _changePart(
      ColorChange.leave(
        kept: effect.color('colorToLeave'),
        // The words of Match Colors, in order.
        choice: ColorChoice.values[effect.parameter('matchColors').round()],
        tolerance: effect.parameter('leaveTolerance') / 100,
        softness: effect.parameter('edgeSoftness') / 100,
        amount: effect.parameter('amountToDecolor') / 100,
      ),
    ),
    EffectKind.channelMixer => _mixerPart(effect),
    EffectKind.arithmetic => _arithmeticPart(effect),
    EffectKind.levels => _levelsPart(effect),
    EffectKind.curves => _drawnCurvesPart(effect),
    EffectKind.colorBalance => _curvesPart(_balanceCurves(effect)),
    EffectKind.colorBalanceHls => _changePart(
      ColorChange.ofAll(
        hueDegrees: effect.parameter('hlsHue'),
        lightness: effect.parameter('hlsLightness') / 100,
        saturation: effect.parameter('hlsSaturation') / 100,
      ),
    ),
    EffectKind.invert => _invertPart(effect),
    EffectKind.blackAndWhite => _PixelPart.of(
      BlackAndWhite([
        for (final colour in const [
          'Reds',
          'Yellows',
          'Greens',
          'Cyans',
          'Blues',
          'Magentas',
        ])
          effect.parameter('grey$colour') / 100,
      ], tint: effect.flag('greyIsTinted') ? effect.color('greyTintColor') : null),
    ),
    EffectKind.photoFilter => _PixelPart.of(_photoFilterOf(effect)),
    EffectKind.vibrance => _vibrancePart(effect),
    EffectKind.selectiveColor => _selectivePart(effect),
    EffectKind.solidComposite => _PixelPart(PaintedSolid(effect)),
    EffectKind.beam || EffectKind.ellipse => _PixelPart(PaintedBeam(effect)),
    EffectKind.threshold => _PixelPart.of(
      ColorSteps.threshold(effect.parameter('thresholdLevel') / 255),
    ),
    EffectKind.posterize => _PixelPart.of(
      ColorSteps.posterize(effect.parameter('posterizeLevel').round()),
    ),
    EffectKind.shiftChannels => _PixelPart(PaintedShift(_shiftOf(effect))),
    EffectKind.exposure => _curvesPart(_exposureCurves(effect)),
    EffectKind.gammaPedestalGain => _curvesPart([
      for (final channel in _colourChannels)
        PedestalCurve(
          gamma: effect.parameter('${channel}Gamma'),
          pedestal: effect.parameter('${channel}Pedestal'),
          gain: effect.parameter('${channel}Gain'),
          blackStretch: effect.parameter('blackStretch'),
        ).of,
    ]),

    // AE's cuts to what a pixel holds between two effects, and a white
    // brightened past white would come out past the colour white goes to —
    // as under a layer colour ([_ColourPart.ofWhatShows]).
    EffectKind.tint => _colourPart(
      effect,
      lerpColorMatrixFromIdentity(
        layerColorMatrix(
          main: effect.color('mapBlackTo'),
          sub: effect.color('mapWhiteTo'),
        ),
        effect.parameter('amountToTint') / 100,
      ),
      ofWhatShows: true,
    ),
    EffectKind.tritone => _tonedPart(
      ColorStrip([
        (at: 0, color: effect.color('toneShadows')),
        (at: 0.5, color: effect.color('toneMidtones')),
        (at: 1, color: effect.color('toneHighlights')),
      ]),
      kept: effect.parameter('toneBlend'),
    ),
    EffectKind.gradientMap => _tonedPart(
      effect.strip('mapGradient'),
      kept: effect.parameter('mapGradientBlend'),
    ),
    EffectKind.fill => _colourPart(
      effect,
      fillMatrix(
        effect.color('fillColor'),
        opacity: effect.parameter('fillOpacity') / 100,
      ),
      ofWhatShows: true,
    ),
    EffectKind.gradientRamp => _gradientPart(effect),
    EffectKind.checkerboard ||
    EffectKind.grid ||
    EffectKind.circle ||
    EffectKind.vignette => _laidPart(effect, PaintedPattern(effect)),
    EffectKind.fourColorGradient => _laidPart(
      effect,
      PaintedFourColors(effect),
    ),
    EffectKind.fractalNoise => _laidPart(effect, PaintedClouds(effect)),
    EffectKind.cellPattern => _laidPart(effect, PaintedCells(effect)),
    EffectKind.focusLines ||
    EffectKind.speedLines => _laidPart(effect, PaintedLines(effect)),
    EffectKind.halftone => _PixelPart(PaintedHalftone(effect)),
    EffectKind.noise => _PixelPart(
      PaintedNoise(
        Grain(
          effect.parameter('noiseAmount') / 100,
          // A sample of a frame nobody named is the first's.
          frame: effect.frame ?? 0,
          coloured: effect.flag('useColorNoise'),
        ),
      ),
    ),
    EffectKind.layerColor => _ColourPart(
      layerColorMatrix(
        main: effect.color('layerColorMain'),
        sub: effect.color('layerColorSub'),
      ),
      ofWhatShows: true,
    ),
    EffectKind.blur => _blurPart(effect),
    EffectKind.directionalBlur => _directionalBlurPart(effect),
    EffectKind.radialBlur => _radialBlurPart(effect, paper),
    EffectKind.cameraLensBlur => _cameraLensBlurPart(effect, paper),
    EffectKind.fastBoxBlur => _boxBlurPart(effect),
    EffectKind.channelBlur => _channelBlurPart(effect),
    EffectKind.unsharpMask => _SpatialPart([
      GaussianBlur.soft(effect.parameter('unsharpRadius')),
      PaintedApart(
        amount: effect.parameter('unsharpAmount') / 100,
        threshold: effect.parameter('unsharpThreshold') / 255,
      ),
    ]),
    EffectKind.sharpen => _roundPart(
      RoundLaw.sharpen(effect.parameter('sharpenAmount') / 100),
    ),
    EffectKind.colorEmboss => _embossPart(effect, ofItsOwnColour: true),
    EffectKind.emboss => _embossPart(effect, ofItsOwnColour: false),
    EffectKind.findEdges => _edgesPart(effect),
    EffectKind.minimax => _minimaxPart(effect),
    EffectKind.mosaic => const _MosaicPart(),
    EffectKind.median =>
      effect.parameter('medianRadius').round() == 0
          ? const _NoPart()
          : const _MedianPart(),
    EffectKind.bulge ||
    EffectKind.ripple ||
    EffectKind.spherize ||
    EffectKind.twirl => _movingRoundPart(effect, paper),
    EffectKind.opticsCompensation ||
    EffectKind.waveWarp => _movingAllPart(effect, paper),
    EffectKind.cornerPin ||
    EffectKind.magnify ||
    EffectKind.mirror ||
    EffectKind.offset ||
    EffectKind.motionTile ||
    EffectKind.polarCoordinates ||
    EffectKind.meshWarp ||
    EffectKind.warp => _laidElsewherePart(effect, paper),
    EffectKind.displacementMap ||
    EffectKind.gradientWipe ||
    EffectKind.setMatte ||
    EffectKind.texturize ||
    EffectKind.compoundBlur => _toldPart(effect, paper),
    EffectKind.dropShadow => _shadowPart(effect),
    EffectKind.radialShadow => _radialShadowPart(effect, paper),
    EffectKind.transform => _transformedPart(effect, paper),
    EffectKind.turbulentDisplace => _stirredPart(effect, paper),
    EffectKind.bevelAlpha => _bevelPart(effect),
    EffectKind.roughenEdges => _roughPart(effect),
    EffectKind.bevelEdges => _PixelPart(PaintedRim(effect)),
    EffectKind.matteChoker => _matteChokePart(effect),
    EffectKind.simpleChoker => _chokePart(effect),
    EffectKind.linearWipe ||
    EffectKind.radialWipe ||
    EffectKind.venetianBlinds ||
    EffectKind.irisWipe => _wipePart(effect),
    EffectKind.lumaKey => _lumaKeyPart(effect),
    EffectKind.unmult => _PixelPart(PaintedUnmult(_unmultOf(effect))),
    EffectKind.glow => _glowPart(effect),
    // ⛔A KEY IS A LEAD OF THE PLAN, NEVER A PAINT: `resolveCompositeEffectPlan`
    // takes each into a `KeyRun` before a paint is resolved. A color key
    // changes ALPHA by a threshold test — there is no color matrix for it,
    // the same way there is none for a blur; the eyedropper applies the
    // keys itself (`CelColorKey.alphaFor`).
    EffectKind.colorKey => const _SplitPart(
      'Colour keys are a plan\'s leads, taken before a paint is '
      'resolved — see resolveCompositeEffectPlan.',
    ),
    // ⛔AND SO MUST A CEL NUMBER. It is no paint state but a picture of
    // its own: the row's tree splits the chain where it stands
    // (`celNumberedRow`), so no chain handed to a paint holds one. Letters
    // laid over the picture are spatial work too — what stands at one
    // point is the picture's, as under a blur.
    EffectKind.celNumber => const _SplitPart(
      'A cel number splits the chain before a paint is resolved — see '
      'celNumberedRow.',
    ),
    // ⛔AND SO MUST A MASK: it cuts the picture before a chain runs on it,
    // and is laid by what lays that picture (`masksOf`,
    // composite_tree_plan.dart) — [resolveCompositeEffectPlan] passes it
    // by.
    EffectKind.mask => const _SplitPart(
      'Masks cut the picture before its chain runs — see masksOf.',
    ),
    // 🗣️I-132-Q34 a (유저 2026-10-30): 「어디에 걸어도 돌고」 — a plugin,
    // at the head of a cel's chain or past anything, runs over the picture
    // the chain made before it, read back.
    EffectKind.plugin => _pluginPart(effect, paper),
    // A sound's filter is no paint: its sample is a no-op, caught above
    // ([EffectKind.filtersSound]).
    EffectKind.equalizer ||
    EffectKind.compressor ||
    EffectKind.noiseRemoval => const _NoPart(),
    // An effect of a kind this build has no word for changes nothing: its
    // sample is a no-op, caught above too ([EffectKind.unread]) — and a
    // folder is no link of a chain that is run ([effectsAsTheyAct]).
    EffectKind.folder || EffectKind.unread => const _NoPart(),
  };
}

/// A plugin's step ([PluginEffect]), reaching as far as its plugin says —
/// where it has a run on this device ([ResolvedLayerEffect.run]); none
/// where it has not, or where its plugin cannot say: drawn as if off, as a
/// plugin that fails.
_PaintPart _pluginPart(ResolvedLayerEffect effect, ui.Rect? paper) {
  final run = effect.run;
  if (run == null) {
    return const _NoPart();
  }
  final canvas = paper == null
      ? const CanvasSize(width: 0, height: 0)
      : CanvasSize(
          width: paper.width.round(),
          height: paper.height.round(),
        );
  final across = paper == null
      ? double.infinity
      : math.max(paper.width, paper.height);
  if (run.runner.toCome != null) {
    // 🚨NOT KNOWN YET, AS FAR AS THE PAPER: its build is still being opened
    // off the isolate that asks (an-endless-plugin-stalls-the-app ④,
    // 2026-11-12). No step of it is run till it is — a recording waits and
    // is made again then (`FrameKernelsToCome.forAPlugin`) —, so this
    // reach is drawn by none; a route that draws it as if off is told it
    // reads as far as any plugin may, never less than this one will (0
    // would cut what it reads at the row's own extent,
    // [extentWithItsReach]).
    return _PluginPart(reach: EdgeInsets.all(across));
  }
  final values = fxPluginValuesOf(
    effect,
    paper: canvas,
    rows: fxPluginRowsOf(effect, run),
  );
  final reach = run.runner.reach(values, (
    frameIndex: run.moment.frameIndex,
    time: run.moment.time,
    frameRate: run.moment.frameRate,
    // A canvas pixel a pixel, as the chain runs ([_paintPartOf]).
    scale: 1,
  ), canvas);
  if (reach == null) {
    // What it draws tells the rest, once its step has run (FxPluginStages).
    run.tell(failed: true);
    return const _NoPart();
  }
  return _PluginPart(reach: _reachWithin(across, reach));
}

/// A plugin's [reach], to no side farther than [across], as long as the
/// paper is: a plugin that names a wild reach is not handed a picture past
/// what the device can hold — the device's guard of the first cut
/// (`_bounded`, 2c09ca4c5, 2026-10-30, 🗣️I-132-Q32 「b 로 첫 판」). ↩️That
/// guard bounded the head of a cel's chain alone, by what the cel could
/// store (its storable rect's long side, the pasteboard with it), while that
/// plugin ran on the CPU over the cel. A step of a chain is planned where
/// its space's paper is known and no cel is — a folder's, an adjustment's
/// and the V row's chains have none — so the bound every chain has is the
/// paper's long side, and one plugin has one bound wherever it stands (관제
/// 2026-11-11, ⓓ; 절대명령 1): only a reach past the paper's long side reads
/// less than it did (float-warp-resamples-in-the-c-engine (2), 2026-11-11).
EdgeInsets _reachWithin(double across, FxPluginReach reach) {
  double held(int side) => math.min(side.toDouble(), across);
  return EdgeInsets.fromLTRB(
    held(reach.left),
    held(reach.top),
    held(reach.right),
    held(reach.bottom),
  );
}

_PaintPart _changePart(ColorChange change) =>
    change.changesNothing ? const _NoPart() : _PixelPart.of(change);

/// fx Photo Filter: one of the glasses of its menu, or — its last word — one
/// of the effect's own colour.
PhotoFilter _photoFilterOf(ResolvedLayerEffect effect) {
  final glass = effect.parameter('photoFilterGlass').round();
  final density = effect.parameter('photoFilterDensity') / 100;
  final keepsBrightness = effect.flag('preserveLuminosity');
  return glass < PhotoGlass.values.length
      ? PhotoFilter(
          PhotoGlass.values[glass].holds,
          density: density,
          keepsBrightness: keepsBrightness,
        )
      : PhotoFilter.of(
          effect.color('photoFilterColor'),
          density: density,
          keepsBrightness: keepsBrightness,
        );
}

/// fx Selective Color, where it moves any ink.
_PaintPart _selectivePart(ResolvedLayerEffect effect) {
  final moves = SelectiveColor([
    for (final group in ColourGroup.values)
      (
        cyan: effect.parameter('${group.name}Cyan') / 100,
        magenta: effect.parameter('${group.name}Magenta') / 100,
        yellow: effect.parameter('${group.name}Yellow') / 100,
        black: effect.parameter('${group.name}Black') / 100,
      ),
  ], ofTheWhole: effect.parameter('inkMethod').round() == 1);
  return moves.changesNothing ? const _NoPart() : _PixelPart.of(moves);
}

_PaintPart _vibrancePart(ResolvedLayerEffect effect) {
  final vibrance = Vibrance(
    vibrance: effect.parameter('vibranceAmount') / 100,
    saturation: effect.parameter('vibranceSaturation') / 100,
  );
  return vibrance.changesNothing
      ? const _NoPart()
      : _PixelPart.of(vibrance);
}

/// fx Channel Mixer, each value a percent: of what a pixel holds after the
/// effect before it, as AE's.
_PaintPart _mixerPart(ResolvedLayerEffect effect) {
  List<double> row(String of) => [
    for (final from in const ['Red', 'Green', 'Blue', 'Constant'])
      effect.parameter('mix$of$from') / 100,
  ];
  final red = row('Red');
  return _colourPart(
    effect,
    mixedChannelsMatrix(
      effect.flag('monochrome')
          ? [red, red, red]
          : [red, row('Green'), row('Blue')],
    ),
    ofWhatShows: true,
  );
}

/// fx Shift Channels: the words of each of its menus, in order.
ChannelShift _shiftOf(ResolvedLayerEffect effect) {
  ChannelSource from(String id) =>
      ChannelSource.values[effect.parameter(id).round()];
  return ChannelShift(
    alpha: from('takeAlphaFrom'),
    red: from('takeRedFrom'),
    green: from('takeGreenFrom'),
    blue: from('takeBlueFrom'),
  );
}

/// A gradient ramp, where any of it shows over the picture.
_PaintPart _gradientPart(ResolvedLayerEffect effect) =>
    effect.parameter('rampBlend') >= 100
    ? const _NoPart()
    : _PixelPart(PaintedGradient(effect));

/// [painted], which [effect] lays over the picture by its own Blending Mode
/// and Opacity: nothing where it lays none of it there.
_PaintPart _laidPart(ResolvedLayerEffect effect, PaintedByPixel painted) =>
    effect.parameter('patternOpacity') <= 0 && _layingOf(effect).over != null
    ? const _NoPart()
    : _PixelPart(painted);

/// What [effect] lays its own picture by — over the picture, or by itself,
/// that gone — and how much of it, of 65535.
({LayerBlendMode? over, int share}) _layingOf(ResolvedLayerEffect effect) => (
  over: EffectOperation.of(effect, 'patternBlend').mode,
  share: _wide(effect.parameter('patternOpacity') * 2.55),
);

/// fx Levels' tables. A level is a byte's, 0…255.
_PaintPart _levelsPart(ResolvedLayerEffect effect) {
  ChannelCurve of(LevelsChannel channel) => ChannelLevels(
    inputBlack: effect.parameter(channel.inputBlack) / 255,
    inputWhite: effect.parameter(channel.inputWhite) / 255,
    gamma: effect.parameter(channel.gamma),
    outputBlack: effect.parameter(channel.outputBlack) / 255,
    outputWhite: effect.parameter(channel.outputWhite) / 255,
  ).of;
  return _PixelPart(
    PaintedTables(
      ChannelTables.wholeAndEach(
        all: of(LevelsChannel.rgb),
        red: of(LevelsChannel.red),
        green: of(LevelsChannel.green),
        blue: of(LevelsChannel.blue),
        alpha: of(LevelsChannel.alpha),
      ),
    ),
  );
}

/// fx Curves' tables.
_PaintPart _drawnCurvesPart(ResolvedLayerEffect effect) => _PixelPart(
  PaintedTables(
    ChannelTables.wholeAndEach(
      all: effect.curve('rgbCurve').reads,
      red: effect.curve('redCurve').reads,
      green: effect.curve('greenCurve').reads,
      blue: effect.curve('blueCurve').reads,
      alpha: effect.curve('alphaCurve').reads,
    ),
  ),
);

/// fx Invert, by the words of its Channel, in order.
_PaintPart _invertPart(ResolvedLayerEffect effect) {
  final laid = 1 - effect.parameter('invertBlend') / 100;
  if (laid <= 0) {
    return const _NoPart();
  }
  // As a tint, AE's: of what a pixel holds after the effect before it.
  _PaintPart colour(List<double> matrix) => _colourPart(
    effect,
    lerpColorMatrixFromIdentity(matrix, laid),
    ofWhatShows: true,
  );
  _PaintPart inHls({
    bool hue = false,
    bool lightness = false,
    bool saturation = false,
  }) => _PixelPart.of(
    HlsChange.turnedOver(
      hue: hue,
      lightness: lightness,
      saturation: saturation,
      laid: laid,
    ),
  );
  return switch (effect.parameter('invertChannel').round()) {
    // All of a YIQ turned over is all of its red, green and blue so.
    0 || 8 => colour(invertedChannelsMatrix(const {0, 1, 2})),
    final channel && < 4 => colour(invertedChannelsMatrix({channel - 1})),
    4 => inHls(hue: true, lightness: true, saturation: true),
    5 => inHls(hue: true),
    6 => inHls(lightness: true),
    7 => inHls(saturation: true),
    final part && < 12 => colour(invertedYiqMatrix(YiqPart.values[part - 9])),
    _ => _PixelPart(
      PaintedTables(
        ChannelTables.ofAlpha((alpha) => alpha + (1 - 2 * alpha) * laid),
      ),
    ),
  };
}

/// Red, green and blue as the ids of a parameter for each of them begin.
const _colourChannels = ['red', 'green', 'blue'];

/// Each of the three bent by its curve of [colours], the alpha as it is.
_PaintPart _curvesPart(List<ChannelCurve> colours) =>
    _PixelPart(PaintedTables(ChannelTables.of(colours)));

/// fx Arithmetic: red, green and blue each worked with its number — nothing
/// where that leaves all three as they are.
_PaintPart _arithmeticPart(ResolvedLayerEffect effect) {
  final sums = [
    for (final channel in _colourChannels)
      ChannelArithmetic(
        ChannelSum.values[effect.parameter('arithmeticOperator').round()],
        effect.parameter('${channel}Value'),
        clips: effect.flag('clipResultValues'),
      ),
  ];
  return sums.every((sum) => sum.changesNone)
      ? const _NoPart()
      : _PixelPart(
          PaintedTables(
            ChannelTables.of([
              for (final sum in sums) sum.of,
            ], inWholeBytes: true),
          ),
        );
}

/// fx Exposure's curves: the Master's for the three, or each channel's own
/// — the words of its Channels, in order.
List<ChannelCurve> _exposureCurves(ResolvedLayerEffect effect) {
  ChannelCurve of(String channel) => ExposureCurve(
    exposure: effect.parameter('${channel}Exposure'),
    offset: effect.parameter('${channel}Offset'),
    gamma: effect.parameter('${channel}GammaCorrection'),
    inLight: !effect.flag('bypassLinearLight'),
  ).of;
  final master = effect.parameter('exposureChannels').round() == 0;
  return [
    for (final channel in _colourChannels) of(master ? 'master' : channel),
  ];
}

/// fx Color Balance's curves, each value a percent.
List<ChannelCurve> _balanceCurves(ResolvedLayerEffect effect) {
  final keepsLight = effect.flag('preserveLuminosity');
  List<double> of(String range) {
    final three = [
      for (final channel in const ['Red', 'Green', 'Blue'])
        effect.parameter('$range${channel}Balance') / 100,
    ];
    return keepsLight ? balanceOfNoLight(three) : three;
  }

  final (shadows, midtones, highlights) = (
    of('shadow'),
    of('midtone'),
    of('highlight'),
  );
  return [
    for (var channel = 0; channel < 3; channel += 1)
      BalanceCurve(
        shadow: shadows[channel],
        midtone: midtones[channel],
        highlight: highlights[channel],
      ).of,
  ];
}

/// fx Change to Color's change.
ColorChange _changeToColor(ResolvedLayerEffect effect) {
  // The words of Change, in order: Hue; Hue & Lightness; Hue & Saturation;
  // Hue, Lightness & Saturation.
  final what = effect.parameter('changeWhat').round();
  return ColorChange.to(
    from: effect.color('changeFrom'),
    to: effect.color('changeTo'),
    hueTolerance: effect.parameter('hueTolerance') / 100,
    lightnessTolerance: effect.parameter('lightnessTolerance') / 100,
    saturationTolerance: effect.parameter('saturationTolerance') / 100,
    softness: effect.parameter('changeSoftness') / 100,
    light: what == 1 || what == 3,
    saturated: what == 2 || what == 3,
    // The words of Change By, in order: Setting, Transforming.
    transforms: effect.parameter('changeBy').round() == 1,
    showsTheChoice: effect.flag('viewCorrectionMatte'),
  );
}

/// A colour kind's [matrix] at [effect]'s opacity
/// ([ResolvedLayerEffect.effectOpacity]): the matrix itself where it lays
/// all it makes, else the blend with the identity — its mix folded in, as
/// an adjustment's is ([lerpColorMatrixFromIdentity]) — the mix wherever
/// the matrix leaves a pixel in range, as AE's float mix is everywhere;
/// where it would clip, the fold mixes before the clip.
_ColourPart _colourPart(
  ResolvedLayerEffect effect,
  List<double> matrix, {
  bool ofWhatShows = false,
}) {
  final opacity = effect.effectOpacity;
  return _ColourPart(
    opacity >= 1 ? matrix : lerpColorMatrixFromIdentity(matrix, opacity),
    ofWhatShows: ofWhatShows,
  );
}

/// A Gaussian ([_wayPart]).
_PaintPart _blurPart(ResolvedLayerEffect effect) => _wayPart([
  GaussianBlur.along(
    effect.parameter('blurDimensions'),
    radius: effect.parameter('blurriness'),
    edge: BlurEdge.of(effect),
  ),
]);

/// Boxes ([_wayPart]) — nothing where they are narrower than the engine
/// tells from none.
_PaintPart _boxBlurPart(ResolvedLayerEffect effect) {
  final blur = BoxBlur.along(
    effect.parameter('blurDimensions'),
    radius: effect.parameter('blurRadius'),
    times: effect.parameter('iterations').round(),
    edge: BlurEdge.of(effect),
  );
  return blur.wholeReach == (0, 0) ? const _NoPart() : _wayPart([blur]);
}

/// fx Minimax ([_wayPart]): the most or the least, or the one and then the
/// other — nothing where it takes in no pixel but itself. Its Don't Shrink
/// Edges is the paper's edge read again past it, whose pixel lies in every
/// square that goes past it.
_PaintPart _minimaxPart(ResolvedLayerEffect effect) {
  final radius = effect.parameter('minimaxRadius').round();
  if (radius == 0) {
    return const _NoPart();
  }
  final (most, andBack) =
      switch (effect.parameter('minimaxOperation').round()) {
        0 => (false, false),
        1 => (true, false),
        2 => (false, true),
        _ => (true, true),
      };
  return _wayPart([
    ExtremeSquare.along(
      effect.parameter('minimaxDirection'),
      radius: radius,
      most: most,
      andBack: andBack,
      channels: ExtremeChannels
          .values[effect.parameter('minimaxChannel').round()],
      edge: effect.flag('dontShrinkEdges')
          ? BlurEdge.replicate
          : BlurEdge.black,
    ),
  ]);
}

/// fx Channel Blur ([_wayPart]): the picture as opaque as it is once
/// blurred by the alpha's own radius, and then the colours of each radius
/// blurred by that and taken of it — each radius as far as any other blur's
/// ([GaussianBlur]).
_PaintPart _channelBlurPart(ResolvedLayerEffect effect) {
  double radiusOf(String channel) =>
      effect.parameter('${channel}Blurriness');
  final edge = BlurEdge.of(effect);
  GaussianBlur blur(double by) => GaussianBlur.along(
    effect.parameter('blurDimensions'),
    radius: by,
    edge: edge,
  );
  final colours = <double, int>{};
  for (final (at, channel) in _colourChannels.indexed) {
    colours.update(
      radiusOf(channel),
      (those) => those | 1 << at,
      ifAbsent: () => 1 << at,
    );
  }
  final alpha = radiusOf('alpha');
  return _wayPart([
    if (alpha > 0) ...[blur(alpha), const PaintedAsOpaque(back: 1)],
    for (final MapEntry(key: by, value: those) in colours.entries)
      if (by > 0) ...[
        blur(by),
        PaintedTaken(those, onThePaper: edge.keepsToThePaper),
      ],
  ]);
}

/// [made], its blurs all of one edge ([_edgeOf]): what the composite draw
/// carries, or a step where they read past the paper's edge
/// ([PaperEdgeEffect]) — nothing for nothing.
_PaintPart _wayPart(List<PaintedEffect> made) => made.isEmpty
    ? const _NoPart()
    : _edgeOf(made).keepsToThePaper
    ? _PaperEdgePart(made)
    : _SpatialPart(made);

/// What the blurs of [made] read past the edge of what they are handed.
BlurEdge _edgeOf(List<PaintedEffect> made) =>
    made.whereType<WayBlur>().first.edge;

/// A glow: its bright part, that blurred — not where its radius is none —
/// and the light laid with the picture the bright part came of.
_PaintPart _glowPart(ResolvedLayerEffect effect) {
  final glow = Glow.of(effect);
  return _SpatialPart([
    PaintedBright(glow.bright),
    if (glow.reach > 0)
      GaussianBlur.along(
        effect.parameter('glowDimensions'),
        radius: glow.reach,
        edge: BlurEdge.black,
      ),
    PaintedGlow(
      operation: glow.operation.mode,
      light: glow.light,
      back: glow.reach > 0 ? 2 : 1,
    ),
  ]);
}

/// A drop shadow: what the picture casts, that blurred — not where it is as
/// hard as it falls — and the picture laid over it, but where the shadow is
/// all that is asked for.
_PaintPart _shadowPart(ResolvedLayerEffect effect) {
  final shadow = DropShadow.of(effect);
  return _SpatialPart([
    PaintedCast(shadow.cast),
    if (shadow.reach > 0)
      GaussianBlur(
        across: shadow.reach,
        down: shadow.reach,
        edge: BlurEdge.black,
      ),
    if (!shadow.isAlone)
      PaintedOver(back: shadow.reach > 0 ? 2 : 1),
  ]);
}

/// A radial shadow: what the picture casts thrown from where its light
/// stands, that blurred — not where it is as hard as it falls —, and the
/// picture over it, but where the shadow is all that is asked for.
///
/// 📐Blurred where it lies: a light of some width softens the shadow of what
/// stands even with it as much everywhere.
_PaintPart _radialShadowPart(ResolvedLayerEffect effect, ui.Rect? paper) {
  if (paper == null) {
    return const _SplitPart('What a light throws goes by where its paper is.');
  }
  final far = effect.parameter('projectionDistance') / 100;
  final blur = GaussianBlur.soft(effect.parameter('shadowSoftness'));
  // The words of Render, in order: Regular, Glass Edge.
  final stained = effect.parameter('shadowRender').round() == 1;
  final made = <PaintedEffect>[
    PaintedCast(
      PictureCast(
        effect.color('shadowColor'),
        opacity: effect.parameter('shadowOpacity') / 100,
        stained: stained ? effect.parameter('colorInfluence') / 100 : 0,
      ),
    ),
    if (far > 0)
      PaintedPlaced(
        PlacedPicture.thrown(
          paperOnWholePixels(paper),
          _placeOn(paper, effect, 'lightSource'),
          far: far,
        ),
      ),
    if (blur.wholeReach != (0, 0)) blur,
  ];
  return _SpatialPart([
    ...made,
    if (!effect.flag('shadowOnly')) PaintedOver(back: made.length),
  ]);
}

/// fx Transform: what its map lays elsewhere, and as clear as its Opacity
/// says — one alone where the other changes nothing.
_PaintPart _transformedPart(ResolvedLayerEffect effect, ui.Rect? paper) {
  if (paper == null) {
    return const _SplitPart('Where a picture is set down goes by its paper.');
  }
  final lane = effect.parameter;
  final (anchor, position) = (
    _placeOn(paper, effect, 'transformAnchor'),
    _placeOn(paper, effect, 'transformPosition'),
  );
  final down = lane('scaleHeight') / 100;
  final across = effect.flag('uniformScale') ? down : lane('scaleWidth') / 100;
  final opacity = lane('transformOpacity') / 100;
  final stays =
      anchor == position &&
      (across, down) == (1.0, 1.0) &&
      lane('skew') == 0 &&
      lane('transformRotation') % 360 == 0;
  final made = <PaintedEffect>[
    if (!stays)
      PaintedPlaced(
        PlacedPicture.transformed(
          paperOnWholePixels(paper),
          anchor: anchor,
          position: position,
          scale: (across, down),
          skew: lane('skew'),
          skewAxis: lane('skewAxis'),
          degrees: lane('transformRotation'),
        ),
      ),
    if (opacity < 1) PaintedColour(fadingMatrix(opacity)),
  ];
  return made.isEmpty ? const _NoPart() : _SpatialPart(made);
}

/// fx Bevel Alpha, where its edges have a thickness: how opaque the picture
/// is, softened that far, as a height, and the picture lit by how that
/// rises. No edge is thinner than a pixel, but as much fainter.
_PaintPart _bevelPart(ResolvedLayerEffect effect) {
  final thickness = effect.parameter('edgeThickness');
  if (thickness <= 0) {
    return const _NoPart();
  }
  final height = GaussianBlur.soft(math.max(thickness, 1));
  return _SpatialPart([
    height,
    PaintedBevel(
      height,
      degrees: effect.parameter('lightAngle'),
      argb: effect.color('lightColor'),
      intensity:
          effect.parameter('lightIntensity') * math.min(thickness, 1),
    ),
  ]);
}

/// A choker: the picture grown or shrunk by as many pixels, and the picture
/// itself as opaque as that.
_PaintPart _chokePart(ResolvedLayerEffect effect) {
  final spread = RoundLaw.spread(-effect.parameter('chokeMatte'));
  return spread.isEmpty
      ? const _NoPart()
      : _SpatialPart([
          for (final law in spread) PaintedRound(law),
          PaintedAsOpaque(back: spread.length),
        ]);
}

/// How deep each pixel lies within the picture, and that eaten into as deep
/// as clouds say.
_PaintPart _roughPart(ResolvedLayerEffect effect) {
  final rounds = RoundLaw.within(PaintedRough.depthOf(effect));
  return _SpatialPart([
    for (final law in rounds) PaintedRound(law),
    PaintedRough(effect, back: rounds.length),
  ]);
}

/// fx Matte Choker: what a choke does, softened and cut back about its
/// middle, stage after stage — the picture itself as opaque as the last
/// leaves it.
///
/// 📐A shape blurred and cut where the blur is half stands where it stood but
/// at its corners, which it rounds, and closes what is narrower than the
/// blur: the threshold dynamics of Merriman, Bence and Osher ("Diffusion
/// generated motion by mean curvature", 1992). A hundred of
/// its Gray Level Softness cuts nothing, and the blur is what is left.
///
/// ↩️A draft of it, never landed, was held to fifteen of After Effects 2027's
/// (2026-12-26, card warps-edges-and-light-join-the-fx-list), a blur cut
/// between two levels by its Choke. This is another formula (card
/// effects-made-our-own-way).
_PaintPart _matteChokePart(ResolvedLayerEffect effect) {
  final stages = [
    for (final stage in const ['1', '2']) ...[
      for (final law in RoundLaw.spread(-effect.parameter('choke$stage')))
        PaintedRound(law),
      ..._cutBack(
        GaussianBlur.soft(effect.parameter('geometricSoftness$stage')),
        kept: effect.parameter('greyLevelSoftness$stage') / 100,
      ),
    ],
  ];
  final made = [
    for (var at = effect.parameter('iterations').round(); at > 0; at -= 1)
      ...stages,
  ];
  return made.isEmpty
      ? const _NoPart()
      : _SpatialPart([...made, PaintedAsOpaque(back: made.length)]);
}

/// [blur], and what it made cut back about its middle to as much of its
/// softness as is [kept], 0…1 — nothing where it blurs nothing.
List<PaintedEffect> _cutBack(GaussianBlur blur, {required double kept}) => [
  if (blur.wholeReach != (0, 0)) ...[
    blur,
    if (kept < 1)
      PaintedTables(
        ChannelTables.ofAlpha(
          ChannelLevels(
            inputBlack: (1 - kept) / 2,
            inputWhite: (1 + kept) / 2,
          ).of,
        ),
      ),
  ],
];

/// A wipe: how much it leaves by where on the paper a pixel lies — blurred
/// where its edge is feathered, and the picture cut by that. None where it
/// has not begun, or is an iris of no size.
_PaintPart _wipePart(ResolvedLayerEffect effect) {
  final wipe = PaintedWipe(effect);
  return wipe.hidesAny
      ? _mattePart(wipe, [wipe.feather])
      : const _NoPart();
}

/// A luma key: the pixels its band of light leaves, the edge of what stays
/// thinned — or, under 0, thickened — as fx Simple Choker's is, and then
/// feathered. The eyedropper reads the key as it is, neither thinned nor
/// feathered.
_PaintPart _lumaKeyPart(ResolvedLayerEffect effect) => _mattePart(
  PaintedBand(
    LightBand.key(
      // The words of Key Type, in order.
      LumaKeyType.values[effect.parameter('lumaKeyType').round()],
      threshold: effect.parameter('lumaThreshold'),
      tolerance: effect.parameter('lumaTolerance'),
    ),
  ),
  [
    for (final law in RoundLaw.spread(-effect.parameter('lumaThin')))
      PaintedRound(law),
    GaussianBlur.soft(effect.parameter('lumaFeather')),
  ],
);

/// The background fx Unmult lifts a picture off, by its menu, and the level
/// that is it.
Unmult _unmultOf(ResolvedLayerEffect effect) {
  final white = effect.parameter('unmultGround') == 1;
  return Unmult(
    white: white,
    level: effect.parameter(white ? 'unmultWhite' : 'unmultBlack'),
    softness: effect.parameter('unmultSoftness'),
    lifted: effect.flag('unmultLifts'),
  );
}

/// How much of a picture stays by [matte], each pixel by itself — or, where
/// one of [round] reads past a pixel, that much alone, gone through those,
/// and the picture cut by what comes of it.
_PaintPart _mattePart(PaintedMatte matte, List<PaintedEffect> round) {
  final reading = [
    for (final each in round)
      if (each is! WayBlur || each.wholeReach != (0, 0)) each,
  ];
  return reading.isEmpty
      ? _PixelPart(matte)
      : _SpatialPart([
          PaintedMatteAlone(matte, forWhat: reading),
          ...reading,
          PaintedCut(back: reading.length + 1),
        ], byPixel: matte.through);
}

/// fx Tritone and Gradient Map: how bright each pixel is, and the colour
/// [strip] has there — each channel by a curve of its own —, [kept] of a
/// hundred of the picture's own.
_PaintPart _tonedPart(ColorStrip strip, {required double kept}) {
  final grey = layerColorMatrix(main: 0xFF000000, sub: 0xFFFFFFFF);
  final tables = ChannelTables.of([
    for (final channel in const [argbRed, argbGreen, argbBlue])
      strip.channel(channel),
  ]);
  final laid = 1 - kept / 100;
  final made = _mixedIn([PaintedColour(grey), PaintedTables(tables)], laid);
  return _SpatialPart(made, byPixel: (pixel, on) {
    final light = luminanceOf(pixel.red, pixel.green, pixel.blue).round();
    final toned = tables.through((
      red: light,
      green: light,
      blue: light,
      alpha: pixel.alpha,
    ));
    int mixed(int made, int was) => (was + (made - was) * laid).round();
    return (
      red: mixed(toned.red, pixel.red),
      green: mixed(toned.green, pixel.green),
      blue: mixed(toned.blue, pixel.blue),
      alpha: pixel.alpha,
    );
  });
}

_PaintPart _roundPart(RoundLaw law) => _SpatialPart([PaintedRound(law)]);

/// Where [effect]'s point [id] stands on [paper] ([ResolvedLayerEffect
/// .pointOnPaper]), in the pixels that lies in.
(double, double) _placeOn(
  ui.Rect paper,
  ResolvedLayerEffect effect,
  String id,
) {
  final point = effect.pointOnPaper(
    id,
    CanvasSize(width: paper.width.round(), height: paper.height.round()),
  );
  return (paper.left + point.x, paper.top + point.y);
}

/// A [law] of where [paper]'s pixels are read from, those as far out as
/// [reach] of its centre, where it has one — none where that is under half a
/// pixel.
_PaintPart _movedPart(
  ui.Rect? paper, {
  required double reach,
  required MovedAbout Function(ui.Rect paper) law,
}) => reach < MovedAbout.leastReach
    ? const _NoPart()
    : _MovedPart(paper == null ? null : law(paper));

/// How far out of its centre [effect] moves pixels: a percent of [paper]'s
/// longer side, its lane [id] — as far as can be on a paper still to come.
double _reachOfTheLongerSide(
  ui.Rect? paper,
  ResolvedLayerEffect effect,
  String id,
) {
  final share = effect.parameter(id) / 100;
  if (share == 0) {
    return 0;
  }
  return paper == null ? double.infinity : share * paper.longestSide;
}

double _diagonalOf(ui.Rect paper) =>
    math.sqrt(paper.width * paper.width + paper.height * paper.height);

/// An fx that reads the pixels round a centre from another place
/// ([MovedEffect]) — none where it turns or lifts by nothing.
_PaintPart _movingRoundPart(ResolvedLayerEffect effect, ui.Rect? paper) {
  final lane = effect.parameter;
  _PaintPart moves(
    double reach,
    String center,
    MovedAbout Function((double, double) center, ui.Rect paper) law,
  ) => _movedPart(
    paper,
    reach: reach,
    law: (paper) => law(_placeOn(paper, effect, center), paper),
  );
  double share(String id) => _reachOfTheLongerSide(paper, effect, id);
  return switch (effect.kind) {
    EffectKind.twirl when lane('twirlAngle') != 0 => moves(
      share('twirlRadius'),
      'twirlCenter',
      (center, _) => MovedAbout.twirl(
        center,
        degrees: lane('twirlAngle'),
        radius: share('twirlRadius'),
      ),
    ),
    EffectKind.ripple when lane('rippleHeight') != 0 => moves(
      share('rippleRadius'),
      'rippleCenter',
      (center, _) => MovedAbout.ripple(
        center,
        radius: share('rippleRadius'),
        width: lane('rippleWidth'),
        height: lane('rippleHeight'),
        phase: lane('ripplePhase'),
        outward: lane('rippleConversion') == 1,
      ),
    ),
    EffectKind.spherize => moves(
      lane('sphereRadius'),
      'sphereCenter',
      (center, _) => MovedAbout.spherize(center, radius: lane('sphereRadius')),
    ),
    // Its taper is of its width.
    EffectKind.bulge when lane('bulgeHeight') != 0 => moves(
      math.min(lane('bulgeWidth'), lane('bulgeDown')),
      'bulgeCenter',
      (center, paper) => MovedAbout.bulge(
        center,
        across: lane('bulgeWidth'),
        down: lane('bulgeDown'),
        height: lane('bulgeHeight'),
        taper: lane('taperRadius') / lane('bulgeWidth'),
        pinnedTo: effect.flag('pinAllEdges') ? paper : null,
      ),
    ),
    _ => const _NoPart(),
  };
}

/// An fx that reads all of its paper's pixels from another place
/// ([MovedEffect]) — none where it lifts by nothing or sees no wider.
_PaintPart _movingAllPart(ResolvedLayerEffect effect, ui.Rect? paper) {
  final lane = effect.parameter;
  _PaintPart moves(MovedAbout Function(ui.Rect paper) law) =>
      _movedPart(paper, reach: double.infinity, law: law);
  return switch (effect.kind) {
    EffectKind.waveWarp when lane('waveHeight') != 0 => moves(
      (paper) => MovedAbout.wave(
        paper,
        shape: WaveShape.values[lane('waveType').round()],
        height: lane('waveHeight'),
        width: lane('waveWidth'),
        degrees: lane('waveDirection'),
        phase: lane('wavePhase'),
        pins: Pinning.values[lane('wavePinning').round()],
      ),
    ),
    // What it sees its field of view wide is the paper's width, its height
    // or its diagonal.
    EffectKind.opticsCompensation when lane('fieldOfView') != 0 => moves(
      (paper) => MovedAbout.lens(
        _placeOn(paper, effect, 'viewCenter'),
        paper: paper,
        field: lane('fieldOfView'),
        side: switch (lane('fovOrientation').round()) {
          0 => paper.width,
          1 => paper.height,
          _ => _diagonalOf(paper),
        },
        reversed: effect.flag('reverseLensDistortion'),
      ),
    ),
    _ => const _NoPart(),
  };
}

/// An fx another row's picture tells ([ToldEffect]) — none where it moves
/// nothing.
_PaintPart _toldPart(ResolvedLayerEffect effect, ui.Rect? paper) {
  if (paper == null) {
    return const _ToldPart(null);
  }
  final law = _toldLaw(effect, paperOnWholePixels(paper));
  return law.changesNothing ? const _NoPart() : _ToldPart(law);
}

ToldByARow _toldLaw(ResolvedLayerEffect effect, ui.Rect paper) {
  final lane = effect.parameter;
  switch (effect.kind) {
    case EffectKind.displacementMap:
      Displaced way(String by, String most) {
        // The words of its menus, in order: the row's eight, all there is,
        // and then two that move nothing — a half, and off.
        const those = [..._toldNumbers, ChannelSource.fullOn];
        final at = lane(by).round();
        return at < those.length
            ? (by: those[at], most: lane(most))
            : (by: ChannelSource.fullOff, most: 0);
      }
      return DisplacedByARow(
        paper,
        across: way('displacedAcrossBy', 'mostAcross'),
        down: way('displacedDownBy', 'mostDown'),
        wraps: effect.flag('wrapPixelsAround'),
      );
    case EffectKind.gradientWipe:
      return MattedByARow.wipe(
        paper,
        completion: lane('wipeCompletion') / 100,
        softness: lane('wipeSoftness') / 100,
        inverted: effect.flag('invertGradient'),
      );
    case EffectKind.texturize:
      return TexturedByARow(
        paper,
        light: lane('lightDirection'),
        contrast: lane('textureContrast'),
      );
    case EffectKind.compoundBlur:
      return BlurredByARow(
        paper,
        sigma: GaussianBlur.soft(lane('maximumBlur')).sigmaX,
        inverted: effect.flag('invertBlur'),
      );
    case _:
      const all = [ChannelSource.fullOn, ChannelSource.fullOff];
      return MattedByARow.matte(
        paper,
        by: [..._toldNumbers, ...all][lane('mattedBy').round()],
        premultiplied: effect.flag('premultiplyMatte'),
        inverted: effect.flag('invertMatte'),
        cuts: effect.flag('matteCutsTheOriginal'),
      );
  }
}

/// fx Turbulent Displace — none where it pushes nothing.
_PaintPart _stirredPart(ResolvedLayerEffect effect, ui.Rect? paper) {
  final lane = effect.parameter;
  final amount = lane('displaceAmount') / 100;
  if (amount == 0) {
    return const _NoPart();
  }
  return _MovedPart(
    paper == null
        ? null
        : StirredAbout(
            StirKind.values[lane('displacement').round()],
            _evolvedNoise(effect),
            paper: paperOnWholePixels(paper),
            amount: amount,
            size: lane('displaceSize'),
            offset: _placeOn(paper, effect, 'turbulenceOffset'),
            deep: lane('complexity'),
            seed: lane('randomSeed').round(),
            pins: Pinning.values[lane('displacePinning').round()],
          ),
  );
}

/// The numbers of a row's pixel, in the order of the menus of them: a
/// Displacement Map's and a Set Matte's.
const _toldNumbers = [
  ChannelSource.red,
  ChannelSource.green,
  ChannelSource.blue,
  ChannelSource.alpha,
  ChannelSource.luminance,
  ChannelSource.hue,
  ChannelSource.lightness,
  ChannelSource.saturation,
];

/// An fx that lays its paper's picture whole somewhere else ([MovedEffect])
/// — none where that is where it was, or where none of it shows.
_PaintPart _laidElsewherePart(ResolvedLayerEffect effect, ui.Rect? paper) {
  if (paper == null) {
    return const _MovedPart(null);
  }
  final lane = effect.parameter;
  final whole = paperOnWholePixels(paper);
  (double, double) at(String id) => _placeOn(paper, effect, id);
  switch (effect.kind) {
    case EffectKind.offset:
      final (x, y) = at('shiftCenterTo');
      final shift = (x - paper.center.dx, y - paper.center.dy);
      final laid = 1 - lane('offsetBlend') / 100;
      return laid <= 0 || PlacedPicture.staysPut(whole, shift)
          ? const _NoPart()
          : _MovedPart(PlacedPicture.offset(whole, shift), laid: laid);
    case EffectKind.mirror:
      return _MovedPart(
        PlacedPicture.mirror(
          whole,
          at('mirrorCenter'),
          degrees: lane('mirrorAngle'),
        ),
      );
    case EffectKind.cornerPin:
      return _pinnedPart(whole, [
        for (final corner in const [
          'pinUpperLeft',
          'pinUpperRight',
          'pinLowerRight',
          'pinLowerLeft',
        ])
          at(corner),
      ]);
    case EffectKind.magnify:
      return _magnifiedPart(effect, whole, at('magnifyCenter'));
    case EffectKind.motionTile:
      return _tiledPart(effect, whole, at('tileCenter'));
    case EffectKind.warp:
      return _warpedPart(effect, whole);
    case EffectKind.meshWarp:
      return _meshWarpedPart(effect.mesh(meshId), whole);
    case _:
      return _MovedPart(
        PolarTurn(
          whole,
          back: lane('polarConversion') == 1,
          goes: lane('polarInterpolation') / 100,
        ),
      );
  }
}

/// fx Motion Tile: [paper]'s picture over and over, one of them about
/// [center].
_PaintPart _tiledPart(
  ResolvedLayerEffect effect,
  ui.Rect paper,
  (double, double) center,
) {
  final lane = effect.parameter;
  return _MovedPart(
    TiledWall(
      paper,
      center,
      tile: (lane('tileWidth') / 100, lane('tileHeight') / 100),
      laid: (lane('tileOutputWidth') / 100, lane('tileOutputHeight') / 100),
      mirrored: effect.flag('tileMirrors'),
      phase: lane('tilePhase'),
      rows: effect.flag('tilePhaseAcross'),
    ),
  );
}

/// fx Corner Pin: [paper]'s picture between its four [corners], round from
/// the upper left — by one map, or by its rows where none lays it between
/// them; none where each stands at the paper's own.
_PaintPart _pinnedPart(ui.Rect paper, List<(double, double)> corners) {
  final own = [
    for (final corner in [
      paper.topLeft,
      paper.topRight,
      paper.bottomRight,
      paper.bottomLeft,
    ])
      (corner.dx, corner.dy),
  ];
  if (listEquals(corners, own)) {
    return const _NoPart();
  }
  if (!PictureByRows.oneMapLays(corners)) {
    return _MovedPart(PictureByRows(paper, corners));
  }
  // From the first corner of each: the smaller the numbers, the nearer the
  // map lands.
  List<CanvasPoint> from(
    (double, double) first,
    List<(double, double)> all,
  ) => [
    for (final (x, y) in all) CanvasPoint(x: x - first.$1, y: y - first.$2),
  ];
  final (there, here) = (from(corners.first, corners), from(own.first, own));
  final forth = solveHomography(here, there);
  final back = solveHomography(there, here);
  return _MovedPart(
    forth == null || back == null
        ? PictureByRows(paper, corners)
        : PlacedPicture.pin(
            paper,
            first: corners.first,
            forth: forth,
            back: back,
          ),
  );
}

/// fx Magnify — none where none of it is laid over the picture, which stays
/// but for its Blending Mode None.
///
/// Its Link takes its Size, or that and its Feather, as many times as large
/// as what it shows: linked, they are told on the picture and not on the
/// paper — a stop's field and the image of it, which is that times the
/// magnification (Hecht, "Optics", §5.3) —, so what the glass takes in stays
/// what it was however much larger it shows it.
///
/// ↩️Till 2026-12-26 it said here: 「🔬Its Link takes its Size, or that and its
/// Feather, as many times as large as what it shows (After Effects 2027, 검증
/// 2026-12-24).」 That is what the law above has it do too, so no picture
/// changed with it (🗣️유저 12-28, card effects-made-our-own-way-Q1).
_PaintPart _magnifiedPart(
  ResolvedLayerEffect effect,
  ui.Rect paper,
  (double, double) centre,
) {
  final lane = effect.parameter;
  final over = EffectOperation.of(effect, 'magnifyBlend');
  final share = lane('magnifyOpacity') / 100;
  if (share <= 0 && over != EffectOperation.none) {
    return const _NoPart();
  }
  final times = lane('magnification') / 100;
  final link = lane('magnifyLink');
  return _MovedPart(
    PlacedPicture.lens(
      paper,
      centre,
      times: times,
      square: lane('magnifyShape') == 1,
      size: lane('magnifySize') * (link >= 1 ? times : 1),
      feather: lane('magnifyFeather') * (link >= 2 ? times : 1),
      share: share,
    ),
    over: over,
  );
}

/// fx Warp: [paper]'s picture drawn to its shape's net, that tapered as its
/// two distortions say — none where nothing bends it and neither does.
_PaintPart _warpedPart(ResolvedLayerEffect effect, ui.Rect paper) {
  double share(String id) => effect.parameter(id) / 100;
  final (bend, across, down) = (
    share('warpBend'),
    share('horizontalDistortion'),
    share('verticalDistortion'),
  );
  if ((bend, across, down) == (0.0, 0.0, 0.0)) {
    return const _NoPart();
  }
  final net = WarpStyle.values[effect.parameter('warpStyle').round()].net(
    bend,
    width: paper.width,
    height: paper.height,
    // The words of Warp Axis, in order: Horizontal, Vertical.
    onItsSide: effect.parameter('warpAxis').round() == 1,
  );
  return _MovedPart(
    WarpedPatch(paper, taperedNet(net, across: across, down: down)),
  );
}

/// fx Mesh Warp: [paper]'s picture as [mesh] carries it — none where no
/// handle of it is.
_PaintPart _meshWarpedPart(MeshShape mesh, ui.Rect paper) {
  if (mesh == MeshShape.atRest) {
    return const _NoPart();
  }
  final surface = MeshSurface(mesh);
  return _MovedPart(
    WarpedPatch(
      paper,
      surface.net(width: paper.width, height: paper.height),
      across: surface.across,
      down: surface.down,
    ),
  );
}

/// fx Find Edges: the picture as OKLab has it, and its lines.
_PaintPart _edgesPart(ResolvedLayerEffect effect) => _blendedPart(
  effect,
  'edgesBlend',
  [
    const PaintedInLab(),
    PaintedRound(RoundLaw.edges(inverted: effect.flag('invertEdges'))),
  ],
);

/// An emboss: how high the picture stands, softened as far as Relief says,
/// and that surface lit — nothing where a pixel's own colour lies flat. No
/// slope is shorter than a pixel, but as much less steep.
_PaintPart _embossPart(
  ResolvedLayerEffect effect, {
  required bool ofItsOwnColour,
}) {
  final relief = effect.parameter('relief');
  final steep = effect.parameter('embossContrast') / 100 * math.min(relief, 1);
  if (ofItsOwnColour && steep <= 0) {
    return const _NoPart();
  }
  final height = GaussianBlur.soft(math.max(relief, 1));
  return _blendedPart(effect, 'embossBlend', [
    PaintedHeight(reach: height.wholeReach.$1),
    height,
    PaintedRelief(
      height,
      degrees: effect.parameter('embossDirection'),
      steep: steep,
      ofItsOwnColour: ofItsOwnColour,
    ),
  ]);
}

/// What [effect] has [made] of the picture, laid over it but for the percent
/// of it that its lane [blend] keeps — nothing where that is all of it.
_PaintPart _blendedPart(
  ResolvedLayerEffect effect,
  String blend,
  List<PaintedEffect> made,
) {
  final laid = 1 - effect.parameter(blend) / 100;
  return laid <= 0 ? const _NoPart() : _SpatialPart(_mixedIn(made, laid));
}

/// What a chain draws in its turn — a step's lead, or a painted effect — by
/// where it takes what is drawn.
///
/// ↩️Each said how far past its input it draws, a number a side: one round a
/// point had none — a chain under it ran over all the canvas, and a dab's
/// frame was drawn again as far round it as the paper's farthest corner is
/// carried — and a blur along a line grew its buffer by its length every
/// way (till 2026-12-23).
abstract class ChainDraw {
  const ChainDraw();

  /// Where a change within [drawn] of the picture it is handed changes what
  /// it makes. Never less than [drawn] itself: what it makes may be laid
  /// over what it was handed.
  ui.Rect past(ui.Rect drawn);

  /// What of the picture it is handed says what it makes within [shows]: the
  /// other way about, and never less than [shows] itself. As far as a pixel
  /// is carried, so far off one is read from — but by a draw that carries
  /// each one way.
  ui.Rect takes(ui.Rect shows) => past(shows);

  /// How far the ink of what it makes lies, of a picture whose own lies as
  /// [handed] says — null where that is all it says: [past] whatever has
  /// been drawn.
  InkFade? inkOf(InkFade handed) => null;

  /// Whether it may draw where nothing drawn takes it, all over its
  /// picture: it shows what is clear, reads the paper's edge again past the
  /// paper, or runs apart.
  bool get drawsAnywhere;
}

/// What a run of a chain's painted effects paints, one after another
/// ([paintedEffectsOf]).
sealed class PaintedEffect extends ChainDraw {
  const PaintedEffect();

  @override
  ui.Rect past(ui.Rect drawn) => drawn;

  /// It shows what is clear, all over the paper.
  @override
  bool get drawsAnywhere => false;
}

/// An effect that makes each straight pixel another by that pixel and where
/// it lies — the engine runs it over a picture and [through] over the
/// eyedropper's one pixel, from the same words. It works on what shows, so
/// no colour before it is folded into it, nor one after.
sealed class PaintedByPixel extends PaintedEffect {
  const PaintedByPixel();

  /// What it makes of [pixel], the one [on] the paper.
  WidePixel through(WidePixel pixel, PixelOfPaper on);
}

/// [made] of [pixel]'s colour, as opaque as it was.
WidePixel _coloured(WidePixel pixel, WideColour made) =>
    (red: made.red, green: made.green, blue: made.blue, alpha: pixel.alpha);

/// The colour effects standing together, folded into one 4×5 matrix.
final class PaintedColour extends PaintedEffect {
  const PaintedColour(this.matrix);

  final List<double> matrix;
}

/// A [law] of one pixel's colour, by that colour alone — fx Change Color's
/// and its two kin's, Color Balance (HLS)'s and Invert's in HLS, Threshold's
/// and Posterize's, Black & White's, Photo Filter's and Vibrance's.
final class PaintedLaw extends PaintedByPixel {
  const PaintedLaw(this.law);

  final PixelLaw law;

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) => _coloured(
    pixel,
    law.through(pixel.red, pixel.green, pixel.blue),
  );
}

/// Each channel through a table of its own ([ChannelTables]) — fx Levels,
/// Color Balance, Exposure and Gamma/Pedestal/Gain, and Invert's alpha: what
/// the engine runs (`Colour::Tables`).
final class PaintedTables extends PaintedByPixel {
  const PaintedTables(this.tables);

  final ChannelTables tables;

  @override
  bool get drawsAnywhere => tables.showsTheClear;

  @override
  InkFade inkOf(InkFade handed) => handed.cut(tables.clearUpTo);

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) =>
      tables.through(pixel);
}

/// fx Shift Channels, each channel taken from another ([ChannelShift]): what
/// the engine runs (`Colour::Shift`).
final class PaintedShift extends PaintedByPixel {
  const PaintedShift(this.shift);

  final ChannelShift shift;

  @override
  bool get drawsAnywhere => shift.showsTheClear;

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) => shift.through(pixel);
}

/// A blur laid a way at a time, the rows first, as the engine takes it
/// (ways.rs): a Gaussian, boxes, or the most or the least of a square.
@immutable
sealed class WayBlur extends PaintedEffect {
  const WayBlur({required this.edge});

  /// What it reads past its input's edge ([BlurEdge]) — nothing, Black, or
  /// the input's own pixels: again, mirrored or wrapped round. Not as a
  /// rule: a layer's artwork must not smear its edge pixels outward forever
  /// — outside its coverage there is nothing, and that is what the picture
  /// should show. Over the paper cut out alone, the edge is the paper's.
  /// ↩️The Flutter walk drew it by a `ui.ImageFilter.blur`, DECAL, CLAMP for
  /// this, till the Flutter chain went (the-flutter-fx-chain-is-a-second-chain).
  final BlurEdge edge;

  /// The whole pixels its spread touches each way: how far the engine's
  /// passes reach either side of a pixel, and so how far past its input it
  /// paints ([past]) — one answer for both, or a reach put short leaves
  /// its last pixels out.
  (int, int) get wholeReach;

  /// Nothing past its input read again: what its [edge] has read there is
  /// its step's to say ([PaperEdgeEffect]).
  @override
  ui.Rect past(ui.Rect drawn) {
    final (x, y) = wholeReach;
    return EdgeInsets.symmetric(
      horizontal: x.toDouble(),
      vertical: y.toDouble(),
    ).inflateRect(drawn);
  }

  /// [radius] across and down along [dimensions], the words of a menu of
  /// them in order: both ways, across alone, up and down alone.
  static (double, double) _along(double dimensions, double radius) =>
      switch (dimensions.round()) {
        1 => (radius, 0),
        2 => (0, radius),
        _ => (radius, radius),
      };
}

/// The channels fx Minimax takes the most or the least of, in its menu's
/// order; the rest are left as they are.
enum ExtremeChannels {
  color(0x0e),
  alphaAndColor(0x1e),
  red(0x02),
  green(0x04),
  blue(0x08),
  alpha(0x10);

  const ExtremeChannels(this.word);

  /// As the engine names them (extreme.wgsl): a bit each, red's to alpha's,
  /// from the second on.
  final int word;
}

/// fx Minimax ([_minimaxPart]) as the engine takes it: each pixel the
/// most, or the least, of the square that goes [reach] either side of
/// it (extreme.rs).
final class ExtremeSquare extends WayBlur {
  ExtremeSquare.along(
    double dimensions, {
    required int radius,
    required this.most,
    required this.andBack,
    required this.channels,
    required super.edge,
  }) : reach = switch (WayBlur._along(dimensions, radius.toDouble())) {
         (final across, final down) => (across.round(), down.round()),
       };

  /// How far either side of a pixel its square goes, across and down.
  final (int, int) reach;

  @override
  (int, int) get wholeReach =>
      andBack ? (2 * reach.$1, 2 * reach.$2) : reach;

  /// The most, not the least.
  final bool most;

  /// Whether the other follows it, over what it made.
  final bool andBack;
  final ExtremeChannels channels;
}

/// fx Gaussian Blur ([_blurPart]) as the engine takes it: its sigma each
/// way, and how far each way it reaches past a pixel
/// ([blurSpreadForRadius]) — the engine lays the Gaussian itself from these
/// numbers (🗣️유저 gpu-canonical-store-Q2, composite_tree_plan.dart).
final class GaussianBlur extends WayBlur {
  /// One of the radius [across] and [down].
  GaussianBlur({
    required double across,
    required double down,
    required super.edge,
  }) : sigmaX = across * blurSigmaPerRadius,
       sigmaY = down * blurSigmaPerRadius,
       reachX = blurSpreadForRadius(across),
       reachY = blurSpreadForRadius(down);

  /// What a number of a softness or of a feather is ([blurSigmaPerRadius]):
  /// as far as [by] pixels every way, nothing past what it is handed.
  GaussianBlur.soft(double by)
    : this(across: by, down: by, edge: BlurEdge.black);

  /// A blur of [radius] along [dimensions] ([WayBlur._along]).
  factory GaussianBlur.along(
    double dimensions, {
    required double radius,
    required BlurEdge edge,
  }) {
    final (across, down) = WayBlur._along(dimensions, radius);
    return GaussianBlur(across: across, down: down, edge: edge);
  }

  final double sigmaX;
  final double sigmaY;
  final double reachX;
  final double reachY;

  @override
  (int, int) get wholeReach => (reachX.ceil(), reachY.ceil());

  @override
  InkFade inkOf(InkFade handed) =>
      handed.blurred((sigmaX, sigmaY), wholeReach);

  /// How much a pixel [far] pixels off across counts beside the middle one:
  /// what the eyedropper lays round its one pixel itself
  /// ([PaintedWipe.through]) — asked no farther than it reaches.
  double weighs(int far) =>
      far == 0 ? 1 : alikeExp(-far * far / (2 * sigmaX * sigmaX));

  /// How much an edge it softens rises between the two pixels beside its
  /// first — as steep as any slope it leaves —, of all that edge rises.
  double get steepest {
    var all = weighs(0);
    for (var far = 1; far <= wholeReach.$1; far += 1) {
      all += 2 * weighs(far);
    }
    return (weighs(0) + weighs(1)) / all;
  }
}

/// fx Fast Box Blur ([_boxBlurPart]) as the engine takes it: how far its box
/// goes each way, in [parts] of a pixel, and how many [times] it is laid
/// (boxed.rs).
///
/// A box 2·radius + 1 pixels long, what a radius runs on past a pixel taken
/// of the next one out (Gwosdek, Grewenig, Bruhn and Weickert, "Theoretical
/// foundations of Gaussian convolution by extended box filtering", 2011).
///
/// ↩️Till 2026-12-26 it said here: 「🔬As After Effects' lays it (검증
/// 2026-12-23, on what-reads-round-a-pixel-joins-the-fx-list): a box
/// 2·radius + 1 pixels long, what a radius runs on past a pixel taken of the
/// next one out — to 0.02 of 255 once and three times over.」 The sums are the
/// same still; what they stand on is told anew since (유저: our own, on
/// published formulas — card effects-made-our-own-way).
final class BoxBlur extends WayBlur {
  BoxBlur.along(
    double dimensions, {
    required double radius,
    required this.times,
    required super.edge,
  }) : radii = switch (WayBlur._along(dimensions, radius * parts)) {
         (final across, final down) => (across.round(), down.round()),
       };

  /// A pixel's, the engine's `boxed::PARTS`.
  static const int parts = 64;

  /// Across, then down.
  final (int, int) radii;
  final int times;

  @override
  (int, int) get wholeReach {
    int reach(int radius) => (radius / parts).ceil() * times;
    return (reach(radii.$1), reach(radii.$2));
  }
}

/// A gradient ramp ([ColorGradient]): the straight colours of what lies
/// there, by where on the paper it does (`Colour::Gradient`).
final class PaintedGradient extends PaintedByPixel {
  const PaintedGradient(this.ramp);

  final ResolvedLayerEffect ramp;

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) => _coloured(
    pixel,
    this
        .on(on.paper.canvasRect)
        .through(pixel.red, pixel.green, pixel.blue, (x: on.x, y: on.y)),
  );

  /// It on [paper], in the pixels that lies in.
  ColorGradient on(ui.Rect paper) {
    return ColorGradient.between(
      _placeOn(paper, ramp, 'rampStart'),
      _placeOn(paper, ramp, 'rampEnd'),
      startColor: ramp.color('rampStartColor'),
      endColor: ramp.color('rampEndColor'),
      // The words of Ramp Shape, in order: Linear Ramp, Radial Ramp.
      round: ramp.parameter('rampShape').round() == 1,
      share: 1 - ramp.parameter('rampBlend') / 100,
      scatter: ramp.parameter('rampScatter'),
    );
  }
}

/// A shape of one colour laid over the picture by where on the paper a pixel
/// lies.
sealed class PaintedInk extends PaintedByPixel {
  const PaintedInk(this.effect);

  final ResolvedLayerEffect effect;

  /// By itself and by Normal it lies on the whole paper; by any other blend
  /// it changes the picture's colour alone: where there is none there is
  /// nothing to blend with (inked.wgsl has whose word that is).
  @override
  bool get drawsAnywhere =>
      laying.over == null || laying.over == LayerBlendMode.normal;

  ({LayerBlendMode? over, int share}) get laying => _layingOf(effect);

  int get colour => argbAsRgbWord(effect.color('patternColor'));

  /// How much of the pixel at ([x], [y]) it takes on [paper], of 65535.
  int takenAt(ui.Rect paper, int x, int y);

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) {
    final taken = _liesOnIt(on)
        ? takenAt(on.paper.canvasRect, on.x, on.y) * laying.share / 65535
        : 0.0;
    final (:red, :green, :blue) = _wideColourOf(colour);
    final shown = (red: red, green: green, blue: blue, alpha: taken.round());
    if (laying.over == null) {
      return shown;
    }
    return drawsAnywhere ? _overIt(pixel, shown) : _withinIt(pixel, shown);
  }
}

/// A pattern ([LaidPattern], `Colour::Pattern`): [effect]'s Checkerboard,
/// Grid, Circle or Vignette.
final class PaintedPattern extends PaintedInk {
  const PaintedPattern(super.effect);

  @override
  int takenAt(ui.Rect paper, int x, int y) => on(paper).takenAt(x, y);

  /// It on [paper], in the pixels that lies in.
  LaidPattern on(ui.Rect paper) {
    final lane = effect.parameter;
    if (effect.kind == EffectKind.circle) {
      return _discOn(paper);
    }
    if (effect.kind == EffectKind.vignette) {
      final (:half, :softness) = vignetteOn(
        effect,
        wide: paper.width,
        high: paper.height,
      );
      return LaidPattern.beside(
        _placeOn(paper, effect, 'vignetteCenter'),
        half: half,
        softness: softness,
      );
    }
    final anchor = _placeOn(paper, effect, 'patternAnchor');
    final (width, height) = (lane('patternWidth'), lane('patternHeight'));
    // The words of Size From, in order.
    final size = switch (lane('patternSizeFrom').round()) {
      0 => switch (_placeOn(paper, effect, 'patternCorner')) {
        (final x, final y) => ((x - anchor.$1).abs(), (y - anchor.$2).abs()),
      },
      1 => (width, width),
      _ => (width, height),
    };
    final feather = (lane('patternFeatherWidth'), lane('patternFeatherHeight'));
    return effect.kind == EffectKind.checkerboard
        ? LaidPattern.squares(anchor, size: size, feather: feather)
        : LaidPattern.lines(
            anchor,
            size: size,
            border: lane('gridBorder'),
            feather: feather,
            turned: effect.flag('gridInverted'),
          );
  }

  LaidPattern _discOn(ui.Rect paper) {
    final lane = effect.parameter;
    final radius = lane('circleRadius');
    // The words of Edge, in order.
    final edge = lane('circleEdge').round();
    final half = lane('circleThickness') * (edge >= 3 ? radius / 100 : 1) / 2;
    final (outer, inner) = switch (edge) {
      0 => (radius, 0.0),
      1 => switch (lane('circleEdgeRadius')) {
        final other => (math.max(radius, other), math.min(radius, other)),
      },
      _ => (radius + half, radius - half),
    };
    final per = edge == 4 ? radius / 100 : 1;
    return LaidPattern.disc(
      _placeOn(paper, effect, 'circleCenter'),
      radius: outer,
      hole: inner > 0 ? inner : null,
      feather: (
        outer: lane('circleFeatherOuter') * per,
        inner: lane('circleFeatherInner') * per,
      ),
      turned: effect.flag('circleInverted'),
    );
  }
}

/// Lines ([SpeedLines], `Colour::Streaks`): [effect]'s Focus Lines or Speed
/// Lines.
final class PaintedLines extends PaintedInk {
  const PaintedLines(super.effect);

  @override
  int takenAt(ui.Rect paper, int x, int y) => on(paper).takenAt(x, y);

  /// Them on [paper], in the pixels that lies in.
  SpeedLines on(ui.Rect paper) {
    final lane = effect.parameter;
    final line = (
      thickness: lane('lineThickness') / 100,
      randomness: lane('lineRandomness') / 100,
      taper: lane('lineTaper') / 100,
    );
    final (time, seed) = (_evolvedNoise(effect), lane('randomSeed').round());
    return effect.kind == EffectKind.focusLines
        ? SpeedLines.round(
            _placeOn(paper, effect, 'linesCenter'),
            half: (
              paper.width * lane('linesWidth') / 200,
              paper.height * lane('linesHeight') / 200,
            ),
            count: lane('linesCount').round(),
            line: line,
            time: time,
            seed: seed,
          )
        : SpeedLines.along(
            _placeOn(paper, effect, 'linesOffset'),
            degrees: lane('linesAngle'),
            long: lane('linesLength'),
            apart: lane('linesSpacing'),
            line: line,
            time: time,
            seed: seed,
          );
  }
}

/// A soft line of two colours ([DrawnBeam], `Colour::Beam`): fx Beam's, or an
/// ellipse's outline, fx Ellipse's.
final class PaintedBeam extends PaintedByPixel {
  const PaintedBeam(this.effect);

  final ResolvedLayerEffect effect;

  @override
  bool get drawsAnywhere => true;

  /// What it is laid by; null where it is there by itself.
  LayerBlendMode? get over =>
      effect.flag('overOriginal') ? LayerBlendMode.normal : null;

  /// It on [paper], in the pixels that lies in.
  DrawnBeam on(ui.Rect paper) {
    final lane = effect.parameter;
    final colours = (
      inside: effect.color('insideColor'),
      outside: effect.color('outsideColor'),
    );
    final soft = lane('beamSoftness');
    if (effect.kind == EffectKind.ellipse) {
      return DrawnBeam.round(
        _placeOn(paper, effect, 'ellipseCenter'),
        across: lane('ellipseWidth') / 2,
        down: lane('ellipseHeight') / 2,
        half: lane('ellipseThickness') / 2,
        colours: colours,
        soft: soft,
      );
    }
    final (startX, startY) = _placeOn(paper, effect, 'beamStart');
    final (endX, endY) = _placeOn(paper, effect, 'beamEnd');
    return DrawnBeam.shot(
      (x: startX, y: startY, half: lane('beamStartThickness') / 2),
      (x: endX, y: endY, half: lane('beamEndThickness') / 2),
      length: lane('beamLength'),
      time: lane('beamTime'),
      away: effect.flag('beamInDepth'),
      colours: colours,
      soft: soft,
    );
  }

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) {
    final shown = _liesOnIt(on)
        ? this.on(on.paper.canvasRect).shownAt(on.x, on.y)
        : (red: 0, green: 0, blue: 0, alpha: 0);
    return over == null ? shown : _overIt(pixel, shown);
  }
}

/// A colour under the picture (`Colour::Solid`): fx Solid Composite's.
final class PaintedSolid extends PaintedByPixel {
  const PaintedSolid(this.effect);

  final ResolvedLayerEffect effect;

  @override
  bool get drawsAnywhere => true;

  /// What the picture is laid over it by.
  LayerBlendMode get over => EffectOperation.over(effect, 'solidBlend').mode!;

  int get colour => argbAsRgbWord(effect.color('solidColor'));

  /// How much there is of it and of the picture, of 65535.
  ({int solid, int source}) get shares => (
    solid: _wide(effect.parameter('solidOpacity') * 2.55),
    source: _wide(effect.parameter('sourceOpacity') * 2.55),
  );

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) {
    final (:red, :green, :blue) = _wideColourOf(colour);
    final (:solid, :source) = shares;
    return _overIt(
      (
        red: red,
        green: green,
        blue: blue,
        alpha: _liesOnIt(on) ? solid : 0,
      ),
      (
        red: pixel.red,
        green: pixel.green,
        blue: pixel.blue,
        alpha: (pixel.alpha * source / 65535).round(),
      ),
    );
  }
}

/// A picture of an effect's own over the one it is on, as clear as that is.
sealed class PaintedWithin extends PaintedByPixel {
  const PaintedWithin(this.effect);

  final ResolvedLayerEffect effect;

  ({LayerBlendMode? over, int share}) get laying => _layingOf(effect);

  /// What it is at the pixel ([x], [y]) of [paper].
  WideColour shownAt(ui.Rect paper, int x, int y);

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) => _shownWithinIt(
    pixel,
    shownAt(on.paper.canvasRect, on.x, on.y),
    laying,
  );
}

/// [grey], of 65535, as a colour.
WideColour _greyOf(int grey) => (red: grey, green: grey, blue: grey);

/// Four colours of four places ([FourColors]): the straight colours of what
/// lies there, by where on the paper it does (`Colour::Four`).
final class PaintedFourColors extends PaintedWithin {
  const PaintedFourColors(super.effect);

  /// It on [paper], in the pixels that lies in.
  FourColors on(ui.Rect paper) => FourColors(
    of: [
      for (var one = 1; one <= 4; one += 1)
        (
          _placeOn(paper, effect, 'fourPoint$one'),
          effect.color('fourColor$one'),
        ),
    ],
    blend: effect.parameter('fourBlend'),
    jitter: effect.parameter('fourJitter'),
  );

  @override
  WideColour shownAt(ui.Rect paper, int x, int y) =>
      on(paper).shownAt((x: x, y: y));
}

/// Clouds over a picture ([CloudNoise]), as clear as that is
/// (`Colour::Clouds`): fx Fractal Noise.
final class PaintedClouds extends PaintedWithin {
  const PaintedClouds(super.effect);

  /// Them on [paper], in the pixels that lies in.
  CloudNoise on(ui.Rect paper) {
    final lane = effect.parameter;
    final scale = lane('noiseScale') / 100;
    return CloudNoise(
      CloudKind.values[lane('fractalType').round()],
      _evolvedNoise(effect),
      lattices: CloudLattices(
        offset: _placeOn(paper, effect, 'turbulenceOffset'),
        centre: (paper.center.dx, paper.center.dy),
        size: effect.flag('noiseUniformScaling')
            ? (scale, scale)
            : (lane('noiseScaleWidth') / 100, lane('noiseScaleHeight') / 100),
        degrees: lane('noiseRotation'),
        each: (
          size: lane('subScaling') / 100,
          degrees: lane('subRotation'),
          offset: _wayOf(paper, effect, 'subOffset'),
        ),
        perspective: effect.flag('perspectiveOffset'),
      ),
      deep: lane('complexity'),
      influence: lane('subInfluence') / 100,
      seed: lane('randomSeed').round(),
      tone: GreyTone(
        contrast: lane('noiseContrast') / 100,
        brightness: lane('noiseBrightness') / 100,
        overflow: GreyOverflow.values[lane('noiseOverflow').round()],
        inverted: effect.flag('noiseInverted'),
      ),
    );
  }

  @override
  WideColour shownAt(ui.Rect paper, int x, int y) =>
      _greyOf(on(paper).greyAt(x, y));
}

/// Cells over a picture ([CellNoise]), as clear as that is
/// (`Colour::Cells`): fx Cell Pattern.
final class PaintedCells extends PaintedWithin {
  const PaintedCells(super.effect);

  /// Them on [paper], in the pixels that lies in.
  CellNoise on(ui.Rect paper) {
    final lane = effect.parameter;
    return CellNoise(
      CellKind.values[lane('cellKind').round()],
      _evolvedNoise(effect),
      offset: _placeOn(paper, effect, 'cellOffset'),
      size: lane('cellSize'),
      disperse: lane('cellDisperse'),
      seed: lane('randomSeed').round(),
      tone: GreyTone(
        contrast: lane('cellContrast') / 100,
        brightness: 0,
        overflow: GreyOverflow.values[lane('cellOverflow').round()],
        inverted: effect.flag('cellInverted'),
      ),
    );
  }

  @override
  WideColour shownAt(ui.Rect paper, int x, int y) =>
      _greyOf(on(paper).greyAt(x, y));
}

/// A halftone of the picture ([Halftone], `Colour::Screened`): [effect]'s, a
/// Halftone.
final class PaintedHalftone extends PaintedByPixel {
  const PaintedHalftone(this.effect);

  final ResolvedLayerEffect effect;

  /// It on [paper], in the pixels that lies in.
  Halftone on(ui.Rect paper) {
    final lane = effect.parameter;
    return Halftone(
      HalftoneShape.values[lane('halftoneShape').round()],
      HalftoneInks.values[lane('halftoneInk').round()],
      place: _placeOn(paper, effect, 'halftoneOffset'),
      size: lane('halftoneSize'),
      degrees: lane('halftoneAngle'),
      ink: argbAsRgbWord(effect.color('dotColor')),
      ground: argbAsRgbWord(effect.color('groundColor')),
      share: _wide(lane('groundOpacity') * 2.55),
    );
  }

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) =>
      this.on(on.paper.canvasRect).through(pixel, on.x, on.y);
}

/// The noise of [effect], as far on as its Evolution is.
GradientNoise _evolvedNoise(ResolvedLayerEffect effect) => GradientNoise(
  turns: effect.parameter('evolution') / 360,
  cycle: effect.flag('cycleEvolution')
      ? effect.parameter('cycle').round()
      : null,
);

/// How far the point [id] of [effect] lies from the corner of [paper], where
/// it rests.
(double, double) _wayOf(ui.Rect paper, ResolvedLayerEffect effect, String id) {
  final (x, y) = _placeOn(paper, effect, id);
  return (x - paper.left, y - paper.top);
}

/// [laid] over [pixel], as the eyedropper reads what an effect lays by a
/// blend: as Normal, whichever it is — a row's own it reads so too
/// (`canvas_color_sampler.dart`).
WidePixel _overIt(WidePixel pixel, WidePixel laid) {
  final top = laid.alpha / 65535;
  final under = pixel.alpha / 65535 * (1 - top);
  final all = top + under;
  if (all == 0) {
    return pixel;
  }
  int channel(int was, int now) => ((now * top + was * under) / all).round();
  return (
    red: channel(pixel.red, laid.red),
    green: channel(pixel.green, laid.green),
    blue: channel(pixel.blue, laid.blue),
    alpha: (all * 65535).round(),
  );
}

/// What shows at [pixel] of a picture of an effect's own, [own] there: it
/// over what the pixel shows, or by itself, as clear as the pixel was.
WidePixel _shownWithinIt(
  WidePixel pixel,
  WideColour own,
  ({LayerBlendMode? over, int share}) laying,
) {
  final (:red, :green, :blue) = own;
  final (:over, :share) = laying;
  return over == null
      ? (
          red: red,
          green: green,
          blue: blue,
          alpha: (pixel.alpha * share / 65535).round(),
        )
      : _withinIt(pixel, (red: red, green: green, blue: blue, alpha: share));
}

/// [laid] over what there is of [pixel], as clear as that was (the engine's
/// `blend_within`), its blend read as [_overIt]'s is.
WidePixel _withinIt(WidePixel pixel, WidePixel laid) {
  if (pixel.alpha == 0) {
    return pixel;
  }
  final over = _overIt((
    red: pixel.red,
    green: pixel.green,
    blue: pixel.blue,
    alpha: 65535,
  ), laid);
  return (
    red: over.red,
    green: over.green,
    blue: over.blue,
    alpha: pixel.alpha,
  );
}

/// The three channels of [word], R|G<<8|B<<16, on the engine's scale.
WideColour _wideColourOf(int word) => (
  red: (word & 0xff) * 257,
  green: (word >> 8 & 0xff) * 257,
  blue: (word >> 16 & 0xff) * 257,
);

/// Grain ([Grain]): the straight colours of what lies there, each thrown a
/// little lighter or darker (`Colour::Noise`).
final class PaintedNoise extends PaintedByPixel {
  const PaintedNoise(this.noise);

  final Grain noise;

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) => _coloured(
    pixel,
    noise.through(pixel.red, pixel.green, pixel.blue, (x: on.x, y: on.y)),
  );
}

/// A picture lifted off the black or the white it is laid on ([Unmult],
/// `Colour::Unmult`).
final class PaintedUnmult extends PaintedByPixel {
  const PaintedUnmult(this.unmult);

  final Unmult unmult;

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) =>
      unmult.through(pixel);
}

/// The bright part of a picture, past the threshold of its three [words]
/// ([Glow.bright]): what a glow's Gaussian blurs (`Colour::Bright`).
final class PaintedBright extends PaintedEffect {
  const PaintedBright(this.words);

  final List<int> words;
}

/// The picture as OKLab has it (`Colour::Lab`): what fx Find Edges tells an
/// edge by.
final class PaintedInLab extends PaintedEffect {
  const PaintedInLab();
}

/// How high the picture stands, as opaque and as bright as it is, as it lies
/// and by the paper's edge (`Colour::Height`): what an emboss lights the
/// slopes of ([PaintedRelief]).
final class PaintedHeight extends PaintedEffect {
  const PaintedHeight({required this.reach});

  /// What is to soften it reaches so far.
  final int reach;

  /// What the paper's edge holds stands past the paper as well, and what
  /// softens it reads that from the pixel past the last one lit.
  @override
  ui.Rect past(ui.Rect drawn) => drawn.inflate(reach + 1.0);
}

/// A [law] that makes each pixel of the ones a little way round it — fx
/// Sharpen and Find Edges, and what a choke grows and shrinks by
/// (`Colour::Sharpen` and its kin).
final class PaintedRound extends PaintedEffect {
  const PaintedRound(this.law);

  final RoundLaw law;

  /// It draws nowhere that nothing is drawn, save where that grows, but a
  /// pixel changed changes the ones round it.
  @override
  ui.Rect past(ui.Rect drawn) => EdgeInsets.symmetric(
    horizontal: law.right.toDouble(),
    vertical: law.down.toDouble(),
  ).inflateRect(drawn);

  @override
  InkFade? inkOf(InkFade handed) => switch (law.grows) {
    true => handed.grown((law.right, law.down)),
    false => handed.shrunk((law.surely, law.surely)),
    null => null,
  };
}

/// How much stays of a picture, a pixel at a time — what is put, or how much
/// stays alone ([PaintedMatteAlone]), for its edge to be softened.
sealed class PaintedMatte extends PaintedByPixel {
  const PaintedMatte();
}

/// What stays of a picture by how bright it is ([LightBand],
/// `Colour::Band`): fx Luma Key's.
final class PaintedBand extends PaintedMatte {
  const PaintedBand(this.band);

  final LightBand band;

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) =>
      band.keeps(pixel.red, pixel.green, pixel.blue)
      ? pixel
      : (red: pixel.red, green: pixel.green, blue: pixel.blue, alpha: 0);
}

/// The paper's rim lit ([LitRim], `Colour::Rim`): fx Bevel Edges'.
final class PaintedRim extends PaintedByPixel {
  const PaintedRim(this.bevel);

  final ResolvedLayerEffect bevel;

  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) => _coloured(
    pixel,
    this
        .on(on.paper.canvasRect)
        .through(pixel.red, pixel.green, pixel.blue, (x: on.x, y: on.y)),
  );

  /// It on [paper], in the pixels that lies in.
  LitRim on(ui.Rect paper) => LitRim.of(
    paperOnWholePixels(paper),
    share: bevel.parameter('edgeThickness'),
    degrees: bevel.parameter('lightAngle'),
    argb: bevel.color('lightColor'),
    intensity: bevel.parameter('lightIntensity'),
  );
}

/// What an fx wipe leaves of a picture by where on the paper it lies
/// ([WipeShape], `Colour::Wipe`): [effect]'s Linear Wipe, Radial Wipe,
/// Venetian Blinds or Iris Wipe.
final class PaintedWipe extends PaintedMatte {
  PaintedWipe(this.effect);

  final ResolvedLayerEffect effect;

  late final GaussianBlur feather = GaussianBlur.soft(
    effect.parameter(
      effect.kind == EffectKind.irisWipe ? 'irisFeather' : 'wipeFeather',
    ),
  );

  /// Whether it has begun — an iris', by its two radii: another's
  /// completion is its [EffectKind.strength], and it is no part without
  /// ([ResolvedLayerEffect.isNoOp]).
  bool get hidesAny =>
      effect.kind != EffectKind.irisWipe ||
      effect.parameter('irisOuter') > 0 ||
      effect.flag('irisUsesInner') && effect.parameter('irisInner') > 0;

  /// It on [paper], in the pixels that lies in.
  WipeShape on(ui.Rect paper) {
    final whole = paperOnWholePixels(paper);
    final lane = effect.parameter;
    return switch (effect.kind) {
      EffectKind.linearWipe => WipeShape.line(
        whole,
        share: lane('wipeCompletion') / 100,
        degrees: lane('wipeAngle'),
      ),
      EffectKind.radialWipe => WipeShape.sector(
        whole,
        centre: _placeOn(paper, effect, 'wipeCenter'),
        share: lane('wipeCompletion') / 100,
        degrees: lane('wipeStart'),
        way: SectorWay.values[lane('wipeWay').round()],
      ),
      EffectKind.venetianBlinds => WipeShape.stripes(
        whole,
        share: lane('wipeCompletion') / 100,
        degrees: lane('blindsDirection'),
        width: lane('blindsWidth'),
      ),
      _ => WipeShape.star(
        whole,
        centre: _placeOn(paper, effect, 'irisCenter'),
        points: lane('irisPoints').round(),
        outer: lane('irisOuter'),
        inner: effect.flag('irisUsesInner') ? lane('irisInner') : null,
        degrees: lane('irisTurn'),
      ),
    };
  }

  /// The pixel, as much of it as is left: its feather over the pixels that
  /// takes in, or over 49 by 49 squares of them at most.
  @override
  WidePixel through(WidePixel pixel, PixelOfPaper on) {
    final shape = this.on(on.paper.canvasRect);
    final reach = feather.wholeReach.$1;
    final each = (reach / 24).ceil().clamp(1, 1 << 20);
    var (left, all) = (0.0, 0.0);
    for (var y = -reach ~/ each * each; y <= reach; y += each) {
      for (var x = -reach ~/ each * each; x <= reach; x += each) {
        final share = feather.weighs(x) * feather.weighs(y);
        left += share * shape.leftAt(on.x + x, on.y + y, wide: each);
        all += share;
      }
    }
    return (
      red: pixel.red,
      green: pixel.green,
      blue: pixel.blue,
      alpha: (pixel.alpha * left / all / 65535).round(),
    );
  }
}

/// How much [matte] leaves alone, [forWhat] comes after it to read: so far
/// round what is drawn as those do.
final class PaintedMatteAlone extends PaintedEffect {
  const PaintedMatteAlone(this.matte, {required this.forWhat});

  final PaintedMatte matte;
  final List<PaintedEffect> forWhat;

  @override
  ui.Rect past(ui.Rect drawn) =>
      forWhat.fold(drawn, (drawn, each) => each.past(drawn));
}

/// What the effect before it made laid with the picture that the one [back]
/// before it was handed: a law of two pictures.
sealed class PaintedOnEarlier extends PaintedEffect {
  const PaintedOnEarlier({this.back = 1});

  final int back;
}

/// The picture its effect was handed, [back] before this, cut by what that
/// effect made since: a softened matte's (`Op::Matte`).
final class PaintedCut extends PaintedOnEarlier {
  const PaintedCut({required super.back});
}

/// The picture its effect was handed, [back] before this, as opaque as what
/// that effect made since: a choke's, and one whose alpha is blurred apart
/// (`Op::Matte`).
final class PaintedAsOpaque extends PaintedOnEarlier {
  const PaintedAsOpaque({required super.back});
}

/// The picture its effect was handed, [back] before this, eaten into from its
/// edges by how deep within it that effect has told each pixel to lie
/// ([RoughEdge], `Op::Laid`, blur/rough.wgsl): fx Roughen Edges'.
final class PaintedRough extends PaintedOnEarlier {
  const PaintedRough(this.effect, {required super.back});

  final ResolvedLayerEffect effect;

  /// How deep the pixels of [effect]'s picture are told to lie: as deep as
  /// it eats, wherever the paper lies.
  static DepthWithin depthOf(ResolvedLayerEffect effect) =>
      PaintedRough(effect, back: 0).on(ui.Rect.zero).depth;

  /// It on [paper], in the pixels that lies in.
  RoughEdge on(ui.Rect paper) {
    final lane = effect.parameter;
    final kind = RoughKind.values[lane('edgeType').round()];
    final influence = lane('fractalInfluence');
    final size = lane('edgeScale') / 100 / 4;
    double stretched(double by) =>
        size * alikeExp(math.max(0, by) / 100 * math.ln10);
    final argb = effect.color('edgeColor');
    return RoughEdge(
      kind,
      border: lane('edgeBorder'),
      sharpness: lane('edgeSharpness'),
      clouds: CloudNoise(
        kind.clouds,
        _evolvedNoise(effect),
        lattices: CloudLattices(
          offset: _placeOn(paper, effect, 'turbulenceOffset'),
          centre: (paper.center.dx, paper.center.dy),
          size: (
            stretched(lane('edgeStretch')),
            stretched(-lane('edgeStretch')),
          ),
          degrees: 0,
          each: (size: .5, degrees: 0, offset: (0, 0)),
          perspective: false,
        ),
        deep: lane('complexity'),
        influence: .5,
        seed: lane('randomSeed').round(),
        // White where they have no say, so an edge goes all of its way.
        tone: GreyTone(
          contrast: influence,
          brightness: (1 - influence) / 2,
          overflow: GreyOverflow.clip,
          inverted: false,
        ),
      ),
      colour: (argbRed(argb), argbGreen(argb), argbBlue(argb)),
    );
  }
}

/// The picture lit by how the effect before it — that picture, blurred —
/// rises towards a light (`Op::Laid`, blur/bevel.wgsl). It draws no pixel
/// more nor less.
final class PaintedBevel extends PaintedOnEarlier {
  /// What [height] blurs lit from [degrees], up at 0 and clockwise, by
  /// [intensity] of the colour [argb], 0…1: all of it on the first pixel of
  /// an edge that faces the light squarely, and as much less past that as
  /// the blur falls off there.
  PaintedBevel(
    GaussianBlur height, {
    required double degrees,
    required int argb,
    required double intensity,
  }) : words = [
         (256 / height.steepest).round(),
         (-turnSin(degrees) * 4096).round(),
         (turnCos(degrees) * 4096).round(),
         for (final channel in const [argbRed, argbGreen, argbBlue])
           (channel(argb) / 255 * intensity * 65536).round(),
       ];

  /// bevel.wgsl's: how many times, of 256, the way from the light, of 4096,
  /// and its light, of 65536.
  final List<int> words;

  /// Those beside each too, whose height it rises from.
  ///
  /// ↩️Said of what it takes alone till 2026-12-29: of a picture drawn on,
  /// the pixels a step past its blur were lit as they had been.
  @override
  ui.Rect past(ui.Rect drawn) => drawn.inflate(1);
}

/// The picture, or a middle grey as opaque, lit as a surface as high as the
/// effect before it — the picture's height ([PaintedHeight]), softened —
/// says (`Op::Laid`, blur/relief.wgsl). It draws no pixel more nor less.
///
/// 📐A light thirty degrees high, whose sine is a half, leaves what lies flat
/// as it was: a middle grey stays one. How steep a surface is of so much
/// height is the effect's own to say: here the edge of what is drawn, or one
/// of black and white, is a slope of forty-five degrees at [steep] of one —
/// so the wider it is softened the higher it stands, and is as steep. ↩️Till
/// 2026-12-28 an emboss was a difference between two pixels, so many times
/// over (relief.wgsl has it).
final class PaintedRelief extends PaintedOnEarlier {
  /// What [height] softens lit from [degrees], up at 0 and clockwise. The
  /// picture is what that height was made of, before it was softened.
  PaintedRelief(
    GaussianBlur height, {
    required double degrees,
    required double steep,
    required bool ofItsOwnColour,
  }) : words = [
         _rise(_whole / 2 * height.steepest / steep),
         (turnSin(degrees) * _far).round(),
         (-turnCos(degrees) * _far).round(),
         if (ofItsOwnColour) 1 else 0,
       ],
       super(back: 2);

  /// All a height may be, of which being all opaque is a half and being all
  /// bright the other.
  static const int _whole = 65535;

  /// How far the light comes from along the paper, of 4096 all together:
  /// thirty degrees up, by the cosine of that.
  static const double _far = 4096 * 0.8660254037844386;

  /// The kernel's own bounds: none less than one, nor past its word — a
  /// surface of no steepness, which is flat.
  static int _rise(double by) =>
      by < 0x7fffffff ? math.max(by.round(), 1) : 0x7fffffff;

  /// relief.wgsl's, before the paper's: how much a height rises between a
  /// pixel's two neighbours at forty-five degrees, where the light comes
  /// from, and whether it is the picture's own colour that is lit.
  final List<int> words;

  /// Those beside each too, whose height it rises from.
  @override
  ui.Rect takes(ui.Rect shows) => shows.inflate(1);
}

/// Each colour of the picture carried on, away from what the effect before
/// it — that picture blurred — made of it: by [amount] of what the two are
/// apart, 1 for as much again, less [threshold] of the whole, 0…1
/// (`Op::Laid`, blur/apart.wgsl). It draws no pixel more nor less.
final class PaintedApart extends PaintedOnEarlier {
  const PaintedApart({required this.amount, required this.threshold});

  final double amount;
  final double threshold;

  /// apart.wgsl's: the whole of [amount], its 65535ths, the threshold.
  List<int> get words {
    final times = amount.floor();
    return [
      times,
      ((amount - times) * 65535).round(),
      (threshold * 65535).round(),
    ];
  }
}

/// The picture with [colours] of it those of what the effect before it —
/// that picture blurred — made of it (`Op::Laid`, blur/taken.wgsl).
final class PaintedTaken extends PaintedOnEarlier {
  const PaintedTaken(this.colours, {required this.onThePaper});

  /// A bit each: red's 1, green's 2, blue's 4.
  final int colours;

  /// Whether nothing past the paper is left.
  final bool onThePaper;
}

/// What a picture casts (`Colour::Cast`): what a shadow's Gaussian blurs.
final class PaintedCast extends PaintedEffect {
  const PaintedCast(this.cast);

  final PictureCast cast;

  /// To the sides it falls to, alone: the picture is still to be laid over
  /// it, so what is drawn is where either lies.
  @override
  ui.Rect past(ui.Rect drawn) => drawn.expandToInclude(_fallen(drawn, 1));

  /// From the sides it falls from.
  @override
  ui.Rect takes(ui.Rect shows) => shows.expandToInclude(_fallen(shows, -1));

  /// [of] fallen as far as the shadow has, or as far back at -1: every pixel
  /// any of it lies on, falling between two.
  ui.Rect _fallen(ui.Rect of, int way) => wholePixelsOver(
    of.translate(
      way * cast.right / PictureCast.perPixel,
      way * cast.down / PictureCast.perPixel,
    ),
  );
}

/// What the effect before it made, laid elsewhere by one map
/// (`Colour::Placed`): a radial shadow, thrown from its light, and what a
/// Transform sets down.
final class PaintedPlaced extends PaintedEffect {
  const PaintedPlaced(this.law);

  final PlacedPicture law;

  @override
  ui.Rect past(ui.Rect drawn) => law.past(drawn);

  @override
  ui.Rect takes(ui.Rect shows) => law.takes(shows);
}

/// The picture that the effect [back] before this was handed, over what the
/// one before it made of that (`Op::Laid`, blur/over.wgsl).
final class PaintedOver extends PaintedOnEarlier {
  const PaintedOver({required super.back});
}

/// A glow's light — what the effect before it made — laid with the picture
/// that the one [back] before it was handed (`Op::Laid`, blur/glow.wgsl).
final class PaintedGlow extends PaintedOnEarlier {
  const PaintedGlow({
    required this.operation,
    required this.light,
    required super.back,
  });


  /// What the picture is laid onto the light by; null for the light alone
  /// ([GlowOperation.mode]).
  final LayerBlendMode? operation;

  /// The words of `glow.wgsl` after its operation ([Glow.light]).
  final List<int> light;
}

/// What the effect before it made laid over what that effect was handed —
/// the one [back] before this, where it is made in several — at [share] of
/// it, 0…1 ([ResolvedLayerEffect.effectOpacity]) — the engine lays it
/// (`Op::Mix`, composite_tree_plan.dart). A colour's is folded into its
/// matrix instead ([_colourPart]).
@immutable
final class PaintedMix extends PaintedEffect {
  const PaintedMix(this.share, {this.back = 1});

  final double share;
  final int back;
}

/// What [effects] — a run of a chain's painted effects, which a draw
/// carries ([CompositeEffectPlan.finalEffects], a step's `then`) — paint,
/// in their order: each Gaussian, and the colour between them folded into
/// one matrix — but a colour of what shows ([_ColourPart.ofWhatShows]),
/// which stands after it; nothing for an effect that changes no pixel. The
/// engine lays each (composite_tree_plan.dart).
List<PaintedEffect> paintedEffectsOf(
  List<ResolvedLayerEffect> effects, {
  ui.Rect? paper,
}) {
  final painted = <PaintedEffect>[];
  for (final effect in effects) {
    switch (_paintPartOf(effect, paper: paper)) {
      // Reaching here means a route resolved a chain without splitting it —
      // an assert rather than a silent skip, because the silent version
      // looks exactly like "the artist set Amount to 0".
      case _SplitPart(:final splitBy):
        assert(false, splitBy);
      case _StepPart() ||
          _PaperEdgePart() ||
          _MosaicPart() ||
          _MedianPart() ||
          _MovedPart() ||
          _ToldPart() ||
          _PluginPart():
        assert(
          false,
          'A shaded effect, a blur on the paper, a mosaic, a median, a move, '
          'what another row tells and a plugin are steps of their own — see '
          'resolveCompositeEffectPlan.',
        );
      case _NoPart():
        break;
      case _ColourPart(:final next, :final ofWhatShows):
        if (painted.lastOrNull case PaintedColour(:final matrix)
            when !ofWhatShows) {
          painted.last = PaintedColour(composeColorMatrices(next, matrix));
        } else {
          painted.add(PaintedColour(next));
        }
      case _PixelPart(:final made):
        painted.addAll(_mixedIn([made], effect.effectOpacity));
      case _SpatialPart(:final made):
        painted.addAll(_mixedIn(made, effect.effectOpacity));
    }
  }
  return painted;
}

/// What an effect has [made], and its mix where it lays less than all of it:
/// [share].
List<PaintedEffect> _mixedIn(List<PaintedEffect> made, double share) => [
  ...made,
  if (share < 1) PaintedMix(share, back: made.length),
];

/// A directional blur: a step of passes along its way.
_PaintPart _directionalBlurPart(ResolvedLayerEffect effect) {
  final length = effect.parameter('blurLength');
  final radians = effect.parameter('direction') * math.pi / 180;
  final (dx, dy) = (alikeSin(radians), -alikeCos(radians));
  return _StepPart(directionalBlurPasses(dx: dx, dy: dy, length: length));
}

/// A radial blur of no amount changes no pixel, whichever way it turns —
/// as [_directionalBlurPart]'s length. Its centre stands on [paper] — where
/// its keys put it, or the paper's middle — and the
/// paper's corner farthest from it is how far a pixel it blurs lies: how
/// finely it is laid ([radialBlurPasses]). Ink past the paper is blurred as
/// finely as its edge is.
_PaintPart _radialBlurPart(ResolvedLayerEffect effect, ui.Rect? paper) {
  final amount = effect.parameter('amount');
  // Asked by a reader that does no spatial work: it skips the part, so
  // nothing in it is read.
  if (paper == null) {
    return const _StepPart([]);
  }
  final (centerX, centerY) = _placeOn(paper, effect, 'center');
  final center = ui.Offset(centerX, centerY);
  final farthest = [
    paper.topLeft,
    paper.topRight,
    paper.bottomLeft,
    paper.bottomRight,
  ].map((corner) => (corner - center).distance).reduce(math.max);
  // The words of Type and of Antialiasing, in order: Spin, Zoom; Best,
  // Draft.
  final spin = effect.parameter('type').round() == 0;
  // Spin's Amount is degrees, Zoom's the streak a percent of the way out.
  final across = spin ? amount * math.pi / 180 : amount / 100;
  return _StepPart(
    radialBlurPasses(
      centerX: center.dx,
      centerY: center.dy,
      spin: spin,
      across: across,
      farthest: farthest,
      draft: effect.parameter('antialiasing').round() == 1,
    ),
  );
}

/// The row of its cut whose picture a step of [effect] reads — a camera
/// lens blur's blur map (🗣️I-132-Q16 a), or the one that tells it
/// ([ToldEffect]) — null where it reads none.
LayerId? effectReadsRow(ResolvedLayerEffect effect) =>
    effect.layers.values.nonNulls.firstOrNull;

/// A camera lens blur of no radius changes no pixel, whatever its iris —
/// as [_directionalBlurPart]'s length. What it reads past the paper is the
/// paper's, on whole pixels, as the Gaussian's is ([paperOnWholePixels]).
_PaintPart _cameraLensBlurPart(ResolvedLayerEffect effect, ui.Rect? paper) {
  final radius = effect.parameter('blurRadius');
  final edge = BlurEdge.of(effect);
  return _StepPart(
    // Asked with no paper where it reads past the paper: a reader that
    // does no spatial work, which skips the part, so nothing in it is read.
    edge.keepsToThePaper && paper == null
        ? const []
        : cameraLensBlurPasses(
            (
              radius: radius,
              iris: (
                // The words of Shape, in order: a triangle's three sides to
                // a decagon's ten.
                sides: effect.parameter('irisShape').round() + 3,
                roundness: effect.parameter('irisRoundness') / 100,
                aspect: effect.parameter('irisAspectRatio'),
                rotation: effect.parameter('irisRotation') * math.pi / 180,
                fringe: effect.parameter('irisDiffractionFringe'),
                softness: effect.parameter('irisSoftness') / 100,
                colours: irisColoursOf(
                  aberration: effect.parameter('irisAberration') / 100,
                  edge: effect.color('irisEdgeColor'),
                ),
              ),
              light: (
                gain: effect.parameter('highlightGain'),
                threshold: effect.parameter('highlightThreshold') / 255,
                saturation: effect.parameter('highlightSaturation') / 100,
                linear: effect.flag('useLinearWorkingSpace'),
                preserves: effect.parameter('highlightPreserve') / 100,
              ),
            ),
            paper: edge.keepsToThePaper
                ? (rect: paperOnWholePixels(paper!), edge: edge)
                : null,
            map: effectReadsRow(effect) == null
                ? null
                : (
                    // The words of Blur Map Channel, in order.
                    channel: IrisMapChannel
                        .values[effect.parameter('blurMapChannel').round()],
                    focal: effect.parameter('blurFocalDistance'),
                    inverts: effect.flag('invertBlurMap'),
                  ),
          ),
  );
}

/// [paper] on whole pixels: where a blur that reads past the paper reads
/// its edge as its [BlurEdge] has it, and is cut to it — the Gaussian's
/// ([PaperEdgeEffect]) and the camera lens blur's alike.
ui.Rect paperOnWholePixels(ui.Rect paper) => ui.Rect.fromLTRB(
  paper.left.roundToDouble(),
  paper.top.roundToDouble(),
  paper.right.roundToDouble(),
  paper.bottom.roundToDouble(),
);

/// The onion-skin Colors tint as a color matrix: every pixel takes the
/// tint's RGB and keeps only its own alpha (scaled by the tint's).
///
/// 🚨THIS EXISTS SO THE GHOST CAN HAVE BOTH. The tint used to be written
/// straight onto `Paint.colorFilter`, which is ONE slot — so a ghost could
/// wear the tint or the row's effects, never both, and the chain was
/// dropped with a comment calling ghosts "editing scaffolding". That was
/// the slot talking, not a decision. ✅유저 2026-08-27 (I-8-Q5) chose "the
/// ghost shows the pixels the screen shows", and a matrix composes with the
/// color effects for free — only a blur still needs its own buffer.
///
/// Rows are `ColorFilter.mode(tint, srcIn)` written out: out.rgb = tint.rgb,
/// out.a = tint.a × in.a. The translation column is 0…255, per
/// `ColorFilter.matrix`'s contract.
List<double> onionTintColorMatrix(int argb) {
  final alpha = argbAlpha(argb) / 255.0;
  final red = argbRed(argb).toDouble();
  final green = argbGreen(argb).toDouble();
  final blue = argbBlue(argb).toDouble();
  return <double>[
    0, 0, 0, 0, red, //
    0, 0, 0, 0, green,
    0, 0, 0, 0, blue,
    0, 0, 0, alpha, 0,
  ];
}

/// What a step draws before its painted effects — each draw a fragment
/// shader over the whole raster, at the identity.
sealed class EffectStepLead extends ChainDraw {
  const EffectStepLead();
}

/// The colour keys standing together in the chain: a draw a key, each over
/// the picture the key before it made and the step's input — what a
/// restore gives back to ([CelColorKey.alphaFor]).
final class KeyRun extends EffectStepLead {
  const KeyRun(this.keys);

  final List<CelColorKey> keys;

  /// Keys take away alone.
  @override
  ui.Rect past(ui.Rect drawn) => drawn;

  @override
  bool get drawsAnywhere => false;
}

/// Where a blur that reads past [paper]'s edge as [edge] has it, and is cut
/// to the paper, takes what is drawn within [drawn], which it would take to
/// [gone] if it were not cut — no farther than the paper, and all over it
/// where [gone] leaves it and comes back at its other side.
ui.Rect _keptToThePaper(
  ui.Rect gone, {
  required ui.Rect drawn,
  required ui.Rect paper,
  required BlurEdge edge,
}) {
  final comesRound =
      edge == BlurEdge.wrapAround && paper.expandToInclude(gone) != paper;
  return comesRound
      ? drawn.expandToInclude(paper)
      : paper.overlaps(gone)
      ? drawn.expandToInclude(gone.intersect(paper))
      : drawn;
}

/// An effect that reads past the pixel and that no `ui.ImageFilter` carries:
/// a directional, a radial or a camera lens blur, drawn in its [passes]'
/// rasters.
///
/// 🔬WHY NOT `ImageFilter.shader`. Measured on Impeller (10-28,
/// `flutter_tester --enable-impeller`): a shader filter is evaluated in
/// device space — a canvas turned 90° left a horizontal blur horizontal,
/// where the Gaussian turned with it — and paints no further than the
/// picture it is handed: a blur 16 long over a dot spread it ±1 px. A step
/// rasters at the identity over a buffer the plan already grew
/// ([CompositeEffectPlan.grown]) — and INSIDE that raster, where
/// neither holds, a directional or a radial blur's passes are shader
/// filters on Impeller: the layers of one picture, not a raster a pass
/// (🗣️effect-step-passes-each-pay-a-snapshot-Q1 a, `applyEffectSteps`, as
/// the Flutter chain ran them till it went —
/// the-flutter-fx-chain-is-a-second-chain).
final class ShadedEffect extends EffectStepLead {
  const ShadedEffect(this.effect, this.passes, {required this.paper});

  final ResolvedLayerEffect effect;
  final List<ShadedPass> passes;

  /// Where the paper lies, which its edge is read by.
  final ui.Rect paper;

  @override
  ui.Rect past(ui.Rect drawn) {
    final edge = BlurEdge.of(effect);
    if (!edge.keepsToThePaper) {
      return passes.fold(drawn, (at, pass) => pass.past(at));
    }
    return _keptToThePaper(
      passes.fold(drawn, (at, pass) => pass.past(at, paper: paper)),
      drawn: drawn,
      paper: paper,
      edge: edge,
    );
  }

  /// A camera lens blur runs apart, over one picture however its row is
  /// drawn on: what it made is made again only as far round a change as it
  /// reads (`FxPluginSince`).
  @override
  bool get drawsAnywhere =>
      BlurEdge.of(effect).keepsToThePaper || effect.kind.runsApart;
}

/// Blurs repeating the paper's edge pixels past it and cut to it — a
/// Gaussian's Repeat Edge Pixels (🗣️I-132-Q14 a, 유저 2026-10-28: the
/// paper's edge, on a layer and a folder alike), what is [made] one after
/// another, a blur over the [paper] cut out of what it is handed.
///
/// 🔬WHY A STEP. Measured on Impeller (10-28, `flutter_tester
/// --enable-impeller`): a blur's clamp repeats the edge of the image it is
/// drawn with and paints past it, and drawn from a part of a larger image
/// it repeats nothing — the decal's pixels. The paper has to be an image of
/// its own, and only a step holds one.
final class PaperEdgeEffect extends EffectStepLead {
  const PaperEdgeEffect(this.effect, this.made, {required this.paper});

  final ResolvedLayerEffect effect;
  final List<PaintedEffect> made;
  final ui.Rect paper;

  @override
  ui.Rect past(ui.Rect drawn) => _keptToThePaper(
    made.fold(drawn, (at, each) => each.past(at)),
    drawn: drawn,
    paper: paper,
    edge: _edgeOf(made),
  );

  @override
  bool get drawsAnywhere => true;
}

/// fx Mosaic: the [paper] cut into blocks alike, on past it as they go
/// (mosaic.rs).
///
/// A whole number of blocks a way, a pixel two of them share mixed of both by
/// how much of it lies in each.
///
/// ↩️Till 2026-12-26 it said here: 「🔬As After Effects' cuts its layer (검증
/// 2026-12-23, on what-reads-round-a-pixel-joins-the-fx-list) … but at the
/// paper's outermost pixels, which AE leaves a hundredth clear.」 It cuts and
/// mixes the same still; a sharp block's one pixel is its middle's since
/// (mosaic.wgsl).
final class MosaicEffect extends EffectStepLead {
  const MosaicEffect(this.effect, {required this.paper});

  final ResolvedLayerEffect effect;
  final ui.Rect paper;

  int get across => effect.parameter('horizontalBlocks').round();
  int get down => effect.parameter('verticalBlocks').round();

  /// Whether a block is one pixel's colour, the one its middle lies in.
  bool get sharp => effect.flag('sharpColors');

  /// All a block touches changes with it.
  @override
  ui.Rect past(ui.Rect drawn) {
    final whole = paperOnWholePixels(paper);
    final (left, right) = _blocksRound(
      (drawn.left - whole.left, drawn.right - whole.left),
      length: whole.width,
      blocks: across,
    );
    final (top, bottom) = _blocksRound(
      (drawn.top - whole.top, drawn.bottom - whole.top),
      length: whole.height,
      blocks: down,
    );
    return ui.Rect.fromLTRB(left, top, right, bottom).shift(whole.topLeft);
  }

  /// The pixels, first to end, that the blocks — so many [blocks] a [length]
  /// — touch that [span] lies in.
  static (double, double) _blocksRound(
    (double, double) span, {
    required double length,
    required int blocks,
  }) {
    final from = (span.$1.floorToDouble() * blocks / length).floorToDouble();
    final end = (span.$2.ceilToDouble() * blocks / length).ceilToDouble();
    return (
      (from * length / blocks).floorToDouble(),
      (end * length / blocks).ceilToDouble(),
    );
  }

  @override
  bool get drawsAnywhere => false;
}

/// fx Median: each colour, and the alpha where it runs on it, the middle one
/// of the square [reach] pixels about its pixel — one on the [paper]
/// counting none past it (median.rs).
///
/// Tukey's running median, of every pixel's straight colour — of an even
/// many the upper middle, so no colour is made that the picture has not.
/// What is clear has no colour, and counts for none: the ink's edge keeps
/// the ink's.
final class MedianEffect extends EffectStepLead {
  const MedianEffect(this.effect, {required this.paper});

  final ResolvedLayerEffect effect;
  final ui.Rect paper;

  int get reach => effect.parameter('medianRadius').round();

  /// Whether the alpha is made as the colours are, or kept.
  bool get onAlpha => effect.flag('operateOnAlpha');

  @override
  ui.Rect past(ui.Rect drawn) => drawn.inflate(reach.toDouble());

  @override
  bool get drawsAnywhere => false;
}

/// What the fx list has under Distort: each pixel read from another place, as
/// [law] says (`Colour::Moved`).
final class MovedEffect extends EffectStepLead {
  const MovedEffect(this.effect, this.law, {this.laid = 1, this.over});

  final ResolvedLayerEffect effect;
  final PlaceLaw law;

  /// How much of what [law] makes its own lanes lay over what it was handed,
  /// 0…1: an Offset's Blend With Original.
  final double laid;

  /// What a lens is laid over the picture by, its Magnify's Blending Mode;
  /// null for a law that lays by none.
  final EffectOperation? over;

  /// How much of it is laid in all.
  double get share => laid * effect.effectOpacity;

  @override
  ui.Rect past(ui.Rect drawn) => law.past(drawn);

  @override
  ui.Rect takes(ui.Rect shows) => law.takes(shows);

  @override
  bool get drawsAnywhere => false;
}

/// An fx that another row's picture tells, as [law] says: the row it names
/// ([effectReadsRow]), read as it shows — nothing changed where that is none
/// of the cut's.
final class ToldEffect extends EffectStepLead {
  const ToldEffect(this.effect, this.law);

  final ResolvedLayerEffect effect;
  final ToldByARow law;

  @override
  ui.Rect past(ui.Rect drawn) => law.past(drawn);

  /// It shows what is clear, all over the paper.
  @override
  bool get drawsAnywhere => law.showsTheClear;
}

/// A plugin's effect past a cel's own pixels (🗣️I-132-Q34 a), run over the
/// step's input read back from the GPU — where a route can wait for it
/// (`FxPluginStages`); drawn as if off where it cannot.
final class PluginEffect extends EffectStepLead {
  const PluginEffect(this.effect, {required this.reach});

  /// The sample with its run ([ResolvedLayerEffect.run]); the step's scale
  /// is the raster's, given where it runs.
  final ResolvedLayerEffect effect;

  /// How far past itself it reads to each side, as its plugin says.
  final EdgeInsets reach;

  /// To the left as far as it reads to its right, and so round.
  @override
  ui.Rect past(ui.Rect drawn) => reach.flipped.inflateRect(drawn);

  @override
  ui.Rect takes(ui.Rect shows) => reach.inflateRect(shows);

  @override
  bool get drawsAnywhere => true;
}

/// One raster a chain takes before the draw that composites it — more than
/// one where its [lead] draws more.
///
/// A step is its [lead] and then the painted effects that follow it, with
/// the lead's last draw: a `ui.Paint` applies its shader, then its colour
/// filter, then its image filter, so "key, then blur" is one raster and
/// needs no second. "Blur, then key" is two, and the first of them has no
/// lead.
@immutable
class CompositeEffectStep {
  const CompositeEffectStep({this.lead, required this.then});

  /// Drawn first; null for a step that only paints.
  final EffectStepLead? lead;

  /// Applied after [lead], in its last draw. ⛔UNRESOLVED, because a blur's
  /// radii belong to the RASTER this step runs in, and only the renderer
  /// knows that scale.
  final List<ResolvedLayerEffect> then;
}

/// A chain that reaches a COMPOSITED picture, in the steps a canvas can take.
///
/// 🚨WHY A CHAIN IS NOT ALWAYS ONE DRAW. Everything a chain used to hold
/// folded into a `ui.Paint`'s colour filter and image filter, so a chain was
/// one draw. A COLOUR KEY is a fragment shader — it can LEAD a draw but never
/// follow anything inside one — so a key that comes after painted state is a
/// second draw, and this is the list of them.
///
/// ⛔The split is not the caller's to get right. [preSteps] are the rasters
/// that happen before the composite draw and [finalEffects] are what that
/// draw carries. Running a step's effects twice, or forgetting the last
/// ones, would be a rendering bug with no error; there is no way to spell
/// either here.
///
/// ↩️The draw carried them as a `ui.Paint` too (`CompositeEffectPaint`, put
/// on every Flutter route by one `layerCompositePaint` once #1304 found the
/// routes clamping opacity apart), till every row stood on the engine and
/// the Flutter chain went (the-flutter-fx-chain-is-a-second-chain): the
/// engine lays them (composite_tree_plan.dart).
@immutable
class CompositeEffectPlan {
  const CompositeEffectPlan._({
    required this.preSteps,
    required this.finalEffects,
    required List<ChainDraw> draws,
    this.clearShown,
  }) : _draws = draws;

  /// Whether it draws anything at all.
  bool get draws => _draws.isNotEmpty;

  /// Whether a step of it runs apart ([EffectKind.runsApart]), over one
  /// picture however its row is drawn on.
  bool get runsApart => _draws.any(_isApart);

  static bool _isApart(ChainDraw draw) => switch (draw) {
    PluginEffect() => true,
    ShadedEffect(:final effect) => effect.kind.runsApart,
    _ => false,
  };

  /// [board], and as far past it as a step run apart draws.
  ui.Rect apartPast(ui.Rect board) => _draws
      .where(_isApart)
      .fold(board, (all, draw) => all.expandToInclude(draw.past(board)));

  static const CompositeEffectPlan none = CompositeEffectPlan._(
    preSteps: [],
    finalEffects: [],
    draws: [],
  );

  /// One that draws [draw] alone, no effect of a chain: a mask's feather.
  CompositeEffectPlan.of(ChainDraw draw)
    : this._(preSteps: const [], finalEffects: const [], draws: [draw]);

  final List<CompositeEffectStep> preSteps;

  /// The painted effects the composite draw carries, unresolved — what the
  /// engine lays after the last step ([paintedEffectsOf]).
  final List<ResolvedLayerEffect> finalEffects;

  /// All the chain draws, in its order: each step's lead and what is painted
  /// after it.
  final List<ChainDraw> _draws;

  /// Where the chain shows what is clear in its input — all of the paper,
  /// whatever the input stands for; null where it shows none of it.
  final ui.Rect? clearShown;

  /// True when the chain is what it always was: one draw, no shader.
  bool get isSingleDraw => preSteps.isEmpty;

  /// Where a change within [drawn] of what the chain is handed changes what
  /// it makes: where each of its draws takes what the one before it made
  /// ([ChainDraw.past]) — nothing past nothing.
  ui.Rect past(ui.Rect drawn) => drawn.isEmpty
      ? drawn
      : _draws.fold(drawn, (at, draw) => draw.past(at));

  /// [rect] as far as the chain paints past it, and all it shows of what is
  /// clear ([clearShown]) — nothing past nothing. ONE rect for ONE buffer:
  /// every step rasterises at the same, which costs a little more memory
  /// than growing it step by step and removes every chance of a seam between
  /// two of them.
  ui.Rect grown(ui.Rect rect) => past(
    rect.isEmpty ? rect : rect.expandToInclude(clearShown ?? rect),
  );

  /// Where what the chain makes of a picture lies, of all that [stands] for:
  /// where it takes the [ink] drawn there, and anywhere where a draw of it
  /// may draw there ([ChainDraw.drawsAnywhere]).
  ui.Rect inkPast(ui.Rect ink, {required ui.Rect stands}) => _drawsAnywhere
      ? stands
      : ink.isEmpty
      ? ink
      : _inkFrom(ink).last;

  /// Where the ink of what each of its draws is handed lies, where [ink] is
  /// the first's, and of what the last makes.
  List<ui.Rect> _inkFrom(ui.Rect ink) {
    final drawn = [ink];
    var lies = InkFade.within(ink);
    // What a draw lays with an earlier picture may lie where either does.
    var all = ink;
    for (final draw in _draws) {
      lies = draw.inkOf(lies) ?? InkFade.within(draw.past(all));
      drawn.add(lies.any);
      all = boxRound(all, lies.any);
    }
    return drawn;
  }

  bool get _drawsAnywhere => _draws.any((draw) => draw.drawsAnywhere);

  /// What of the picture the chain is handed says what it makes within
  /// [shows], and all each of its draws reads on the way: what is asked of
  /// what lies under it.
  ui.Rect takes(ui.Rect shows) =>
      _draws.reversed.fold(shows, (asked, draw) => draw.takes(asked));

  /// Where the chain runs to make what of it [shows] of a picture that
  /// [stands] for so much, drawn on within [ink]: at each of its draws, what
  /// lies there of what is asked of it — [inkPast], all it makes, where all
  /// of that shows; nothing where none does.
  ///
  /// 🚨★A DRAW READS FROM AS FAR AS ITS NUMBERS SAY, AND NOTHING SHOWS PAST
  /// THE PASTEBOARD (a-tall-wave-warp-is-refused-by-the-engine-and-blanks-
  /// the-canvas, 캔버스 베이스 2026-12-24): a wave 14000 high makes a picture
  /// 30,000 pixels wide of a row 2340 wide. ↩️The chain ran over all of it,
  /// whatever showed: 51,983 tiles where the engine's page holds 32,767, so
  /// the frame was refused — no canvas, and no film with that cut in it.
  ui.Rect runsOver(
    ui.Rect ink, {
    required ui.Rect stands,
    required ui.Rect shows,
  }) {
    final handed = _drawsAnywhere
        ? boxRound(stands, clearShown ?? stands)
        : ink;
    if (handed.isEmpty) {
      return ui.Rect.zero;
    }
    final drawn = _inkFrom(handed);
    var over = drawn.last.intersect(shows);
    if (over.isEmpty) {
      return ui.Rect.zero;
    }
    var asked = shows;
    for (var at = _draws.length - 1; at >= 0; at -= 1) {
      asked = _draws[at].takes(asked);
      over = boxRound(over, drawn[at].intersect(asked));
    }
    return over;
  }
}

/// [effects] as the steps a composited picture takes. A step's own effects
/// are left unresolved for the renderer, which lays the raster it runs in.
///
/// [paper] is where the paper lies, in canvas space: a radial blur is laid
/// as finely as the paper's corners lie far from its centre
/// ([_radialBlurPart]), and a border is the paper's
/// ([_keptToThePaper]), so every route that asks a plan where it draws says
/// where its paper is.
///
/// 🚨THE MASKS ARE NO STEP OF IT: they cut the picture the chain runs on
/// ([EffectKind.standsFirst]), and take nothing past it — a chain of masks
/// alone is none.
CompositeEffectPlan resolveCompositeEffectPlan(
  List<ResolvedLayerEffect> effects, {
  required ui.Rect paper,
}) {
  if (effects.isEmpty) {
    return CompositeEffectPlan.none;
  }
  // Each run is "the lead that opens it — keys, or a shaded effect — then
  // the painted effects until the next lead". The first run has no lead.
  final leads = <EffectStepLead?>[null];
  final runs = <List<ResolvedLayerEffect>>[<ResolvedLayerEffect>[]];
  for (final effect in effects) {
    if (effect.kind.standsFirst) {
      continue;
    }
    final key = CelColorKey.fromResolved(effect);
    if (key == null) {
      final part = _paintPartOf(effect, paper: paper);
      // One that changes no pixel, which some tell by their paper alone — a
      // pin whose corners are its own.
      if (part is _NoPart) {
        continue;
      }
      final lead = switch (part) {
        _StepPart(:final passes) => ShadedEffect(effect, passes, paper: paper),
        _PaperEdgePart(:final made) => PaperEdgeEffect(
          effect,
          made,
          paper: paper,
        ),
        _MosaicPart() => MosaicEffect(effect, paper: paper),
        _MedianPart() => MedianEffect(effect, paper: paper),
        _MovedPart(:final law?, :final laid, :final over) => MovedEffect(
          effect,
          law,
          laid: laid,
          over: over,
        ),
        _ToldPart(:final law?) => ToldEffect(effect, law),
        _PluginPart(:final reach) => PluginEffect(effect, reach: reach),
        _ => null,
      };
      if (lead == null) {
        runs.last.add(effect);
      } else {
        leads.add(lead);
        runs.add(<ResolvedLayerEffect>[]);
      }
      continue;
    }
    // ⛔A key that lays none of what it keys (its effect opacity, 0) is
    // dropped, not rasterised. The CPU pass drops it for the same reason: a
    // raster that changes nothing is still a raster.
    if (key.isNoOp) {
      continue;
    }
    // A key right after a key joins its run: a restore gives back what the
    // keys before it took, so they share the picture they started from.
    if (leads.last case KeyRun(:final keys) when runs.last.isEmpty) {
      keys.add(key);
      continue;
    }
    leads.add(KeyRun([key]));
    runs.add(<ResolvedLayerEffect>[]);
  }
  final last = runs.length - 1;
  final painted = [
    for (final run in runs) paintedEffectsOf(run, paper: paper),
  ];
  if (last == 0 && !_paints(painted[last])) {
    return CompositeEffectPlan.none;
  }
  // No step where no lead survived: the chain is one draw, exactly as it
  // always was.
  final steps = <CompositeEffectStep>[];
  for (var i = 0; i < last; i += 1) {
    if (leads[i] == null && runs[i].isEmpty) {
      // The leading run is empty whenever the chain opens with a lead,
      // which is the ordinary shape.
      continue;
    }
    steps.add(CompositeEffectStep(lead: leads[i], then: runs[i]));
  }
  // The last lead has to happen before the final draw carries what follows
  // it.
  if (leads[last] case final lead?) {
    steps.add(CompositeEffectStep(lead: lead, then: const []));
  }
  return CompositeEffectPlan._(
    preSteps: steps,
    finalEffects: runs[last],
    draws: [
      for (final (i, then) in painted.indexed) ...[?leads[i], ...then],
    ],
    clearShown:
        painted.any((run) => run.any((each) => each.drawsAnywhere)) ||
            leads.whereType<ToldEffect>().any((lead) => lead.drawsAnywhere)
        ? paper
        : null,
  );
}

/// Whether [painted] changes a pixel: a blur, what is made by the pixel or
/// of the ones round it, a cast and a glow do, a colour where it is not the
/// identity — a bright part is there for its glow, and a mix lays over what
/// one of those made.
bool _paints(List<PaintedEffect> painted) => painted.any(
  (each) => switch (each) {
    WayBlur() ||
    PaintedByPixel() ||
    PaintedCast() ||
    PaintedPlaced() ||
    PaintedRound() ||
    PaintedOnEarlier() => true,
    PaintedColour(:final matrix) => !colorMatrixIsIdentity(matrix),
    PaintedBright() || PaintedMix() || PaintedMatteAlone() => false,
    PaintedInLab() || PaintedHeight() => false,
  },
);

/// The rect a row, a folder or an adjustment STANDS FOR — [content], all it
/// holds and draws, a row's in its own space — grown by how far its own
/// chain [effects] paints past it, and all of [paper] with it where the
/// chain shows what is clear ([CompositeEffectPlan.grown]): what a frame's
/// world, the buffer of what holds it and its own chain take it to be, so
/// no blur is clipped at an edge it was meant to bleed past. One that holds
/// nothing
/// stands for nothing, whatever its chain reaches.
///
/// 🗣️pasteboard-blur-cut-at-row-extent-Q1 (유저 2026-11-08 19:56): 「행
/// 범위에 그 행의 번짐을 넣는다」. ↩️A row stood for its content alone: a
/// blur on it was cut on the pasteboard at the edge of its last tile, and
/// differed there between a float held and the float landed — and a
/// plug-in at the head of a cel's chain, a step of it now, had its reach
/// cut so (float-warp-resamples-in-the-c-engine (2) ⓑ, 2026-11-11).
ui.Rect extentWithItsReach(
  ui.Rect content,
  List<ResolvedLayerEffect> effects, {
  required ui.Rect paper,
}) => resolveCompositeEffectPlan(effects, paper: paper).grown(content);
