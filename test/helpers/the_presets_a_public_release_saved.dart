import 'package:anicel/src/models/cel_layer_preset.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/export_cel_naming.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_preset.dart';
import 'package:anicel/src/models/export_size_mode.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/fx_basis.dart';
import 'package:anicel/src/models/fx_preset.dart';
import 'package:anicel/src/models/kept_preset.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_color_preset.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/motion_preset.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/services/cel_layer_preset_library.dart';
import 'package:anicel/src/services/fx_preset_library.dart';
import 'package:anicel/src/services/kept_preset_library.dart';
import 'package:anicel/src/services/layer_color_preset_library.dart';
import 'package:anicel/src/services/motion_preset_library.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/services/persistence/app_export_settings_store.dart';

import 'public_settings_kind.dart';

/// The fx presets (I-224) — a bundle of effects under a name.
///
/// ⚠️THEIR EFFECTS ARE THE PROJECT'S, CARRIED BY NOBODY ELSE. A format that
/// changes what an effect's words or its defaults mean carries a project's
/// up as it opens (`carryAnicelProjectUp`, as 1.0.0's colour keys were) —
/// and a preset is no project: its library has a version of its own. So the
/// facts are what each effect APPLIES, its defaults with it, and a meaning
/// moved under a preset 1.0.1 kept turns its sample red.
final publicFxPresets = PublicSettingsKind(
  name: 'fx_presets',
  version: FxPresetLibrary.version,
  write: (path) =>
      _kept(FxPresetLibrary(filePath: path), _sampleFx, _fxFactsOf),
  read: (path) => _read(FxPresetLibrary(filePath: path), _fxFactsOf),
);

/// The layer colour presets (a-row-shows-in-one-colour) — two colours under
/// a name.
final publicLayerColorPresets = PublicSettingsKind(
  name: 'layer_color_presets',
  version: LayerColorPresetLibrary.version,
  write: (path) => _kept(
    LayerColorPresetLibrary(filePath: path),
    _sampleColours,
    _colourFactsOf,
  ),
  read: (path) =>
      _read(LayerColorPresetLibrary(filePath: path), _colourFactsOf),
);

/// The inner layer presets (a-cel-holds-layers-of-its-own-Q9) — the layers of
/// a cel under a name.
final publicInnerLayerPresets = PublicSettingsKind(
  name: 'inner_layer_presets',
  version: CelLayerPresetLibrary.version,
  write: (path) => _kept(
    CelLayerPresetLibrary(filePath: path),
    _sampleInnerLayers,
    _innerLayerFactsOf,
  ),
  read: (path) =>
      _read(CelLayerPresetLibrary(filePath: path), _innerLayerFactsOf),
);

/// The ways of moving (the-fx-system-grows-with-its-users) — an expression
/// under a name.
final publicMotionPresets = PublicSettingsKind(
  name: 'motion_presets',
  version: MotionPresetLibrary.version,
  write: (path) => _kept(
    MotionPresetLibrary(filePath: path),
    _sampleMotions,
    _motionFactsOf,
  ),
  read: (path) => _read(MotionPresetLibrary(filePath: path), _motionFactsOf),
);

/// Ways of moving someone kept: one of the app's own with their numbers, one
/// after another row, and one written by hand.
const _sampleMotions = [
  MotionPreset(
    id: 'motion-preset-public-1',
    name: '둥실',
    text: 'wiggle(8, 24)',
  ),
  MotionPreset(
    id: 'motion-preset-public-2',
    name: 'After the arm',
    text: 'follow("Arm/rotation", 3)',
  ),
  MotionPreset(
    id: 'motion-preset-public-3',
    name: 'Drift',
    text: 'value + 3 * time',
  ),
];

Map<String, Object?> _motionFactsOf(MotionPreset preset) => {
  'text': preset.text,
};

/// The export window's presets, a tab each — what the file keeps beside
/// them (the last settings, the drawers) the window makes again by itself.
final publicExportPresets = PublicSettingsKind(
  name: 'export_settings',
  version: AppExportSettingsStore.version,
  write: (path) async {
    await AppExportSettingsStore(
      filePath: path,
    ).save(AppExportSettings(presets: _sampleExports));
    return _exportFactsOf(_sampleExports);
  },
  read: (path) async => _exportFactsOf(
    (await AppExportSettingsStore(filePath: path).load())?.presets ?? const [],
  ),
);

/// [presets] kept in [library] one by one, as a person keeps them, and
/// their facts.
Future<Map<String, Object?>> _kept<P extends KeptPreset<P>>(
  KeptPresetLibrary<P> library,
  List<P> presets,
  Map<String, Object?> Function(P preset) factsOf,
) async {
  try {
    for (final preset in presets) {
      await library.keep(preset);
    }
  } finally {
    library.dispose();
  }
  return _named(presets, factsOf);
}

/// The facts of what [library] reads.
Future<Map<String, Object?>> _read<P extends KeptPreset<P>>(
  KeptPresetLibrary<P> library,
  Map<String, Object?> Function(P preset) factsOf,
) async {
  try {
    await library.load();
    return _named(library.presets, factsOf);
  } finally {
    library.dispose();
  }
}

Map<String, Object?> _named<P extends KeptPreset<P>>(
  List<P> presets,
  Map<String, Object?> Function(P preset) factsOf,
) => {
  'presets': [
    for (final preset in presets) {'name': preset.name, ...factsOf(preset)},
  ],
};

/// The lanes [_sampleFx]'s effects are read by, each kind's own.
const _fxLanes = {
  EffectKind.colorKey: ['keyOperation', 'keyColor', 'tolerance'],
  EffectKind.blur: ['blurriness', 'blurDimensions', 'repeatEdgePixels'],
  EffectKind.brightnessContrast: ['brightness', 'contrast'],
};

/// The frames each effect is sampled at: on its keys, and between two.
const _fxFrames = [0, 3, 6];

/// Each effect of a preset, in its order.
Map<String, Object?> _fxFactsOf(FxPreset preset) => {
  'effects': [
    for (final effect in preset.effects)
      effectFactsOf(
        effect,
        lanes: _fxLanes[effect.kind] ?? const [],
        frames: _fxFrames,
      ),
  ],
};

/// The facts of [effect], a preset's or a row's: its kind, its switch,
/// where it reads its keys, and what it applies of [lanes] at [frames].
Map<String, Object?> effectFactsOf(
  LayerEffect effect, {
  required List<String> lanes,
  required List<int> frames,
}) => {
  'kind': effect.kind.name,
  'on': effect.enabled,
  'basis': effect.basis.name,
  'applied': [for (final frame in frames) _appliedAt(effect, lanes, frame)],
};

Map<String, Object?> _appliedAt(
  LayerEffect effect,
  List<String> lanes,
  int frame,
) {
  final sample = sampleLayerEffectAt(
    effect,
    frameIndex: frame,
    blocks: null,
    worn: null,
  );
  return {
    for (final lane in lanes) lane: sample.parameter(lane),
    'opacity': sample.effectOpacity,
  };
}

/// Presets someone kept: a colour key as it is added over a blur turned
/// up, and a flicker keyed, at half its effect opacity and read by its
/// blocks, over a blur switched off.
final List<FxPreset> _sampleFx = [
  FxPreset(
    id: 'public-lift-lines',
    name: '선화 추출',
    effects: [
      LayerEffect.defaults(
        id: const EffectId('public-key'),
        kind: EffectKind.colorKey,
      ),
      LayerEffect.defaults(
        id: const EffectId('public-blur'),
        kind: EffectKind.blur,
      ).withParameter('blurriness', EffectParameter(value: 12.5)),
    ],
  ),
  FxPreset(
    id: 'public-flicker',
    name: 'Flicker',
    effects: [
      LayerEffect.defaults(
            id: const EffectId('public-light'),
            kind: EffectKind.brightnessContrast,
          )
          .withParameter(
            'brightness',
            EffectParameter(
              track: PropertyTrack<double>.empty()
                  .withKey(0, 0)
                  .withKey(6, -40),
            ),
          )
          .withParameter('effectOpacity', EffectParameter(value: 50))
          .copyWith(basis: FxBasis.block),
      LayerEffect.defaults(
            id: const EffectId('public-soft'),
            kind: EffectKind.blur,
          )
          .withParameter('blurriness', EffectParameter(value: 4))
          .withParameter('blurDimensions', EffectParameter(value: 1))
          .copyWith(enabled: false),
    ],
  ),
];

Map<String, Object?> _colourFactsOf(LayerColorPreset preset) => {
  'main': preset.color.main,
  'sub': preset.color.sub,
  'on': preset.color.isOn,
};

/// What stands in the preset's cel, the lowest first, a folder's own in it.
Map<String, Object?> _innerLayerFactsOf(CelLayerPreset preset) => {
  'layers': [for (final node in preset.layers.nodes) _innerNodeFactsOf(node)],
};

Map<String, Object?> _innerNodeFactsOf(CelLayerNode node) => {
  'name': node.name,
  'opacity': node.laying.opacity,
  'blend': node.laying.blendMode.name,
  'shown': node.laying.isVisible,
  'clips': node.laying.clipsToBelow,
  'main': node.laying.layerColor?.main,
  'holds': switch (node) {
    CelLayer(:final number) => number,
    CelFolder(:final nodes) => [
      for (final node in nodes) _innerNodeFactsOf(node),
    ],
  },
};

/// Layers someone kept: two as they are drawn, and a folder of corrections
/// laid otherwise in every way a layer is.
final List<CelLayerPreset> _sampleInnerLayers = [
  CelLayerPreset(
    id: 'public-lines-paint',
    name: '선화 · 채색',
    layers: CelLayers(
      nodes: const [
        CelLayer(number: 1, name: '채색'),
        CelLayer(number: 2, name: '선화'),
      ],
    ),
  ),
  CelLayerPreset(
    id: 'public-corrections',
    name: 'Corrections',
    layers: CelLayers(
      nodes: [
        const CelLayer(number: 1, name: 'Rough'),
        CelFolder(
          name: 'Fix',
          collapsed: true,
          nodes: const [
            CelLayer(
              number: 2,
              name: 'Director',
              laying: (
                opacity: 0.5,
                blendMode: LayerBlendMode.multiply,
                isVisible: false,
                clipsToBelow: true,
                layerColor: LayerColor(main: 0xFFC03010),
              ),
            ),
          ],
        ),
      ],
    ),
  ),
];

/// Colours someone kept: one with both of its own, one whose white stays
/// white.
const List<LayerColorPreset> _sampleColours = [
  LayerColorPreset(
    id: 'public-shadow',
    name: '그림자',
    color: LayerColor(main: 0xFF1030C0, sub: 0xFFD0E0FF),
  ),
  LayerColorPreset(
    id: 'public-light',
    name: 'Highlight',
    color: LayerColor(main: 0xFFFF8000),
  ),
];

/// Each preset's name, its tab, and what someone set on it there.
Map<String, Object?> _exportFactsOf(List<ExportPreset> presets) => {
  'presets': [
    for (final preset in presets)
      {
        'name': preset.name,
        'tab': preset.tab.name,
        ...switch (preset.spec) {
          final SequenceExportSpec film => {
            'container': film.format.container.name,
            'codec': film.format.videoCodec.name,
            'mbps': film.format.videoBitrateMbps,
            'scope': film.scope.name,
            'size': film.sizeMode.name,
            'fx': film.layerFx.name,
            'sound': film.includeAudio,
          },
          final CelsExportSpec cels => {
            'still': cels.format.stillFormat.name,
            'channels': cels.format.channels.name,
            'base': cels.base,
            'take': cels.take,
            'kinds': [for (final kind in cels.kinds) kind.name]..sort(),
            'sheet': cels.sheetFormat.name,
            'digits': cels.naming.frameDigits,
            'suffix': cels.naming.suffix,
            'cutFolder': cels.naming.cutFolder,
            'cutFolderAs': cels.naming.cutFolderName.around('C'),
          },
          _ => const {},
        },
      },
  ],
};

/// Presets someone named: a film to look at, and the cels a paint house
/// is sent.
const List<ExportPreset> _sampleExports = [
  ExportPreset(
    id: ExportPresetId('public-rush'),
    name: '러시 체크',
    spec: SequenceExportSpec(
      format: ExportFormatSelection(
        container: ExportVideoContainer.mov,
        videoCodec: ExportVideoCodec.prores422,
        videoBitrateMbps: 24,
      ),
      scope: ExportScopeKind.project,
      sizeMode: ExportSizeMode.canvas,
      layerFx: ExportLayerFx.off,
      includeAudio: false,
    ),
  ),
  ExportPreset(
    id: ExportPresetId('public-paint'),
    name: 'To paint',
    spec: CelsExportSpec(
      format: ExportFormatSelection(
        kind: ExportMediaKind.still,
        stillFormat: ExportStillFormat.tga,
      ),
      kinds: {ExportCelKind.cel, ExportCelKind.timesheet},
      take: 2,
      base: false,
      sheetFormat: ExportTimesheetFormat.xdts,
      naming: ExportCelNaming(
        frameDigits: 4,
        suffix: '_lo',
        cutFolder: true,
        cutFolderName: ExportNameAffix(prefix: 'ep_', suffix: '_paint'),
      ),
    ),
  ),
];
