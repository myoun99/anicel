import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart'
    show SaveAsked, readProjectFile;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_file_a_newer_anicel_saved.dart';
import '../../helpers/cel_text_fixture.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🗣️유저 2026-12-09 (card files-open-across-versions-from-the-public-
/// release): an older Anicel opens a newer file — as CSP opens a file with
/// data an older one cannot use read-only — with no place to save back to:
/// Save asks where, as Save As does, so what this build passed over is
/// never written over (`ProjectFile.placeToSave`, the same no-place a save
/// left behind opens with — a_save_left_behind_opens_with_no_place_test).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String folder;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp('qa-newer-open');
    deleteAfterSessionEnds(directory);
    folder = directory.path.replaceAll(r'\', '/');
  });

  Future<EditorSessionManager> opened(String path) async {
    final read = await readProjectFile(path);
    final session = EditorSessionManager(initialProject: read.project);
    addTearDown(session.dispose);
    session.projectDoor.settle(read);
    return session;
  }

  test('🎯a project a newer Anicel saved opens bound to its file, with no '
      'place to save back to', () async {
    final path = '$folder/later.anicel';
    writeNewerAnicelFile(path, cel: celTextTestKey);

    final session = await opened(path);

    expect(session.projectFile.path, path, reason: 'what it reads out of');
    expect(session.projectFile.placeToSave, isNull);
  });

  test('the CONTROL — a project this build saved opens with its '
      'place', () async {
    final path = '$folder/now.anicel';
    final writer = EditorSessionManager(initialProject: createDefaultProject());
    await writer.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    writer.dispose();

    final session = await opened(path);

    expect(session.projectFile.placeToSave, path);
  });
}
