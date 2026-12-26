@TestOn('vm')
library;

import 'dart:io';

import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/temp_dir.dart';

/// Card a-tests-teardown-takes-the-coordinators-stand-in-away-on-a-mac:
/// the_coordinators_stand_ins.dart has the law and what was red.
void main() {
  var askedInSetUpAll = false;
  setUpAll(
    () async =>
        askedInSetUpAll = await FolderPicker.touchFileCoordinated('any'),
  );

  test('what a file does before its first test has the stand-ins', () {
    expect(askedInSetUpAll, isTrue);
  });

  group('what a test installs over the coordinator goes with it:', () {
    test('one that refuses all it is asked', () async {
      FolderPicker.debugCoordinatedReplacer =
          ({required sourcePath, required destinationPath}) async => false;
      FolderPicker.debugCoordinatedInPlaceReader = (_) async => false;
      FolderPicker.debugCoordinatedToucher = (_) async => false;

      expect(await FolderPicker.touchFileCoordinated('any'), isFalse);
    });

    test('🚨the next has the stand-ins again', () async {
      final folder = Directory.systemTemp.createTempSync('anicel-stand-ins');
      addTearDown(() => deleteTempQuietly(folder));
      final from = File('${folder.path}/from')..writeAsStringSync('new');
      final to = File('${folder.path}/to')..writeAsStringSync('old');

      expect(
        await FolderPicker.replaceFileCoordinated(
          sourcePath: from.path,
          destinationPath: to.path,
        ),
        isTrue,
      );
      expect(to.readAsStringSync(), 'new');
      expect(await FolderPicker.readInPlaceCoordinated(to.path), isTrue);
      expect(await FolderPicker.touchFileCoordinated(to.path), isTrue);
    });
  });

  test('⛔no test sets one to null — on a Mac that asks the real coordinator, '
      'which no test has', () {
    final taken = [
      for (final file in dartFilesUnder('test'))
        for (final seam in standInsTakenAway(file.readAsStringSync()))
          '${file.path}: $seam',
    ];

    expect(
      taken,
      isEmpty,
      reason:
          'nothing has to take a stand-in out: every test starts with them '
          'again. A test that wants no coordinator fakes a platform without '
          'one (FolderPicker.debugOperatingSystem)',
    );
  });

  test('the scan sees a plant', () {
    expect(
      standInsTakenAway(
        [
          for (final seam in stoodInFor) 'FolderPicker.$seam =\n    null;',
          'FolderPicker.${stoodInFor.first} = stands;',
          'FolderPicker.debugCoordinatedReader = null;',
        ].join('\n'),
      ),
      stoodInFor,
    );
  });
}

/// The seams the stand-ins are set at — read of the helper that sets them,
/// so one more is watched as it is added.
final stoodInFor = [
  for (final set in RegExp(r'FolderPicker\.(debug\w+) =').allMatches(
    File('test/helpers/the_coordinators_stand_ins.dart').readAsStringSync(),
  ))
    set.group(1)!,
];

/// Those of [stoodInFor] that [text] sets to null.
List<String> standInsTakenAway(String text) => [
  for (final seam in stoodInFor)
    for (final _ in RegExp('$seam\\s*=\\s*null\\b').allMatches(text)) seam,
];
