import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/run_count.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/project_tree_editor.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import '../helpers/opened_session.dart';
import '../helpers/temp_dir.dart';

/// Layer ids have to be unique across the project a session is editing, and
/// they are the run's count, which starts from nothing at every launch.
///
/// 🚩The bug this file was written for (feedback #30, a friend's working
/// file): the counter was SESSION state and the project arrives from disk, so
/// a project already holding `default-layer-2` got a second one the moment
/// a layer was added. It surfaced as a red screen —
/// `Column(…) has multiple children with key
/// [<'timeline-rail-row-default-layer-2-row'>]` — but the duplicate key is
/// the symptom. The assertion here is on the ids, because that is the fact
/// that is wrong; a test on the widget key would go green the day someone
/// makes the rail tolerate collisions.
///
/// A new project cannot reproduce it: its ids and its counter come from the
/// same run. A file of another run is the whole fixture — here, one whose
/// row holds the very number this run counts next.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qa-layer-id');
  });

  tearDown(() => deleteTempQuietly(directory));

  List<LayerId> everyLayerId(EditorSessionManager session) => [
    for (final track in session.repository.requireProject().tracks)
      for (final cut in track.cuts)
        for (final layer in cut.layers) layer.id,
  ];

  Project withRows(Project project, List<LayerId> ids) => updateCutAnywhere(
    project,
    project.tracks.single.cuts.single.id,
    (cut) => cut.copyWith(
      layers: [
        ...cut.layers,
        for (final id in ids)
          Layer(id: id, name: id.value, frames: const [], timeline: const {}),
      ],
    ),
  )!;

  void expectNoDuplicateIds(EditorSessionManager session, {String? reason}) {
    final ids = everyLayerId(session);
    expect(
      ids.length,
      ids.toSet().length,
      reason: reason ?? 'duplicate layer id in ${ids.map((i) => i.value)}',
    );
  }

  test('a layer added to a REOPENED project does not reuse an id the file '
      'already carries', () async {
    final path = '${directory.path}/scene.anicel';

    // Rows of the numbers this run comes to next, as a longer run wrote them.
    final next = countedSoFar() + 1;
    final spelled = LayerId.minted().value;
    final first = EditorSessionManager(
      initialProject: withRows(createDefaultProject(), [
        for (var ahead = 1; ahead <= 60; ahead += 1)
          LayerId(spelled.replaceFirst('$next', '${next + ahead}')),
      ]),
    );
    expectNoDuplicateIds(first, reason: 'precondition: one session is fine');
    expect(
      everyLayerId(first),
      contains(LayerId.minted()),
      reason: 'fixture: the file must carry an id the count will reach, or '
          'reopening proves nothing',
    );
    await first.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    first.dispose();

    // The run counts past the ids of the file as it reads it.
    final second = await openedSession(path);
    addTearDown(second.dispose);
    expectNoDuplicateIds(second, reason: 'precondition: the file is sound');

    // Several in a row: a fix that only skips the FIRST collision leaves the
    // second add colliding again.
    second.layerStack.addLayer();
    second.layerStack.addLayer();
    second.layerStack.addLayer();
    expectNoDuplicateIds(second);
  });
}
