import 'dart:io' show Directory, Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;

/// [text] with the user's home written `~` wherever a path in it begins
/// there: the folders under the home and the file's name stay, for finding
/// the cause.
///
/// ONE FOLD for every place a person reads a path off a window they may
/// send as a picture — on Windows the home is `C:\Users\<name>\…`, the
/// user's name:
/// - the debug window's caught errors, as they are heard (card
///   the-debug-windows-caught-row-can-show-a-files-place-Q1 = mask, 유저
///   2026-12-15 — `CaughtErrors.hear`);
/// - 🗣️the save-failure notice's 詳細 (card
///   the-save-failure-details-show-the-users-folder-Q1, 유저 2026-12-15:
///   「~ 로 접기」), the failed copy and the error alike;
/// - the rest of that family, every window that says a file's failure or
///   refusal (card
///   the-failed-copy-picker-and-file-errors-show-the-users-folder — the
///   law set by 관제 2026-12-15, 「a path the user READS on screen writes
///   the home as ~; a path an ACTION uses stays the real one」, the user's
///   word on it pending): the failed-copy picker's 詳細
///   (`_pickFailedCopy`), a caught file error (`showFileError`), an
///   import's or an export's warnings (`showImportWarnings`), the files an
///   open refused (`noticeUnsupportedFiles`), a viewer that could not open
///   its file (`viewerCouldNotOpen`), the error a sentence of a failed
///   write or pick carries (`AppStrings` — `_withTheError`) and a failed
///   export job's line;
/// - 🗣️of the paths shown as information, with no failure about them, the
///   debug window's maps rows only (`mappingLines` — card
///   the-failed-copy-picker-and-file-errors-show-the-users-folder-Q1 = c,
///   유저 2026-12-15: 「디버그창만 접음」). ⛔The media pool's hover keeps
///   the real path whole — where a linked file lies is what it is for.
///
/// ⛔Only what is SHOWN is folded: a path an action opens or backs up stays
/// the real one — `~` names no file. ↩️A path shown as information was
/// left for the user to say (same card) — said, above.
String homeFolded(String text) =>
    (debugHomesInstead?.map(_pathAt).nonNulls ?? _homes).fold(
      text,
      (folded, home) => folded.replaceAll(home, '~'),
    );

/// The homes a test names in the machine's stead; `null` (the default)
/// reads the machine's. A pin whose path is a real file in a temp folder
/// names that folder, and sees the fold on every machine — ↩️it was read
/// only where the temp stands under the home, so on Linux and macOS
/// (`/tmp`) it saw nothing (검증/메인PC 2026-12-15, card
/// the-failed-copy-picker-and-file-errors-show-the-users-folder).
@visibleForTesting
List<String>? debugHomesInstead;

/// The homes a path may begin with, each as it may be written — either
/// separator, and on Windows any case: `%USERPROFILE%`, `$HOME` (on iOS
/// the app's own container) and on Android, where neither is set, the
/// app's own folder. Read once, as `dart:io` tells them.
final List<RegExp> _homes = [
  for (final home in [
    Platform.environment['USERPROFILE'],
    Platform.environment['HOME'],
    if (Platform.isAndroid) Directory.systemTemp.parent.path,
  ])
    ?_pathAt(home),
];

/// [home] wherever it starts a path: not inside a longer folder's name
/// on either side. None for a home of fewer than two parts (`/`, `C:`),
/// which would fold what is no one's.
RegExp? _pathAt(String? home) {
  final parts = (home ?? '').split(RegExp(r'[\\/]'));
  while (parts.isNotEmpty && parts.last.isEmpty) {
    parts.removeLast();
  }
  if (parts.length < 2) {
    return null;
  }
  return RegExp(
    '(?<![\\w.\\-])${parts.map(RegExp.escape).join(r'[\\/]')}'
    r'''(?=[\\/'"\s,;)\]]|$)''',
    caseSensitive: !Platform.isWindows,
  );
}
