import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// `a-media-file-picked-from-the-android-downloads-tab-cannot-be-linked`
/// (검증/메인PC 2026-12-13, Galaxy Tab): a file the picker's Downloads tab
/// handed out as `msf:<id>` came in as a copy, with no Link, though its
/// MediaStore row named the file under Download/ — the same file picked
/// through the tablet's own storage came in by its path (PICK-7).
///
/// ⚠️A SOURCE PIN, because this suite runs no Android: it can say each id
/// shape is read; a pick coming in by its path is the tablet's to show.
void main() {
  final source = File(
    'android/app/src/main/kotlin/com/myoun/anicel/MainActivity.kt',
  ).readAsStringSync();

  test('a downloads-provider id is read for the row it points at before '
      'the media store is asked', () {
    final shared = sourceBodyOf(source, 'private fun sharedStoragePathFor(');
    final raw = shared.indexOf('documentId.startsWith("raw:")');
    final row = shared.indexOf('dataPathOf(downloadsRowFor(documentId))');
    final media = shared.indexOf('dataPathOf(mediaUriFor(uri))');
    expect(raw, greaterThanOrEqualTo(0));
    expect(row, greaterThan(raw));
    expect(media, greaterThan(row), reason: 'what no row answers goes on');
  });

  test('msf: is a MediaStore Files row, a bare number a DownloadManager '
      'one', () {
    final rows = sourceBodyOf(source, 'private fun downloadsRowFor(');
    expect(rows, contains('documentId.startsWith("msf:")'));
    expect(rows, contains('MediaStore.Files.getContentUri("external")'));
    expect(rows, contains('content://downloads/public_downloads'));
    expect(rows, contains('ContentUris.withAppendedId(table, it)'));
  });
}
