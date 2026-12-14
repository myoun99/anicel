import 'package:flutter/material.dart';

import '../dialogs/app_prompt_dialog.dart';
import '../dialogs/dialog_verb.dart';
import '../editor_session_manager.dart';
import '../storyboard_layer_policy.dart' show ConteWordsBlock;
import '../text/app_strings.dart';

/// A conte panel's WORDS — the conte sheet's content column — in a window
/// of their own: the words row's Edit (🗣️I-219, 유저 2026-12-12: 「블록에서
/// 편집버튼 통해서 편집창 열면 내용 편집가능」). The cut note's window
/// ([AppPromptDialog], many lines), named by the timeline buttons' law —
/// what it does, and in brackets the kind of thing it does it to (I-24).
class ConteWordsWindow extends StatelessWidget {
  const ConteWordsWindow({super.key, required this.words});

  final String words;

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    return AppPromptDialog(
      windowKey: const ValueKey<String>('conte-words-window'),
      title: strings.windowTitleOn(
        strings.editConteWordsAction,
        strings.tlKindStoryboard,
      ),
      titleIcon: Icons.notes_outlined,
      initialValue: words,
      confirmLabel: strings.commonSave,
      multiline: true,
      fieldKey: const ValueKey<String>('conte-words-text-field'),
      cancelKey: const ValueKey<String>('cancel-conte-words-button'),
      confirmKey: const ValueKey<String>('save-conte-words-button'),
    );
  }
}

/// The words window over the words block the storyboard stands on
/// (`StoryboardCursor.conteWordsBlockStoodOn`), its answer written where
/// the conte sheet writes the same column (`setStoryboardCellAction`) — one
/// undo. Nothing where no block is stood on.
Future<void> editConteWordsStoodOn(
  BuildContext context,
  EditorSessionManager session,
) {
  final block = session.storyboardCursor.conteWordsBlockStoodOn;
  return askAboutThenCommit<ConteWordsBlock, String>(
    context,
    block,
    dialog: (block) => ConteWordsWindow(words: block.words),
    commit: (words) => session.storyboardCursor.setStoryboardCellAction(
      cutId: block!.cutId,
      cellIndex: block.cellIndex,
      action: words,
    ),
  );
}
