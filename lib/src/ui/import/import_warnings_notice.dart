import 'package:flutter/widgets.dart';

import '../../core/home_folded.dart';
import '../dialogs/app_confirm_dialog.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart' show WarningLine;

/// THE notice an import's [warnings] are read in — a converted project's on
/// the Open door, and the import window's behind its 「경고 N가지」: each
/// thing said once, over every name it was said of — open, one line each —
/// and what was said of no one thing as lines of the sentence's own.
///
/// 🗣️F-370 (유저 2026-10-16: 「줄이 너무 한줄로되있어서 알기힘듬. 좀 더
/// 알기쉽게 줄 나누거나 해서 항목화하도록」): the notice was the warnings
/// one after another, the first six of them, and a layer named by a whole
/// paragraph buried what was said of it. F-370-Q1 (유저 2026-10-17: 「끝 줄을
/// 「경고 N가지」 버튼으로 — 누르면 같은 묶음 알림」): the import window's last
/// line was its first three warnings, joined.
///
/// And an export's, under its own [message]: what a file it wrote could not
/// hold — 🗣️I-117-Q2 (유저 2026-10-22): 「내보내기가 끝나면 무엇이
/// 빠졌는지 알린다(PSD 를 읽을 때 못 담은 것을 알리듯이)」.
///
/// The user's home in what a warning says is written `~` ([homeFolded],
/// card the-failed-copy-picker-and-file-errors-show-the-users-folder): a
/// file not read says its reader's error, and a sound not found its place.
/// What it is said of is a name, as the window names the file.
Future<void> showImportWarnings(
  BuildContext context, {
  required Key windowKey,
  required List<WarningLine> warnings,
  String? message,
}) {
  final alone = <String>[];
  final named = <String, List<String>>{};
  for (final (:about, says: said) in warnings) {
    final says = homeFolded(said);
    if (about == null) {
      alone.add(says);
    } else {
      (named[says] ??= []).add(about);
    }
  }
  return showAppNotice(
    context,
    windowKey: windowKey,
    title: AppText.strings.commonNotice,
    message: [message ?? AppText.strings.imLeftBehind, ...alone].join('\n'),
    details: [
      for (final MapEntry(key: says, value: names) in named.entries)
        NoticeDetails(names, heading: says, open: true, oneLineEach: true),
    ],
  );
}
