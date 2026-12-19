import 'package:flutter/widgets.dart';

import '../../models/layer_id.dart';
import '../../models/reference_swap.dart' show ReferenceRedraw;
import '../dialogs/app_confirm_dialog.dart' show showAppNotice;
import '../dialogs/app_progress_dialog.dart' show AppWaitWindow;
import '../dialogs/unread_cel_window.dart' show takePastAnUnreadPicture;
import '../editor_session_manager.dart';
import '../text/app_strings.dart' show AppText;
import 'reference_swap_words.dart';

/// The reference rows [layerIds] show [path] instead of their files
/// (`ProjectImportDoors.swapReference`, I-47) — no window: a row keeps
/// every answer it already gave (Q1 2026-09-27: 「창 없이 바로 바꾼다
/// (언두 하나)」), as ONE undo step. A file a row would not take is said,
/// as the import window would have said it — and why
/// ([referenceSwapWords]).
///
/// 🗣️F-551 (유저 2026-11-04) · Q1 「전부 늘 띄운다」: the file read in and
/// laid behind the app's wait window, under the row's name — a wait, not
/// the import window Q1 2026-09-27 left out.
///
/// 🗣️I-222 (유저 2026-12-13): 「기존에 드래그드롭으로 참조변경하는 기능
/// 있으니 통일할거 통일」 — a file let go on a reference row's frames and
/// the reference popover's 「참조 대상 바꾸기」 are this one code. The
/// popover's press acts on the rows its press does (the rasterize's and the
/// refresh's); a row that does not take the file is left as it is
/// (`ReferenceLeftAlone`), as a drop on it would be refused.
/// ↩️The drop's own `EditorWorkspaceState._swapReference`.
///
/// 🚨A cel picture of a row that would not read this moment stops the
/// press before any row is swapped (`ProjectImportDoors._landAll` reads
/// them all first), and is asked of ([takePastAnUnreadPicture] — -Q3 a:
/// 취소 · 다시 읽기, pressed anew once it reads). ↩️It threw past the
/// window, the rows before it swapped, said to no one.
Future<void> swapReferenceRows(
  BuildContext context,
  EditorSessionManager session,
  List<LayerId> layerIds,
  String path,
) => takePastAnUnreadPicture(
  context,
  () => _swapOnce(context, session, layerIds, path),
  unread: session.unreadPictures,
);

/// [swapReferenceRows]' press, taken once.
Future<void> _swapOnce(
  BuildContext context,
  EditorSessionManager session,
  List<LayerId> layerIds,
  String path,
) async {
  final strings = AppText.strings;
  final line = session.historyManager.gestures.open('Swap layer reference');
  final List<ReferenceRedraw> swapped;
  try {
    swapped = await AppWaitWindow(
      title: layerIds.length == 1
          ? session.layerById(layerIds.single)?.name ?? strings.commonReplace
          : strings.tlSelectedLayers,
      runningLabel: strings.workProgressRunning,
      windowKey: const ValueKey<String>('reference-swap-progress'),
    ).standBehind(context, (_) async {
      final answers = await session.importDoors.swapReference(
        layerIds: layerIds,
        path: path,
      );
      await WidgetsBinding.instance.endOfFrame;
      return answers;
    });
  } finally {
    line.close();
  }
  if (!context.mounted) {
    return;
  }
  final project = session.repository.requireProject();
  final words = {
    for (final answer in swapped) ?referenceSwapWords(answer, path, project),
  };
  if (words.isEmpty) {
    return;
  }
  await showAppNotice(
    context,
    title: strings.commonNotice,
    message: words.join('\n'),
  );
}
