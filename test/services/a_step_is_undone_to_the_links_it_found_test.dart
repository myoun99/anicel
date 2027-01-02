import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/services/repository_step_scope.dart';

void main() {
  test('🎯a step that wrote the link table twice is undone to the one its '
      'first write found', () {
    final repository = ProjectRepository(initialProject: createDefaultProject());
    final scope = RepositoryStepScope(repository, cels: BrushFrameStore());
    final track = repository.requireProject().tracks.first;
    final cut = track.cuts.first;
    LayerLinkRegistry linking(int rows) => LayerLinkRegistry(
      groups: [
        LayerLinkGroup(
          id: 'rows',
          members: [
            for (final row in cut.layers.take(rows))
              LayerLinkMember(
                trackId: track.id,
                cutId: cut.id,
                layerId: row.id,
              ),
          ],
        ),
      ],
    );
    expect(cut.layers.length, greaterThan(2), reason: '⛔premise');
    repository.restoreLinkRegistry(linking(3));
    final found = repository.requireProject().linkRegistry;

    final made = [
      scope.execute(() => repository.restoreLinkRegistry(linking(2)))!,
      scope.execute(
        () => repository.restoreLinkRegistry(LayerLinkRegistry.empty),
      )!,
    ];
    scope.undo(() {}, made);

    expect(repository.requireProject().linkRegistry, found);
  });
}
