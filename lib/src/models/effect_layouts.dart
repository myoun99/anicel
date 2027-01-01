import 'effect_layout.dart';
import 'fx_plugin_description.dart';
import 'layer_effect.dart';

/// HOW EACH KIND OF EFFECT'S VALUES LIE ON ITS ROWS ([EffectLayout]).
///
/// 🗣️Its parts, their names and their order follow AE (I-132-Q4), as its
/// values' do.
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
    parts: [
      EffectPart(
        'changeTolerance',
        label: 'Tolerance',
        holds: ['hueTolerance', 'lightnessTolerance', 'saturationTolerance'],
        called: {
          'hueTolerance': EffectPartWord.hue,
          'lightnessTolerance': EffectPartWord.lightness,
          'saturationTolerance': EffectPartWord.saturation,
        },
      ),
    ],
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
    parts: [
      EffectPart(
        'exposureMaster',
        label: 'Master',
        holds: ['masterExposure', 'masterOffset', 'masterGammaCorrection'],
      ),
      EffectPart(
        'exposureRed',
        label: 'Red',
        holds: ['redExposure', 'redOffset', 'redGammaCorrection'],
        called: {
          'redExposure': EffectPartWord.exposure,
          'redOffset': EffectPartWord.offset,
          'redGammaCorrection': EffectPartWord.gammaCorrection,
        },
      ),
      EffectPart(
        'exposureGreen',
        label: 'Green',
        holds: ['greenExposure', 'greenOffset', 'greenGammaCorrection'],
        called: {
          'greenExposure': EffectPartWord.exposure,
          'greenOffset': EffectPartWord.offset,
          'greenGammaCorrection': EffectPartWord.gammaCorrection,
        },
      ),
      EffectPart(
        'exposureBlue',
        label: 'Blue',
        holds: ['blueExposure', 'blueOffset', 'blueGammaCorrection'],
        called: {
          'blueExposure': EffectPartWord.exposure,
          'blueOffset': EffectPartWord.offset,
          'blueGammaCorrection': EffectPartWord.gammaCorrection,
        },
      ),
    ],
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
    parts: [_evolutionOptions],
    reads: {'cycle': _whileCycling},
  ),
  EffectKind.roughenEdges: EffectLayout(
    parts: [_evolutionOptions],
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
    parts: [
      EffectPart(
        'circleFeather',
        label: 'Feather',
        holds: ['circleFeatherOuter', 'circleFeatherInner'],
        called: {
          'circleFeatherOuter': EffectPartWord.outerEdge,
          'circleFeatherInner': EffectPartWord.innerEdge,
        },
      ),
    ],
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
  EffectKind.cellPattern: _evolving,
  EffectKind.focusLines: _evolving,
  EffectKind.speedLines: _evolving,
  EffectKind.halftone: EffectLayout(
    reads: {
      'dotColor': (id: 'halftoneInk', words: [0]),
    },
  ),
  EffectKind.fractalNoise: EffectLayout(
    parts: [
      EffectPart(
        'noiseTransform',
        label: 'Transform',
        holds: [
          'noiseRotation',
          'noiseUniformScaling',
          'noiseScale',
          'noiseScaleWidth',
          'noiseScaleHeight',
          'turbulenceOffset',
          'perspectiveOffset',
        ],
      ),
      EffectPart(
        'subSettings',
        label: 'Sub Settings',
        holds: ['subInfluence', 'subScaling', 'subRotation', 'subOffset'],
      ),
      _evolutionOptions,
    ],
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
  EffectKind.selectiveColor: EffectLayout(
    parts: [
      EffectPart(
        'inkReds',
        label: 'Reds',
        holds: ['redsCyan', 'redsMagenta', 'redsYellow', 'redsBlack'],
        called: {
          'redsCyan': EffectPartWord.cyan,
          'redsMagenta': EffectPartWord.magenta,
          'redsYellow': EffectPartWord.yellow,
          'redsBlack': EffectPartWord.black,
        },
      ),
      EffectPart(
        'inkYellows',
        label: 'Yellows',
        holds: [
          'yellowsCyan',
          'yellowsMagenta',
          'yellowsYellow',
          'yellowsBlack',
        ],
        called: {
          'yellowsCyan': EffectPartWord.cyan,
          'yellowsMagenta': EffectPartWord.magenta,
          'yellowsYellow': EffectPartWord.yellow,
          'yellowsBlack': EffectPartWord.black,
        },
      ),
      EffectPart(
        'inkGreens',
        label: 'Greens',
        holds: ['greensCyan', 'greensMagenta', 'greensYellow', 'greensBlack'],
        called: {
          'greensCyan': EffectPartWord.cyan,
          'greensMagenta': EffectPartWord.magenta,
          'greensYellow': EffectPartWord.yellow,
          'greensBlack': EffectPartWord.black,
        },
      ),
      EffectPart(
        'inkCyans',
        label: 'Cyans',
        holds: ['cyansCyan', 'cyansMagenta', 'cyansYellow', 'cyansBlack'],
        called: {
          'cyansCyan': EffectPartWord.cyan,
          'cyansMagenta': EffectPartWord.magenta,
          'cyansYellow': EffectPartWord.yellow,
          'cyansBlack': EffectPartWord.black,
        },
      ),
      EffectPart(
        'inkBlues',
        label: 'Blues',
        holds: ['bluesCyan', 'bluesMagenta', 'bluesYellow', 'bluesBlack'],
        called: {
          'bluesCyan': EffectPartWord.cyan,
          'bluesMagenta': EffectPartWord.magenta,
          'bluesYellow': EffectPartWord.yellow,
          'bluesBlack': EffectPartWord.black,
        },
      ),
      EffectPart(
        'inkMagentas',
        label: 'Magentas',
        holds: [
          'magentasCyan',
          'magentasMagenta',
          'magentasYellow',
          'magentasBlack',
        ],
        called: {
          'magentasCyan': EffectPartWord.cyan,
          'magentasMagenta': EffectPartWord.magenta,
          'magentasYellow': EffectPartWord.yellow,
          'magentasBlack': EffectPartWord.black,
        },
      ),
      EffectPart(
        'inkWhites',
        label: 'Whites',
        holds: ['whitesCyan', 'whitesMagenta', 'whitesYellow', 'whitesBlack'],
        called: {
          'whitesCyan': EffectPartWord.cyan,
          'whitesMagenta': EffectPartWord.magenta,
          'whitesYellow': EffectPartWord.yellow,
          'whitesBlack': EffectPartWord.black,
        },
      ),
      EffectPart(
        'inkNeutrals',
        label: 'Neutrals',
        holds: [
          'neutralsCyan',
          'neutralsMagenta',
          'neutralsYellow',
          'neutralsBlack',
        ],
        called: {
          'neutralsCyan': EffectPartWord.cyan,
          'neutralsMagenta': EffectPartWord.magenta,
          'neutralsYellow': EffectPartWord.yellow,
          'neutralsBlack': EffectPartWord.black,
        },
      ),
      EffectPart(
        'inkBlacks',
        label: 'Blacks',
        holds: ['blacksCyan', 'blacksMagenta', 'blacksYellow', 'blacksBlack'],
        called: {
          'blacksCyan': EffectPartWord.cyan,
          'blacksMagenta': EffectPartWord.magenta,
          'blacksYellow': EffectPartWord.yellow,
          'blacksBlack': EffectPartWord.black,
        },
      ),
    ],
  ),
  EffectKind.cameraLensBlur: EffectLayout(
    parts: [
      EffectPart(
        'irisProperties',
        label: 'Iris Properties',
        holds: [
          'irisShape',
          'irisRoundness',
          'irisAspectRatio',
          'irisRotation',
          'irisDiffractionFringe',
          'irisSoftness',
          'irisAberration',
          'irisEdgeColor',
        ],
      ),
      EffectPart(
        'blurMap',
        label: 'Blur Map',
        holds: [
          'blurMapLayer',
          'blurMapChannel',
          'blurFocalDistance',
          'invertBlurMap',
        ],
        called: {
          'blurMapLayer': EffectPartWord.layer,
          'blurMapChannel': EffectPartWord.channel,
          'blurFocalDistance': EffectPartWord.focalDistance,
          'invertBlurMap': EffectPartWord.invert,
        },
      ),
      EffectPart(
        'highlight',
        label: 'Highlight',
        holds: [
          'highlightGain',
          'highlightThreshold',
          'highlightSaturation',
          'highlightPreserve',
        ],
        called: {
          'highlightGain': EffectPartWord.gain,
          'highlightThreshold': EffectPartWord.threshold,
          'highlightSaturation': EffectPartWord.saturation,
          'highlightPreserve': EffectPartWord.preserveColor,
        },
      ),
    ],
  ),
  EffectKind.fourColorGradient: EffectLayout(
    parts: [
      EffectPart(
        'positionsAndColors',
        label: 'Positions & Colors',
        holds: [
          'fourPoint1',
          'fourColor1',
          'fourPoint2',
          'fourColor2',
          'fourPoint3',
          'fourColor3',
          'fourPoint4',
          'fourColor4',
        ],
      ),
    ],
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

const EffectPart _evolutionOptions = EffectPart(
  'evolutionOptions',
  label: 'Evolution Options',
  holds: ['cycleEvolution', 'cycle', 'randomSeed'],
);
const EffectLayout _evolving = EffectLayout(
  parts: [_evolutionOptions],
  reads: {'cycle': _whileCycling},
);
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
