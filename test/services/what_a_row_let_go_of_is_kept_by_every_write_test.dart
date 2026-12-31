import 'dart:io' show File;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/cels_rows_let_go_of.dart';
import 'package:anicel/src/services/project_repository.dart';

/// A cel's inner layers as its row let go of it are what a linked paste
/// brings it back with ([ProjectRepository.layersLastHeldIn]) — so every
/// write that can take a cel out of its row has to have them kept (card
/// inner-layers-are-proven-from-every-side; 상담 2027-01-01: a merge writes
/// a cut's rows whole, and kept none).
void main() {
  const row = LayerId('row');
  final layers = CelLayers(
    nodes: const [CelLayer.first, CelLayer(number: 2, name: 'lines')],
  );

  Layer holding(List<String> cels, {String id = 'row'}) => Layer(
    id: LayerId(id),
    name: id,
    frames: [
      for (final cel in cels)
        Frame(id: FrameId(cel), duration: 1, layers: layers),
    ],
    timeline: {
      for (final (at, cel) in cels.indexed)
        at: TimelineExposure.drawing(FrameId(cel), length: 1),
    },
  );

  Project filmOf(List<Layer> rows) {
    final film = createDefaultProject();
    final track = film.tracks.first;
    return film.copyWith(
      tracks: [
        track.copyWith(
          cuts: [track.cuts.first.copyWith(layers: rows), ...track.cuts.skip(1)],
        ),
      ],
    );
  }

  late ProjectRepository repository;
  setUp(
    () => repository = ProjectRepository(
      initialProject: filmOf([
        holding(['a', 'b']),
        holding(['c'], id: 'other'),
      ]),
    ),
  );

  Cut cut() => repository.requireProject().tracks.first.cuts.first;
  Layer theRow() => cut().layers.firstWhere((layer) => layer.id == row);
  Layer without() => theRow().copyWith(
    frames: [...theRow().frames.where((cel) => cel.id != const FrameId('a'))],
    timeline: {1: theRow().timeline[1]!},
  );

  for (final (write, let) in <(String, void Function())>[
    ('one row', () => repository.replaceLayer(layer: without())),
    (
      'one row through its edit',
      () => repository.updateLayer(layerId: row, update: (_) => without()),
    ),
    ('several rows', () => repository.updateLayers({row: (_) => without()})),
    (
      'a cut\'s rows whole, as a merge does',
      () => repository.setCutLayers(
        cutId: cut().id,
        layers: [
          for (final layer in cut().layers)
            if (layer.id == row) without() else layer,
        ],
      ),
    ),
    (
      'the rows of a step laid once',
      () => repository.asOneConteWrite(
        () => repository.replaceLayer(layer: without()),
      ),
    ),
    (
      'the project whole, as an undo does',
      () => repository.replaceProject(
        filmOf([
          holding(['b']),
          holding(['c'], id: 'other'),
        ]),
      ),
    ),
  ]) {
    test('🎯a write of $write keeps what a cel it takes out held', () {
      expect(repository.layersLastHeldIn(const FrameId('a')), isNull);
      let();
      expect(
        theRow().frames.map((cel) => cel.id),
        [const FrameId('b')],
        reason: '⛔premise',
      );
      expect(repository.layersLastHeldIn(const FrameId('a')), layers);
      expect(repository.layersLastHeldIn(const FrameId('b')), isNull);
      expect(repository.layersLastHeldIn(const FrameId('c')), isNull);
    });
  }

  test('what it held the last time it left is what is kept', () {
    final whole = theRow();
    repository
      ..replaceLayer(layer: without())
      ..replaceLayer(
        layer: whole.copyWith(
          frames: [
            for (final cel in whole.frames)
              cel.copyWith(layers: CelLayers.plain),
          ],
        ),
      );
    repository.setCutLayers(
      cutId: cut().id,
      layers: [
        for (final layer in cut().layers)
          if (layer.id == row) without() else layer,
      ],
    );
    expect(
      repository.layersLastHeldIn(const FrameId('a')),
      CelLayers.plain,
    );
  });

  List<FrameId> gone(List<Layer> before, List<Layer> after) => [
    for (final cel in celsRowsLetGoOf(filmOf(before), filmOf(after)))
      cel.id,
  ];

  test('rows laid in another order let go of nothing, and a row gone of all '
      'it held', () {
    final (one, two) = (holding(['a', 'b']), holding(['c'], id: 'other'));
    expect(gone([one, two], [two, one]), isEmpty);
    expect(gone([one, two], [two]), const [FrameId('a'), FrameId('b')]);
    // Held by the row beside it, it is let go of by its own.
    expect(
      gone([one, two], [holding(['b']), holding(['c', 'a'], id: 'other')]),
      const [FrameId('a')],
    );
  });

  test('a cut gone lets go of all its rows held, and a track gone of its '
      'cuts\' and of its sound rows\'', () {
    final film = filmOf([
      holding(['a']),
      holding(['b'], id: 'other'),
    ]);
    final track = film.tracks.first.copyWith(
      seLayers: [
        holding(['s'], id: 'sound'),
      ],
    );
    final before = film.copyWith(tracks: [track]);
    List<FrameId> left(Project after) => [
      for (final cel in celsRowsLetGoOf(before, after)) cel.id,
    ];
    expect(
      left(film.copyWith(tracks: [track.copyWith(cuts: const [])])),
      const [FrameId('a'), FrameId('b')],
    );
    expect(
      left(film.copyWith(tracks: const [])),
      const [FrameId('s'), FrameId('a'), FrameId('b')],
    );
  });

  // A write that set the project by itself — the laying at a conte step's
  // end did — is one that keeps nothing, and no write of the day need show
  // it: what the step wrote before its end was kept already.
  test('every write of the project stands through one door', () {
    final source = File(
      'lib/src/services/project_repository.dart',
    ).readAsStringSync();
    expect(
      [
        for (final write in RegExp(
          r'\b_currentProject = ([^;,]+)[;,]',
        ).allMatches(source))
          write[1],
      ],
      [
        '_normalized(initialProject)',
        'other._currentProject',
        // The door ([ProjectRepository._stand]), and a project put away.
        'project',
        'null',
      ],
    );
  });
}
