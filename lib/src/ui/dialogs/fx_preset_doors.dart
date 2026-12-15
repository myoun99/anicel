import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../../models/fx_preset.dart';
import '../../models/import/import_warning.dart';
import '../../services/fx_preset_file.dart';
import '../../services/fx_preset_library.dart';
import '../../services/persistence/file_type_groups.dart';
import '../menu/opened_files_door.dart' show OpenedFilesDoor;
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart' show ImportWarningWords;
import 'app_confirm_dialog.dart' show showAppNotice;
import 'folder_pick_flow.dart';
import 'settings_file_export.dart';

/// The fx preset file [name], holding [bytes], brought into [presets]
/// (I-224) — what to say of it: the preset it added, or why the file is
/// not one.
///
/// ONE way in for a preset file, wherever it comes from: the one door
/// (「파일 열기」, a drop) and the preset window's 「読み込み…」. A preset of
/// an id this device keeps comes in in its place ([FxPresetLibrary.keep]),
/// as a company paper's does.
Future<String> bringFxPresetFile(
  FxPresetLibrary presets,
  String name,
  Uint8List bytes,
) async {
  final FxPreset preset;
  try {
    preset = decodeFxPresetFile(utf8.decode(bytes, allowMalformed: true));
  } on ImportRefusal catch (refusal) {
    return refusal.reason.textFor(AppText.language);
  }
  await presets.keep(preset);
  return AppText.strings.fxPresetBrought(preset.name);
}

/// [preset] put in the person's hands as the file it leaves this device in
/// (`.anifxpreset`), by the door every settings file leaves by.
Future<void> exportFxPreset(BuildContext context, FxPreset preset) =>
    handSettingsFileToUser(
      context,
      name: preset.name,
      type: FileTypeGroups.anicelFxPreset,
      contents: () => encodeFxPresetFile(preset),
    );

/// 「読み込み…」: the preset files the person picks, each brought into
/// [presets] ([bringFxPresetFile]) — what each said shown.
Future<void> pickFxPresetFiles(
  BuildContext context,
  FxPresetLibrary presets,
) async {
  final picked = await pickFileGrantsForUser(
    context,
    supportedExtensions: const [anicelFxPresetExtension],
    allowMultiple: true,
    acceptsDocuments: true,
  );
  final said = [
    for (final grant in picked)
      await OpenedFilesDoor.bringGranted(
        grant,
        (name, bytes) => bringFxPresetFile(presets, name, bytes),
      ),
  ].nonNulls.toList();
  if (said.isNotEmpty && context.mounted) {
    await showAppNotice(
      context,
      title: AppText.strings.commonNotice,
      message: said.join('\n'),
      windowKey: const ValueKey<String>('fx-preset-import-notice'),
    );
  }
}
