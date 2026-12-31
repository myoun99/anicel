import 'dart:collection';
import 'dart:math' as math;

import '../../models/canvas_point.dart';
import '../../core/argb_channels.dart';
import '../../core/cloud_noise.dart' show CloudKind;
import '../../core/color_matrix.dart' show luminanceB, luminanceG, luminanceR;
import '../../core/let_go.dart' show Pinning;
import '../../core/photo_filter.dart' show PhotoGlass;
import '../../core/selective_color.dart' show ColourGroup;
import '../../models/canvas_size.dart';
import '../../models/color_strip.dart';
import '../../models/guide_transform.dart';
import '../../models/layer_color.dart';
import '../../models/layer_effect.dart';
import '../../models/levels_channel.dart';
import '../../models/mask_outline.dart';
import '../../models/pasteboard_bounds.dart' show PasteboardBounds;
import '../../models/project_frame_rate.dart';
import '../../models/timeline_exposure.dart';
import '../../models/vignette_shape.dart';
import '../composite_effect_paint.dart' show GaussianBlur;
import '../effect_operation.dart';
import '../mask_cut.dart';
import 'ae_script.dart';

/// After Effects' own name of each kind whose parameters are its, in its
/// order and as they are ([_AeKin.inOrder]).
const _inAeOrder = <EffectKind, String>{
  EffectKind.colorBalance: 'ADBE Color Balance 2',
  EffectKind.colorBalanceHls: 'ADBE Color Balance (HLS)',
  EffectKind.gammaPedestalGain: 'ADBE Gamma/Pedestal/Gain2',
  EffectKind.changeColor: 'ADBE Change Color',
  EffectKind.arithmetic: 'ADBE Arithmetic',
  EffectKind.channelMixer: 'ADBE CHANNEL MIXER',
  EffectKind.sharpen: 'ADBE Sharpen',
  EffectKind.colorEmboss: 'ADBE Color Emboss',
  EffectKind.emboss: 'ADBE Emboss',
  EffectKind.minimax: 'ADBE Minimax',
  EffectKind.mosaic: 'ADBE Mosaic',
  EffectKind.median: 'ADBE Median',
  EffectKind.opticsCompensation: 'ADBE Optics Compensation',
  EffectKind.spherize: 'ADBE Spherize',
  EffectKind.twirl: 'ADBE Twirl',
  EffectKind.warp: 'ADBE WRPMESH',
  EffectKind.blackAndWhite: 'ADBE Black&White',
  EffectKind.vibrance: 'ADBE Vibrance',
  EffectKind.shiftChannels: 'ADBE Shift Channels',
  EffectKind.posterize: 'ADBE Posterize',
  EffectKind.leaveColor: 'ADBE Leave Color',
  EffectKind.tint: 'ADBE Tint',
  // Each pixel another number.
  EffectKind.noise: 'ADBE Noise2',
  EffectKind.linearWipe: 'ADBE Linear Wipe',
  EffectKind.radialWipe: 'ADBE Radial Wipe',
  EffectKind.venetianBlinds: 'ADBE Venetian Blinds',
  EffectKind.irisWipe: 'ADBE IRIS_WIPE',
  EffectKind.tritone: 'ADBE Tritone',
  EffectKind.lumaKey: 'ADBE Luma Key',
  EffectKind.bevelAlpha: 'ADBE Bevel Alpha',
  EffectKind.bevelEdges: 'ADBE Bevel Edges',
  EffectKind.cornerPin: 'ADBE Corner Pin',
  EffectKind.mirror: 'ADBE Mirror',
  EffectKind.motionTile: 'ADBE Tile',
  EffectKind.texturize: 'ADBE Texturize',
  EffectKind.beam: 'ADBE Laser',
  EffectKind.ellipse: 'ADBE ELLIPSE',
};

/// Those whose parameters are its under numbers of their own: After Effects
/// has some between them that the app does not.
const _byAeNumbers = <EffectKind, (String, List<int>)>{
  EffectKind.bulge: ('ADBE Bulge', [1, 2, 3, 4, 5, 7]),
  EffectKind.displacementMap: ('ADBE Displacement Map', [1, 2, 3, 4, 5, 7]),
  EffectKind.setMatte: ('ADBE Set Matte3', [1, 2, 3, 5, 6]),
  EffectKind.transform: ('ADBE Geometry2', [1, 2, 11, 3, 4, 5, 6, 7, 8]),
  EffectKind.compoundBlur: ('ADBE Compound Blur', [1, 2, 4]),
};

/// [effect] as the After Effects effect nearest it, over [comp] on [paper] —
/// null for a kind After Effects has none of: a cel number, a plugin's.
/// Those are not carried (Q2 「날것으로 — 이펙트 없이」).
///
/// 🗣️ae-script-export-Q5 (유저 2026-10-16): 「앱 계산은 앱 것 — AE 탭은
/// 가장 가까운 AE 이펙트로」 — 「환산표는 AE 에서 한 번 재서 만든다」. The
/// table, measured in After Effects 2025 (2026-10-30, its renders sampled
/// where a known picture went through each effect):
/// - Brightness & Contrast is AE's legacy one, the app's sum to the pixel's
///   half: AE adds Brightness to 0…255 where the app adds 2.55 of it, and
///   AE's positive Contrast steepens by 100 / (100 − c) where the app's does
///   by (100 + c) / 100 (its negative is the app's). AE stops at ±150.
/// - A Gaussian is AE's Fast Box Blur, [aeBoxesPerGaussian] boxes as wide as
///   it is ([aeBoxRadiusOf]). ↩️AE's own Gaussian (ADBE Gaussian Blur 2, at
///   1.17 of the app's Blurriness) mixes colours as light — where two meet
///   it comes out up to 68 of 255 off the app's, whatever the project's
///   colour settings, and it has no setting for it (After Effects 2027,
///   2026-12-26, card a-gaussian-leaves-for-after-effects-mixed-as-light).
/// - Directional Blur is a tent in AE, a box in the app: lengths matched by
///   how wide an edge goes from a quarter to three quarters
///   ([aeBlurLengthPerBlurLength]).
/// - Linear Color Key cuts at Matching Tolerance × 2.55 off the key, one
///   channel off or all three — the app's tolerance; two channels off, AE
///   lets about 15 % more through.
/// - Levels and Fill are AE's own to a value a byte cannot tell (measured in
///   After Effects 2027, 2026-12-22 — `channel_tables.dart`,
///   `fillMatrix`).
/// - Every other of a colour's takes the app's values as they are, its names
///   and ranges AE's and its formula the app's (I-132-Q4; card
///   effects-made-our-own-way): what goes by how bright a colour is goes by
///   Rec. 709 here (`luminanceOf`), what works in light by sRGB's curve
///   (`srgbLight`), and what chooses or moves a colour, Black & White's
///   greys, Vibrance and Color Balance (HLS) among them, in OKLab
///   (`oklab.dart`) — a tolerance of a whole 2 where AE counts to 2. So do
///   Radial Blur and Camera Lens Blur. Their menus are AE's words in AE's
///   order, counted from 1; a 0…255 the app holds where AE holds 0…1 is
///   divided down.
AeEffect? aeEffectOf(
  LayerEffect effect, {
  required ({int frames, ProjectFrameRate rate}) comp,
  required CanvasSize paper,
  required SplayTreeMap<int, TimelineExposure>? blocks,
}) {
  final (:frames, :rate) = comp;
  final kin = _AeKin(effect, frames: frames, paper: paper, blocks: blocks);
  if (_inAeOrder[effect.kind] case final name?) {
    return kin.inOrder(name);
  }
  if (_byAeNumbers[effect.kind] case (final name, final numbers)) {
    return kin.inOrder(name, numbers: numbers);
  }
  return _aeKinOf(kin, rate);
}

/// [kin]'s effect, of a kind whose values are not After Effects' one by one.
AeEffect? _aeKinOf(_AeKin kin, ProjectFrameRate rate) =>
    switch (kin.effect.kind) {
    EffectKind.brightnessContrast => kin.brightnessContrast(),
    EffectKind.hueSaturation => kin.hueSaturation(),
    EffectKind.levels => kin.levels(),
    EffectKind.exposure => kin.exposure(),
    EffectKind.invert => kin.invert(),
    EffectKind.findEdges => kin.findEdges(),

    EffectKind.ripple => kin.ripple(rate),
    EffectKind.waveWarp => kin.waveWarp(rate),
    EffectKind.roughenEdges => kin.roughenEdges(),
    EffectKind.turbulentDisplace => kin.turbulentDisplace(),
    EffectKind.photoFilter => kin.photoFilter(),
    EffectKind.threshold => kin.threshold(),
    EffectKind.changeToColor => kin.changeToColor(),
    EffectKind.fill => kin.fill(),
    EffectKind.gradientRamp => kin.gradientRamp(),
    EffectKind.checkerboard => kin.checkerboard(),
    EffectKind.grid => kin.grid(),
    EffectKind.circle => kin.circle(),
    EffectKind.vignette => kin.vignette(),
    EffectKind.gradientMap => kin.gradientMap(),
    EffectKind.fourColorGradient => kin.fourColorGradient(),
    EffectKind.solidComposite => kin.solidComposite(),
    EffectKind.fractalNoise => kin.fractalNoise(),
    EffectKind.selectiveColor => kin.selectiveColor(),
    EffectKind.magnify => kin.magnify(),

    EffectKind.offset => kin.offset(),
    EffectKind.polarCoordinates => kin.polarCoordinates(),

    EffectKind.gradientWipe => kin.gradientWipe(),

    EffectKind.matteChoker => kin.matteChoker(),
    EffectKind.simpleChoker => kin.simpleChoker(),
    EffectKind.unmult => kin.unmult(),
    EffectKind.blur => kin.gaussianBlur(),
    EffectKind.fastBoxBlur => kin.fastBoxBlur(),
    EffectKind.channelBlur => kin.channelBlur(),
    EffectKind.unsharpMask => kin.unsharpMask(),
    EffectKind.directionalBlur => kin.directionalBlur(),
    EffectKind.radialBlur => kin.radialBlur(),
    EffectKind.cameraLensBlur => kin.cameraLensBlur(),
    EffectKind.dropShadow => kin.dropShadow(),
    EffectKind.radialShadow => kin.radialShadow(),
    EffectKind.glow => kin.glow(),
    EffectKind.colorKey => kin.linearColorKey(),
    // None that After Effects has — a mask is its layer's own there
    // ([aeMaskOf]).
    _ => null,
  };

/// [mask], a mask drawn, as the After Effects mask it is, over a comp
/// [frames] long on [paper] — After Effects' own kind of thing, by its own
/// names: a path, a mode, Inverted, Mask Feather, Mask Opacity and Mask
/// Expansion, each what it is in the app (fx-masks-and-mattes).
///
/// Its path is keyed in the layer's own pixels, its box's middle, size and
/// turn in it: After Effects has no box of a mask to key. One switched off
/// is there in mode None, its path kept.
AeMask aeMaskOf(
  LayerEffect mask, {
  required int frames,
  required CanvasSize paper,
  required SplayTreeMap<int, TimelineExposure>? blocks,
}) {
  final cuts = masksOf(
    _AeLanes(mask, frames: frames, paper: paper, blocks: blocks).samples,
    paper: paper.canvasRect,
  );
  AeChannel each(List<double> Function(MaskCut cut) value) =>
      AeChannel.sampled(frames, (frame) => value(cuts[frame]));
  // After Effects keys neither: what they are as the comp opens.
  final MaskCut(:mode, :inverted) = cuts.first;
  return AeMask(
    mode: mask.enabled ? mode : null,
    inverted: inverted,
    path: each((cut) => _maskCorners(cut.outline)),
    feather: each((cut) => [cut.feather]),
    opacity: each((cut) => [cut.opacity * 100]),
    expansion: each((cut) => [cut.expansion]),
    nearer: {
      if (cuts.any((cut) => cut.mode != mode || cut.inverted != inverted))
        AeNearer.maskHeldAsItOpens,
    },
  );
}

/// [outline]'s corners as After Effects' path takes them ([AeMask.path]):
/// a box's four, an ellipse's four points with the handles that round
/// them ([_roundness]), every other shape's own. One of no three corners
/// covers nothing: its box's middle, three times.
List<double> _maskCorners(MaskOutline outline) {
  final box = maskBoxPlacement(outline);
  List<double> corner(CanvasPoint at, {double dx = 0, double dy = 0}) {
    final GuideTransform(:a, :b, :c, :d) = box;
    final there = box.apply(at);
    final (x, y) = (a * dx + c * dy, b * dx + d * dy);
    return [there.x, there.y, -x, -y, x, y];
  }

  const r = _roundness / 2;
  return switch (outline.drawn) {
    (shape: MaskShape.rect, path: _, laid: _) => [
      for (final (x, y) in const [
        (-0.5, -0.5),
        (0.5, -0.5),
        (0.5, 0.5),
        (-0.5, 0.5),
      ])
        ...corner(CanvasPoint(x: x, y: y)),
    ],
    (shape: MaskShape.ellipse, path: _, laid: _) => [
      ...corner(CanvasPoint(x: 0, y: -0.5), dx: r),
      ...corner(CanvasPoint(x: 0.5, y: 0), dy: r),
      ...corner(CanvasPoint(x: 0, y: 0.5), dx: -r),
      ...corner(CanvasPoint(x: -0.5, y: 0), dy: -r),
    ],
    (shape: _, :final path, laid: _) when path.points.length >= 3 => [
      for (final at in path.points) ...corner(at),
    ],
    _ => [
      for (var at = 0; at < 3; at += 1) ...corner(CanvasPoint(x: 0, y: 0)),
    ],
  };
}

/// How long a handle rounds a quarter of a circle of radius 1: 4⁄3·(√2 −
/// 1), out by less than a 3,000th of the radius.
const double _roundness = 0.5522847498307936;

/// The colour a row shows in, as After Effects' Tint — Map Black To its
/// main colour and Map White To its sub, all of it: what it is there, laid
/// after every other effect of the layer as the app lays it.
///
/// The picture goes to the Tint in the app's own grey ([_aeAppGrey]): AE's
/// Tint weighs a colour by Rec. 601, the app's layer colour by Rec. 709
/// (`luminanceR` and its kin), and only of a grey do the two say the same.
/// ↩️The Tint stood alone: a painted colour came out up to 33 of 255 off
/// what the app shows (measured in After Effects 2027, 2026-12-22).
List<AeEffect> aeLayerColorOf(LayerColor color) => [
  _aeAppGrey,
  AeEffect(
    matchName: 'ADBE Tint',
    values: {
      'ADBE Tint-0001': AeChannel.still(_aeColor(color.main)),
      'ADBE Tint-0002': AeChannel.still(_aeColor(color.sub)),
      'ADBE Tint-0003': const AeChannel.still([100]),
    },
  ),
];

/// A picture in the app's grey: After Effects' Channel Mixer, Monochrome,
/// its red the app's luminance in per cents — the app's grey within 2 of
/// 65535 on 32,768 colours (measured in After Effects 2027, 2026-12-22).
const _aeAppGrey = AeEffect(
  matchName: 'ADBE CHANNEL MIXER',
  values: {
    'ADBE CHANNEL MIXER-0001': AeChannel.still([luminanceR * 100]),
    'ADBE CHANNEL MIXER-0002': AeChannel.still([luminanceG * 100]),
    'ADBE CHANNEL MIXER-0003': AeChannel.still([luminanceB * 100]),
    'ADBE CHANNEL MIXER-0013': AeChannel.still([1]),
  },
);

/// What a layer shows, in its whole colour: After Effects' Shift Channels
/// with Take Alpha From at Full On, its ninth — a clipping group's base as
/// the rows clipped to it blend with it (I-92, `CompositeOpaque`).
const aeWholeAlpha = AeEffect(
  matchName: 'ADBE Shift Channels',
  values: {'ADBE Shift Channels-0001': AeChannel.still([9])},
);

/// [argb] as After Effects holds a colour: each channel 0…1, opaque.
List<double> _aeColor(int argb) => [
  argbRed(argb) / 255,
  argbGreen(argb) / 255,
  argbBlue(argb) / 255,
  1,
];

/// How many boxes a Gaussian is in After Effects ([aeBoxRadiusOf]): an edge
/// through four is at most 1.6 of 255 off the app's own from a Blurriness of
/// 8 up, and through AE's usual three 2.1; more than four have a radius too
/// short to drag.
const int aeBoxesPerGaussian = 4;

/// The Blur Radius of After Effects' Fast Box Blur whose
/// [aeBoxesPerGaussian] boxes spread a pixel as far as the app's Gaussian of
/// [blurriness] does.
///
/// A box goes 2·radius + 1 pixels, what the radius runs on past a pixel
/// taken of the next one out (`BoxBlur`), so how far it spreads (its
/// variance) is n(n + 1) / 3 at a whole radius n and in between what the
/// share of the next pixel makes it.
double aeBoxRadiusOf(double blurriness) {
  if (blurriness <= 0) {
    return 0;
  }
  final blur = GaussianBlur(
    across: blurriness,
    down: blurriness,
    edge: BlurEdge.black,
  );
  var weight = blur.weighs(0);
  var spread = 0.0;
  for (var far = 1; far <= blur.wholeReach.$1; far += 1) {
    weight += 2 * blur.weighs(far);
    spread += 2 * blur.weighs(far) * far * far;
  }
  final each = spread / weight / aeBoxesPerGaussian;
  var whole = 0;
  while ((whole + 1) * (whole + 2) / 3 <= each) {
    whole += 1;
  }
  final next = whole + 1;
  return whole +
      (2 * whole + 1) *
          (each - whole * next / 3) /
          (2 * (next * next - each));
}

/// After Effects' Directional Blur length for the app's: an edge a quarter
/// to three quarters across 0.54 of AE's length, half of the app's.
const double aeBlurLengthPerBlurLength = 0.93;

/// After Effects' legacy Contrast that steepens as the app's [contrast]
/// does: the app's (100 + c) / 100 both ways; AE's that below 0 and
/// 100 / (100 − c) above.
double aeLegacyContrastOf(double contrast) =>
    contrast <= 0 ? contrast : 100 * contrast / (100 + contrast);

/// An effect sampled at each of the comp's frames — where its basis reads its
/// keys over the row's blocks, as the screen does — and a lane of it as a
/// property of After Effects'.
class _AeLanes {
  _AeLanes(
    this.effect, {
    required this.frames,
    required this.paper,
    required SplayTreeMap<int, TimelineExposure>? blocks,
  }) : samples = [
         for (var frame = 0; frame < frames; frame += 1)
           sampleLayerEffectAt(
             effect,
             frameIndex: frame,
             blocks: blocks,
             // A script for After Effects runs no plugin of this device.
             worn: null,
           ),
       ];

  final LayerEffect effect;
  final int frames;
  final CanvasSize paper;
  final List<ResolvedLayerEffect> samples;

  AeChannel _channel(List<double> Function(ResolvedLayerEffect at) value) =>
      AeChannel.sampled(frames, (frame) => value(samples[frame]));

  AeChannel _number(double Function(ResolvedLayerEffect at) value) =>
      _channel((at) => [value(at)]);

  AeChannel _same(String id) => _number((at) => at.parameter(id));

  /// Lane [id], a percent here and 0…1 to a script.
  AeChannel _share(String id) => _number((at) => at.parameter(id) / 100);

  AeChannel _color(String id) => _channel((at) => _aeColor(at.color(id)));

  /// A point, where it rests on the paper while nothing keys it.
  AeChannel _point(String id) => _channel((at) {
    final point = at.pointOnPaper(id, paper);
    return [point.x, point.y];
  });

  AeChannel _menu(String id) =>
      _number((at) => at.parameter(id).roundToDouble() + 1);

  AeChannel _flag(String id) => _number((at) => at.flag(id) ? 1 : 0);

  AeChannel _byte(String id) => _number((at) => at.parameter(id) / 255);
}

/// An effect as one of After Effects' is written: its lanes the values of
/// that by their numbers, and what is said of them.
class _AeWritten extends _AeLanes {
  _AeWritten(
    super.effect, {
    required super.frames,
    required super.paper,
    required super.blocks,
  });

  /// [matchName]'s effect whose properties are the app's own, value for
  /// value and in its order, from its first on or as [numbers] has them —
  /// but the row it reads ([AeEffect.reads]).
  AeEffect inOrder(String matchName, {List<int>? numbers}) =>
      _ae(matchName, {
        for (final (at, spec) in effect.kind.parameters.indexed)
          if (spec.unit != EffectParameterUnit.layer)
            '${numbers?[at] ?? at + 1}'.padLeft(4, '0'): switch (spec.unit) {
              EffectParameterUnit.choice => _menu(spec.id),
              EffectParameterUnit.color => _color(spec.id),
              EffectParameterUnit.flag => _flag(spec.id),
              EffectParameterUnit.point => _point(spec.id),
              _ => _same(spec.id),
            },
      });

  /// [matchName]'s effect of [values], at its effect opacity where its kind
  /// takes one ([EffectKind.takesEffectOpacity]) — AE's Compositing Options
  /// ▸ Effect Opacity, the app's own (I-226 ②) — and [nearer], what of the
  /// app's it took as the nearest it has.
  AeEffect _ae(
    String matchName,
    Map<String, AeChannel> values, {
    Set<AeNearer> nearer = const {},
  }) => AeEffect(
    matchName: matchName,
    enabled: effect.enabled,
    reads: effect.layers.values.nonNulls.firstOrNull,
    isToldByIt: effect.kind.isToldByARow,
    opacity: effect.kind.takesEffectOpacity
        ? _same(effectOpacitySpec.id)
        : null,
    values: {
      for (final MapEntry(key: number, value: value) in values.entries)
        '$matchName-$number': value,
    },
    nearer: nearer,
  );

  /// The [lanes] of each of [groups], a lane named by both: numbered on from
  /// [first], and each group's [apart] from the one before's.
  Map<String, AeChannel> _sameOfEach(
    List<String> groups,
    List<String> lanes, {
    required int first,
    required int apart,
  }) => {
    for (final (group, name) in groups.indexed)
      for (final (at, lane) in lanes.indexed)
        '${first + apart * group + at}'.padLeft(4, '0'): _same('$name$lane'),
  };

  /// The speed or the phase of what runs on by itself ([EffectKind.running]):
  /// as its lane has it where it runs at one speed throughout, which any
  /// clock runs alike — and where it does not, its speed keyed or its row
  /// read by its blocks and still through each, at no speed, its phase where
  /// each frame has it ([ResolvedLayerEffect.onTheClock]).
  AeChannel _run(String id, ProjectFrameRate rate) => _number(
    (at) => (_runsEvenly ? at : at.onTheClock(rate)).parameter(id),
  );

  late final bool _runsEvenly = samples.indexed.every((each) {
    final (frame, at) = each;
    return (at.ran ?? 0) == at.parameter(effect.kind.running!.speed) * frame;
  });

  /// AE's Repeat Edge Pixels, of the app's menu of four ([blurEdgeSpec]):
  /// off for Black and on for the rest — Reflect and Wrap Around, which
  /// AE has none of, as the nearest it has (🗣️I-226-Q4 A), said when the
  /// export ends ([_edgeNearer]).
  AeChannel _repeatEdgePixels() =>
      _number((at) => BlurEdge.of(at).keepsToThePaper ? 1 : 0);

  /// Reflect and Wrap Around taken as Repeat Edge Pixels on, where a frame
  /// of the comp reads either ([_repeatEdgePixels]).
  Set<AeNearer> _edgeNearer() => {
    if (samples.any(
      (at) => switch (BlurEdge.of(at)) {
        BlurEdge.reflect || BlurEdge.wrapAround => true,
        BlurEdge.black || BlurEdge.replicate => false,
      },
    ))
      AeNearer.edgeAsRepeated,
  };

  /// Any Border Type but Black taken as Black, where a frame of the comp
  /// reads one: AE's Directional and Radial Blur read nothing past the
  /// layer.
  Set<AeNearer> _edgeAsBlack() => {
    if (samples.any((at) => BlurEdge.of(at).keepsToThePaper))
      AeNearer.edgeAsBlack,
  };
}

/// One effect's kin in After Effects ([aeEffectOf]), a property of the kin
/// per lane.
class _AeKin extends _AeWritten {
  _AeKin(
    super.effect, {
    required super.frames,
    required super.paper,
    required super.blocks,
  });

  AeEffect brightnessContrast() => _ae('ADBE Brightness & Contrast 2', {
    '0001': _number((at) => at.parameter('brightness') * 2.55),
    '0002': _number((at) => aeLegacyContrastOf(at.parameter('contrast'))),
    '0003': const AeChannel.still([1]),
  });

  AeEffect hueSaturation() => _ae('ADBE HUE SATURATION', {
    '0004': _same('hue'),
    '0005': _same('saturation'),
    '0006': _same('lightness'),
  });

  /// AE's Levels (Individual Controls): a level is 0…1 to a script, and a
  /// group's two marks stand between a channel's five and the next one's.
  AeEffect levels() => _ae('ADBE Pro Levels2', {
    for (final channel in LevelsChannel.values)
      for (final (at, value) in [
        _byte(channel.inputBlack),
        _byte(channel.inputWhite),
        _same(channel.gamma),
        _byte(channel.outputBlack),
        _byte(channel.outputWhite),
      ].indexed)
        '${4 + channel.index * 7 + at}'.padLeft(4, '0'): value,
  });

  /// AE's Channel counts the lines between its menu's groups: one after its
  /// fourth word and one after every four from there.
  AeEffect invert() => _ae('ADBE Invert', {
    '0001': _number((at) {
      final word = at.parameter('invertChannel').round();
      return word + 1.0 + word ~/ 4;
    }),
    '0002': _same('invertBlend'),
  });

  /// AE's Filter counts the line before its last word, Custom.
  AeEffect photoFilter() => _ae('ADBE PhotoFilterPS', {
    '0001': _number((at) {
      final word = at.parameter('photoFilterGlass').round();
      return word < PhotoGlass.values.length ? word + 1 : word + 2;
    }),
    '0002': _color('photoFilterColor'),
    '0003': _same('photoFilterDensity'),
    '0004': _flag('preserveLuminosity'),
  });

  /// AE's Level is 0…1 to a script.
  AeEffect threshold() =>
      _ae('ADBE Threshold2', {'0001': _byte('thresholdLevel')});

  /// The Master's three from its third property, each channel's from five
  /// past the last one's, for a group's two marks stand between them.
  AeEffect exposure() => _ae('ADBE Exposure2', {
    '0001': _menu('exposureChannels'),
    ..._sameOfEach(
      const ['master', 'red', 'green', 'blue'],
      const ['Exposure', 'Offset', 'GammaCorrection'],
      first: 3,
      apart: 5,
    ),
    '0022': _flag('bypassLinearLight'),
  });

  /// Its tolerances are 0…2 to a script, whole at 2, and its softness 0…1.
  AeEffect changeToColor() => _ae('ADBE Change To Color', {
    '0001': _color('changeFrom'),
    '0002': _color('changeTo'),
    '0003': _menu('changeWhat'),
    '0004': _menu('changeBy'),
    '0005': _number((at) => at.parameter('hueTolerance') / 50),
    '0006': _number((at) => at.parameter('lightnessTolerance') / 50),
    '0007': _number((at) => at.parameter('saturationTolerance') / 50),
    '0008': _share('changeSoftness'),
    '0009': _flag('viewCorrectionMatte'),
  });

  AeEffect fill() => _ae('ADBE Fill', {
    '0002': _color('fillColor'),
    '0005': _share('fillOpacity'),
  });

  AeEffect gradientRamp() => _ae('ADBE Ramp', {
    '0001': _point('rampStart'),
    '0002': _color('rampStartColor'),
    '0003': _point('rampEnd'),
    '0004': _color('rampEndColor'),
    '0005': _menu('rampShape'),
    '0006': _same('rampScatter'),
    '0007': _share('rampBlend'),
  });

  /// Its properties at 6 and 9 are the two marks of its Feather's group.
  AeEffect checkerboard() => _ae('ADBE Checkerboard', {
    ..._squares(),
    '0007': _same('patternFeatherWidth'),
    '0008': _same('patternFeatherHeight'),
    ..._laid(10),
  });

  /// Its properties at 7 and 10 are the two marks of its Feather's group.
  AeEffect grid() => _ae('ADBE Grid', {
    ..._squares(),
    '0006': _same('gridBorder'),
    '0008': _same('patternFeatherWidth'),
    '0009': _same('patternFeatherHeight'),
    '0011': _flag('gridInverted'),
    ..._laid(12),
  });

  /// Its properties at 5 and 8 are the two marks of its Feather's group, and
  /// its one slider is what its Edge says.
  AeEffect circle() => _ae('ADBE Circle', {
    '0001': _point('circleCenter'),
    '0002': _same('circleRadius'),
    '0003': _menu('circleEdge'),
    '0004': _number(
      (at) => at.parameter(
        at.parameter('circleEdge') == 1 ? 'circleEdgeRadius' : 'circleThickness',
      ),
    ),
    '0006': _same('circleFeatherOuter'),
    '0007': _same('circleFeatherInner'),
    '0009': _flag('circleInverted'),
    ..._laid(10),
  });

  /// All but a circle, laid as a circle is: After Effects has no ellipse to
  /// lay a colour beside, so one of two lengths goes as the circle between
  /// them, its edge as much of it as the ellipse's is.
  AeEffect vignette() {
    ({(double, double) half, double softness}) shape(ResolvedLayerEffect at) =>
        vignetteOn(at, wide: paper.width * 1.0, high: paper.height * 1.0);
    double radius(ResolvedLayerEffect at) => switch (shape(at).half) {
      (final wide, final high) => (wide + high) / 2,
    };
    return _ae(
      'ADBE Circle',
      {
        '0001': _point('vignetteCenter'),
        '0002': _number(radius),
        '0006': _number((at) {
          final (half: (wide, high), :softness) = shape(at);
          final narrower = math.min(wide, high);
          return narrower > 0 ? softness * radius(at) / narrower : softness;
        }),
        '0009': const AeChannel.still([1]),
        ..._laid(10),
      },
      nearer: {
        if (samples.any((at) => shape(at).half.$1 != shape(at).half.$2))
          AeNearer.ellipseAsCircle,
      },
    );
  }

  /// A strip's colours at its two ends and its middle: After Effects'
  /// Tritone, which holds those three. A strip it draws otherwise than those
  /// do is said to be nearer.
  AeEffect gradientMap() {
    const places = [1.0, 0.5, 0.0];
    ColorStrip strip(ResolvedLayerEffect at) => at.strip('mapGradient');
    return _ae(
      'ADBE Tritone',
      {
        for (final (at, place) in places.indexed)
          '000${at + 1}': _channel(
            (sample) => _aeColor(strip(sample).colorAt(place)),
          ),
        '0004': _same('mapGradientBlend'),
      },
      nearer: {
        if (!samples.every((at) => strip(at).isToldAt(places)))
          AeNearer.stripAsThreeColours,
      },
    );
  }

  AeEffect fourColorGradient() => _ae('ADBE 4ColorGradient', {
    for (var one = 1; one <= 4; one += 1) ...{
      '${2 * one - 1}'.padLeft(4, '0'): _point('fourPoint$one'),
      '${2 * one}'.padLeft(4, '0'): _color('fourColor$one'),
    },
    '0009': _same('fourBlend'),
    '0010': _same('fourJitter'),
    '0013': _same('patternOpacity'),
    '0014': _number(
      (at) => EffectOperation.of(at, 'patternBlend').inFourColors.toDouble(),
    ),
  });

  AeEffect solidComposite() => _ae('ADBE Solid Composite', {
    '0001': _same('sourceOpacity'),
    '0002': _color('solidColor'),
    '0003': _same('solidOpacity'),
    '0004': _number(
      (at) => EffectOperation.over(at, 'solidBlend').overSolid.toDouble(),
    ),
  });

  /// Its values are the app's as they are, and its clouds After Effects' own
  /// of those: no two throw alike. Ridged, which its menu has none of, is
  /// what lies far from the middle turned over.
  AeEffect fractalNoise() {
    bool isRidged(ResolvedLayerEffect at) =>
        at.parameter('fractalType').round() == CloudKind.ridged.index;
    return _ae('ADBE Fractal Noise', {
      // Basic, or Turbulent Basic.
      '0001': _number(
        (at) => at.parameter('fractalType').round() == 0 ? 1 : 4,
      ),
      '0003': _number(
        (at) => at.flag('noiseInverted') == isRidged(at) ? 0 : 1,
      ),
      '0004': _same('noiseContrast'),
      '0005': _same('noiseBrightness'),
      '0006': _menu('noiseOverflow'),
      '0008': _same('noiseRotation'),
      '0009': _flag('noiseUniformScaling'),
      '0010': _same('noiseScale'),
      '0011': _same('noiseScaleWidth'),
      '0012': _same('noiseScaleHeight'),
      '0013': _point('turbulenceOffset'),
      '0031': _flag('perspectiveOffset'),
      '0015': _same('complexity'),
      '0017': _same('subInfluence'),
      '0018': _same('subScaling'),
      '0019': _same('subRotation'),
      '0020': _point('subOffset'),
      '0023': _same('evolution'),
      '0025': _flag('cycleEvolution'),
      '0026': _same('cycle'),
      '0027': _same('randomSeed'),
      '0029': _same('patternOpacity'),
      '0030': _number(
        (at) => EffectOperation.of(at, 'patternBlend').inNoise.toDouble(),
      ),
    });
  }

  /// Its Details hold a group's four from its ninth property and the next
  /// one's from six past those, for a group's two marks stand between them;
  /// the four over them are only what its menu shows of these.
  AeEffect selectiveColor() => _ae('ADBE SelectiveColor', {
    '0001': _menu('inkMethod'),
    ..._sameOfEach(
      [for (final group in ColourGroup.values) group.name],
      const ['Cyan', 'Magenta', 'Yellow', 'Black'],
      first: 9,
      apart: 6,
    ),
  });

  /// Where the squares of a pattern stand and how wide they are.
  Map<String, AeChannel> _squares() => {
    '0001': _point('patternAnchor'),
    '0002': _menu('patternSizeFrom'),
    '0003': _point('patternCorner'),
    '0004': _same('patternWidth'),
    '0005': _same('patternHeight'),
  };

  /// A pattern's colour, its opacity and its blend, its properties from
  /// [first].
  Map<String, AeChannel> _laid(int first) => {
    '$first'.padLeft(4, '0'): _color('patternColor'),
    '${first + 1}'.padLeft(4, '0'): _same('patternOpacity'),
    '${first + 2}'.padLeft(4, '0'): _number(
      (at) => EffectOperation.of(at, 'patternBlend').inPattern.toDouble(),
    ),
  };

  /// Its two grey level softnesses are 0…1 to a script.
  AeEffect matteChoker() => _ae('ADBE Matte Choker', {
    for (final (at, stage) in const ['1', '2'].indexed) ...{
      '000${3 * at + 1}': _same('geometricSoftness$stage'),
      '000${3 * at + 2}': _same('choke$stage'),
      '000${3 * at + 3}': _share('greyLevelSoftness$stage'),
    },
    '0007': _same('iterations'),
  });

  AeEffect simpleChoker() =>
      _ae('ADBE Simple Choker', {'0002': _same('chokeMatte')});

  /// Its one level is that of the background it lifts off.
  AeEffect unmult() => _ae('ADBE Unmult', {
    '0030': _menu('unmultGround'),
    '0031': _number(
      (at) =>
          at.parameter(
            at.parameter('unmultGround') == 1 ? 'unmultWhite' : 'unmultBlack',
          ) /
          255,
    ),
    '0032': _byte('unmultSoftness'),
    '0033': _flag('unmultLifts'),
  });

  AeEffect gaussianBlur() => _ae('ADBE Box Blur2', {
    '0001': _number((at) => aeBoxRadiusOf(at.parameter('blurriness'))),
    '0002': _number((_) => aeBoxesPerGaussian.toDouble()),
    '0003': _menu('blurDimensions'),
    '0004': _repeatEdgePixels(),
  }, nearer: _edgeNearer());

  AeEffect magnify() => _ae('ADBE Magnify', {
    '0010': _menu('magnifyShape'),
    '0001': _point('magnifyCenter'),
    '0003': _same('magnification'),
    '0011': _menu('magnifyLink'),
    '0002': _same('magnifySize'),
    '0004': _same('magnifyFeather'),
    '0005': _same('magnifyOpacity'),
    '0012': _number(
      (at) => EffectOperation.of(at, 'magnifyBlend').inFourColors.toDouble(),
    ),
  });

  AeEffect offset() => _ae('ADBE Offset', {
    '0001': _point('shiftCenterTo'),
    '0002': _share('offsetBlend'),
  });

  AeEffect polarCoordinates() => _ae('ADBE Polar Coordinates', {
    '0001': _share('polarInterpolation'),
    '0002': _menu('polarConversion'),
  });

  AeEffect ripple(ProjectFrameRate rate) => _ae('ADBE Ripple', {
    '0001': _same('rippleRadius'),
    '0002': _point('rippleCenter'),
    '0003': _menu('rippleConversion'),
    '0004': _run('rippleSpeed', rate),
    '0005': _same('rippleWidth'),
    '0006': _same('rippleHeight'),
    '0007': _run('ripplePhase', rate),
  });

  /// After Effects' menu of its pins holds two lines that are none.
  /// Its values are the app's as they are, its noise After Effects' own. A pin
  /// holds the whole of a move, as its locked ones do; it has none of the
  /// middle.
  AeEffect turbulentDisplace() => _ae('ADBE Turbulent Displace', {
    // Its smoother three stand between these, and a rule on either side.
    '0001': _number((at) {
      final kind = at.parameter('displacement').round();
      return kind < 3 ? kind + 1 : kind + 6;
    }),
    '0002': _same('displaceAmount'),
    '0003': _same('displaceSize'),
    '0004': _point('turbulenceOffset'),
    '0005': _same('complexity'),
    '0006': _same('evolution'),
    '0008': _flag('cycleEvolution'),
    '0009': _same('cycle'),
    '0010': _same('randomSeed'),
    '0012': _number(
      (at) => switch (Pinning.values[at.parameter('displacePinning').round()]) {
        Pinning.none || Pinning.center => 1,
        Pinning.allEdges => 11,
        Pinning.horizontalEdges => 12,
        Pinning.verticalEdges => 13,
        Pinning.leftEdge => 14,
        Pinning.rightEdge => 15,
        Pinning.topEdge => 16,
        Pinning.bottomEdge => 17,
      },
    ),
  });

  /// Its values are the app's as they are, its noise After Effects' own.
  AeEffect roughenEdges() => _ae('ADBE Roughen Edges', {
    '0001': _menu('edgeType'),
    '0010': _color('edgeColor'),
    '0002': _same('edgeBorder'),
    '0003': _same('edgeSharpness'),
    '0004': _same('fractalInfluence'),
    '0005': _same('edgeScale'),
    '0006': _same('edgeStretch'),
    '0007': _point('turbulenceOffset'),
    '0008': _same('complexity'),
    '0009': _same('evolution'),
    '0012': _flag('cycleEvolution'),
    '0013': _same('cycle'),
    '0014': _same('randomSeed'),
  });

  AeEffect waveWarp(ProjectFrameRate rate) => _ae('ADBE Wave Warp', {
    '0001': _menu('waveType'),
    '0002': _same('waveHeight'),
    '0003': _same('waveWidth'),
    '0004': _same('waveDirection'),
    '0005': _run('waveSpeed', rate),
    '0006': _number((at) {
      final pins = at.parameter('wavePinning').round();
      return pins < 3 ? pins + 1 : pins + (pins < 7 ? 2 : 3);
    }),
    '0007': _run('wavePhase', rate),
  });

  AeEffect fastBoxBlur() => _ae('ADBE Box Blur2', {
    '0001': _same('blurRadius'),
    '0002': _same('iterations'),
    '0003': _menu('blurDimensions'),
    '0004': _repeatEdgePixels(),
  }, nearer: _edgeNearer());

  AeEffect channelBlur() => _ae('ADBE Channel Blur', {
    '0001': _same('redBlurriness'),
    '0002': _same('greenBlurriness'),
    '0003': _same('blueBlurriness'),
    '0004': _same('alphaBlurriness'),
    '0005': _repeatEdgePixels(),
    '0006': _menu('blurDimensions'),
  }, nearer: _edgeNearer());

  AeEffect unsharpMask() => _ae('ADBE Unsharp Mask2', {
    '0001': _same('unsharpAmount'),
    '0002': _same('unsharpRadius'),
    '0003': _byte('unsharpThreshold'),
  });

  AeEffect gradientWipe() => _ae('ADBE Gradient Wipe', {
    '0001': _share('wipeCompletion'),
    '0002': _share('wipeSoftness'),
    '0005': _flag('invertGradient'),
  });

  AeEffect findEdges() => _ae('ADBE Find Edges', {
    '0001': _flag('invertEdges'),
    '0002': _share('edgesBlend'),
  });

  AeEffect directionalBlur() => _ae('ADBE Motion Blur', {
    '0001': _same('direction'),
    '0002': _number(
      (at) => at.parameter('blurLength') * aeBlurLengthPerBlurLength,
    ),
  }, nearer: _edgeAsBlack());

  AeEffect radialBlur() => _ae('ADBE Radial Blur', {
    '0001': _same('amount'),
    '0002': _point('center'),
    '0003': _menu('type'),
    // The app's Best is AE's High, its second word; Draft its Low.
    '0004': _number((at) => at.parameter('antialiasing').round() == 0 ? 2 : 1),
  }, nearer: _edgeAsBlack());

  AeEffect cameraLensBlur() => _ae('ADBE Camera Lens Blur', {
    '0001': _same('blurRadius'),
    '0003': _menu('irisShape'),
    '0004': _same('irisRoundness'),
    '0005': _same('irisAspectRatio'),
    '0006': _same('irisRotation'),
    '0007': _same('irisDiffractionFringe'),
    '0011': _menu('blurMapChannel'),
    '0013': _byte('blurFocalDistance'),
    '0014': _flag('invertBlurMap'),
    '0017': _same('highlightGain'),
    '0018': _byte('highlightThreshold'),
    '0019': _same('highlightSaturation'),
    '0021': _repeatEdgePixels(),
    '0022': _flag('useLinearWorkingSpace'),
  }, nearer: {
    ..._edgeNearer(),
    if (samples.any(
      (at) =>
          at.parameter('irisSoftness') != 0 ||
          at.parameter('irisAberration') != 0 ||
          at.parameter('highlightPreserve') != 0,
    ))
      AeNearer.lensAsHardAndWhite,
  });

  AeEffect dropShadow() => _ae('ADBE Drop Shadow', {
    '0001': _color('shadowColor'),
    '0002': _number((at) => at.parameter('shadowOpacity') * 2.55),
    '0003': _same('shadowDirection'),
    '0004': _same('shadowDistance'),
    '0005': _same('shadowSoftness'),
    '0006': _flag('shadowOnly'),
  });

  /// Its opacity and its Color Influence are 0…1 to a script. The layer is
  /// resized, so that no shadow ends with it, as none does here.
  AeEffect radialShadow() => _ae('ADBE Radial Shadow', {
    '0001': _color('shadowColor'),
    '0002': _share('shadowOpacity'),
    '0003': _point('lightSource'),
    '0004': _same('projectionDistance'),
    '0005': _same('shadowSoftness'),
    '0006': _menu('shadowRender'),
    '0007': _share('colorInfluence'),
    '0008': _flag('shadowOnly'),
    '0009': const AeChannel.still([1]),
  });

  AeEffect glow() => _ae('ADBE Glo2', {
    '0001': _menu('glowBasedOn'),
    '0002': _number((at) => at.parameter('glowThreshold') * 2.55),
    '0003': _same('glowRadius'),
    '0004': _same('glowIntensity'),
    '0005': _menu('compositeOriginal'),
    '0006': _number(
      (at) => EffectOperation.of(at, 'glowOperation').inGlow.toDouble(),
    ),
    '0007': _menu('glowColors'),
    '0008': _menu('colorLooping'),
    '0009': _same('colorLoops'),
    '0010': _same('colorPhase'),
    '0011': _number((at) => at.parameter('glowMidpoint') / 100),
    '0012': _color('glowColorA'),
    '0013': _color('glowColorB'),
    '0014': _menu('glowDimensions'),
  });

  AeEffect linearColorKey() => _ae(
    'ADBE Linear Color Key2',
    {
      '0003': _color('keyColor'),
      '0005': _number((at) => at.parameter('tolerance') / 2.55),
      '0006': const AeChannel.still([0]),
      '0007': _menu('keyOperation'),
    },
  );
}
