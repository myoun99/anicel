import '../models/fx_preset.dart';
import '../models/layer_effect.dart';
import 'kept_preset_library.dart';
import 'persistence/app_support_path.dart';

/// THE FX PRESETS ON THIS DEVICE (I-224), kept as every kind of preset is
/// ([KeptPresetLibrary]). What one holds is a copy's effects under a name
/// ([FxPreset]).
class FxPresetLibrary extends KeptPresetLibrary<FxPreset> {
  FxPresetLibrary({String? filePath})
    : super(form: form, filePath: filePath ?? defaultFilePath());

  /// How a file holds them, and a copy of effects in words.
  static const KeptPresetForm<FxPreset> form = KeptPresetForm(
    fileName,
    version: version,
    read: FxPreset.fromJson,
  );

  /// ⚠️Spelled out again below, as the palettes' is
  /// (`ColorPaletteFileService.fileName`).
  static const String fileName = 'fx_presets.json';

  /// ⚠️Sandboxed under `FLUTTER_TEST`, as every library of the room is: a
  /// widget test reaching it through the production wiring would list, and
  /// write into, the developer's own presets.
  static String defaultFilePath() =>
      testRedirectedAppSettingsPath('fx_presets.json', sandbox: 'fx_presets');

  /// The file's version.
  static const int version = 1;

  /// [effects] kept as a new preset called [name], at the end.
  Future<FxPreset> save(String name, List<LayerEffect> effects) async {
    final preset = FxPreset(
      id: KeptPresetLibrary.mintId('fx-preset'),
      name: name,
      effects: effects,
    );
    await keep(preset);
    return preset;
  }
}
