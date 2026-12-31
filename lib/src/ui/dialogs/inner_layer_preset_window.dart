import 'package:flutter/material.dart';

import '../../models/cel_layer_preset.dart';
import '../../models/cel_layers.dart';
import '../../models/cel_layers_from_a_preset.dart';
import '../../services/cel_layer_preset_library.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart' show CelLayerNodeWords;
import '../widgets/quiet_line.dart';
import 'kept_preset_window.dart';
import 'preset_file_doors.dart';

/// Opens the one window the inner layer presets are kept in
/// ([KeptPresetWindow]) over [presets]. Its add keeps [stoodIn] — the layers
/// of the cel stood on, read as the window opens; null where there is none.
Future<void> showInnerLayerPresetWindow(
  BuildContext context, {
  required CelLayerPresetLibrary presets,
  required CelLayers? stoodIn,
}) => showKeptPresetWindow(
  context,
  (shelves) => KeptPresetWindow<CelLayerPreset>(
    presets: presets,
    keyPrefix: 'inner-layer-preset',
    title: AppText.strings.innerLayerPresetsTitle,
    titleIcon: Icons.layers_outlined,
    kind: AppText.strings.presetKindInnerLayer,
    addLabel: AppText.strings.innerLayerPresetAdd,
    onAdd: stoodIn == null
        ? null
        : (name) => presets.save(name, stoodIn.keptBy(innerLayerWords)),
    holds: (context, preset) => quietLine(context, innerLayersIn(preset)),
    shelves: shelves,
  ),
);

/// What a layer inside a cel, or a folder of them, reads as.
String innerLayerWords(CelLayerNode node) => node.labelIn(AppText.strings);

/// [preset]'s layers by name, the topmost first, as the panel lists them —
/// not the folders they are in.
String innerLayersIn(CelLayerPreset preset) => [
  for (final layer in preset.layers.layers) innerLayerWords(layer),
].reversed.join(' · ');

/// The inner layer presets of [presets], as a preset file reaches them.
PresetShelf innerLayerPresetShelf(CelLayerPresetLibrary presets) =>
    keptPresetShelf(
      presets,
      brought: AppText.strings.innerLayerPresetBrought,
    );
