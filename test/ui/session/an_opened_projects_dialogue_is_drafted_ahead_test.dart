import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/dialogue_reader.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart'
    show SaveAsked, readProjectFile;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// Card the-dialogue-dictionary-is-unpacked-while-the-screen-is-built: the
/// first rows built of a project just opened unpacked the 28 MB dictionary
/// where they were built — the user's app stood 0.50 s (2026-12-26). A
/// project's lines are drafted as it is read, on a worker.
void main() {
  late Directory folder;
  late bool corpus;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-drafted-ahead');
    corpus = debugWorkersRunHere;
    // The corpus runs every worker's job here; the road production takes
    // is the one under test.
    debugWorkersRunHere = false;
  });

  tearDown(() {
    debugWorkersRunHere = corpus;
    deleteTempQuietly(folder);
  });

  test('the lines of an opened project are drafted before anything is built '
      'of it, none of them here — a line a hand read is not', () async {
    const drafted = '山の上で待つ';
    const read = '川の下へ行く';
    final project = createDefaultProject();
    final track = project.tracks.first;
    final se = track.seLayers.first;
    final session = EditorSessionManager(
      initialProject: project.copyWith(
        tracks: [
          track.copyWith(
            seLayers: [
              se.copyWith(
                timeline: {
                  0: const TimelineExposure.drawing(FrameId('a'), length: 4),
                  8: const TimelineExposure.drawing(FrameId('b'), length: 4),
                },
                frames: [
                  Frame(id: const FrameId('a'), duration: 4, name: drafted),
                  Frame(
                    id: const FrameId('b'),
                    duration: 4,
                    name: read,
                    seReading: (kana: 'かわ', line: read),
                  ),
                ],
              ),
              ...track.seLayers.skip(1),
            ],
          ),
          ...project.tracks.skip(1),
        ],
      ),
    );
    addTearDown(session.dispose);
    final path = '${folder.path.replaceAll('\\', '/')}/a.anicel';
    await session.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    final here = DialogueReader.debugDraftedHere;

    final opened = await readProjectFile(path);

    expect(dialogueToDraft(opened.project), contains(drafted));
    expect(dialogueToDraft(opened.project), isNot(contains(read)));
    expect(DialogueReader.kanaDraftOf(drafted), 'やまのうえでまつ');
    expect(DialogueReader.debugDraftedHere, here, reason: 'none here');
  });
}
