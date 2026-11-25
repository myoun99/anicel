// A FOLDER COMES IN AS ITS FILES (H93).
//
// 🗣️유저 2026-11-26: 「폴더열기로 할 시 지금 컷 규칙 뭔가 지정해서 열텐데,
// 그거말고 그냥 여러파일선택 임포트를 폴더전체로 확장시킨느낌으로 작동해서
// 규칙 따로 안두고 파일열기 로직 그대로 사용하도록. 진짜 단순하게 폴더
// 모든내용 선택해서 임포트한단게 끝」 · Q1: 「그 폴더 바로 안의 파일만」.
//
// So a folder handed to the import window is the files directly inside it,
// picked together: the rows those files would give, and what they would
// bring in. Each case is measured against a window handed the files
// themselves — the same rows, the same layers.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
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
  /// one size — `B1` alone, a file nothing opens, and a folder `sub` with a
  /// picture of its own; answers the folder and the three pictures directly
  /// inside it, spelled as a pick hands them ([handedPath]).
  Future<({String folder, List<String> pictures, String inner})> writeFolder(
    WidgetTester tester,
  ) async => (await tester.runAsync(() async {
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
      pictures: [for (final file in [a1, a2, b1]) handedPath(file).path!],
      inner: handedPath(inner).path!,
    );
  }))!;

  /// The window on [picked], once the run among them is measured — its row
  /// is named by its span then (🗣️H95) — and its rows by path and name.
  Future<({EditorSessionManager session, List<(String, String)> rows})> open(
    WidgetTester tester,
    List<FolderGrant> picked,
  ) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(session: s, picked: picked),
        ),
      ),
    );
    await tester.pump();
    List<(String, String)> rows() => [
      for (final row in tester
          .widget<ImportFileTable>(find.byType(ImportFileTable))
          .rows)
        (row.path, row.name),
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
      for (final file in cut.pictures) handedPath(file),
    ]);
    await tester.pumpWidget(const SizedBox());

    final folder = await open(tester, [handedPath(cut.folder)]);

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
    final folder = await open(tester, [handedPath(cut.folder)]);

    final listed = [for (final (path, _) in folder.rows) path];
    expect(listed, isNot(contains(cut.inner)));
    expect(
      listed.where((path) => path.endsWith('notes.xyz')),
      isEmpty,
    );
  });

  testWidgets('Import brings in what the files picked together bring', (
    tester,
  ) async {
    final cut = await writeFolder(tester);
    final picked = await open(tester, [
      for (final file in cut.pictures) handedPath(file),
    ]);
    final fromFiles = await place(tester, picked.session);
    await tester.pumpWidget(const SizedBox());

    final folder = await open(tester, [handedPath(cut.folder)]);
    final fromFolder = await place(tester, folder.session);

    expect(fromFolder, fromFiles);
    expect(fromFolder, unorderedEquals([('A', 2), ('B1', 1)]));
  });
}
