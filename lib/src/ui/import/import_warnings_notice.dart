import 'package:flutter/widgets.dart';

import '../../models/import/import_warning.dart' show ImportWarning;
import '../dialogs/app_confirm_dialog.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart' show ImportWarningWords, WarningLine;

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
/// 🗣️A path in what a warning says is the real one whole, the user's home
/// and all — a file not read says its reader's error, and a sound not found
/// its place, and the user reads it to judge (유저 2026-12-16, card
/// the-failed-copy-picker-and-file-errors-show-the-users-folder: 「사용자가
/// 보고 판단하는 그런 창들은 투명하게 경로 보여야되」). ↩️It wrote the
/// home `~` (2026-12-15) — the fold is the debug window's alone now
/// (`homeFolded`).
Future<void> showImportWarnings(
  BuildContext context, {
  required Key windowKey,
  required List<WarningLine> warnings,
  String? message,
}) {
  final alone = <String>[];
  final named = <String, List<String>>{};
  for (final (:about, :says) in warnings) {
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

/// What a file the app wrote left out of it ([leftOut]) — the export
/// window's files and 「다른 이름으로 저장」's picture (F-716: a PSD is one of
/// its formats now) said in the one notice, once the file is out. Nothing
/// when nothing was (I-117-Q2 above).
Future<void> showWhatTheFileLeftOut(
  BuildContext context,
  List<ImportWarning> leftOut,
) async {
  if (leftOut.isEmpty) {
    return;
  }
  await showImportWarnings(
    context,
    windowKey: const ValueKey<String>('export-left-out-notice'),
    message: AppText.strings.exLeftOutOfTheFile,
    warnings: [
      for (final warning in leftOut) warning.partsFor(AppText.language),
    ],
  );
}
