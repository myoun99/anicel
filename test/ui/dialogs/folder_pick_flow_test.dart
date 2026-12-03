import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/app_documents.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart'
    show ProviderDocument;
import 'package:anicel/src/ui/dialogs/folder_pick_flow.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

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
              result = (await pickFolderGrantForUser(context))?.path;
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

  group('a folder with no path — a Google Drive folder, which Android\'s '
      'folder window lists — is the CALLER\'s to take '
      '(handing-many-outputs-to-a-drive-folder-is-refused-on-android, 유저 '
      '2026-12-04: 「지금은 가능한걸 불가능하다고 닫아버리고있는거같아서」)', () {
    const drive = ProviderDocument(
      uri: 'content://drive/tree/Out',
      name: 'Out',
    );
    const asDocument = FolderGrant.providerDocument(
      drive,
      kind: GrantKind.folder,
    );

    /// The flow on Android with its grant, the window answering [answer]:
    /// what it answered, and what it said — the texts of the window it put
    /// up, closed so the flow can finish.
    Future<({FolderGrant? grant, List<String> said})> pickAs(
      WidgetTester tester,
      FolderGrant answer, {
      required bool acceptsDocuments,
    }) async {
      debugOperatingSystemOverride = 'android';
      AppStorage.debugAllFilesAccessOverride = true;
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async =>
          answer;
      FolderGrant? grant;
      var done = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                grant = await pickFolderGrantForUser(
                  context,
                  acceptsDocuments: acceptsDocuments,
                );
                done = true;
              },
              child: const Text('pick'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      // Every text on the screen but the button's own — a window's title
      // among them, which is a kind of `Text` (`EllipsisText`) and so no
      // match for `find.byType(Text)`.
      final said = [
        for (final text in tester.widgetList<Text>(
          find.byWidgetPredicate((widget) => widget is Text),
        ))
          if (text.data case final data? when data != 'pick') data,
      ];
      final close = find.text(AppText.strings.commonClose);
      if (close.evaluate().isNotEmpty) {
        await tester.tap(close);
        await tester.pumpAndSettle();
      }
      expect(done, isTrue, reason: 'the flow answered rather than hanging');
      return (grant: grant, said: said);
    }

    testWidgets('one that works through documents gets it, and nothing is '
        'said', (tester) async {
      final picked = await pickAs(tester, asDocument, acceptsDocuments: true);
      expect(picked.grant?.document, drive);
      expect(picked.said, isEmpty);
    });

    testWidgets('🗣️one that needs a path — a relink — is told the cause '
        'alone: the location has no path, and no way round it (유저 '
        '2026-12-04: 「앱이 바뀌면 낡는메시지 말고, 그냥 원인만 심플하게」)', (
      tester,
    ) async {
      final picked = await pickAs(tester, asDocument, acceptsDocuments: false);
      final strings = AppText.strings;
      expect(picked.grant, isNull);
      expect(
        picked.said,
        containsAll([strings.folderNoPathTitle, strings.folderNoPathMessage]),
      );
    });

    testWidgets('a place that refused is said as that — not as a window '
        'that did not open', (tester) async {
      final picked = await pickAs(
        tester,
        const FolderGrant.refused(),
        acceptsDocuments: true,
      );
      final strings = AppText.strings;
      expect(picked.grant, isNull);
      expect(picked.said, contains(strings.placeRefused));
      expect(picked.said, isNot(contains(strings.folderPickUnavailable)));
    });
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

  test('a folder window misses Google Drive on iOS alone — where the order '
      'line warns of it; Android\'s lists Drive and its folder is poured '
      'into (handing-many-outputs-to-a-drive-folder-is-refused-on-android, '
      'the Galaxy Tab, 유저 2026-12-04)', () {
    expect(aFolderWindowMissesGoogleDriveOn('ios'), isTrue);
    for (final os in const ['android', 'windows', 'macos', 'linux']) {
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
