import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/fx_preset.dart';
import '../../models/layer_effect.dart';
import '../../models/reorder_target.dart';
import '../../services/fx_preset_library.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import '../widgets/app_window.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/face_ink_well.dart';
import '../widgets/instant_tap_region.dart';
import '../widgets/stand_on_reorder_list.dart';
import 'app_confirm_dialog.dart';
import 'app_prompt_dialog.dart';
import 'dialog_verb.dart';
import 'fx_preset_doors.dart';
import 'preset_file_doors.dart';

/// Opens the fx preset window over [presets]. Its save keeps [selected] —
/// what a copy of the rail's selected fx headers takes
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
    builder: (context) => FxPresetWindow(
      presets: presets,
      selected: selected,
      shelves: shelves,
    ),
  );
}

/// THE ONE PLACE THE FX PRESETS ARE KEPT (I-224): the list, and what is
/// done to it — save, rename, the file out and in, delete; the order by a
/// drag, as a palette's and a brush group's.
///
/// 🗣️I-224-Q1 (유저 2026-12-16): 「메뉴엔 적용만, 관리는 창 하나」 ·
/// 「창은 만드는게 직관적인거고」. ⛔The Fx list's プリセット level only
/// applies one; nothing there changes the list.
class FxPresetWindow extends StatefulWidget {
  const FxPresetWindow({
    super.key,
    required this.presets,
    required this.selected,
    required this.shelves,
  });

  final FxPresetLibrary presets;
  final List<LayerEffect> selected;

  /// Where the preset files it brings in go, by what each holds.
  final List<PresetShelf> shelves;

  @override
  State<FxPresetWindow> createState() => _FxPresetWindowState();
}

class _FxPresetWindowState extends State<FxPresetWindow> {
  /// The preset the row buttons act on — the row last pressed.
  String? _pickedId;

  /// The list's height: the room it takes whatever it holds.
  static const double _listHeight = 264;

  FxPreset? get _picked => widget.presets.presets
      .where((preset) => preset.id == _pickedId)
      .firstOrNull;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.presets,
    builder: (context, _) => _window(context),
  );

  Widget _window(BuildContext context) {
    final strings = AppText.strings;
    final picked = _picked;
    VoidCallback? onPicked(Future<void> Function(FxPreset preset) act) =>
        picked == null ? null : () => unawaited(act(picked));
    return AppWindow(
      windowKey: const ValueKey<String>('fx-preset-window'),
      title: strings.fxPresetsTitle,
      titleIcon: Icons.auto_awesome_motion_outlined,
      onClose: () => Navigator.of(context).pop(),
      width: 560,
      scrollBody: false,
      opensOnItsYes: false,
      body: SizedBox(height: _listHeight, child: _list()),
      actions: [
        AppWindowAction(
          label: strings.fxPresetSave,
          actionKey: const ValueKey<String>('fx-preset-save'),
          onPressed: widget.selected.isEmpty ? null : () => unawaited(_save()),
        ),
        AppWindowAction(
          label: strings.commonRename,
          actionKey: const ValueKey<String>('fx-preset-rename'),
          onPressed: onPicked(_rename),
        ),
        AppWindowAction(
          label: strings.fxPresetExport,
          actionKey: const ValueKey<String>('fx-preset-export'),
          onPressed: onPicked((preset) => exportFxPreset(context, preset)),
        ),
        AppWindowAction(
          label: strings.fxPresetImport,
          actionKey: const ValueKey<String>('fx-preset-import'),
          onPressed: () =>
              unawaited(pickFxPresetFiles(context, widget.shelves)),
        ),
        AppWindowAction(
          label: strings.commonDelete,
          actionKey: const ValueKey<String>('fx-preset-delete'),
          emphasis: AppWindowActionEmphasis.danger,
          onPressed: onPicked(_delete),
        ),
      ],
    );
  }

  Widget _list() {
    final listed = widget.presets.presets;
    return ContentScrollbar(
      builder: (context, controller) => StandOnReorderList(
        listKey: const ValueKey<String>('fx-preset-list'),
        scrollController: controller,
        itemCount: listed.length,
        entryKeyOf: (index) =>
            ValueKey<String>('fx-preset-entry-${listed[index].id}'),
        canMove: (_) => true,
        onReorderItem: (from, target) => unawaited(
          widget.presets.move(
            listed[from],
            reorderAnchorAt(listed, movedIndex: from, target: target),
          ),
        ),
        itemBuilder: (context, index, row) => row.grip(
          _PresetRow(
            preset: listed[index],
            picked: listed[index].id == _pickedId,
            onPick: () => setState(() => _pickedId = listed[index].id),
          ),
        ),
      ),
    );
  }

  /// The selected effects kept as a new preset under the name the person
  /// gives — and picked, so the buttons act on what was just made.
  Future<void> _save() => askThenCommit<String>(
    context,
    dialog: (_) => AppPromptDialog.keyed(
      keyPrefix: 'fx-preset-name',
      title: AppText.strings.fxPresetSave,
      titleIcon: Icons.bookmark_add_outlined,
      fieldLabel: AppText.strings.commonNameField,
      initialValue: '',
      confirmLabel: AppText.strings.commonSave,
      emptyError: AppText.strings.fxPresetNameEmpty,
    ),
    commit: (name) async {
      final saved = await widget.presets.save(name, widget.selected);
      if (mounted) {
        setState(() => _pickedId = saved.id);
      }
    },
  );

  Future<void> _rename(FxPreset preset) => askThenCommit<String>(
    context,
    dialog: (_) => AppPromptDialog.keyed(
      keyPrefix: 'fx-preset-rename',
      title: AppText.strings.fxPresetRename,
      titleIcon: Icons.drive_file_rename_outline,
      fieldLabel: AppText.strings.commonNameField,
      initialValue: preset.name,
      confirmLabel: AppText.strings.commonRename,
      emptyError: AppText.strings.fxPresetNameEmpty,
    ),
    commit: (name) => widget.presets.rename(preset.id, name),
  );

  /// [preset] off this device, once the person says so — as a palette and
  /// a shortcut preset of theirs go.
  Future<void> _delete(FxPreset preset) => confirmThenCommit(
    context,
    dialog: (context) => confirmWindow(
      context,
      ConfirmQuestion(
        keys: confirmDialogKeys('fx-preset-delete'),
        title: AppText.strings.fxPresetDelete,
        titleIcon: Icons.delete_outline,
        message: AppText.strings.fxPresetDeleteBody(preset.name),
      ),
      accept: ConfirmChoice(AppText.strings.commonDelete),
    ),
    commit: () => widget.presets.remove(preset.id),
  );
}

/// A preset's row: its name over the effects it holds, its face a chosen
/// cell's while [picked] — colour alone, as every selection is told
/// ([chosenCellFace]). A press picks it, as a brush group's tab is picked
/// ([InstantTapRegion]); a drag that leaves it moves it.
class _PresetRow extends StatelessWidget {
  const _PresetRow({
    required this.preset,
    required this.picked,
    required this.onPick,
  });

  final FxPreset preset;
  final bool picked;
  final VoidCallback onPick;

  static const double _extent = 40;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final (:edge, :fill) = chosenCellFace(colorScheme, selected: picked);
    final language = AppText.language;
    final body = Material(
      color: Colors.transparent,
      child: FaceInkWell(
        key: ValueKey<String>('fx-preset-${preset.id}'),
        edge: edge,
        fill: fill,
        margin: const EdgeInsets.symmetric(vertical: 1),
        // The pick rides the raw pointer, as a group tab's does; the well
        // keeps a no-op tap for its ripple and its semantics.
        onTap: () {},
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EllipsisText(
                preset.name,
                maxLines: 1,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: picked
                      ? colorScheme.onSurface
                      : colorScheme.onSurfaceVariant,
                ),
              ),
              EllipsisText(
                [
                  for (final effect in preset.effects)
                    effect.labelFor(language),
                ].join(' · '),
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return SizedBox(
      height: _extent,
      child: InstantTapRegion(onTap: (_) => onPick(), child: body),
    );
  }
}
