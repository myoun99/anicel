import 'package:flutter/material.dart';

import '../../models/layer_color.dart';
import '../../models/layer_color_preset.dart';
import '../../models/layer_effect.dart' show EffectKind;
import '../../services/layer_color_preset_library.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import '../widgets/swatch_dot.dart';
import 'kept_preset_window.dart';
import 'preset_file_doors.dart';

/// Opens the one window the layer colour presets are kept in
/// ([KeptPresetWindow]) over [presets]. Its add keeps [shown] — the two
/// colours of the row the menu was opened on, read as the window opens;
/// null where no row stood on takes a colour.
Future<void> showLayerColorPresetWindow(
  BuildContext context, {
  required LayerColorPresetLibrary presets,
  required LayerColor? shown,
}) {
  final shelves = PresetShelvesScope.of(context);
  return showDialog<void>(
    context: context,
    builder: (context) => KeptPresetWindow<LayerColorPreset>(
      presets: presets,
      keyPrefix: 'layer-color-preset',
      title: AppText.strings.layerColorPresetsTitle,
      titleIcon: editorActionIcon(EditorActionIds.layerColorToggle)!,
      kind: EffectKind.layerColor.labelFor(AppText.language),
      addLabel: AppText.strings.layerColorPresetAdd,
      onAdd: shown == null ? null : (name) => presets.save(name, shown),
      mark: _colorsOf,
      shelves: shelves,
    ),
  );
}

/// The layer colour presets of [presets], as a preset file reaches them.
///
/// 🗣️a-row-shows-in-one-colour (유저 2026-12-20): 「그리고 레이어 컬러
/// 프리셋도 내보내기 존재하도록」.
PresetShelf layerColorPresetShelf(LayerColorPresetLibrary presets) =>
    keptPresetShelf(
      presets,
      brought: AppText.strings.layerColorPresetBrought,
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
