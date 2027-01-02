import 'dart:collection' show SplayTreeSet;
import 'dart:math' as math;

import '../../core/collection_equality.dart';
import '../../core/neighbour_pairs.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_id.dart';
import '../../models/mask_outline.dart' show MaskMode;
import '../../models/project_frame_rate.dart';

/// After Effects as the AE Script tab hands it over (ae-script-export): a
/// project of comps, each a stack of layers, written as ONE ExtendScript
/// the user runs in After Effects (File › Scripts › Run Script File…)
/// beside the cels it names.
///
/// 🗣️ae-script-export-Q1 (유저 2026-10-15): 「카메라같은건 애초에 업계에서
/// 카메라용 컴포지션(카메라 해상도 크기의 컴포지션,그안에 소재 컴포지션있음),
/// 그리고 소재 컴포지션(캔버스 사이즈의 컴포지션. 여기에 원본 그림이 들어감)」
/// — what goes in which comp is the plan's (`aeCompsOf`); this is how a
/// comp is SAID to After Effects.
///
/// ⛔Nothing here reads the app's model beyond the blend a layer wears and
/// the mode of a mask, whose words are AE's: the values are already AE's —
/// percents, degrees, pixels of the comp.
class AeScript {
  const AeScript({required this.name, required this.rate, required this.comps});

  /// The project bin everything the script makes goes into.
  final String name;

  final ProjectFrameRate rate;

  /// Every comp, in the order the script makes them: a comp a layer shows
  /// comes before the comp that layer stands in.
  final List<AeComp> comps;
}

/// One comp: a stack of layers, BOTTOM-UP, over [frames] frames.
class AeComp {
  const AeComp({
    required this.name,
    required this.width,
    required this.height,
    required this.frames,
    required this.layers,
    this.mattes = const [],
    this.maps = const {},
    this.tucked = false,
    this.leftOut = const [],
  });

  final String name;
  final int width;
  final int height;
  final int frames;

  /// Bottom-up, as the app stacks its rows — the script adds each on top of
  /// the ones before it.
  final List<AeLayer> layers;

  /// The [layers] shown through another of them, After Effects' own track
  /// matte (fx-masks-and-mattes-Q1, 유저 2026-12: the app's two are After
  /// Effects' two).
  final List<AeMatte> mattes;

  /// The layers of [layers] its effects read a row of the cut in, by that
  /// row ([AeEffect.reads]).
  final Map<LayerId, AeLayer> maps;

  /// Whether the comp goes into the bin's sub-bin of parts — a row's cels,
  /// a folder's picture — rather than beside the cut comps.
  final bool tucked;

  /// What the rows laid here — or, an adjustment row of nothing else, laid
  /// nowhere — wear that After Effects is not handed, by the row: said when
  /// the export ends (🗣️I-117-Q2).
  final List<({String row, AeLeftOut what})> leftOut;
}

/// What a row wears that After Effects is not handed (🗣️I-117-Q2) — where
/// [AeNearer] is what it is handed as the nearest it has.
enum AeLeftOut {
  /// An effect, switched on, it has no kin of: not carried (Q2).
  effect,

  /// Its clip to the layer below (I-92), to a row the comp it is laid in
  /// has no layer of: the layer is laid whole.
  clipping,

  /// Its track matte, whose row the comp it is laid in has no layer of: the
  /// layer is laid whole.
  matte,

  /// That it passes through what blends in it, a folder at less than its
  /// whole strength: a comp's layers blend within the comp, and After Effects
  /// has no layer that is mixed with what lies below it.
  passing,
}

/// Layer [layer] shown through [by], a layer of the same comp: by its alpha
/// or by how bright it is, or through what either leaves.
typedef AeMatte = ({AeLayer layer, AeLayer by, bool luminance, bool inverted});

/// What a layer shows: a picture file, another comp, a sound — or nothing, a
/// null layer that only carries the layers parented to it.
sealed class AeLayerSource {
  const AeLayerSource();
}

/// A picture beside the script, at [path] relative to it, shown from
/// [frame] for [length] frames — a cel of a row's cel comp, one frame; a
/// guide drawn once for the cut, all of it.
final class AeStill extends AeLayerSource {
  const AeStill({required this.path, required this.frame, this.length = 1});

  final String path;
  final int frame;
  final int length;
}

/// Another comp of the script, shown whole over this one — or, with
/// [AeLayer.timeRemap], a frame of it at a time.
final class AeCompSource extends AeLayerSource {
  const AeCompSource(this.comp);

  final AeComp comp;
}

/// A null layer: no picture — the transform it lends the layers parented
/// to it (a folder that composites nothing of its own).
final class AeNullSource extends AeLayerSource {
  const AeNullSource();
}

/// A sound beside the script, at [path] relative to it, heard from the
/// comp's start — the cut's own, as the app plays it.
///
/// 🗣️ae-script-export-Q4 (유저 2026-10-16): 「넣는다 — 앱이 놓은 그대로
/// WAV 로」.
final class AeSound extends AeLayerSource {
  const AeSound(this.path);

  final String path;
}

/// An adjustment layer: no picture — its [AeLayer.effects] work on every
/// layer under it, its opacity their mix (an adjustment row).
final class AeAdjustmentSource extends AeLayerSource {
  const AeAdjustmentSource();
}

/// One layer of a comp.
class AeLayer {
  const AeLayer({
    required this.name,
    required this.source,
    this.transform,
    this.blend = LayerBlendMode.normal,
    this.enabled = true,
    this.parent,
    this.timeRemap = const [],
    this.guide = false,
    this.stencils = false,
    this.masks = const [],
    this.effects = const [],
  });

  final String name;
  final AeLayerSource source;

  /// Whether it shows nothing of itself and cuts all that is under it in
  /// its comp by its alpha — After Effects' Stencil Alpha, in place of a
  /// [blend]: a clipping group cut by its base (I-92).
  final bool stencils;

  /// After Effects' masks on it, first laid first: they cut what it shows
  /// before its [effects].
  final List<AeMask> masks;

  /// After Effects' effects on it, first applied first.
  final List<AeEffect> effects;

  /// Whether it is After Effects' guide layer: seen in the comp's window,
  /// never in a render — 🗣️ae-script-export-Q3 (유저 2026-10-16) 「AE 가이드
  /// 레이어로 따로」, for the camera's path and the directions.
  final bool guide;

  /// Null leaves After Effects' own: the picture centred in the comp.
  final AeTransform? transform;

  final LayerBlendMode blend;
  final bool enabled;

  /// The layer of the same comp whose transform this one's is under — a
  /// folder's null. Its values are in that layer's space.
  final AeLayer? parent;

  /// Which frame of an [AeCompSource] shows from each frame on, a HOLD key
  /// each — the frames where it changes. Empty plays the comp as it runs.
  final List<({int frame, int source})> timeRemap;

  AeLayer copyWith({
    AeTransform? transform,
    LayerBlendMode? blend,
    bool? enabled,
    bool? guide,
  }) => AeLayer(
    name: name,
    source: source,
    transform: transform ?? this.transform,
    blend: blend ?? this.blend,
    enabled: enabled ?? this.enabled,
    parent: parent,
    timeRemap: timeRemap,
    guide: guide ?? this.guide,
    stencils: stencils,
    masks: masks,
    effects: effects,
  );
}

/// A layer's transform, After Effects' five, each over the comp's frames.
/// [scale] and [opacity] are percents, [rotation] degrees clockwise.
class AeTransform {
  const AeTransform({
    required this.anchor,
    required this.position,
    required this.scale,
    required this.rotation,
    required this.opacity,
  });

  final AeChannel anchor;
  final AeChannel position;
  final AeChannel scale;
  final AeChannel rotation;
  final AeChannel opacity;

  AeTransform copyWith({AeChannel? opacity}) => AeTransform(
    anchor: anchor,
    position: position,
    scale: scale,
    rotation: rotation,
    opacity: opacity ?? this.opacity,
  );
}

/// One of After Effects' effects on a layer, by its [matchName]: its
/// properties' values over the comp, each by its own match name, and its
/// [opacity] — the effect's mix with what it was handed (Compositing
/// Options › Effect Opacity), a percent; null leaves it whole.
class AeEffect {
  const AeEffect({
    required this.matchName,
    required this.values,
    this.reads,
    this.isToldByIt = false,
    this.opacity,
    this.enabled = true,
    this.nearer = const {},
  });

  final String matchName;
  final Map<String, AeChannel> values;

  /// The row of the cut it reads, by the one property of it that takes a
  /// layer ([AeComp.maps]) — and whether that row is what tells it all it
  /// makes: it is laid switched off then where its comp has no such layer,
  /// for After Effects would have it read the layer it is on.
  final LayerId? reads;
  final bool isToldByIt;

  final AeChannel? opacity;
  final bool enabled;

  /// What of the app's effect After Effects has no kin of and takes as the
  /// nearest it has ([AeNearer]).
  final Set<AeNearer> nearer;
}

/// One of After Effects' masks on a layer, its values over the comp in the
/// layer's own pixels and percents.
class AeMask {
  const AeMask({
    required this.mode,
    required this.inverted,
    required this.path,
    required this.feather,
    required this.opacity,
    required this.expansion,
    this.nearer = const {},
  });

  /// How it joins the masks before it — null for After Effects' None: one
  /// that cuts nothing.
  final MaskMode? mode;

  final bool inverted;

  /// Its corners, the last joined to the first, six numbers each: where it
  /// is, then its handle in and its handle out, from there.
  final AeChannel path;

  final AeChannel feather;
  final AeChannel opacity;
  final AeChannel expansion;

  /// [AeEffect.nearer]'s twin.
  final Set<AeNearer> nearer;
}

/// What of an app's effect After Effects has no kin of and takes as the
/// nearest it has — said when the export ends, by the layer that wears it
/// (🗣️I-117-Q2, `aeLeftOutOf`).
enum AeNearer {
  /// A blur's Border Type Reflect or Wrap Around, as its Repeat Edge Pixels
  /// on (🗣️I-226-Q4 A).
  edgeAsRepeated,

  /// A directional or a radial blur's Border Type but Black, as Black:
  /// After Effects' Directional and Radial Blur read nothing past the
  /// layer (🗣️I-226-Q4 A).
  edgeAsBlack,

  /// A mask whose Mode or Inverted changes along the comp, as what they are
  /// where it opens: After Effects keys neither.
  maskHeldAsItOpens,

  /// A Vignette's ellipse of two lengths, as the circle between them: After
  /// Effects' Circle has one.
  ellipseAsCircle,

  /// A Gradient Map's colours, as the three After Effects' Tritone holds.
  stripAsThreeColours,

  /// A Camera Lens Blur's Edge Softness, Chromatic Aberration or Preserve
  /// Highlight Color, left out: After Effects' has none of the three.
  lensAsHardAndWhite,
}

/// One property's value over a comp: the one value it holds, or its value
/// at every frame.
///
/// ⛔A value a frame, not keys: how a value becomes keys is After Effects'
/// question ([writeAeScript]) — which property can be thinned, which must
/// be keyed at every frame.
class AeChannel {
  const AeChannel.still(List<double> this.value) : frames = null;

  /// [at] at each of [count] frames — one value when it never changes.
  factory AeChannel.sampled(int count, List<double> Function(int frame) at) {
    final frames = [for (var frame = 0; frame < count; frame += 1) at(frame)];
    final first = frames.first;
    return frames.every((value) => _sameValue(value, first))
        ? AeChannel.still(first)
        : AeChannel._frames(frames);
  }

  const AeChannel._frames(List<List<double>> this.frames) : value = null;

  final List<double>? value;
  final List<List<double>>? frames;
}

bool _sameValue(List<double> a, List<double> b) => listEquals(a, b);

/// AE-friendly number text: integers bare, fractions trimmed to at most
/// four decimals without trailing zeros.
String formatAeNumber(double value) {
  if (value == value.roundToDouble()) {
    return value.round().toString();
  }
  var text = value.toStringAsFixed(4);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  if (text.endsWith('.')) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}

/// After Effects' name for [blend] (`BlendingMode.…`). A folder's 통과 has
/// none: a folder that passes its rows through is no layer of its own.
///
/// 🔬The adds and the dodges are named by what they draw, not by what they
/// are called (관제 2026-12-22, After Effects 2027 beside the app, within 5
/// of 255 where the picture is half there): the app's add is its Linear
/// Dodge, a glow's add its Add, a glow's dodge its Classic Color Dodge.
/// ↩️The add was written as Add, 43 off where half there, and the two glows
/// as the plain ones, said to be the nearest it had.
String aeBlendingModeOf(LayerBlendMode blend) => switch (blend) {
  LayerBlendMode.passThrough || LayerBlendMode.normal => 'NORMAL',
  LayerBlendMode.darken => 'DARKEN',
  LayerBlendMode.multiply => 'MULTIPLY',
  LayerBlendMode.colorBurn => 'COLOR_BURN',
  LayerBlendMode.linearBurn => 'LINEAR_BURN',
  LayerBlendMode.subtract => 'SUBTRACT',
  LayerBlendMode.lighten => 'LIGHTEN',
  LayerBlendMode.screen => 'SCREEN',
  LayerBlendMode.colorDodge => 'COLOR_DODGE',
  LayerBlendMode.add => 'LINEAR_DODGE',
  LayerBlendMode.overlay => 'OVERLAY',
  LayerBlendMode.softLight => 'SOFT_LIGHT',
  LayerBlendMode.hardLight => 'HARD_LIGHT',
  LayerBlendMode.difference => 'DIFFERENCE',
  LayerBlendMode.vividLight => 'VIVID_LIGHT',
  LayerBlendMode.linearLight => 'LINEAR_LIGHT',
  LayerBlendMode.pinLight => 'PIN_LIGHT',
  LayerBlendMode.hardMix => 'HARD_MIX',
  LayerBlendMode.exclusion => 'EXCLUSION',
  LayerBlendMode.darkerColor => 'DARKER_COLOR',
  LayerBlendMode.lighterColor => 'LIGHTER_COLOR',
  LayerBlendMode.divide => 'DIVIDE',
  LayerBlendMode.hue => 'HUE',
  LayerBlendMode.saturation => 'SATURATION',
  LayerBlendMode.chroma => 'COLOR',
  LayerBlendMode.luminosity => 'LUMINOSITY',
  LayerBlendMode.glowDodge => 'CLASSIC_COLOR_DODGE',
  LayerBlendMode.glowAdd => 'ADD',
};

/// [script] as ExtendScript.
///
/// 🔬What After Effects 2025 does with a script, measured on it (`-noui -r`,
/// 2026-10-30) — each a rule below:
/// - a property object is fetched again for every call ([_helpers]' `tf`):
///   one held across a change of its layer's properties crashed AE;
/// - Time Remap's two keys are overwritten and the rest removed, never all
///   removed first: keying a Time Remap left with no key crashed AE;
/// - a comp shown through Time Remap keeps its own frame rate when nested:
///   left to follow its holder, AE drew the cel comps' frames wrong — held
///   ones mixed, the same keys giving the same wrong frames every render —
///   where image-sequence footage under the same keys was right; with the
///   rate kept, every frame was the one keyed. AE then reads a value as the
///   frame at or just under it (0.9999 → 1, 1.6 → 1), so a value is the
///   cel's own frame;
/// - no spatial tangent is set (a two-value tangent crashed AE): a spatial
///   value is keyed at EVERY frame instead, so the path between keys is
///   only ever the path between two frames, and Position is keyed as its
///   two dimensions apart, which are not spatial and so thin as the others.
///
/// ASCII alone: a script without a byte-order mark is read in the system's
/// code page, so every other character is written escaped.
String writeAeScript(AeScript script) =>
    _AeScriptWriter(script).write();

class _AeScriptWriter {
  _AeScriptWriter(this.script);

  final AeScript script;
  final StringBuffer _out = StringBuffer();
  final Map<String, String> _footage = {};
  final Map<AeComp, String> _comps = Map.identity();

  String write() {
    final rate = script.rate;
    _out
      ..writeln('// Anicel -> After Effects. Run it in After Effects')
      ..writeln('// (File > Scripts > Run Script File...) with the cels it')
      ..writeln('// names beside it.')
      ..writeln('(function () {')
      ..writeln('  var RATE_N = ${rate.numerator};')
      ..writeln('  var RATE_D = ${rate.denominator};')
      ..writeln(_helpers)
      ..writeln('  app.beginUndoGroup(${_string(script.name)});')
      ..writeln(
        '  var bin = app.project.items.addFolder(${_string(script.name)});',
      )
      ..writeln('  var parts = app.project.items.addFolder("parts");')
      ..writeln('  parts.parentFolder = bin;')
      ..writeln('  var S = [];')
      ..writeln('  var C = [];')
      ..writeln('  var L = [];');
    for (final comp in script.comps) {
      _writeComp(comp);
    }
    _out
      ..writeln('  app.endUndoGroup();')
      ..writeln('}());');
    return _out.toString();
  }

  void _writeComp(AeComp comp) {
    final id = 'C[${_comps.length}]';
    _comps[comp] = id;
    _out.writeln(
      '  $id = comp(${_string(comp.name)}, ${comp.width}, ${comp.height}, '
      '${comp.frames}, ${comp.tucked ? 'parts' : 'bin'});',
    );
    final layers = <AeLayer, String>{};
    for (final layer in comp.layers) {
      final layerId = 'L[${layers.length}]';
      layers[layer] = layerId;
      _writeLayer(id, layer, layers);
    }
    // Once every layer is made: a matte may stand over what it cuts.
    for (final (:layer, :by, :luminance, :inverted) in comp.mattes) {
      final type = '${luminance ? 'LUMA' : 'ALPHA'}'
          '${inverted ? '_INVERTED' : ''}';
      _out.writeln(
        '  matte(${layers[layer]}, ${layers[by]}, TrackMatteType.$type);',
      );
    }
    for (final layer in comp.layers) {
      for (final (index, effect) in layer.effects.indexed) {
        final id = layers[layer]!;
        if (layers[comp.maps[effect.reads]] case final map?) {
          _out.writeln('  read($id, ${index + 1}, $map);');
        } else if (effect.isToldByIt) {
          final off = _pathText(['ADBE Effect Parade', index + 1]);
          _out.writeln('  prop($id, $off).enabled = false;');
        }
      }
    }
    // The nulls on top, in the order they stand, as AE hands them over.
    final nulls = [
      for (final layer in comp.layers)
        if (layer.source is AeNullSource) layer,
    ];
    for (final layer in nulls.reversed) {
      _out.writeln('  ${layers[layer]}.moveToBeginning();');
    }
    _out.writeln('  L = [];');
  }

  /// [layer], made in the comp [compId] names under the name [layers]
  /// gave it.
  void _writeLayer(String compId, AeLayer layer, Map<AeLayer, String> layers) {
    final id = layers[layer]!;
    switch (layer.source) {
      case AeStill(:final path, :final frame, :final length):
        _out.writeln(
          '  $id = still($compId, ${_footageOf(path)}, $frame, $length);',
        );
      case AeCompSource(comp: final source):
        _out.writeln('  $id = $compId.layers.add(${_comps[source]});');
      case AeNullSource():
        _out.writeln('  $id = $compId.layers.addNull($compId.duration);');
      case AeSound(:final path):
        _out.writeln('  $id = $compId.layers.add(${_footageOf(path)});');
      case AeAdjustmentSource():
        _out.writeln('  $id = adjustment($compId);');
    }
    _out.writeln('  $id.name = ${_string(layer.name)};');
    if (layer.timeRemap.isNotEmpty) {
      final frames = [for (final hold in layer.timeRemap) hold.frame];
      final sources = [for (final hold in layer.timeRemap) hold.source];
      _out.writeln('  remap($id, [${frames.join(', ')}], '
          '[${sources.join(', ')}]);');
    }
    final parent = layer.parent;
    if (parent != null) {
      _out.writeln('  parent($id, ${layers[parent]});');
    }
    final transform = layer.transform;
    if (transform != null) {
      _writeTransform(id, transform);
    }
    for (final (index, mask) in layer.masks.indexed) {
      _writeMask(id, index + 1, mask);
    }
    for (final (index, effect) in layer.effects.indexed) {
      _writeEffect(id, index + 1, effect);
    }
    if (layer.stencils) {
      _out.writeln('  $id.blendingMode = BlendingMode.STENCIL_ALPHA;');
    } else if (layer.blend != LayerBlendMode.normal &&
        layer.blend != LayerBlendMode.passThrough) {
      _out.writeln(
        '  $id.blendingMode = BlendingMode.${aeBlendingModeOf(layer.blend)};',
      );
    }
    if (!layer.enabled) {
      _out.writeln('  $id.enabled = false;');
    }
    if (layer.guide) {
      _out.writeln('  $id.guideLayer = true;');
    }
  }

  String _footageOf(String path) => _footage.putIfAbsent(path, () {
    final id = 'S[${_footage.length}]';
    _out.writeln('  $id = footage(${_string(path)});');
    return id;
  });

  void _writeTransform(String id, AeTransform transform) {
    // Every one is written, its default too: a value is in its parent's
    // space, and AE moved it when the parent was set.
    _channel(id, _transformAt('ADBE Anchor Point'), transform.anchor,
        everyFrame: true);
    final position = transform.position;
    if (position.frames case final frames?) {
      _out.writeln('  split($id);');
      _channel(
        id,
        _transformAt('ADBE Position_0'),
        AeChannel._frames([for (final value in frames) [value[0]]]),
      );
      _channel(
        id,
        _transformAt('ADBE Position_1'),
        AeChannel._frames([for (final value in frames) [value[1]]]),
      );
    } else {
      _channel(id, _transformAt('ADBE Position'), position);
    }
    _channel(id, _transformAt('ADBE Scale'), transform.scale);
    _channel(id, _transformAt('ADBE Rotate Z'), transform.rotation);
    _channel(id, _transformAt('ADBE Opacity'), transform.opacity);
  }

  /// [mask], the [index]th on layer [id] (from 1).
  void _writeMask(String id, int index, AeMask mask) {
    final mode = switch (mask.mode) {
      null => 'NONE',
      MaskMode.add => 'ADD',
      MaskMode.subtract => 'SUBTRACT',
      MaskMode.intersect => 'INTERSECT',
    };
    _out.writeln('  mask($id, MaskMode.$mode, ${mask.inverted});');
    void laid(
      String name,
      AeChannel channel, [
      String Function(List<double> value) said = _value,
    ]) => _channel(id, ['ADBE Mask Parade', index, name], channel, said: said);
    laid('ADBE Mask Shape', mask.path, (corners) => 'outline(${_value(corners)})');
    laid(
      'ADBE Mask Feather',
      mask.feather,
      // Across and down, which the app's one is.
      (feather) => _value([...feather, ...feather]),
    );
    laid('ADBE Mask Opacity', mask.opacity);
    laid('ADBE Mask Offset', mask.expansion);
  }

  /// [effect], the [index]th on layer [id] (from 1).
  void _writeEffect(String id, int index, AeEffect effect) {
    _out.writeln('  fx($id, ${_string(effect.matchName)});');
    for (final MapEntry(key: name, value: channel) in effect.values.entries) {
      _channel(id, ['ADBE Effect Parade', index, name], channel);
    }
    if (effect.opacity case final opacity?) {
      _channel(id, [
        'ADBE Effect Parade',
        index,
        'ADBE Effect Built In Params',
        'ADBE Effect Mask Opacity',
      ], opacity);
    }
    if (!effect.enabled) {
      _out.writeln(
        '  prop($id, ${_pathText(['ADBE Effect Parade', index])})'
        '.enabled = false;',
      );
    }
  }

  static List<Object> _transformAt(String name) => [
    'ADBE Transform Group',
    name,
  ];

  /// [channel] onto the property at [path] under layer [id] — match names,
  /// or an effect's place among the layer's: its one value, or keys — at
  /// every frame for a spatial property ([everyFrame]), else only where the
  /// linear keys would not give a frame its own value ([_keyedFrames]).
  /// [said] writes a value as the property takes it.
  void _channel(
    String id,
    List<Object> path,
    AeChannel channel, {
    bool everyFrame = false,
    String Function(List<double> value) said = _value,
  }) {
    final at = _pathText(path);
    if (channel.value case final value?) {
      _out.writeln('  hold($id, $at, ${said(value)});');
      return;
    }
    final frames = channel.frames!;
    final kept = everyFrame
        ? [for (var frame = 0; frame < frames.length; frame += 1) frame]
        : _keyedFrames(frames);
    _out.writeln(
      '  keys($id, $at, [${kept.join(', ')}], '
      '[${[for (final frame in kept) said(frames[frame])].join(', ')}]);',
    );
  }

  static String _pathText(List<Object> path) => '[${[
    for (final step in path)
      if (step is String) _string(step) else '$step',
  ].join(', ')}]';

  static String _value(List<double> value) => value.length == 1
      ? formatAeNumber(value.single)
      : '[${value.map(formatAeNumber).join(', ')}]';
}

/// How far from a frame's value the line between two linear keys may pass
/// it, in the property's own unit — a percent, a degree, a pixel, a colour
/// that runs to 1. No one sees it: a thousandth of a percent is a hundredth
/// of a pixel at the edge of a 2000px picture, of a colour a quarter of an
/// 8-bit level.
///
/// ↩️1e-9, asked of three frames in a row: a straight zoom an older build
/// saved — its picture's size keyed, where a camera is its frame's — plays
/// to 3e-4 of a percent as it did, and left with a key on every frame
/// (card `a-straight-zoom-leaves-for-after-effects-with-a-key-on-every-frame`,
/// 2026-12-24).
const double _besideItsLine = 1e-3;

/// The frames of [frames] that need a key for linear keys to give every
/// frame its value: the ends, both sides of where a path comes to other
/// corners — no line goes between the two — and between two that do, the
/// one farthest from their line, as long as that is off it by more than
/// [_besideItsLine].
///
/// Asked of the line between the keys, not of a frame and the two beside
/// it: a slow curve bends by nothing at any one frame, and is far off its
/// line at the middle.
List<int> _keyedFrames(List<List<double>> frames) {
  final keyed = SplayTreeSet<int>.of([
    0,
    for (var frame = 1; frame < frames.length; frame += 1)
      if (frames[frame].length != frames[frame - 1].length) ...[
        frame - 1,
        frame,
      ],
    frames.length - 1,
  ]);
  final open = neighbourPairs(keyed.toList()).toList();
  while (open.isNotEmpty) {
    final (from, to) = open.removeLast();
    var farthest = _besideItsLine;
    int? bends;
    for (var frame = from + 1; frame < to; frame += 1) {
      final off = _offTheLine(frames, from: from, to: to, at: frame);
      if (off > farthest) {
        farthest = off;
        bends = frame;
      }
    }
    if (bends != null) {
      keyed.add(bends);
      open
        ..add((from, bends))
        ..add((bends, to));
    }
  }
  return keyed.toList();
}

/// How far the value [at] a frame is from the line between those of [from]
/// and [to], on the number it is the farthest on.
double _offTheLine(
  List<List<double>> frames, {
  required int from,
  required int to,
  required int at,
}) {
  final start = frames[from];
  final value = frames[at];
  final end = frames[to];
  final share = (at - from) / (to - from);
  var farthest = 0.0;
  for (var i = 0; i < value.length; i += 1) {
    final onTheLine = start[i] + (end[i] - start[i]) * share;
    farthest = math.max(farthest, (value[i] - onTheLine).abs());
  }
  return farthest;
}

/// [text] as a script string literal, ASCII alone ([writeAeScript]).
String _string(String text) {
  final out = StringBuffer('"');
  for (final unit in text.codeUnits) {
    switch (unit) {
      case 0x22:
        out.write(r'\"');
      case 0x5c:
        out.write(r'\\');
      case 0x0a:
        out.write(r'\n');
      case 0x0d:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      default:
        if (unit < 0x20 || unit > 0x7e) {
          out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
        } else {
          out.writeCharCode(unit);
        }
    }
  }
  out.write('"');
  return out.toString();
}

/// The functions every script calls — the rules [writeAeScript] names.
///
/// `fit`: a value past what After Effects' property takes is its end —
/// After Effects throws for it, and the script stops there (measured in
/// After Effects 2025, 2026-10-30: Brightness ±150, Effect Opacity 0…100).
/// The nearest it has is its end (ae-script-export-Q5).
const String _helpers = r'''
  function t(frame) { return frame * RATE_D / RATE_N; }
  var here = new File($.fileName).parent;
  function comp(name, width, height, frames, into) {
    var made = app.project.items.addComp(name, width, height, 1, t(frames),
      RATE_N / RATE_D);
    made.parentFolder = into;
    return made;
  }
  function footage(path) {
    var options = new ImportOptions(new File(here.fsName + "/" + path));
    options.sequence = false;
    var item = app.project.importFile(options);
    item.parentFolder = parts;
    return item;
  }
  function still(into, item, frame, length) {
    var layer = into.layers.add(item);
    layer.inPoint = t(frame);
    layer.outPoint = t(frame + length);
    return layer;
  }
  function prop(layer, path) {
    var at = layer;
    for (var i = 0; i < path.length; i += 1) { at = at.property(path[i]); }
    return at;
  }
  function fit(at, value) {
    if (typeof value !== "number") { return value; }
    if (at.hasMin && value < at.minValue) { return at.minValue; }
    if (at.hasMax && value > at.maxValue) { return at.maxValue; }
    return value;
  }
  function hold(layer, path, value) {
    prop(layer, path).setValue(fit(prop(layer, path), value));
  }
  function keys(layer, path, frames, values) {
    var times = [];
    var fitted = [];
    var i;
    for (i = 0; i < frames.length; i += 1) {
      times.push(t(frames[i]));
      fitted.push(fit(prop(layer, path), values[i]));
    }
    prop(layer, path).setValuesAtTimes(times, fitted);
    for (i = 1; i <= prop(layer, path).numKeys; i += 1) {
      if (prop(layer, path).isInterpolationTypeValid(
          KeyframeInterpolationType.LINEAR)) {
        prop(layer, path).setInterpolationTypeAtKey(i,
          KeyframeInterpolationType.LINEAR, KeyframeInterpolationType.LINEAR);
      }
    }
  }
  function split(layer) {
    prop(layer, ["ADBE Transform Group", "ADBE Position"])
      .dimensionsSeparated = true;
  }
  function outline(corners) {
    var made = new Shape();
    var at = [];
    var into = [];
    var out = [];
    for (var i = 0; i < corners.length; i += 6) {
      at.push([corners[i], corners[i + 1]]);
      into.push([corners[i + 2], corners[i + 3]]);
      out.push([corners[i + 4], corners[i + 5]]);
    }
    made.vertices = at;
    made.inTangents = into;
    made.outTangents = out;
    made.closed = true;
    return made;
  }
  function mask(layer, mode, inverted) {
    var made = layer.property("ADBE Mask Parade").addProperty("ADBE Mask Atom");
    made.maskMode = mode;
    made.inverted = inverted;
  }
  function fx(layer, name) {
    layer.property("ADBE Effect Parade").addProperty(name);
  }
  function adjustment(into) {
    var layer = into.layers.addSolid([1, 1, 1], "adjustment", into.width,
      into.height, 1, into.duration);
    layer.adjustmentLayer = true;
    return layer;
  }
  function parent(layer, to) {
    if (layer.setParentWithJump) { layer.setParentWithJump(to); }
    else { layer.parent = to; }
  }
  function read(layer, number, map) {
    var effect = prop(layer, ["ADBE Effect Parade", number]);
    for (var i = 1; i <= effect.numProperties; i += 1) {
      var at = effect.property(i);
      if (at.propertyValueType === PropertyValueType.LAYER_INDEX) {
        at.setValue(map.index);
        return;
      }
    }
  }
  function matte(layer, by, type) {
    var shown = by.enabled;
    var over;
    if (layer.setTrackMatte) { layer.setTrackMatte(by, type); }
    else {
      // Before 23.0 a layer takes its matte from the one right over it.
      over = by.duplicate();
      over.moveBefore(layer);
      layer.trackMatteType = type;
    }
    by.enabled = shown;
  }
  function remap(layer, frames, sources) {
    var times = [];
    var values = [];
    var i;
    var k;
    var ours;
    layer.source.preserveNestedFrameRate = true;
    layer.timeRemapEnabled = true;
    for (i = 0; i < frames.length; i += 1) {
      times.push(t(frames[i]));
      values.push(t(sources[i]));
    }
    layer.property("ADBE Time Remapping").setValuesAtTimes(times, values);
    for (k = layer.property("ADBE Time Remapping").numKeys; k >= 1; k -= 1) {
      ours = false;
      for (i = 0; i < times.length; i += 1) {
        if (Math.abs(layer.property("ADBE Time Remapping").keyTime(k) -
            times[i]) < 1e-6) { ours = true; }
      }
      if (!ours) { layer.property("ADBE Time Remapping").removeKey(k); }
    }
    for (k = 1; k <= layer.property("ADBE Time Remapping").numKeys; k += 1) {
      layer.property("ADBE Time Remapping").setInterpolationTypeAtKey(k,
        KeyframeInterpolationType.HOLD, KeyframeInterpolationType.HOLD);
    }
    layer.outPoint = layer.containingComp.duration;
  }''';
