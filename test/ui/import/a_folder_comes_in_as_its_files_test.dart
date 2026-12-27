// A FOLDER COMES IN AS ITS FILES (H93).
//
// 🗣️유저 2026-11-26: 「폴더열기로 할 시 지금 컷 규칙 뭔가 지정해서 열텐데,
// 그거말고 그냥 여러파일선택 임포트를 폴더전체로 확장시킨느낌으로 작동해서
// 규칙 따로 안두고 파일열기 로직 그대로 사용하도록. 진짜 단순하게 폴더
// 모든내용 선택해서 임포트한단게 끝」 · Q1: 「그 폴더 바로 안의 파일만」.
//
// So a folder handed to the one door is the files directly inside it,
// picked together: each goes where it would go — the rows those files
// would give the import window, what they would bring in, and every other
// kind where a pick sends it. Each case is measured against the files
// themselves handed over — the same rows, the same layers, the same roads.
//
// ↩️What they bring stood in the open cut, as the files' does: the folder is
// a bundle of its own in the window, and a cut of its own once it is in
// (I-233, 유저 2026-12-21: 「폴더열기는 폴더 하나를 폴더타입 컷으로서
// 만들어서 들이도록」 — folders_stand_as_bundles_test.dart).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/home_folded.dart';
import 'package:anicel/src/services/persistence/file_type_groups.dart'
    show openableExtensions;
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/menu/opened_files_door.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-folder-files');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  final sep = Platform.pathSeparator;

  /// A folder `cut` holding `A1` · `A2` — one numbered run, two pictures of
  /// one size — `B1` alone, a brush file, a file nothing opens, and a
  /// folder `sub` with a picture of its own; answers the folder and the
  /// three pictures directly inside it, spelled as a pick hands them
  /// ([handedFile]).
  Future<({String folder, List<String> pictures, String inner})> writeFolder(
    WidgetTester tester,
  ) async => (await tester.runAsync(() async {
    await File('${tempDir.path}${sep}cut${sep}Pack.abr')
        .create(recursive: true)
        .then((file) => file.writeAsBytes(const [7, 7]));
    final a1 = await writeSolidPng(tempDir, 'cut${sep}A1.png');
    final a2 = await writeSolidPng(
      tempDir,
      'cut${sep}A2.png',
      rgba: 0x445566FF,
    );
    final b1 = await writeSolidPng(
      tempDir,
      'cut${sep}B1.png',
      rgba: 0x778899FF,
    );
    final inner = await writeSolidPng(tempDir, 'cut${sep}sub${sep}C1.png');
    await File('${tempDir.path}${sep}cut${sep}notes.xyz').writeAsString('-');
    return (
      folder: '${tempDir.path}${sep}cut',
      pictures: [for (final file in [a1, a2, b1]) handedFile(file).path!],
      inner: handedFile(inner).path!,
    );
  }))!;

  /// The window on what the one door hands it of [handed], once the run
  /// among them is measured — its row is named by its span then (🗣️H95) —
  /// and its rows by path and name.
  Future<({EditorSessionManager session, List<(String, String)> rows})> open(
    WidgetTester tester,
    List<FolderGrant> handed,
  ) async {
    final sorted = await sortOpened(handed);
    final picked = intoTheImportWindow(sorted);
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(
            session: s,
            picked: picked,
            folders: foldersIntoTheImportWindow(sorted),
          ),
        ),
      ),
    );
    await tester.pump();
    List<(String, String)> rows() => [
      for (final row in tester
          .widget<ImportFileTable>(find.byType(ImportFileTable))
          .rows)
        if (row.bundle == null) (row.path, row.name),
    ];
    final span = AppText.strings.imRunSpan('A1', 'A2', 2);
    expect(
      await settleAsync(
        tester,
        () => rows().any((row) => row.$2 == span),
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: '⛔fixture: the run is measured',
    );
    return (session: s, rows: rows());
  }

  /// What Import brings into [s]'s open cut, by each new layer's name and
  /// how many frames it holds.
  Future<List<(String, int)>> place(
    WidgetTester tester,
    EditorSessionManager s,
  ) async {
    final before = {for (final layer in s.requireActiveCut.layers) layer.id};
    List<(String, int)> added() => [
      for (final layer in s.requireActiveCut.layers)
        if (!before.contains(layer.id)) (layer.name, layer.frames.length),
    ];
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await settleAsync(tester, () => added().isNotEmpty);
    await tester.pumpAndSettle();
    return added();
  }

  testWidgets('a folder lists the rows its files picked together list — a '
      'numbered run among them one row, named by its span', (tester) async {
    final cut = await writeFolder(tester);
    final picked = await open(tester, [
      for (final file in cut.pictures) handedFile(file),
    ]);
    await tester.pumpWidget(const SizedBox());

    final folder = await open(tester, await handedPaths([cut.folder]));

    expect(folder.rows, picked.rows);
    expect(
      [for (final (_, name) in folder.rows) name],
      [AppText.strings.imRunSpan('A1', 'A2', 2), 'B1'],
    );
  });

  testWidgets('only the files directly inside it come in: a folder inside '
      'it brings nothing, and a file nothing opens is no row', (
    tester,
  ) async {
    final cut = await writeFolder(tester);
    final folder = await open(tester, await handedPaths([cut.folder]));

    final listed = [for (final (path, _) in folder.rows) path];
    expect(listed, isNot(contains(cut.inner)));
    expect(
      listed.where((path) => path.endsWith('notes.xyz')),
      isEmpty,
    );
  });

  testWidgets('Import brings in what the files picked together bring — in a '
      'cut of its own', (tester) async {
    final cut = await writeFolder(tester);
    final picked = await open(tester, [
      for (final file in cut.pictures) handedFile(file),
    ]);
    final fromFiles = await place(tester, picked.session);
    await tester.pumpWidget(const SizedBox());

    final folder = await open(tester, await handedPaths([cut.folder]));
    final stoodIn = folder.session.requireActiveCut.id;
    final fromFolder = await place(tester, folder.session);

    expect(folder.session.requireActiveCut.id, isNot(stoodIn));
    expect(fromFolder, containsAll(fromFiles));
    expect(fromFiles, unorderedEquals([('A', 2), ('B', 1)]));
  });

  /// What the one door did with [handed], in the order it did it: each
  /// road by its name and what it got, each notice by what it said — the
  /// window's by the files it got, a folder's grant (its token) left out.
  Future<List<String>> knock(
    WidgetTester tester,
    List<FolderGrant> handed,
  ) async {
    final done = <String>[];
    Future<String?> brought(String road, String name) async {
      done.add('$road: $name');
      return '$road from $name';
    }

    final door = OpenedFilesDoor(
      openProjects: (picks) async =>
          done.add('projects: ${[for (final pick in picks) pick.path]}'),
      importWindow:
          (
            picked, {
            required folders,
            required ownRowTexts,
            required toPool,
          }) async => done.add(
            'window: ${[
              for (final grant in picked)
                if (grant.kind == GrantKind.file) grant.path,
            ]}',
          ),
      bringBrushes: (name, _) => brought('brushes', name),
      bringFont: (_) => brought('fonts', 'a font'),
      bringShortcuts: (files) async => [
        for (final file in files) (await brought('shortcuts', file.name))!,
      ],
      bringPresets: (name, _) => brought('presets', name),
      bringFxPlugins: (name, _) => brought('fx plugins', name),
    );
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await door.open(context, handed);
                finished = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await settleAsync(
      tester,
      () => finished,
      everyFrame: () async {
        await tester.pump();
        final close = find.byKey(const ValueKey<String>('app-notice-close'));
        if (close.evaluate().isNotEmpty) {
          final notice = tester.widget<AppConfirmDialog>(
            find.byType(AppConfirmDialog),
          );
          done.add(
            'notice: ${notice.message} '
            '${[for (final list in notice.details) ...list.lines]}',
          );
          await tester.tap(close);
          await tester.pump();
        }
      },
    );
    expect(finished, isTrue, reason: 'the door finished');
    return done;
  }

  // 🗣️H93 「파일열기 로직 그대로」: no kind is set aside because it came in a
  // folder — each takes the road a pick of it takes.
  testWidgets('🎯through the one door a folder does what picking its files '
      'together does — a brush to the brushes, a file nothing opens named, '
      'the pictures into the window', (tester) async {
    // The temp is the home here, so a fold would change the path the
    // refusal names on every machine — not only where the temp stands under
    // the user's home.
    debugHomesInstead = [tempDir.path];
    addTearDown(() => debugHomesInstead = null);
    final cut = await writeFolder(tester);
    final files = [
      for (final name in ['A1.png', 'A2.png', 'B1.png', 'notes.xyz'])
        handedFile('${cut.folder}$sep$name'),
      handedFile('${cut.folder}${sep}Pack.abr'),
    ];

    final fromFiles = await knock(tester, files);
    await tester.pumpWidget(const SizedBox());
    final fromFolder = await knock(tester, await handedPaths([cut.folder]));

    expect(fromFiles, [
      // The refusal names its file by its real path whole, the user's home
      // and all (🗣️유저 2026-12-16; ↩️it was written ~), as the window is
      // handed the real paths.
      'notice: ${AppText.strings.unsupportedFileMessage(openableExtensions)} '
          '${[files[3].path!]}',
      'brushes: Pack.abr',
      'notice: brushes from Pack.abr []',
      'window: ${[for (final file in files.take(3)) file.path]}',
    ], reason: '⛔premise: what the pick does');
    expect(fromFolder, fromFiles);
  });
}
