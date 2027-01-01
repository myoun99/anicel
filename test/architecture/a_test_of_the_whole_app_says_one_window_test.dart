import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/project_scratch_folder.dart';
import '../helpers/source_ledger.dart' show codeOfLines;

/// 🚨**A TEST OF THE WHOLE APP OPENS ONE WINDOW** — `openTestWindow`
/// (`test/helpers/test_window.dart`), never `setSurfaceSize`.
///
/// `setSurfaceSize` lays the app out in the size asked for and leaves the
/// window saying 800×600 (`MediaQuery.sizeOf`), so what stands where by the
/// window's size — a pill on this strip or on that — stands as no window of
/// either size has it: five files reported an overflow and a missing seat
/// that no user could see (board a-tests-window-says-another-size-than-the-
/// one-it-is-laid-in, 2026-12-26).
///
/// ⛔**A COUNT THAT GOES DOWN ALONE.** The files that do it today stay till
/// somebody is in them; a new one starts right.
void main() {
  /// How many files mount the app and lay it out by `setSurfaceSize` — 377
  /// when it was first counted, 2026-12-26.
  const stillLying = 387;

  /// ⚠️Exempt from its own scan: the files it plants are strings that hold
  /// the very calls.
  const itself = 'a_test_of_the_whole_app_says_one_window_test.dart';

  List<String> lyingUnder(String root) => [
    for (final file in dartFilesUnder(root))
      if (file.path.replaceAll(r'\', '/') case final path
          when !path.endsWith('/$itself'))
        if (codeOfLines(file.readAsStringSync()) case final code
            when code.contains('HomePage(') && code.contains('setSurfaceSize('))
          path,
  ];

  test('no more tests lay the whole app out in one size and tell it another', () {
    final lying = lyingUnder('test');
    expect(
      lying.length,
      lessThanOrEqualTo(stillLying),
      reason: 'a test that mounts the app asks for its window with '
          'openTestWindow(tester, size), which says the size it is laid out '
          'in. One of these is new:\n${lying.join('\n')}',
    );
    expect(
      lying.length,
      greaterThan(stillLying - 20),
      reason: 'many went to openTestWindow — lower the count to '
          '${lying.length}',
    );
  });

  test('the scan sees what it forbids, and nothing beside it', () {
    final planted = Directory.systemTemp.createTempSync('one-window');
    deleteAfterSessionEnds(planted);
    void plant(String name, String body) =>
        File('${planted.path}/$name').writeAsStringSync(body);
    const lays = '  tester.binding.setSurfaceSize(size);\n';
    const mounts = '  tester.pumpWidget(HomePage());\n';
    plant('both_test.dart', 'void main() {\n$lays$mounts}\n');
    plant('no_app_test.dart', 'void main() {\n$lays}\n');
    plant(
      'one_window_test.dart',
      'void main() {\n  openTestWindow(tester, size);\n$mounts}\n',
    );
    plant('said_test.dart', 'void main() {\n  // setSurfaceSize(\n$mounts}\n');
    expect(
      [for (final path in lyingUnder(planted.path)) path.split('/').last],
      ['both_test.dart'],
    );
  });
}
