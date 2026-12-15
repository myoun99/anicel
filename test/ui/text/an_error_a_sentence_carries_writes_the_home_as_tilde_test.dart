import 'dart:io' show FileSystemException, Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

/// Card the-failed-copy-picker-and-file-errors-show-the-users-folder: a
/// sentence of a failed file write or pick carries the error's own words,
/// and a file's error names its path — the user's home, on Windows their
/// name, is written ~ in every such sentence, in every language, whichever
/// window says it.
void main() {
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];

  test('every sentence that carries a file\'s error writes the user\'s home '
      'as ~ — the folders under it and the file\'s name stay', () {
    final sep = Platform.pathSeparator;
    final error = FileSystemException(
      'Cannot open file',
      '$home${sep}Documents${sep}cut.anicel',
    );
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
        expect(
          said,
          contains("'~${sep}Documents${sep}cut.anicel'"),
          reason: where,
        );
        expect(said, isNot(contains(home)), reason: where);
      }
    }
  }, skip: home == null);
}
