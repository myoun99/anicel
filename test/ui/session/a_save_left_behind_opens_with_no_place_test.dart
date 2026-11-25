import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart' show saveProject;
import 'package:anicel/src/ui/session/project_file_door.dart'
    show SaveAsked, readProjectFile;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// 🗣️a-picker-over-the-app-crashes-the-gles-raster-on-1103-Q2 (유저
/// 2026-11-26): 「저장 안 된 새 프로젝트처럼 연다」 — a save a run that ended
/// left behind, opened on the launch's 예, is named as it was being saved
/// and has no place: Save asks where as Save As does, and a close asks to
/// save, as for a new project. It stays bound to the file it was read out
/// of, which the save that places it reads what it carries out of.
void main() {
  late Directory folder;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-left-save');
    FolderPicker.debugOperatingSystem = 'windows';
  });

  tearDown(() {
    FolderPicker.debugOperatingSystem = null;
    deleteTempQuietly(folder);
  });

  String at(String name) => '${folder.path.replaceAll('\\', '/')}/$name';

  /// What Save As left in a run's outbox: a whole project file.
  Future<String> leftSave() async {
    final path = at('Outbox/left-1-0/cut12.anicel');
    Directory(at('Outbox/left-1-0')).createSync(recursive: true);
    final writer = EditorSessionManager(initialProject: createDefaultProject());
    await writer.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    writer.dispose();
    return path;
  }

  /// The session 예 opens [path] as.
  Future<EditorSessionManager> openedWithNoPlace(String path) async {
    final read = await readProjectFile(path, placeless: true);
    final session = EditorSessionManager(initialProject: read.project);
    session.projectDoor.settle(read);
    return session;
  }

  test('🎯named as it was being saved, bound to its file, with no place — '
      'and unsaved, so a close asks', () async {
    final path = await leftSave();
    final session = await openedWithNoPlace(path);
    addTearDown(session.dispose);

    expect(session.repository.requireProject().name, 'cut12');
    expect(session.projectFile.path, path, reason: 'what it reads out of');
    expect(session.projectFile.placeToSave, isNull);
    expect(session.projectFile.hasUnsavedChanges, isTrue);
    expect(session.projectFile.wouldLoseWork(), isTrue);
  });

  test('the save that places it gives it that place, clean — the file it '
      'writes holds the project', () async {
    final path = await leftSave();
    final session = await openedWithNoPlace(path);
    addTearDown(session.dispose);
    final cuts = session.activeTrack.cuts.length;
    final placed = at('placed/cut12.anicel');
    Directory(at('placed')).createSync();

    await session.projectDoor.saveProjectToFile(
      placed,
      asked: SaveAsked.byAPerson,
    );

    expect(session.projectFile.placeToSave, placed);
    expect(session.projectFile.hasUnsavedChanges, isFalse);
    final read = await readProjectFile(placed);
    expect(read.project.tracks.first.cuts, hasLength(cuts));
  });

  testWidgets('Save asks where, as Save As does — from no folder of the '
      'app\'s room — and the file left behind is not written', (
    tester,
  ) async {
    final (path, session, before) = (await tester.runAsync(() async {
      final path = await leftSave();
      final session = await openedWithNoPlace(path);
      return (path, session, File(path).readAsBytesSync());
    }))!;
    final asked = <({String name, String? folder})>[];
    FolderPicker.debugSaveDestinationPicker =
        ({required String suggestedName, String? initialDirectory}) async {
          asked.add((name: suggestedName, folder: initialDirectory));
          return const FolderGrant.cancelled();
        };
    var done = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await saveProject(context, session);
                done = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    for (var frame = 0; frame < 100 && !done; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(done, isTrue, reason: 'the save never came back');
    expect(asked, hasLength(1), reason: 'Save asked where');
    expect(asked.single.name, 'cut12.anicel');
    expect(asked.single.folder, isNot(contains('Outbox')));
    expect(File(path).readAsBytesSync(), before);
    expect(session.projectFile.placeToSave, isNull);
    session.dispose();
    await tester.pump();
  });
}
