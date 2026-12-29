import '../../models/fx_preset.dart';
import '../../models/layer_effect.dart';
import '../fx_preset_library.dart';
import '../kept_preset_library.dart';
import '../persistence/settings_file.dart';
import 'copy_in_words.dart';

/// [effects] as a copy in words: a preset of them, named by what they are —
/// so one kept in a file, and one sent in a message, are one thing.
String effectsInWords(String title, List<LayerEffect> effects) => copyInWords(
  title,
  FxPresetLibrary.form.alone([
    FxPreset(
      id: KeptPresetLibrary.mintId('fx-preset'),
      name: title,
      effects: effects,
    ),
  ]),
);

/// The effects [copy] holds, preset after preset.
List<LayerEffect> effectsHeldBy(SettingsFile copy) => [
  for (final preset in FxPresetLibrary.form.of(copy) ?? const <FxPreset>[])
    ...preset.effects,
];
