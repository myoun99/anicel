import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/commands/row_delete.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a delete takes is read off the delete itself, tried where the
/// project stands ([rowsDeleteRowsTakes]) — at every press of the delete
/// key and every opening of its window. 🔬On Surface, 1500 cuts, the press
/// stood the app 64 ms: the trial settled the whole film as one from
/// elsewhere, and put every row of it in a set twice (저장 2026-12-28).
void main() {
  Layer row(String id, {String? inFolder}) => Layer(
    id: LayerId(id),
    name: id,
    kind: LayerKind.animation,
    folderId: inFolder == null ? null : LayerId(inFolder),
    frames: const [],
  );

  test('🚨a film is not read for it, and stands as it stood', () {
    var reads = 0;
    var ids = 0;
    final repository = ProjectRepository(
      initialProject: _film([
        for (var i = 0; i < 300; i += 1)
          _CountedCut('c$i', [
            _CountedRow('c$i-a', () => ids += 1),
            _CountedRow('c$i-b', () => ids += 1),
          ], () => reads += 1),
      ]),
    );
    final standing = repository.requireProject();
    Set<LayerId> taken() => rowsDeleteRowsTakes(
      repository,
      cutId: const CutId('c150'),
      trackId: const TrackId('t'),
      ids: const [LayerId('c150-a')],
    );
    expect(taken(), {const LayerId('c150-a')});
    reads = 0;
    ids = 0;

    expect(taken(), {const LayerId('c150-a')});

    expect(repository.requireProject(), same(standing));
    // Each cut's list asked for twice, to tell which are not the very one
    // they were.
    expect(reads, lessThan(300 * 3));
    expect(ids, lessThan(100), reason: 'the rows of the one cut it changed');
  });

  test('what goes with the row named is in it, a row that stays is not', () {
    final repository = ProjectRepository(
      initialProject: _film([
        Cut(
          id: const CutId('c'),
          name: 'c',
          duration: 12,
          canvasSize: const CanvasSize(width: 8, height: 8),
          layers: [
            row('held', inFolder: 'folder'),
            Layer(
              id: const LayerId('folder'),
              name: 'folder',
              kind: LayerKind.folder,
              frames: const [],
            ),
            row('stays'),
          ],
        ),
      ]),
    );

    expect(
      rowsDeleteRowsTakes(
        repository,
        cutId: const CutId('c'),
        trackId: const TrackId('t'),
        ids: const [LayerId('folder')],
      ),
      {const LayerId('folder'), const LayerId('held')},
    );
  });
}

Project _film(List<Cut> cuts) => Project(
  id: const ProjectId('project'),
  name: 'Project',
  tracks: [Track(id: const TrackId('t'), name: 't', cuts: cuts)],
  createdAt: DateTime.utc(2026, 12, 28),
);

/// A row that tells of each read of its id.
class _CountedRow extends Layer {
  _CountedRow(String id, this._read)
    : super(id: LayerId(id), name: id, frames: const []);

  final void Function() _read;

  @override
  LayerId get id {
    _read();
    return super.id;
  }
}

/// A cut that tells of each read of its rows.
class _CountedCut extends Cut {
  _CountedCut(String id, List<Layer> rows, this._read)
    : super(
        id: CutId(id),
        name: id,
        duration: 12,
        canvasSize: const CanvasSize(width: 8, height: 8),
        layers: rows,
      );

  final void Function() _read;

  @override
  List<Layer> get layers {
    _read();
    return super.layers;
  }
}
