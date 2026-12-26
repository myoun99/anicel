import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/app_documents.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/folder_pick_flow.dart';

import '../../helpers/temp_dir.dart';

/// [handOverFilesForUser] on each road (drive-folder-windows-Q1 · F-221):
/// which window a road opens, what that window needs before it can, and
/// that what it placed stands where it said. Every road is reached from the
/// Windows workstation through the OS seam.
///
/// A desktop has no road — it is asked before anything is made — and that
/// is pinned where the roads are named (`folder_pick_flow_test.dart`). A
/// window that is BACKED OUT OF is asked about on every road alike, and
/// that law has its own file (`a_backed_out_hand_over_is_asked_about_test`)
/// — iOS's road among them, which the export window drives besides
/// (`finished_outputs_are_handed_over_test`). Here a backed-out window is
/// only ever let go ([letGo]), to see what it left.
void main() {
  late Directory temp;
  late Directory picked;
  late String file;
  late String folder;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('qa-hand-over-roads');
    picked = Directory('${temp.path}/picked')..createSync();
    file = (File('${temp.path}/frame_0001.png')..writeAsStringSync('a')).path;
    folder = (Directory('${temp.path}/CUT001')..createSync()).path;
    File('$folder/0001.png').writeAsStringSync('b');
  });

  tearDown(() {
    debugOperatingSystemOverride = null;
    AppStorage.debugAllFilesAccessOverride = null;
    FolderPicker.debugFolderPicker = null;
    FolderPicker.debugFileExporter = null;
    FolderPicker.debugFilesExporter = null;
    deleteTempQuietly(temp);
  });

  /// What the hand-over answered, once it has — null while a window of its
  /// own still waits for the user.
  HandOver? handed;

  /// The name the hand-over says ONE file landed under — null when it says
  /// none.
  String? landed() => (handed! as HandOverPlaced).loneFileName;

  /// Where the hand-over says each file can be read from.
  List<String> read() => (handed! as HandOverPlaced).files;

  /// Hands [paths] over from a mounted context and answers what came of it.
  Future<HandOver?> handOver(WidgetTester tester, List<String> paths) async {
    handed = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              handed = await handOverFilesForUser(context, paths: paths);
            },
            child: const Text('hand over'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('hand over'));
    await tester.pumpAndSettle();
    return handed;
  }

  /// Lets the outputs of a backed-out window go, at the question it is
  /// asked.
  Future<void> letGo(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey<String>('hand-over-pending-discard')),
    );
    await tester.pumpAndSettle();
  }

  /// Android's windows, counted: the save window that takes one file, and
  /// the folder window answering [picked] — or backed out of.
  ({List<String> saved, List<String?> askedFolder}) androidWindows({
    bool folderBackedOut = false,
  }) {
    debugOperatingSystemOverride = 'android';
    AppStorage.debugAllFilesAccessOverride = true;
    final saved = <String>[];
    final askedFolder = <String?>[];
    FolderPicker.debugFileExporter = ({
      required String sourcePath,
      String? suggestedName,
    }) async {
      saved.add(sourcePath);
      return FolderGrant.granted(path: sourcePath, kind: GrantKind.file);
    };
    FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
      askedFolder.add(initialDirectory);
      return folderBackedOut
          ? const FolderGrant.cancelled()
          : FolderGrant.granted(path: picked.path);
    };
    return (saved: saved, askedFolder: askedFolder);
  }

  testWidgets('Android: ONE file goes through the save window', (
    tester,
  ) async {
    final windows = androidWindows();

    expect(await handOver(tester, [file]), isA<HandOverPlaced>());
    expect(windows.saved, [file]);
    expect(windows.askedFolder, isEmpty, reason: 'one file asks no folder');
    expect(read(), [file], reason: 'where the window placed it');
  });

  testWidgets('🎯Android: ONE file is handed over with NO All-Files grant — '
      'it is poured where the save window says and never written again, so '
      'nothing of it needs a real path', (tester) async {
    final windows = androidWindows();
    AppStorage.debugAllFilesAccessOverride = false;

    expect(await handOver(tester, [file]), isA<HandOverPlaced>());

    expect(windows.saved, [file]);
    expect(
      find.byKey(const ValueKey<String>('storage-grant-dialog')),
      findsNothing,
    );
  });

  testWidgets('Android: SEVERAL outputs still need it — a folder is written '
      'into through its real path — and are told so, not moved', (
    tester,
  ) async {
    final windows = androidWindows();
    AppStorage.debugAllFilesAccessOverride = false;

    await handOver(tester, [file, folder]);

    expect(
      find.byKey(const ValueKey<String>('storage-grant-dialog')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('storage-grant-cancel')));
    await tester.pumpAndSettle();
    await letGo(tester);

    expect(handed, isA<HandOverDeclined>());
    expect(windows.askedFolder, isEmpty, reason: 'the window never opened');
    expect(File(file).existsSync(), isTrue);
  });

  testWidgets('🎯Android: SEVERAL outputs are asked ONE folder window and '
      'moved into the folder it answers — a folder among them whole', (
    tester,
  ) async {
    final windows = androidWindows();

    expect(await handOver(tester, [file, folder]), isA<HandOverPlaced>());

    expect(windows.askedFolder, hasLength(1));
    expect(windows.saved, isEmpty, reason: 'the save window takes one file');
    expect(File('${picked.path}/frame_0001.png').readAsStringSync(), 'a');
    expect(File('${picked.path}/CUT001/0001.png').readAsStringSync(), 'b');
    expect(File(file).existsSync(), isFalse, reason: 'moved, not copied');
    expect(Directory(folder).existsSync(), isFalse);
  });

  testWidgets('Android: a folder window backed out of has moved nothing', (
    tester,
  ) async {
    androidWindows(folderBackedOut: true);

    await handOver(tester, [file, folder]);
    await letGo(tester);

    expect(handed, isA<HandOverDeclined>());
    expect(File(file).existsSync(), isTrue);
    expect(File('$folder/0001.png').existsSync(), isTrue);
    expect(picked.listSync(), isEmpty);
  });

  testWidgets('Android: ONE folder is not one file — it is asked the folder '
      'window, not put through the save window', (tester) async {
    final windows = androidWindows();

    expect(await handOver(tester, [folder]), isA<HandOverPlaced>());

    expect(windows.saved, isEmpty);
    expect(windows.askedFolder, hasLength(1));
    expect(File('${picked.path}/CUT001/0001.png').readAsStringSync(), 'b');
    expect(landed(), isNull, reason: 'a folder window names no lone file');
    expect(
      [for (final path in read()) File(path).readAsStringSync()],
      ['b'],
      reason: 'the file in it, where it stands in the folder',
    );
  });

  /// iOS's windows, counted: the export picker — which takes a copy, and
  /// keeps it beside a file of the same name under a name of its own, as
  /// iOS does — and the folder window answering [picked].
  ({List<List<String>> exported, List<String?> askedFolder}) iosWindows() {
    debugOperatingSystemOverride = 'ios';
    final exported = <List<String>>[];
    final askedFolder = <String?>[];
    FolderPicker.debugFilesExporter = (sourcePaths) async {
      exported.add(sourcePaths);
      final kept = '${picked.path}/frame_0001 2.png';
      File(sourcePaths.single).copySync(kept);
      return FolderGrant.granted(path: kept, kind: GrantKind.file);
    };
    FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
      askedFolder.add(initialDirectory);
      return FolderGrant.granted(path: picked.path);
    };
    return (exported: exported, askedFolder: askedFolder);
  }

  testWidgets('🎯iOS: ONE file goes through the export picker, and the name '
      'it landed under is heard — the window\'s, not the one it was made '
      'under (H112)', (tester) async {
    final windows = iosWindows();

    expect(await handOver(tester, [file]), isA<HandOverPlaced>());

    expect(windows.exported, [
      [file],
    ]);
    expect(windows.askedFolder, isEmpty);
    expect(landed(), 'frame_0001 2.png');
    expect(read(), [
      file,
    ], reason: 'where it landed is not the app\'s to read — the file it was '
        'made as is');
  });

  testWidgets('🎯iOS: SEVERAL outputs are asked ONE folder window and moved '
      'into it — the export picker, which replaces no file of the same '
      'name, never opens (H112-Q1, 유저 2026-11-30: 「복수는 폴더쪽」)', (
    tester,
  ) async {
    File('${picked.path}/frame_0001.png').writeAsStringSync('old');
    final windows = iosWindows();

    expect(await handOver(tester, [file, folder]), isA<HandOverPlaced>());

    expect(windows.askedFolder, hasLength(1));
    expect(windows.exported, isEmpty);
    expect(
      File('${picked.path}/frame_0001.png').readAsStringSync(),
      'a',
      reason: 'the file of the same name is replaced',
    );
    expect(File('${picked.path}/CUT001/0001.png').readAsStringSync(), 'b');
    expect(landed(), isNull);
  });
}
