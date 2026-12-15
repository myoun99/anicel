import 'dart:io' show FileSystemException, Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/home_folded.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

/// 🗣️Card the-failed-copy-picker-and-file-errors-show-the-users-folder (유저
/// 2026-12-16: 「경로숨김은 디버그창에서만 숨긴단거야. 사용자가 보고
/// 판단하는 그런 창들은 투명하게 경로 보여야되.」): a sentence of a failed
/// file write or pick carries the error's own words, and a file's error
/// names its path — the real one whole, the user's home and all, in every
/// such sentence, in every language, whichever window says it: the user
/// reads it to judge. ↩️The home was written ~ in them (2026-12-15); the
/// fold is the debug window's alone now.
void main() {
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];

  test('every sentence that carries a file\'s error names its path whole, '
      'the user\'s home and all — no ~ stands for it', () {
    final sep = Platform.pathSeparator;
    final path = '$home${sep}Documents${sep}cut.anicel';
    expect(homeFolded(path), isNot(path), reason: 'a fold would change it');
    final error = FileSystemException('Cannot open file', path);
    for (final language in AppLanguage.values) {
      final strings = AppStrings.of(language);
      for (final (name, said) in [
        ('exFailed', strings.exFailed(error)),
        ('fileExportPlaceUnchosen', strings.fileExportPlaceUnchosen(error)),
        ('settingsExportNotWritten', strings.settingsExportNotWritten(error)),
        ('brExportNotWritten', strings.brExportNotWritten(error)),
        ('brImportPickFailed', strings.brImportPickFailed(error)),
      ]) {
        final where = '$name, ${language.name}';
        expect(said, contains("'$path'"), reason: where);
        expect(said, isNot(contains('~')), reason: where);
      }
    }
  }, skip: home == null);
}
