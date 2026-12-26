import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/persistence/app_save_settings.dart';
import '../dialogs/app_confirm_dialog.dart';
import '../editor_session_manager.dart';
import '../menu/editor_top_strip.dart' show promptSaveProjectAs;
import '../session/project_file.dart' show PlaceAsk;
import '../text/app_strings.dart';
import 'canvas_warning_pill.dart';

/// 「아직 저장한 적 없음」 on the canvas's warning pill ([CanvasWarningPill]):
/// the autosave came due on a project with nowhere to be written
/// ([ProjectFile.placeAsk]). Pressed, the window asks for its first file;
/// the pill stands till the project is saved or the answer is 「나중에」 —
/// one closed without either leaves it — and while the autosave is on,
/// whose question it is.
///
/// 🗣️the-autosave-box-swallows-a-stroke-Q1 (유저 2026-12-26): 「캔버스 위의
/// 알약으로 알린다」. ↩️The window came up by itself, and a stroke begun as
/// it did closed it and was laid nowhere — once the hand rested
/// (`HandAtRest`) still, where the hand came back at that moment.
///
/// PEN-12 #8: asked once a project — 「나중에」 is a person's choice to live
/// risky, and no tick nags after it ([PlaceAsk.declined]). Every platform
/// asks (PICK-2): the Save As behind it is the OS file dialog on Windows
/// and Linux, a grant on the others ([promptSaveProjectAs]).
///
/// Where it stands is the panel's to say (`BrushCanvasPanel.warning`), under
/// what the frame warns of.
class NeverSavedPill extends StatelessWidget {
  const NeverSavedPill({super.key, required this.session});

  final EditorSessionManager session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      session.projectFile.placeAsk,
      AppSave.settings,
    ]),
    builder: (_, _) =>
        session.projectFile.placeAsk.value != PlaceAsk.standing ||
            AppSave.settings.value.periodicSnapshotMinutes == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 4),
            child: CanvasWarningPill(
              name: 'never-saved-pill',
              words: AppText.strings.neverSavedOnTheCanvas,
              onOpen: () => unawaited(_ask(context)),
            ),
          ),
  );

  Future<void> _ask(BuildContext context) async {
    final save = await askConfirm(
      context,
      ConfirmQuestion(
        keys: (
          window: const ValueKey<String>('unsaved-autosave-dialog'),
          decline: const ValueKey<String>('unsaved-autosave-later'),
          accept: const ValueKey<String>('unsaved-autosave-save'),
        ),
        title: AppText.strings.unsavedAutosaveTitle,
        titleIcon: Icons.save_outlined,
        message: AppText.strings.unsavedAutosaveBody,
      ),
      decline: ConfirmChoice(AppText.strings.commonNotNow),
      accept: ConfirmChoice(AppText.strings.commonSaveAs),
    );
    if (save == false) {
      session.projectFile.declineAPlace();
    }
    if ((save ?? false) && context.mounted) {
      await promptSaveProjectAs(context, session);
    }
  }
}
