import 'effect_handle.dart';
import 'layer_effect.dart';

/// THE MARKS EACH KIND OF EFFECT PUTS ON THE PICTURE ([EffectHandle]) — none
/// for one whose values are of no place: a grade's, a sound's.
///
/// 🗣️the-fx-system-grows-with-its-users-Q1 (유저 2026-12-29), over the
/// mock-up's table of eighty-three: 「더할수있는거 더하는방향 … 캔버스에서
/// 최대한 조작하게하고싶어서」. What is every effect's alike — Effect Opacity
/// — is on none: it would stand on each.
///
/// ★A switch and no map: a kind added says here what it is touched by, or
/// that it is touched by nothing, before it compiles.
List<EffectHandle> effectHandlesOf(EffectKind kind) => switch (kind) {
  EffectKind.opticsCompensation => const [
    EffectHandle.point('viewCenter'),
    EffectHandle.size('fieldOfView', about: 'viewCenter', per: 2),
  ],
  EffectKind.spherize => const [
    EffectHandle.point('sphereCenter'),
    EffectHandle.size('sphereRadius', about: 'sphereCenter'),
  ],
  EffectKind.polarCoordinates => const [
    EffectHandle.bar('polarInterpolation'),
  ],
  EffectKind.turbulentDisplace => const [
    EffectHandle.point('turbulenceOffset'),
    EffectHandle.size('displaceSize', about: 'turbulenceOffset'),
    EffectHandle.lift('displaceAmount', about: 'turbulenceOffset'),
  ],
  EffectKind.twirl => const [
    EffectHandle.point('twirlCenter'),
    EffectHandle.size(
      'twirlRadius',
      about: 'twirlCenter',
      per: 0.01,
      of: EffectScale.longer,
    ),
    EffectHandle.arm(turn: 'twirlAngle', about: 'twirlCenter', rest: 60),
  ],
  EffectKind.bulge => const [
    EffectHandle.point('bulgeCenter'),
    EffectHandle.size('bulgeWidth', about: 'bulgeCenter'),
    EffectHandle.size('bulgeDown', about: 'bulgeCenter', way: 180),
    EffectHandle.lift('bulgeHeight', about: 'bulgeCenter', per: 24),
    EffectHandle.ring('taperRadius', about: 'bulgeCenter'),
  ],
  EffectKind.mirror => const [
    EffectHandle.point('mirrorCenter'),
    EffectHandle.arm(
      turn: 'mirrorAngle',
      about: 'mirrorCenter',
      way: 90,
      rest: 80,
    ),
  ],
  EffectKind.cornerPin => const [
    EffectHandle.point('pinUpperLeft', joins: 'pinUpperRight'),
    EffectHandle.point('pinUpperRight', joins: 'pinLowerRight'),
    EffectHandle.point('pinLowerRight', joins: 'pinLowerLeft'),
    EffectHandle.point('pinLowerLeft', joins: 'pinUpperLeft'),
  ],
  EffectKind.displacementMap => const [
    EffectHandle.arm(reach: 'mostAcross', way: 90),
    EffectHandle.arm(reach: 'mostDown', way: 180),
  ],
  EffectKind.transform => const [
    EffectHandle.point('transformAnchor'),
    EffectHandle.point('transformPosition'),
    EffectHandle.size(
      'scaleWidth',
      about: 'transformPosition',
      follows: 'transformRotation',
      outline: EffectOutline.none,
    ),
    EffectHandle.size(
      'scaleHeight',
      about: 'transformPosition',
      way: 180,
      follows: 'transformRotation',
      outline: EffectOutline.none,
    ),
    EffectHandle.arm(
      turn: 'transformRotation',
      about: 'transformPosition',
      rest: 120,
    ),
    EffectHandle.bar('transformOpacity', about: 'transformPosition'),
  ],
  EffectKind.offset => const [
    EffectHandle.point('shiftCenterTo'),
    EffectHandle.bar('offsetBlend', about: 'shiftCenterTo'),
  ],
  EffectKind.warp => const [
    EffectHandle.lift('warpBend'),
    EffectHandle.size('horizontalDistortion', outline: EffectOutline.line),
    EffectHandle.size(
      'verticalDistortion',
      way: 180,
      outline: EffectOutline.line,
    ),
  ],
  EffectKind.ripple => const [
    EffectHandle.point('rippleCenter'),
    EffectHandle.size(
      'rippleRadius',
      about: 'rippleCenter',
      per: 0.01,
      of: EffectScale.longer,
    ),
    EffectHandle.size(
      'rippleWidth',
      about: 'rippleCenter',
      way: 180,
      outline: EffectOutline.line,
    ),
    EffectHandle.lift('rippleHeight', about: 'rippleCenter', per: 2),
    EffectHandle.arm(turn: 'ripplePhase', about: 'rippleCenter', rest: 50),
  ],
  EffectKind.waveWarp => const [
    EffectHandle.arm(turn: 'waveDirection', rest: 90),
    EffectHandle.size(
      'waveWidth',
      follows: 'waveDirection',
      outline: EffectOutline.line,
    ),
    EffectHandle.lift('waveHeight', way: 180, follows: 'waveDirection', per: 2),
  ],
  EffectKind.magnify => const [
    EffectHandle.point('magnifyCenter'),
    EffectHandle.size('magnifySize', about: 'magnifyCenter'),
    EffectHandle.ring(
      'magnifyFeather',
      about: 'magnifyCenter',
      past: ['magnifySize'],
    ),
    EffectHandle.lift('magnification', about: 'magnifyCenter', per: 0.4),
    EffectHandle.bar('magnifyOpacity', about: 'magnifyCenter'),
  ],
  EffectKind.fourColorGradient => const [
    EffectHandle.point('fourPoint1'),
    EffectHandle.point('fourPoint2'),
    EffectHandle.point('fourPoint3'),
    EffectHandle.point('fourPoint4'),
    EffectHandle.swatch('fourColor1', about: 'fourPoint1'),
    EffectHandle.swatch('fourColor2', about: 'fourPoint2'),
    EffectHandle.swatch('fourColor3', about: 'fourPoint3'),
    EffectHandle.swatch('fourColor4', about: 'fourPoint4'),
    EffectHandle.bar('fourBlend'),
    EffectHandle.bar('fourJitter'),
    EffectHandle.bar('patternOpacity'),
  ],
  EffectKind.grid => const [
    ..._cells,
    EffectHandle.lift('gridBorder', about: 'patternAnchor'),
  ],
  EffectKind.cellPattern => const [
    EffectHandle.point('cellOffset'),
    EffectHandle.size('cellSize', about: 'cellOffset'),
  ],
  EffectKind.focusLines => const [
    EffectHandle.point('linesCenter'),
    EffectHandle.size(
      'linesWidth',
      about: 'linesCenter',
      per: 0.005,
      of: EffectScale.across,
    ),
    EffectHandle.size(
      'linesHeight',
      about: 'linesCenter',
      way: 180,
      per: 0.005,
      of: EffectScale.down,
    ),
    EffectHandle.swatch('patternColor', about: 'linesCenter', way: 0),
    EffectHandle.bar('lineThickness', about: 'linesCenter'),
    EffectHandle.bar('lineRandomness', about: 'linesCenter'),
    EffectHandle.bar('patternOpacity', about: 'linesCenter'),
  ],
  EffectKind.speedLines => const [
    EffectHandle.point('linesOffset'),
    EffectHandle.arm(
      turn: 'linesAngle',
      reach: 'linesLength',
      about: 'linesOffset',
      way: 90,
    ),
    EffectHandle.size(
      'linesSpacing',
      about: 'linesOffset',
      way: 180,
      follows: 'linesAngle',
      outline: EffectOutline.line,
    ),
    EffectHandle.swatch('patternColor', about: 'linesOffset', way: 0),
    EffectHandle.bar('lineThickness', about: 'linesOffset'),
    EffectHandle.bar('lineRandomness', about: 'linesOffset'),
    EffectHandle.bar('lineTaper', about: 'linesOffset'),
    EffectHandle.bar('patternOpacity', about: 'linesOffset'),
  ],
  EffectKind.checkerboard => _cells,
  EffectKind.beam => const [
    EffectHandle.point('beamStart', joins: 'beamEnd'),
    EffectHandle.point('beamEnd'),
    EffectHandle.size(
      'beamStartThickness',
      about: 'beamStart',
      per: 0.5,
      outline: EffectOutline.line,
    ),
    EffectHandle.size(
      'beamEndThickness',
      about: 'beamEnd',
      per: 0.5,
      outline: EffectOutline.line,
    ),
    EffectHandle.swatch('insideColor', about: 'beamEnd', way: 0),
    EffectHandle.swatch('outsideColor', about: 'beamEnd'),
    EffectHandle.bar('beamLength'),
    EffectHandle.bar('beamTime'),
    EffectHandle.bar('beamSoftness'),
  ],
  EffectKind.gradientRamp => const [
    EffectHandle.point('rampStart', joins: 'rampEnd'),
    EffectHandle.point('rampEnd'),
    EffectHandle.swatch('rampStartColor', about: 'rampStart', way: 0),
    EffectHandle.swatch('rampEndColor', about: 'rampEnd'),
    EffectHandle.bar('rampScatter'),
    EffectHandle.bar('rampBlend'),
  ],
  EffectKind.circle => const [
    EffectHandle.point('circleCenter'),
    EffectHandle.size('circleRadius', about: 'circleCenter'),
    EffectHandle.size(
      'circleEdgeRadius',
      about: 'circleCenter',
      way: 180,
      outline: EffectOutline.line,
    ),
    EffectHandle.lift(
      'circleThickness',
      about: 'circleCenter',
      past: ['circleRadius'],
    ),
    EffectHandle.ring(
      'circleFeatherOuter',
      about: 'circleCenter',
      past: ['circleRadius'],
    ),
    EffectHandle.ring(
      'circleFeatherInner',
      about: 'circleCenter',
      way: 45,
      past: ['circleRadius'],
    ),
    EffectHandle.swatch('patternColor', about: 'circleCenter'),
    EffectHandle.bar('patternOpacity', about: 'circleCenter'),
  ],
  EffectKind.vignette => const [
    EffectHandle.point('vignetteCenter'),
    EffectHandle.size(
      'vignetteWidth',
      about: 'vignetteCenter',
      per: 0.005,
      of: EffectScale.across,
    ),
    EffectHandle.size(
      'vignetteHeight',
      about: 'vignetteCenter',
      way: 180,
      per: 0.005,
      of: EffectScale.down,
    ),
    EffectHandle.swatch('patternColor', about: 'vignetteCenter'),
    EffectHandle.bar('vignetteFeather', about: 'vignetteCenter'),
    EffectHandle.bar('patternOpacity', about: 'vignetteCenter'),
  ],
  EffectKind.fill => const [
    EffectHandle.swatch('fillColor'),
    EffectHandle.bar('fillOpacity'),
  ],
  EffectKind.ellipse => const [
    EffectHandle.point('ellipseCenter'),
    EffectHandle.size('ellipseWidth', about: 'ellipseCenter', per: 0.5),
    EffectHandle.size(
      'ellipseHeight',
      about: 'ellipseCenter',
      way: 180,
      per: 0.5,
    ),
    EffectHandle.lift(
      'ellipseThickness',
      about: 'ellipseCenter',
      past: ['ellipseHeight'],
    ),
    EffectHandle.swatch('insideColor', about: 'ellipseCenter', way: 270),
    EffectHandle.swatch('outsideColor', about: 'ellipseCenter'),
    EffectHandle.bar('beamSoftness'),
  ],
  EffectKind.blur => const [EffectHandle.ring('blurriness')],
  EffectKind.fastBoxBlur => const [EffectHandle.ring('blurRadius')],
  EffectKind.directionalBlur => const [
    EffectHandle.arm(turn: 'direction', reach: 'blurLength', rest: 24),
  ],
  EffectKind.radialBlur => const [
    EffectHandle.point('center'),
    EffectHandle.arm(reach: 'amount', about: 'center', way: 90, rest: 40),
  ],
  EffectKind.compoundBlur => const [EffectHandle.ring('maximumBlur')],
  EffectKind.channelBlur => const [
    EffectHandle.ring('redBlurriness'),
    EffectHandle.ring('greenBlurriness', way: 315),
    EffectHandle.ring('blueBlurriness', way: 45),
    EffectHandle.ring('alphaBlurriness', way: 135),
  ],
  EffectKind.cameraLensBlur => const [
    EffectHandle.ring('blurRadius'),
    EffectHandle.arm(turn: 'irisRotation', rest: 60),
    EffectHandle.size(
      'irisAspectRatio',
      per: 60,
      outline: EffectOutline.line,
    ),
  ],
  EffectKind.unsharpMask => const [
    EffectHandle.ring('unsharpRadius'),
    EffectHandle.bar('unsharpAmount'),
  ],
  EffectKind.sharpen => const [EffectHandle.bar('sharpenAmount')],
  EffectKind.noise => const [EffectHandle.bar('noiseAmount')],
  EffectKind.median => const [EffectHandle.ring('medianRadius')],
  EffectKind.fractalNoise => const [
    EffectHandle.point('turbulenceOffset'),
    EffectHandle.size(
      'noiseScale',
      about: 'turbulenceOffset',
      follows: 'noiseRotation',
    ),
    EffectHandle.size(
      'noiseScaleWidth',
      about: 'turbulenceOffset',
      follows: 'noiseRotation',
      outline: EffectOutline.line,
    ),
    EffectHandle.size(
      'noiseScaleHeight',
      about: 'turbulenceOffset',
      way: 180,
      follows: 'noiseRotation',
      outline: EffectOutline.line,
    ),
    EffectHandle.arm(
      turn: 'noiseRotation',
      about: 'turbulenceOffset',
      rest: 60,
    ),
    EffectHandle.bar('patternOpacity', about: 'turbulenceOffset'),
  ],
  EffectKind.colorKey => const [
    EffectHandle.pick('keyColor'),
    EffectHandle.bar('tolerance'),
  ],
  EffectKind.lumaKey => const [
    EffectHandle.ring('lumaThin'),
    EffectHandle.ring('lumaFeather', way: 45, past: ['lumaThin']),
    EffectHandle.bar('lumaThreshold'),
    EffectHandle.bar('lumaTolerance'),
  ],
  EffectKind.unmult => const [
    EffectHandle.bar('unmultBlack'),
    EffectHandle.bar('unmultWhite'),
    EffectHandle.bar('unmultSoftness'),
  ],
  EffectKind.simpleChoker => const [
    EffectHandle.ring('chokeMatte', rest: 40),
  ],
  EffectKind.matteChoker => const [
    EffectHandle.ring('geometricSoftness1'),
    EffectHandle.ring('choke1', way: 315, rest: 40),
    EffectHandle.ring('geometricSoftness2', way: 45),
    EffectHandle.ring('choke2', way: 135, rest: 40),
  ],
  EffectKind.dropShadow => const [
    EffectHandle.arm(turn: 'shadowDirection', reach: 'shadowDistance'),
    EffectHandle.ring(
      'shadowSoftness',
      about: 'shadowDistance',
      way: 270,
      follows: 'shadowDirection',
      rest: 9,
    ),
    EffectHandle.swatch(
      'shadowColor',
      about: 'shadowDistance',
      way: 0,
      follows: 'shadowDirection',
    ),
    EffectHandle.bar('shadowOpacity', about: 'shadowDistance'),
  ],
  EffectKind.radialShadow => const [
    EffectHandle.point('lightSource'),
    EffectHandle.lift('projectionDistance', about: 'lightSource', per: 2),
    EffectHandle.ring('shadowSoftness', about: 'lightSource', rest: 9),
    EffectHandle.swatch('shadowColor', about: 'lightSource'),
    EffectHandle.bar('shadowOpacity', about: 'lightSource'),
  ],
  EffectKind.bevelAlpha => const [
    ..._lit,
    EffectHandle.lift('edgeThickness', per: 4),
  ],
  EffectKind.bevelEdges => const [
    ..._lit,
    EffectHandle.lift('edgeThickness', of: EffectScale.shorter),
  ],
  EffectKind.roughenEdges => const [
    EffectHandle.point('turbulenceOffset'),
    EffectHandle.ring('edgeBorder', about: 'turbulenceOffset'),
    EffectHandle.size('edgeScale', about: 'turbulenceOffset'),
    EffectHandle.swatch('edgeColor', about: 'turbulenceOffset'),
  ],
  EffectKind.findEdges => const [EffectHandle.bar('edgesBlend')],
  EffectKind.glow => const [
    EffectHandle.ring('glowRadius'),
    EffectHandle.bar('glowThreshold'),
    EffectHandle.bar('glowIntensity'),
    EffectHandle.swatch('glowColorA'),
    EffectHandle.swatch('glowColorB'),
  ],
  EffectKind.motionTile => const [
    EffectHandle.point('tileCenter'),
    EffectHandle.size(
      'tileWidth',
      about: 'tileCenter',
      per: 0.005,
      of: EffectScale.across,
      outline: EffectOutline.box,
    ),
    EffectHandle.size(
      'tileHeight',
      about: 'tileCenter',
      way: 180,
      per: 0.005,
      of: EffectScale.down,
      outline: EffectOutline.box,
    ),
    EffectHandle.size(
      'tileOutputWidth',
      per: 0.005,
      of: EffectScale.across,
      outline: EffectOutline.box,
    ),
    EffectHandle.size(
      'tileOutputHeight',
      way: 180,
      per: 0.005,
      of: EffectScale.down,
      outline: EffectOutline.box,
    ),
  ],
  EffectKind.halftone => const [
    EffectHandle.point('halftoneOffset'),
    EffectHandle.size('halftoneSize', about: 'halftoneOffset', way: 180),
    EffectHandle.arm(
      turn: 'halftoneAngle',
      about: 'halftoneOffset',
      way: 90,
      rest: 60,
    ),
    EffectHandle.swatch('dotColor', about: 'halftoneOffset', way: 0),
    EffectHandle.swatch('groundColor', about: 'halftoneOffset'),
    EffectHandle.bar('groundOpacity', about: 'halftoneOffset'),
  ],
  EffectKind.mosaic => const [
    EffectHandle.bar('horizontalBlocks'),
    EffectHandle.bar('verticalBlocks'),
  ],
  EffectKind.colorEmboss || EffectKind.emboss => const [
    EffectHandle.arm(
      turn: 'embossDirection',
      reach: 'relief',
      rest: 40,
      per: 4,
    ),
    EffectHandle.bar('embossContrast'),
    EffectHandle.bar('embossBlend'),
  ],
  EffectKind.threshold => const [EffectHandle.bar('thresholdLevel')],
  EffectKind.texturize => const [
    EffectHandle.arm(turn: 'lightDirection', rest: 70),
    EffectHandle.bar('textureContrast'),
  ],
  EffectKind.posterize => const [EffectHandle.bar('posterizeLevel')],
  EffectKind.gradientWipe => const [
    EffectHandle.bar('wipeCompletion'),
    EffectHandle.bar('wipeSoftness'),
  ],
  EffectKind.radialWipe => const [
    EffectHandle.point('wipeCenter'),
    EffectHandle.arm(turn: 'wipeStart', about: 'wipeCenter', rest: 90),
    EffectHandle.ring('wipeFeather', about: 'wipeCenter', rest: 20),
    EffectHandle.bar('wipeCompletion', about: 'wipeCenter'),
  ],
  EffectKind.venetianBlinds => const [
    EffectHandle.arm(turn: 'blindsDirection', rest: 90),
    EffectHandle.size(
      'blindsWidth',
      follows: 'blindsDirection',
      outline: EffectOutline.line,
    ),
    EffectHandle.ring('wipeFeather', rest: 20),
    EffectHandle.bar('wipeCompletion'),
  ],
  EffectKind.linearWipe => const [
    EffectHandle.arm(turn: 'wipeAngle', rest: 90),
    EffectHandle.ring('wipeFeather', rest: 20),
    EffectHandle.bar('wipeCompletion'),
  ],
  EffectKind.irisWipe => const [
    EffectHandle.point('irisCenter'),
    EffectHandle.arm(turn: 'irisTurn', reach: 'irisOuter', about: 'irisCenter'),
    EffectHandle.corner(
      'irisPoints',
      about: 'irisCenter',
      follows: 'irisTurn',
      past: ['irisOuter'],
    ),
    EffectHandle.size(
      'irisInner',
      about: 'irisCenter',
      way: 0,
      follows: 'irisTurn',
      between: 'irisPoints',
      outline: EffectOutline.none,
    ),
    EffectHandle.ring(
      'irisFeather',
      about: 'irisCenter',
      way: 180,
      follows: 'irisTurn',
      past: ['irisOuter'],
      outline: EffectOutline.star,
    ),
  ],
  EffectKind.changeColor => const [
    EffectHandle.pick('colorToChange'),
    EffectHandle.bar('hueTransform'),
    EffectHandle.bar('lightnessTransform'),
    EffectHandle.bar('saturationTransform'),
    EffectHandle.bar('matchingTolerance'),
    EffectHandle.bar('matchingSoftness'),
  ],
  EffectKind.changeToColor => const [
    EffectHandle.pick('changeFrom'),
    EffectHandle.swatch('changeTo'),
    EffectHandle.bar('changeSoftness'),
  ],
  EffectKind.leaveColor => const [
    EffectHandle.pick('colorToLeave'),
    EffectHandle.bar('amountToDecolor'),
    EffectHandle.bar('leaveTolerance'),
    EffectHandle.bar('edgeSoftness'),
  ],
  EffectKind.tint => const [
    EffectHandle.swatch('mapBlackTo'),
    EffectHandle.swatch('mapWhiteTo'),
    EffectHandle.bar('amountToTint'),
  ],
  EffectKind.tritone => const [
    EffectHandle.swatch('toneHighlights'),
    EffectHandle.swatch('toneMidtones'),
    EffectHandle.swatch('toneShadows'),
    EffectHandle.bar('toneBlend'),
  ],
  EffectKind.gradientMap => const [EffectHandle.bar('mapGradientBlend')],
  EffectKind.photoFilter => const [
    EffectHandle.swatch('photoFilterColor'),
    EffectHandle.bar('photoFilterDensity'),
  ],
  EffectKind.solidComposite => const [
    EffectHandle.swatch('solidColor'),
    EffectHandle.bar('sourceOpacity'),
    EffectHandle.bar('solidOpacity'),
  ],
  EffectKind.blackAndWhite => const [
    EffectHandle.swatch('greyTintColor'),
  ],
  EffectKind.minimax => const [EffectHandle.ring('minimaxRadius')],
  // Its own box carries it: its shape, its corners and its turn.
  EffectKind.mask ||
  EffectKind.celNumber ||
  // Colours by numbers, which no place on the picture is one of.
  EffectKind.brightnessContrast ||
  EffectKind.arithmetic ||
  EffectKind.channelMixer ||
  EffectKind.colorBalance ||
  EffectKind.colorBalanceHls ||
  EffectKind.exposure ||
  EffectKind.gammaPedestalGain ||
  EffectKind.hueSaturation ||
  EffectKind.invert ||
  EffectKind.setMatte ||
  EffectKind.shiftChannels ||
  EffectKind.levels ||
  EffectKind.curves ||
  EffectKind.selectiveColor ||
  EffectKind.vibrance ||
  EffectKind.layerColor ||
  // Its handles are its mesh's own, as many as that has.
  EffectKind.meshWarp ||
  // Sounds.
  EffectKind.equalizer ||
  EffectKind.compressor ||
  EffectKind.noiseRemoval ||
  // Its own description says a plugin's; one unread says nothing.
  EffectKind.plugin ||
  EffectKind.folder ||
  EffectKind.unread => const [],
};

/// The marks [effect] puts on the picture: what its kind says, or what its
/// plugin does.
List<EffectHandle> handlesOfEffect(LayerEffect effect) =>
    effect.plugin?.handles ?? effectHandlesOf(effect.kind);

/// A grid's and a checkerboard's cells: a cell from the anchor to the
/// corner, or as wide as one length says, or as two do — Size From's three.
const List<EffectHandle> _cells = [
  EffectHandle.point('patternAnchor'),
  EffectHandle.point('patternCorner'),
  EffectHandle.size(
    'patternWidth',
    about: 'patternAnchor',
    outline: EffectOutline.cell,
  ),
  EffectHandle.size(
    'patternHeight',
    about: 'patternAnchor',
    way: 180,
    outline: EffectOutline.cell,
  ),
  EffectHandle.ring(
    'patternFeatherWidth',
    about: 'patternAnchor',
    way: 270,
    outline: EffectOutline.line,
  ),
  EffectHandle.ring(
    'patternFeatherHeight',
    about: 'patternAnchor',
    way: 0,
    outline: EffectOutline.line,
  ),
  EffectHandle.swatch('patternColor', about: 'patternAnchor'),
  EffectHandle.bar('patternOpacity'),
];

/// What the light of the two bevels is touched by.
const List<EffectHandle> _lit = [
  EffectHandle.arm(turn: 'lightAngle', rest: 70),
  EffectHandle.swatch('lightColor'),
  EffectHandle.bar('lightIntensity'),
];
