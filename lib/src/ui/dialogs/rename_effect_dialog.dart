import 'package:flutter/material.dart';

import '../text/app_strings.dart';
import 'app_prompt_dialog.dart';

/// Rename dialog for an effect. Pops the trimmed new name — empty, its
/// kind's own name again — or nothing on cancel.
class RenameEffectDialog extends StatelessWidget {
  const RenameEffectDialog({super.key, required this.initialName});

  final String initialName;

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    return AppPromptDialog.keyed(
      keyPrefix: 'rename-effect',
      title: strings.windowTitleOn(strings.editNameAction, strings.tlEffects),
      titleIcon: Icons.drive_file_rename_outline,
      initialValue: initialName,
      confirmLabel: strings.commonRename,
    );
  }
}
