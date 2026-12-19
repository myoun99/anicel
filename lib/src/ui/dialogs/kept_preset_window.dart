import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/kept_preset.dart';
import '../../models/reorder_target.dart';
import '../../services/kept_preset_library.dart';
import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/face_ink_well.dart';
import '../widgets/instant_tap_region.dart';
import '../widgets/stand_on_reorder_list.dart';
import 'app_confirm_dialog.dart';
import 'app_prompt_dialog.dart';
import 'dialog_verb.dart';

/// The doors a kind's presets go out as files and come in by.
typedef KeptPresetFileDoors<P> = ({
  Future<void> Function(BuildContext context, P preset) export,
  Future<void> Function(BuildContext context) import,
});

/// THE ONE PLACE A KIND OF PRESETS IS CHANGED IN ([KeptPreset]): the list,
/// and what is done to it — save, rename, the file out and in, delete; the
/// order by a drag, as a palette's and a brush group's.
///
/// 🗣️I-224-Q1 (유저 2026-12-16): 「메뉴엔 적용만, 관리는 창 하나」 ·
/// 「창은 만드는게 직관적인거고」. ⛔The menu's level only applies one;
/// nothing there changes the list.
class KeptPresetWindow<P extends KeptPreset<P>> extends StatefulWidget {
  const KeptPresetWindow({
    super.key,
    required this.presets,
    required this.keyPrefix,
    required this.title,
    required this.titleIcon,
    required this.saveLabel,
    required this.onSave,
    required this.holds,
    this.fileDoors,
  });

  final KeptPresetLibrary<P> presets;

  /// What the keys of the window and all in it begin with.
  final String keyPrefix;

  final String title;
  final IconData titleIcon;

  /// What the save keeps, in its button's words and its name window's.
  final String saveLabel;

  /// Keeps what the window was opened over under a name; null where that
  /// is nothing.
  final Future<P> Function(String name)? onSave;

  /// The line under a preset's name: what it holds.
  final Widget Function(BuildContext context, P preset) holds;

  /// Null for a kind whose presets leave with every setting alone (I-142).
  final KeptPresetFileDoors<P>? fileDoors;

  @override
  State<KeptPresetWindow<P>> createState() => _KeptPresetWindowState<P>();
}

class _KeptPresetWindowState<P extends KeptPreset<P>>
    extends State<KeptPresetWindow<P>> {
  /// The preset the row buttons act on — the row last pressed.
  String? _pickedId;

  /// The list's height: the room it takes whatever it holds.
  static const double _listHeight = 264;

  P? get _picked => widget.presets.presets
      .where((preset) => preset.id == _pickedId)
      .firstOrNull;

  String _key(String part) => '${widget.keyPrefix}-$part';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.presets,
    builder: (context, _) => _window(context),
  );

  Widget _window(BuildContext context) {
    final strings = AppText.strings;
    final picked = _picked;
    final onSave = widget.onSave;
    final fileDoors = widget.fileDoors;
    VoidCallback? onPicked(Future<void> Function(P preset) act) =>
        picked == null ? null : () => unawaited(act(picked));
    return AppWindow(
      windowKey: ValueKey<String>(_key('window')),
      title: widget.title,
      titleIcon: widget.titleIcon,
      onClose: () => Navigator.of(context).pop(),
      width: 560,
      scrollBody: false,
      opensOnItsYes: false,
      body: SizedBox(height: _listHeight, child: _list()),
      actions: [
        AppWindowAction(
          label: widget.saveLabel,
          actionKey: ValueKey<String>(_key('save')),
          onPressed: onSave == null ? null : () => unawaited(_save(onSave)),
        ),
        AppWindowAction(
          label: strings.commonRename,
          actionKey: ValueKey<String>(_key('rename')),
          onPressed: onPicked(_rename),
        ),
        if (fileDoors != null) ...[
          AppWindowAction(
            label: strings.fxPresetExport,
            actionKey: ValueKey<String>(_key('export')),
            onPressed: onPicked(
              (preset) => fileDoors.export(context, preset),
            ),
          ),
          AppWindowAction(
            label: strings.fxPresetImport,
            actionKey: ValueKey<String>(_key('import')),
            onPressed: () => unawaited(fileDoors.import(context)),
          ),
        ],
        AppWindowAction(
          label: strings.commonDelete,
          actionKey: ValueKey<String>(_key('delete')),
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
        listKey: ValueKey<String>(_key('list')),
        scrollController: controller,
        itemCount: listed.length,
        entryKeyOf: (index) =>
            ValueKey<String>(_key('entry-${listed[index].id}')),
        canMove: (_) => true,
        onReorderItem: (from, target) => unawaited(
          widget.presets.move(
            listed[from],
            reorderAnchorAt(listed, movedIndex: from, target: target),
          ),
        ),
        itemBuilder: (context, index, row) => row.grip(
          _PresetRow(
            rowKey: ValueKey<String>(_key(listed[index].id)),
            name: listed[index].name,
            holds: widget.holds(context, listed[index]),
            picked: listed[index].id == _pickedId,
            onPick: () => setState(() => _pickedId = listed[index].id),
          ),
        ),
      ),
    );
  }

  /// What the window was opened over kept as a new preset under the name
  /// the person gives — and picked, so the buttons act on what was just
  /// made.
  Future<void> _save(Future<P> Function(String name) onSave) =>
      askThenCommit<String>(
        context,
        dialog: (_) => AppPromptDialog.keyed(
          keyPrefix: _key('name'),
          title: widget.saveLabel,
          titleIcon: Icons.bookmark_add_outlined,
          fieldLabel: AppText.strings.commonNameField,
          initialValue: '',
          confirmLabel: AppText.strings.commonSave,
          emptyError: AppText.strings.keptPresetNameEmpty,
        ),
        commit: (name) async {
          final saved = await onSave(name);
          if (mounted) {
            setState(() => _pickedId = saved.id);
          }
        },
      );

  Future<void> _rename(P preset) => askThenCommit<String>(
    context,
    dialog: (_) => AppPromptDialog.keyed(
      keyPrefix: _key('rename'),
      title: AppText.strings.keptPresetRename,
      titleIcon: Icons.drive_file_rename_outline,
      fieldLabel: AppText.strings.commonNameField,
      initialValue: preset.name,
      confirmLabel: AppText.strings.commonRename,
      emptyError: AppText.strings.keptPresetNameEmpty,
    ),
    commit: (name) => widget.presets.rename(preset.id, name),
  );

  /// [preset] off this device, once the person says so — as a palette and
  /// a shortcut preset of theirs go.
  Future<void> _delete(P preset) => confirmThenCommit(
    context,
    dialog: (context) => confirmWindow(
      context,
      ConfirmQuestion(
        keys: confirmDialogKeys(_key('delete')),
        title: AppText.strings.keptPresetDelete,
        titleIcon: Icons.delete_outline,
        message: AppText.strings.keptPresetDeleteBody(preset.name),
      ),
      accept: ConfirmChoice(AppText.strings.commonDelete),
    ),
    commit: () => widget.presets.remove(preset.id),
  );
}

/// A preset's row: its name over what it holds, its face a chosen cell's
/// while [picked] — colour alone, as every selection is told
/// ([chosenCellFace]). A press picks it, as a brush group's tab is picked
/// ([InstantTapRegion]); a drag that leaves it moves it.
class _PresetRow extends StatelessWidget {
  const _PresetRow({
    required this.rowKey,
    required this.name,
    required this.holds,
    required this.picked,
    required this.onPick,
  });

  final Key rowKey;
  final String name;
  final Widget holds;
  final bool picked;
  final VoidCallback onPick;

  static const double _extent = 40;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final (:edge, :fill) = chosenCellFace(colorScheme, selected: picked);
    final body = Material(
      color: Colors.transparent,
      child: FaceInkWell(
        key: rowKey,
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
                name,
                maxLines: 1,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: picked
                      ? colorScheme.onSurface
                      : colorScheme.onSurfaceVariant,
                ),
              ),
              holds,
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
