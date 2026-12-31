import '../models/cel_layer_preset.dart';
import '../models/cel_layers.dart';
import 'kept_preset_library.dart';
import 'persistence/app_support_path.dart';

/// THE INNER LAYER PRESETS ON THIS DEVICE, kept as every kind of preset is
/// ([KeptPresetLibrary]).
class CelLayerPresetLibrary extends KeptPresetLibrary<CelLayerPreset> {
  CelLayerPresetLibrary({String? filePath})
    : super(
        form: const KeptPresetForm(
          fileName,
          version: version,
          read: CelLayerPreset.fromJson,
        ),
        filePath: filePath ?? defaultFilePath(),
      );

  /// ⚠️Spelled out again below, as the fx presets' is.
  static const String fileName = 'inner_layer_presets.json';

  /// ⚠️Sandboxed under `FLUTTER_TEST`, as the fx presets' is.
  static String defaultFilePath() => testRedirectedAppSettingsPath(
    'inner_layer_presets.json',
    sandbox: 'inner_layer_presets',
  );

  /// The file's version.
  static const int version = 1;

  /// [layers] kept as a new preset called [name], at the end — each of them
  /// named already (`CelLayersFromAPreset.keptBy`).
  Future<CelLayerPreset> save(String name, CelLayers layers) async {
    final preset = CelLayerPreset(
      id: KeptPresetLibrary.mintId('inner-layer-preset'),
      name: name,
      layers: layers,
    );
    await keep(preset);
    return preset;
  }
}
