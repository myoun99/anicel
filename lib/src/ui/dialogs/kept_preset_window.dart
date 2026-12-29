import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/kept_preset.dart';
import '../../models/reorder_target.dart';
import '../../services/kept_preset_library.dart';
import '../text/app_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/app_window.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/glyph_text_button.dart';
import '../widgets/stand_on_reorder_list.dart';
import 'app_confirm_dialog.dart';
import 'app_prompt_dialog.dart';
import 'dialog_verb.dart';
import 'preset_file_doors.dart';

/// Shows a [KeptPresetWindow] over [context], handed the shelves that stand
/// there: a window is above them, and would find none.
Future<void> showKeptPresetWindow(
  BuildContext context,
  Widget Function(List<PresetShelf> shelves) window,
) {
  final shelves = PresetShelvesScope.of(context);
  return showDialog<void>(
    context: context,
    builder: (context) => window(shelves),
  );
}

/// What a preset holds, said in the one line under its name.
class KeptPresetLine extends StatelessWidget {
  const KeptPresetLine(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return EllipsisText(
      text,
      maxLines: 1,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// THE ONE PLACE A KIND OF PRESETS IS CHANGED IN ([KeptPreset]): the list,
/// each row with what is done to it — rename, the file out, delete — and
/// under the last of them what adds one: what the window was opened over,
/// and a file in. The order is by a drag, as a palette's and a brush
/// group's.
///
/// 🗣️I-224-Q1 (유저 2026-12-16): 「메뉴엔 적용만, 관리는 창 하나」 ·
/// 「창은 만드는게 직관적인거고」. ⛔The menu's level only applies one;
/// nothing there changes the list.
///
/// 🗣️a-row-shows-in-one-colour (유저 2026-12-20): 「컬러 프리셋창에 아래에
/// 삭제 이름변경 없애고 해당 항목의 오른쪽에 버튼두도록. … 그러면 지금
/// 선택된 상태라는게 존재하는거같은데 그거도 필요없을듯」 — and of the save
/// at the foot: 「필요없으면 없애고 있으면 항목안에 넣고」. ⛔No row is
/// picked: a button acts on the row it is in.
class KeptPresetWindow<P extends KeptPreset<P>> extends StatelessWidget {
  const KeptPresetWindow({
    super.key,
    required this.presets,
    required this.keyPrefix,
    required this.title,
    required this.titleIcon,
    required this.kind,
    required this.addLabel,
    required this.onAdd,
    required this.shelves,
    this.mark,
    this.holds,
  });

  final KeptPresetLibrary<P> presets;

  /// What the keys of the window and all in it begin with.
  final String keyPrefix;

  final String title;
  final IconData titleIcon;

  /// What the kind is called in the name of a file one leaves in
  /// ([handPresetFileToUser]).
  final String kind;

  /// What a new preset is made of, in the words of the row that adds it and
  /// of the window that asks its name.
  final String addLabel;

  /// Keeps what the window was opened over under a name; null where that
  /// is nothing.
  final Future<void> Function(String name)? onAdd;

  /// What stands before a preset's name, for a kind a picture tells — its
  /// colours.
  final Widget Function(BuildContext context, P preset)? mark;

  /// The line under a preset's name, for a kind words tell: what it holds.
  final Widget Function(BuildContext context, P preset)? holds;

  /// Where the preset files it brings in go, by what each holds.
  final List<PresetShelf> shelves;

  /// The list's height: the room it takes whatever it holds.
  static const double _listHeight = _PresetRow.extent * 8;

  String _key(String part) => '$keyPrefix-$part';

  @override
  Widget build(BuildContext context) => AppWindow(
    windowKey: ValueKey<String>(_key('window')),
    title: title,
    titleIcon: titleIcon,
    onClose: () => Navigator.of(context).pop(),
    width: 560,
    scrollBody: false,
    body: SizedBox(
      height: _listHeight,
      child: ListenableBuilder(
        listenable: presets,
        builder: (context, _) => _list(context),
      ),
    ),
  );

  Widget _list(BuildContext context) {
    final listed = presets.presets;
    return ContentScrollbar(
      builder: (context, controller) => StandOnReorderList(
        listKey: ValueKey<String>(_key('list')),
        scrollController: controller,
        itemCount: listed.length,
        entryKeyOf: (index) =>
            ValueKey<String>(_key('entry-${listed[index].id}')),
        canMove: (_) => true,
        onReorderItem: (from, target) => unawaited(
          presets.move(
            listed[from],
            reorderAnchorAt(listed, movedIndex: from, target: target),
          ),
        ),
        itemBuilder: (context, index, row) => _row(context, listed[index], row),
        footer: _adds(context),
      ),
    );
  }

  Widget _row(BuildContext context, P preset, StandOnRow row) {
    final strings = AppText.strings;
    Widget button(
      String part, {
      required String tooltip,
      required IconData icon,
      required Future<void> Function() act,
      Color? ink,
    }) => AppIconButton(
      keyValue: _key('${preset.id}-$part'),
      tooltip: tooltip,
      size: _PresetRow.button,
      icon: Icon(icon, color: ink),
      onPressed: () => unawaited(act()),
    );
    return _PresetRow(
      key: ValueKey<String>(_key(preset.id)),
      name: preset.name,
      mark: mark?.call(context, preset),
      holds: holds?.call(context, preset),
      grip: row.grip,
      buttons: [
        button(
          'rename',
          tooltip: strings.keptPresetRename,
          icon: Icons.drive_file_rename_outline,
          act: () => _rename(context, preset),
        ),
        button(
          'export',
          tooltip: strings.keptPresetExport,
          icon: Icons.upload_file_outlined,
          act: () => handPresetFileToUser(
            context,
            name: preset.name,
            kind: kind,
            contents: () => presets.settingsFileOf(preset),
          ),
        ),
        button(
          'delete',
          tooltip: strings.keptPresetDelete,
          icon: Icons.delete_outline,
          ink: AppColors.deleteGlyph(enabled: true),
          act: () => _delete(context, preset),
        ),
      ],
    );
  }

  /// What puts a new preset in the list, under its last.
  Widget _adds(BuildContext context) {
    final onAdd = this.onAdd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _PresetRow.extent,
          child: GlyphTextButton(
            keyValue: _key('add'),
            glyph: Icons.add,
            adds: true,
            label: addLabel,
            onPressed: onAdd == null
                ? null
                : () => unawaited(_add(context, onAdd)),
          ),
        ),
        SizedBox(
          height: _PresetRow.extent,
          child: GlyphTextButton(
            keyValue: _key('import'),
            glyph: Icons.file_open_outlined,
            label: AppText.strings.keptPresetImport,
            onPressed: () => unawaited(pickPresetFiles(context, shelves)),
          ),
        ),
      ],
    );
  }

  /// What the window was opened over kept as a new preset under the name
  /// the person gives.
  Future<void> _add(
    BuildContext context,
    Future<void> Function(String name) onAdd,
  ) => askThenCommit<String>(
    context,
    dialog: (_) => AppPromptDialog.keyed(
      keyPrefix: _key('name'),
      title: addLabel,
      titleIcon: Icons.bookmark_add_outlined,
      fieldLabel: AppText.strings.commonNameField,
      initialValue: '',
      confirmLabel: AppText.strings.commonSave,
      emptyError: AppText.strings.keptPresetNameEmpty,
    ),
    commit: onAdd,
  );

  Future<void> _rename(BuildContext context, P preset) =>
      askThenCommit<String>(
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
        commit: (name) => presets.rename(preset.id, name),
      );

  /// [preset] off this device, once the person says so — as a palette and
  /// a shortcut preset of theirs go.
  Future<void> _delete(BuildContext context, P preset) => confirmThenCommit(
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
    commit: () => presets.remove(preset.id),
  );
}

/// A preset's row: what tells it — its mark, its name over what it holds —
/// and its buttons at the end. A press on it does nothing; a drag that
/// leaves what tells it moves it ([grip]), and one begun on a button is the
/// button's.
class _PresetRow extends StatelessWidget {
  const _PresetRow({
    super.key,
    required this.name,
    required this.mark,
    required this.holds,
    required this.grip,
    required this.buttons,
  });

  final String name;
  final Widget? mark;
  final Widget? holds;
  final Widget Function(Widget handle) grip;
  final List<Widget> buttons;

  static const double extent = 40;

  /// A button as tall as the row it ends: a finger's room, which no token
  /// of a panel's bar gives.
  static const button = AppIconButtonBox(
    width: 36,
    height: extent,
    iconSize: 18,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: extent,
      child: Row(
        children: [
          Expanded(
            child: grip(
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    if (mark case final mark?) ...[
                      mark,
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          EllipsisText(
                            name,
                            maxLines: 1,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          ?holds,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ...buttons,
        ],
      ),
    );
  }
}
