import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🗣️H112 (유저 2026-11-30, the Galaxy Tab): a PNG saved beside a 1.png
/// stood as 「1.png (1)」, and the real 1.png was greyed out in the window.
/// Android's save window was told every file was 「any bytes」
/// (`application/octet-stream`), so the provider took the whole name for
/// the name — the extension included — and listed a PNG as a file of
/// another type.
///
/// The window is told the type of the extension, by the system's own table;
/// a name whose extension the table lacks — the project's own, `.anicel` —
/// is made as any bytes, as every name was: an unknown type makes some
/// providers refuse to create at all.
///
/// ⚠️A SOURCE PIN, because no machine this suite runs on is a tablet: it
/// can say what the window is told; what the provider names the file is
/// the device's to show.
void main() {
  final activity = File(
    'android/app/src/main/kotlin/com/myoun/anicel/MainActivity.kt',
  ).readAsStringSync();

  test('the save window is told the type of the name it offers', () {
    final export = sourceBodyOf(activity, 'private fun exportFile(');
    expect(export, contains('Intent.ACTION_CREATE_DOCUMENT'));
    expect(export, contains('type = documentTypeOf(title)'));
    expect(export, contains('putExtra(Intent.EXTRA_TITLE, title)'));
    expect(
      export,
      isNot(contains('"application/octet-stream"')),
      reason: 'every file made as any bytes is the bug itself',
    );
  });

  test('the type is the extension\'s, by the system\'s table — any bytes '
      'only where the table has none', () {
    final type = sourceBodyOf(activity, 'private fun documentTypeOf(');
    expect(type, contains("substringAfterLast('.', \"\").lowercase()"));
    expect(
      type,
      contains('MimeTypeMap.getSingleton()'),
    );
    expect(type, contains('.getMimeTypeFromExtension(extension)'));
    expect(type, contains('?: "application/octet-stream"'));
  });
}
