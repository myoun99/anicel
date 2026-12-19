import 'package:flutter/widgets.dart';

import '../../models/reference_swap.dart' show ReferenceRedraw;
import '../dialogs/app_confirm_dialog.dart' show showAppNotice;
import '../dialogs/app_progress_dialog.dart' show AppWaitWindow;
import '../dialogs/unread_cel_window.dart' show takePastAnUnreadPicture;
import '../editor_session_manager.dart';
import '../text/app_strings.dart' show AppText;
import 'reference_swap_words.dart';

/// [paths] read from their files as they are now, and every reference row
/// that shows one drawn from it again (`ProjectImportDoors.readAgainFrom`):
/// behind the app's wait window, under the name of the one file read
/// (F-53), as ONE undo step — and a file a row of it would not take said,
/// as the import window says it ([referenceSwapWords]).
///
/// 🗣️I-205 (유저 2026-12-09 「레이어의 참조버튼에 전처럼 래스터라이즈버튼
/// 되돌리고, 거기에 추가로 갱신버튼」 — the reference popover's press and
/// the pool's file menu's, one code) and its Q1 (「품기에선 「원본에서 다시
/// 품기」」). A row's own file swapped for another is `swapReference`'s
/// (F-551); this reads the same files again.
///
/// 🚨A cel picture of a row that would not read this moment stops the
/// press before any row is drawn (`ProjectImportDoors._landAll` reads them
/// all first), and is asked of ([takePastAnUnreadPicture] — -Q3 a: 취소 ·
/// 다시 읽기, pressed anew once it reads). ↩️It threw past the window, the
/// rows before it drawn, said to no one.
Future<void> readMediaAgain(
  BuildContext context,
  EditorSessionManager session,
  Set<String> paths,
) => takePastAnUnreadPicture(
  context,
  () => _readAgainOnce(context, session, paths),
  unread: session.unreadPictures,
);

/// [readMediaAgain]'s press, taken once.
Future<void> _readAgainOnce(
  BuildContext context,
  EditorSessionManager session,
  Set<String> paths,
) async {
  final strings = AppText.strings;
  final line = session.historyManager.gestures.open('Read media again');
  final Map<String, ReferenceRedraw> undrawn;
  try {
    undrawn = await AppWaitWindow(
      title: paths.length == 1
          ? session.repository.requireProject().shownNameOfMedia(paths.single)
          : strings.mediaReadAgain,
      runningLabel: strings.workProgressRunning,
      windowKey: const ValueKey<String>('media-read-again-progress'),
    ).standBehind(context, (_) => session.importDoors.readAgainFrom(paths));
  } finally {
    line.close();
  }
  final project = session.repository.requireProject();
  final words = [
    for (final MapEntry(key: path, value: answer) in undrawn.entries)
      ?referenceSwapWords(answer, path, project),
  ];
  if (words.isEmpty || !context.mounted) {
    return;
  }
  await showAppNotice(
    context,
    title: strings.commonNotice,
    message: words.join('\n'),
  );
}
