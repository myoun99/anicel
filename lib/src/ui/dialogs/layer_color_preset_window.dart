import 'package:flutter/material.dart';

import '../../models/layer_color.dart';
import '../../models/layer_color_preset.dart';
import '../../services/layer_color_preset_library.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../text/app_strings.dart';
import '../widgets/swatch_dot.dart';
import 'kept_preset_window.dart';

/// Opens the one window the layer colour presets are kept in
/// ([KeptPresetWindow]) over [presets]. Its add keeps [shown] — the two
/// colours of the row the menu was opened on, read as the window opens;
/// null where no row stood on takes a colour.
Future<void> showLayerColorPresetWindow(
  BuildContext context, {
  required LayerColorPresetLibrary presets,
  required LayerColor? shown,
}) => showDialog<void>(
  context: context,
  builder: (context) => KeptPresetWindow<LayerColorPreset>(
    presets: presets,
    keyPrefix: 'layer-color-preset',
    title: AppText.strings.layerColorPresetsTitle,
    titleIcon: editorActionIcon(EditorActionIds.layerColorToggle)!,
    addLabel: AppText.strings.layerColorPresetAdd,
    onAdd: shown == null ? null : (name) => presets.save(name, shown),
    mark: _colorsOf,
  ),
);

/// [preset]'s two colours: what black shows as, then what white does.
Widget _colorsOf(BuildContext context, LayerColorPreset preset) => Row(
  mainAxisSize: MainAxisSize.min,
  spacing: SwatchDot.pairGap,
  children: [
    for (final argb in [preset.color.main, preset.color.sub])
      SwatchDot(Color(argb)),
  ],
);
