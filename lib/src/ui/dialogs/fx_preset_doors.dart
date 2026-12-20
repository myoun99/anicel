import 'package:flutter/widgets.dart';

import '../../models/fx_preset.dart';
import '../../services/fx_preset_library.dart';
import '../../services/preset_file.dart' show presetFileExtensions;
import '../text/app_strings.dart';
import 'folder_pick_flow.dart';
import 'preset_file_doors.dart';

/// The fx presets of [presets] (I-224), as a preset file reaches them. A
/// preset of an id this device keeps comes in in its place
/// ([FxPresetLibrary.keep]), as a company paper's does.
PresetShelf fxPresetShelf(FxPresetLibrary presets) => presetShelf(
  FxPresetLibrary.fileName,
  read: fxPresetsInSettingsFile,
  keep: (brought) async => [
    for (final preset in brought)
      AppText.strings.fxPresetBrought((await presets.keep(preset)).name),
  ],
);

/// [preset] put in the person's hands as a preset file.
Future<void> exportFxPreset(BuildContext context, FxPreset preset) =>
    handPresetFileToUser(
      context,
      name: preset.name,
      kind: AppText.strings.presetKindFx,
      contents: () => fxPresetSettingsFile(preset),
    );

/// 「読み込み…」: the preset files the person picks, each brought onto
/// [shelves] ([bringPickedPresetFiles]).
Future<void> pickFxPresetFiles(
  BuildContext context,
  List<PresetShelf> shelves,
) async {
  final picked = await pickFileGrantsForUser(
    context,
    supportedExtensions: presetFileExtensions,
    allowMultiple: true,
    acceptsDocuments: true,
  );
  if (context.mounted) {
    await bringPickedPresetFiles(context, shelves, picked);
  }
}
