import 'dart:async';

import 'package:flutter/material.dart';

import '../text/app_strings.dart';
import 'app_icon_button.dart';
import 'app_window.dart';
import 'panel_flyout.dart';

/// A window's field for a NAME that is written again and again — a speaker,
/// one of the staff: typed as any field is, or picked at its ▾ from the names
/// the project has written of its kind.
///
/// 🗣️I-236 (유저 2026-12-22): 「se편집창등 이름 적는곳, 옆에 줄? 삼각형
/// 아래향하는거? 아무튼 버튼 만들어서 프로젝트에 썼던 이름들 눌러서 간편하게
/// 쓸수있도록」 — so this one button wears a ▾, which no button that opens a
/// list does ([PanelFlyoutButton]).
class UsedNameField extends StatelessWidget {
  const UsedNameField({
    super.key,
    required this.label,
    required this.fieldKey,
    required this.controller,
    required this.used,
  });

  final String label;

  /// The field's key; its ▾ is keyed by it, `-used` after.
  final ValueKey<String> fieldKey;
  final TextEditingController? controller;

  /// The names there are to pick, in the order they are listed
  /// (`speakersUsedIn` · `staffUsedIn`). With none the ▾ stands, and is off.
  final List<String> used;

  @override
  Widget build(BuildContext context) => AppWindowTextField(
    label: label,
    fieldKey: fieldKey,
    controller: controller,
    trailing: Builder(
      builder: (anchor) => AppIconButton(
        keyValue: '${fieldKey.value}-used',
        tooltip: AppText.strings.namesUsed,
        size: AppIconButtonSize.standard,
        icon: const Icon(Icons.arrow_drop_down),
        onPressed: used.isEmpty
            ? null
            : () => unawaited(showPanelFlyout(anchor, entries: _names)),
      ),
    ),
  );

  List<PanelFlyoutEntry> get _names => used.asFlyoutValueChoices(
    current: controller?.text.trim(),
    choiceOf: (name) =>
        PanelFlyoutChoice(key: '${fieldKey.value}-used-$name', label: name),
    onPicked: (name) => controller?.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    ),
  );
}
