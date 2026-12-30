import 'package:flutter/material.dart';

import '../../models/motion_preset.dart';
import '../../services/motion_preset_library.dart';
import '../text/app_strings.dart';
import '../widgets/quiet_line.dart';
import 'kept_preset_window.dart';
import 'preset_file_doors.dart';

/// Opens the one window the ways of moving are kept in ([KeptPresetWindow])
/// over [presets]. Its add keeps [text] — what the row it was opened from
/// goes by, null where its keys alone give its value.
Future<void> showMotionPresetWindow(
  BuildContext context, {
  required MotionPresetLibrary presets,
  required String? text,
}) => showKeptPresetWindow(
  context,
  (shelves) => KeptPresetWindow<MotionPreset>(
    presets: presets,
    keyPrefix: 'motion-preset',
    title: AppText.strings.motionPresetsTitle,
    titleIcon: Icons.waves_outlined,
    kind: AppText.strings.presetKindMotion,
    addLabel: AppText.strings.motionPresetAdd,
    onAdd: text == null ? null : (name) => presets.save(name, text),
    holds: _textOf,
    shelves: shelves,
  ),
);

/// The ways of moving in [presets], as a preset file reaches them.
PresetShelf motionPresetShelf(MotionPresetLibrary presets) =>
    keptPresetShelf(presets, brought: AppText.strings.motionPresetBrought);

Widget _textOf(BuildContext context, MotionPreset preset) =>
    quietLine(context, preset.text);
