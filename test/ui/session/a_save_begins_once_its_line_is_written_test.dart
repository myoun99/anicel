import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_memory_log_held.dart';
import '../../helpers/temp_dir.dart';

/// A save is the work the app is likeliest to be killed in for its memory,
/// and what the next launch says of it is one line, written before the save
/// begins (`MemoryBlackBox`). The screen does not wait for that line, so the
/// save does.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('🚨 a save begins once its line is written, and is over once it is '
      'closed', () async {
    final directory = Directory.systemTemp.createTempSync('anicel-save-line');
    addTearDown(() => deleteTempQuietly(directory));
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final path = '${directory.path}/project.anicel';

    await MemoryLogHeld().seenWaitedFor(
      () => session.projectDoor.saveProjectToFile(
        path,
        asked: SaveAsked.byAPerson,
      ),
      begun: () => directory.listSync().isNotEmpty,
    );
    expect(File(path).existsSync(), isTrue);
  });
}
