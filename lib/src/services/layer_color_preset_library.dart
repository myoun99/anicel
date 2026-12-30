import '../models/layer_color.dart';
import '../models/layer_color_preset.dart';
import 'kept_preset_library.dart';
import 'persistence/app_support_path.dart';

/// THE LAYER COLOUR PRESETS ON THIS DEVICE, kept as every kind of preset is
/// ([KeptPresetLibrary]).
class LayerColorPresetLibrary extends KeptPresetLibrary<LayerColorPreset> {
  LayerColorPresetLibrary({String? filePath})
    : super(
        form: const KeptPresetForm(
          fileName,
          version: version,
          read: LayerColorPreset.fromJson,
        ),
        filePath: filePath ?? defaultFilePath(),
      );

  /// ⚠️Spelled out again below, as the fx presets' is.
  static const String fileName = 'layer_color_presets.json';

  /// ⚠️Sandboxed under `FLUTTER_TEST`, as the fx presets' is.
  static String defaultFilePath() => testRedirectedAppSettingsPath(
    'layer_color_presets.json',
    sandbox: 'layer_color_presets',
  );

  /// The file's version.
  static const int version = 1;

  /// [color]'s two kept as a new preset called [name], at the end — shown,
  /// whether or not the row they were read from is.
  Future<LayerColorPreset> save(String name, LayerColor color) async {
    final preset = LayerColorPreset(
      id: KeptPresetLibrary.mintId('layer-color-preset'),
      name: name,
      color: color.copyWith(isOn: true),
    );
    await keep(preset);
    return preset;
  }
}
