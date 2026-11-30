import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/app_documents.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/folder_pick_flow.dart';

/// PICK-2: the storage gate in front of the folder picker.
///
/// Android resolves the system tree back to a real path, and that probe
/// fails without the All-Files grant — so a pick made without it refuses
/// every folder and blames the folder. The gate raises the grant notice
/// instead, and it is the piece the round left uncovered: its only test
/// consumer was the in-app browser, which the same round deleted.
///
/// Both branches are unreachable from the Windows workstation this app is
/// written on, so the flow reads its OS through a seam.
void main() {
  late List<String?> picked;

  setUp(() {
    picked = [];
    FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
      picked.add(initialDirectory);
      return const FolderGrant.granted(path: '/picked/folder');
    };
  });

  tearDown(() {
    FolderPicker.debugFolderPicker = null;
    FolderPicker.debugOperatingSystem = null;
    debugOperatingSystemOverride = null;
    AppStorage.debugAllFilesAccessOverride = null;
  });

  /// Runs the flow from a mounted context and returns what it answered.
  Future<String?> runFlow(WidgetTester tester) async {
    String? result;
    var done = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await pickFolderForUser(context);
              done = true;
            },
            child: const Text('pick'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('pick'));
    await tester.pumpAndSettle();
    // The notice is modal: dismiss it so the awaiting flow can finish.
    final close = find.byKey(const ValueKey<String>('storage-grant-cancel'));
    if (close.evaluate().isNotEmpty) {
      await tester.tap(close);
      await tester.pumpAndSettle();
    }
    expect(done, isTrue, reason: 'the flow answered rather than hanging');
    return result;
  }

  testWidgets('Android without the grant is told, and the picker never '
      'opens', (tester) async {
    debugOperatingSystemOverride = 'android';
    AppStorage.debugAllFilesAccessOverride = false;

    final result = await runFlow(tester);

    expect(result, isNull);
    expect(
      picked,
      isEmpty,
      reason: 'opening the picker first would refuse every folder and read '
          'as the folder being wrong',
    );
  });

  testWidgets('Android WITH the grant goes straight to the picker', (
    tester,
  ) async {
    debugOperatingSystemOverride = 'android';
    AppStorage.debugAllFilesAccessOverride = true;

    expect(await runFlow(tester), '/picked/folder');
    expect(picked, hasLength(1));
  });

  testWidgets('every other platform ignores the grant entirely', (
    tester,
  ) async {
    // The refused grant is the trap: a gate that forgot to check WHICH
    // platform it is on would stop a desktop pick dead, and desktop has no
    // grant to go and turn on.
    AppStorage.debugAllFilesAccessOverride = false;

    for (final os in const ['windows', 'macos', 'linux', 'ios']) {
      debugOperatingSystemOverride = os;
      picked.clear();
      expect(await runFlow(tester), '/picked/folder', reason: os);
      expect(picked, hasLength(1), reason: os);
    }
  });

  test('the gate is Android and nothing else', () {
    expect(folderPickNeedsStorageGrant('android'), isTrue);
    for (final os in const ['ios', 'macos', 'windows', 'linux', 'fuchsia']) {
      expect(folderPickNeedsStorageGrant(os), isFalse, reason: os);
    }
  });

  test('finished outputs reach the user by the window their COUNT takes: '
      'one file — the OS\'s own window for one (iOS\'s export picker, '
      'Android\'s save window); several — a folder window, on both (H112-Q1, '
      '유저 2026-11-30: 「단일파일은 일반저장, 복수는 폴더쪽」)', () {
    expect(handOverRoadFor('ios', oneFile: true), HandOverRoad.exportPicker);
    expect(handOverRoadFor('android', oneFile: true), HandOverRoad.saveWindow);
    for (final os in const ['ios', 'android']) {
      expect(
        handOverRoadFor(os, oneFile: false),
        HandOverRoad.folderWindow,
        reason: os,
      );
    }
  });

  test('a folder window misses Google Drive on the two mobiles, and on no '
      'desktop — where the order line warns of it', () {
    for (final os in const ['ios', 'android']) {
      expect(aFolderWindowMissesGoogleDriveOn(os), isTrue, reason: os);
    }
    for (final os in const ['windows', 'macos', 'linux']) {
      expect(aFolderWindowMissesGoogleDriveOn(os), isFalse, reason: os);
    }
  });

  test('⛔a desktop has no road for finished outputs — it is asked before '
      'anything is made, so nothing waits for a window there', () {
    for (final os in const ['macos', 'windows', 'linux']) {
      for (final oneFile in const [true, false]) {
        expect(
          outputsAskedTheirPlaceFirst(os, oneFile: oneFile),
          isTrue,
          reason: os,
        );
        expect(
          () => handOverRoadFor(os, oneFile: oneFile),
          throwsStateError,
          reason: os,
        );
      }
    }
  });

  test('the ORDER is the OS\'s. ONE file is asked first where a save window '
      'answers with a path — the desktops, macOS among them — and SEVERAL '
      'everywhere, iOS too (H112-Q1)', () {
    for (final os in const ['windows', 'linux', 'macos']) {
      expect(outputsAskedTheirPlaceFirst(os, oneFile: true), isTrue);
    }
    for (final os in const ['windows', 'linux', 'macos', 'android', 'ios']) {
      expect(
        outputsAskedTheirPlaceFirst(os, oneFile: false),
        isTrue,
        reason: os,
      );
    }
    for (final os in const ['android', 'ios']) {
      expect(
        outputsAskedTheirPlaceFirst(os, oneFile: true),
        isFalse,
        reason: os,
      );
    }
  });

  test('🚨a file handed over and never written again goes the export '
      'window\'s road for one file on every platform — a Mac asks its save '
      'window first like Windows, not the iPad\'s make-first (F-221 ③, 유저 '
      '2026-10-06: 「맥도 그럼 윈도랑 통일할수있으면 통일」)', () {
    for (final os in const ['windows', 'linux', 'macos', 'ios', 'android']) {
      FolderPicker.debugOperatingSystem = os;
      expect(
        writtenFileIsStagedFirst,
        !outputsAskedTheirPlaceFirst(os, oneFile: true),
        reason: os,
      );
    }
    FolderPicker.debugOperatingSystem = 'macos';
    expect(
      writtenFileIsStagedFirst,
      isFalse,
      reason: 'the Mac\'s, which made first until 2026-10-15',
    );
  });
}
