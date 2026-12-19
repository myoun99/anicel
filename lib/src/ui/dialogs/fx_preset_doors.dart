import 'package:flutter/widgets.dart';

import '../../models/fx_preset.dart';
import '../../services/fx_preset_library.dart';
import '../../services/preset_file.dart' show presetFileExtensions;
import '../text/app_strings.dart';
import 'folder_pick_flow.dart';
import 'preset_file_doors.dart';

/// The fx presets of [presets] (I-224), as a preset file reaches them.
PresetShelf fxPresetShelf(FxPresetLibrary presets) =>
    keptPresetShelf(presets, brought: AppText.strings.fxPresetBrought);

/// [preset] of [presets] put in the person's hands as a preset file.
Future<void> exportFxPreset(
  BuildContext context,
  FxPresetLibrary presets,
  FxPreset preset,
) => handPresetFileToUser(
  context,
  name: preset.name,
  kind: AppText.strings.presetKindFx,
  contents: () => presets.settingsFileOf(preset),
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
