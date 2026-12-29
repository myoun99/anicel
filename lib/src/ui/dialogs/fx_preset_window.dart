import 'package:flutter/material.dart';

import '../../models/fx_preset.dart';
import '../../models/layer_effect.dart';
import '../../services/fx_preset_library.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import '../widgets/ellipsis_text.dart';
import 'kept_preset_window.dart';
import 'preset_file_doors.dart';

/// Opens the one window the fx presets (I-224) are kept in
/// ([KeptPresetWindow]) over [presets]. Its add keeps [selected] — what a
/// copy of the rail's selected fx headers takes
/// (`EffectClipboard.copyHere`), read as the window opens: nothing under a
/// window moves while it is up.
Future<void> showFxPresetWindow(
  BuildContext context, {
  required FxPresetLibrary presets,
  required List<LayerEffect> selected,
}) {
  final shelves = PresetShelvesScope.of(context);
  return showDialog<void>(
    context: context,
    builder: (context) => KeptPresetWindow<FxPreset>(
      presets: presets,
      keyPrefix: 'fx-preset',
      title: AppText.strings.fxPresetsTitle,
      titleIcon: Icons.auto_awesome_motion_outlined,
      kind: AppText.strings.presetKindFx,
      addLabel: AppText.strings.fxPresetAdd,
      onAdd: selected.isEmpty ? null : (name) => presets.save(name, selected),
      holds: _effectsOf,
      shelves: shelves,
    ),
  );
}

/// The fx presets of [presets], as a preset file reaches them.
PresetShelf fxPresetShelf(FxPresetLibrary presets) =>
    keptPresetShelf(presets, brought: AppText.strings.fxPresetBrought);

/// [preset]'s effects by name, in its order — not the folders they are in.
Widget _effectsOf(BuildContext context, FxPreset preset) {
  final theme = Theme.of(context);
  return EllipsisText(
    [
      for (final effect in effectsAsTheyAct(preset.effects))
        effect.labelFor(AppText.language),
    ].join(' · '),
    maxLines: 1,
    style: theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );
}
