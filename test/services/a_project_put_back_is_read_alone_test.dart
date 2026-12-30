import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// A project put in the repository whole — an undo's, another file's — is
/// settled by itself: what stood before it says only which of its cuts are
/// settled already, never what became of the others
/// ([ProjectRepository.replaceProject]).
void main() {
  Layer conte(String cut) => Layer(
    id: LayerId('$cut-conte'),
    name: 'Conte',
    kind: LayerKind.storyboard,
    frames: const [],
  );
  Layer riding(String cut, {String name = 'X'}) => Layer(
    id: LayerId('$cut-x'),
    name: name,
    kind: LayerKind.storyboard,
    attachedToLayerId: LayerId('$cut-conte'),
    conteKey: const ConteKey('x'),
    frames: const [],
  );
  List<int> rowsIn(ProjectRepository repository) => [
    for (final cut in repository.requireProject().tracks.single.cuts)
      cut.layers.length,
  ];

  test('🚨a cut put back at another length keeps its camera\'s keys where '
      'they are', () {
    Cut cut(int duration, List<int> keys) => Cut(
      id: const CutId('c'),
      name: 'c',
      duration: duration,
      canvasSize: const CanvasSize(width: 8, height: 8),
      camera: CutCamera.fromTrack(
        TransformTrack.empty().copyWith(
          position: PropertyTrack(
            keys: {
              for (final frame in keys)
                frame: PropertyKey(CanvasPoint(x: frame.toDouble(), y: 0)),
            },
          ),
        ),
      ),
      layers: const [],
    );
    final repository = ProjectRepository(initialProject: _film([cut(12, [11])]));

    repository.replaceProject(_film([cut(24, [0, 11])]));

    final camera = repository.requireProject().tracks.single.cuts.single.camera;
    expect(camera.track.position.keys.keys, [0, 11]);
  });

  test('🚨a film from elsewhere whose cuts wear the ids of these is not read '
      'as an edit of them: no row of it is the one a hand renamed', () {
    final repository = ProjectRepository(
      initialProject: _film([
        _cut('a', [conte('a'), riding('a')]),
        _cut('b', [conte('b'), riding('b')]),
      ]),
    );

    repository.replaceProject(
      _film([
        _cut('a', [conte('a'), riding('a')]),
        _cut('b', [conte('b'), riding('b', name: 'Y')]),
      ]),
    );

    expect(
      [
        for (final cut in repository.requireProject().tracks.single.cuts)
          cut.layers.last.name,
      ],
      ['X', 'X'],
    );
  });

  test('🚨put back inside a step, the contes wait for the step\'s last write',
      () {
    final repository = ProjectRepository(
      initialProject: _film([_cut('a', const [])]),
    );

    repository.asOneConteWrite(() {
      repository
        ..replaceProject(
          _film([
            _cut('a', [conte('a')]),
            _cut('b', [conte('b'), riding('b')]),
          ]),
        )
        ..deleteLayer(cutId: const CutId('b'), layerId: const LayerId('b-x'));
    });

    expect(rowsIn(repository), [1, 1]);
  });
}

Project _film(List<Cut> cuts) => Project(
  id: const ProjectId('project'),
  name: 'Project',
  tracks: [Track(id: const TrackId('t'), name: 't', cuts: cuts)],
  createdAt: DateTime.utc(2026, 12, 28),
);

Cut _cut(String id, List<Layer> rows) => Cut(
  id: CutId(id),
  name: id,
  duration: 12,
  canvasSize: const CanvasSize(width: 8, height: 8),
  layers: rows,
);
