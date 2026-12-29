import 'effect_layout.dart';
import 'fx_plugin_description.dart';
import 'layer_effect.dart';

/// HOW EACH KIND OF EFFECT'S VALUES LIE ON ITS ROWS ([EffectLayout]).
///
/// ★What is read only sometimes is what the pixel laws ask of a menu or a
/// checkbox before they read it (`resolveCompositeEffectPlan`) — asked of
/// the engine's own pictures in
/// `test/native/a_value_that_is_not_read_changes_no_pixel_test.dart`.
/// 🔬Every value of every kind that draws was asked at every word of its
/// menus and checkboxes, thirty settings each (2026-12-29): the ones here
/// are all that never changed a pixel, but for what no picture shows — a
/// channel under no alpha, a key that takes nothing away.
EffectLayout effectLayoutOf(EffectKind kind) =>
    _layouts[kind] ?? EffectLayout.plain;

const Map<EffectKind, EffectLayout> _layouts = {
  // The matte alone is what is looked at.
  EffectKind.changeColor: EffectLayout(
    reads: {
      'hueTransform': _whileCorrected,
      'lightnessTransform': _whileCorrected,
      'saturationTransform': _whileCorrected,
    },
  ),
  EffectKind.changeToColor: EffectLayout(
    reads: {
      'changeTo': _whileNoMatteIsShown,
      'changeWhat': _whileNoMatteIsShown,
      'changeBy': _whileNoMatteIsShown,
    },
  ),
  // Add and Subtract alone go past a channel's ends.
  EffectKind.arithmetic: EffectLayout(
    reads: {'clipResultValues': (id: 'arithmeticOperator', words: [3, 4])},
  ),
  // Colours alone lie on their alpha: not the alpha, nor Full and Off.
  EffectKind.setMatte: EffectLayout(
    reads: {
      'premultiplyMatte': (id: 'mattedBy', words: [0, 1, 2, 4, 5, 6, 7]),
    },
  ),
  // Half and Off move nothing.
  EffectKind.displacementMap: EffectLayout(
    reads: {
      'mostAcross': (id: 'displacedAcrossBy', words: _whatMoves),
      'mostDown': (id: 'displacedDownBy', words: _whatMoves),
    },
  ),
  // Fisheye and Inflate are the same whichever way they lie.
  EffectKind.warp: EffectLayout(
    reads: {
      'warpAxis': (
        id: 'warpStyle',
        words: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 13, 14],
      ),
    },
  ),
  // Similar and Dissimilar are a band; brighter and darker, one side.
  EffectKind.lumaKey: EffectLayout(
    reads: {'lumaTolerance': (id: 'lumaKeyType', words: [2, 3])},
  ),
  EffectKind.blackAndWhite: EffectLayout(
    reads: {'greyTintColor': _whileTinted},
  ),
  EffectKind.channelMixer: EffectLayout(
    reads: {
      'mixGreenRed': _whileInColour,
      'mixGreenGreen': _whileInColour,
      'mixGreenBlue': _whileInColour,
      'mixGreenConstant': _whileInColour,
      'mixBlueRed': _whileInColour,
      'mixBlueGreen': _whileInColour,
      'mixBlueBlue': _whileInColour,
      'mixBlueConstant': _whileInColour,
    },
  ),
  EffectKind.exposure: EffectLayout(
    reads: {
      'masterExposure': _whileOneForAll,
      'masterOffset': _whileOneForAll,
      'masterGammaCorrection': _whileOneForAll,
      'redExposure': _whileEachItsOwn,
      'redOffset': _whileEachItsOwn,
      'redGammaCorrection': _whileEachItsOwn,
      'greenExposure': _whileEachItsOwn,
      'greenOffset': _whileEachItsOwn,
      'greenGammaCorrection': _whileEachItsOwn,
      'blueExposure': _whileEachItsOwn,
      'blueOffset': _whileEachItsOwn,
      'blueGammaCorrection': _whileEachItsOwn,
    },
  ),
  // The last word of the menu: a glass of the effect's own colour.
  EffectKind.photoFilter: EffectLayout(
    reads: {'photoFilterColor': (id: 'photoFilterGlass', words: [20])},
  ),
  EffectKind.transform: EffectLayout(
    reads: {'scaleWidth': (id: 'uniformScale', words: [0])},
  ),
  EffectKind.turbulentDisplace: EffectLayout(
    reads: {'cycle': _whileCycling},
  ),
  EffectKind.roughenEdges: EffectLayout(
    reads: {
      // Roughen Color, Rusty Color and Photocopy Color.
      'edgeColor': (id: 'edgeType', words: [1, 5, 7]),
      // Rust has no edge of its own to sharpen.
      'edgeSharpness': (id: 'edgeType', words: [0, 1, 2, 3, 6, 7]),
      'cycle': _whileCycling,
    },
  ),
  EffectKind.checkerboard: _aPatternOfCells,
  EffectKind.grid: _aPatternOfCells,
  EffectKind.circle: EffectLayout(
    // Edge: None, Edge Radius, and the three of a thickness.
    reads: {
      'circleEdgeRadius': (id: 'circleEdge', words: [1]),
      'circleThickness': (id: 'circleEdge', words: [2, 3, 4]),
      'circleFeatherInner': (id: 'circleEdge', words: [1, 2, 3, 4]),
    },
  ),
  EffectKind.unmult: EffectLayout(
    reads: {
      'unmultBlack': (id: 'unmultGround', words: [0]),
      'unmultWhite': (id: 'unmultGround', words: [1]),
    },
  ),
  EffectKind.fractalNoise: EffectLayout(
    reads: {
      'noiseScale': (id: 'noiseUniformScaling', words: [1]),
      'noiseScaleWidth': (id: 'noiseUniformScaling', words: [0]),
      'noiseScaleHeight': (id: 'noiseUniformScaling', words: [0]),
      'cycle': _whileCycling,
    },
  ),
  EffectKind.radialShadow: EffectLayout(
    reads: {'colorInfluence': (id: 'shadowRender', words: [1])},
  ),
  EffectKind.glow: EffectLayout(
    reads: {
      'colorLooping': _whileOfTwoColours,
      'colorLoops': _whileOfTwoColours,
      'colorPhase': _whileOfTwoColours,
      'glowMidpoint': _whileOfTwoColours,
      'glowColorA': _whileOfTwoColours,
      'glowColorB': _whileOfTwoColours,
    },
  ),
  EffectKind.irisWipe: EffectLayout(
    reads: {'irisInner': (id: 'irisUsesInner', words: [1])},
  ),
};

/// How the values of [kind], or of the [plugin] it is of, lie on its rows.
EffectLayout layoutOf(EffectKind kind, FxPluginDescription? plugin) =>
    plugin?.layout ?? effectLayoutOf(kind);

/// The lanes of [effect] the row [lane] stands for: itself; a part's row,
/// the values that stand in it; the effect's own — null — every one.
///
/// ★What a verb on a header acts on, whichever header it is, is this.
List<String> lanesUnder(LayerEffect effect, String? lane) {
  if (lane == null) {
    return effect.lanes;
  }
  final part = layoutOf(effect.kind, effect.plugin).partAt(lane);
  return part == null
      ? [lane]
      : [
          for (final each in effect.lanes)
            if (part.holds.contains(each)) each,
        ];
}

const List<int> _whatMoves = [0, 1, 2, 3, 4, 5, 6, 7, 8];
const EffectReadWhen _whileCorrected = (id: 'changeColorView', words: [0]);
const EffectReadWhen _whileNoMatteIsShown = (
  id: 'viewCorrectionMatte',
  words: [0],
);
const EffectReadWhen _whileTinted = (id: 'greyIsTinted', words: [1]);
const EffectReadWhen _whileInColour = (id: 'monochrome', words: [0]);
const EffectReadWhen _whileOneForAll = (id: 'exposureChannels', words: [0]);
const EffectReadWhen _whileEachItsOwn = (id: 'exposureChannels', words: [1]);
const EffectReadWhen _whileCycling = (id: 'cycleEvolution', words: [1]);
const EffectReadWhen _whileOfTwoColours = (id: 'glowColors', words: [1]);
const EffectLayout _aPatternOfCells = EffectLayout(
  // Size From: Corner Point, Width Slider, Width & Height Sliders.
  reads: {
    'patternCorner': (id: 'patternSizeFrom', words: [0]),
    'patternWidth': (id: 'patternSizeFrom', words: [1, 2]),
    'patternHeight': (id: 'patternSizeFrom', words: [2]),
  },
);
