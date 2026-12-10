import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-658 (유저 2026-12-08): 「콘티패널 줌 조작할때 낮은줌에서 특히
/// 느리고」 — a big row's picture painter asks the cut holding a row of
/// every block in its window at every paint, and the conte rail asks each
/// seat's head wherever it lives several times a build; each ask walked
/// every row of every cut. Found by one walk a project now ([rowInHandIn],
/// [layerAnywhereOrNull]), `cutPositionOf`'s law.
void main() {
  group('anywhere', () {
    test('🚨asked again, a project is walked no more', () {
      final reads = _Reads();
      final project = _project([
        for (var i = 0; i < 600; i += 1) _CountedCut('c$i', ['c$i-a'], reads),
      ]);
      reads.count = 0;

      layerAnywhereOrNull(project, const LayerId('c599-a'));
      final walked = reads.count;
      expect(
        walked,
        greaterThanOrEqualTo(600),
        reason: '⛔CONTROL: one walk reads every cut',
      );

      for (var i = 0; i < 600; i += 3) {
        expect(
          layerAnywhereOrNull(project, LayerId('c$i-a'))?.id,
          LayerId('c$i-a'),
        );
      }
      expect(reads.count, walked, reason: 'read off the one walk');
    });

    test('the first row of an id the walk meets — a track\'s own rows before '
        'its cuts\'; a row none holds, none', () {
      final own = Layer(
        id: const LayerId('shared'),
        name: 'the track\'s',
        frames: const [],
      );
      final project = Project(
        id: const ProjectId('project'),
        name: 'Project',
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 't',
            seLayers: [own],
            cuts: [
              _cut('a', ['shared']),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      );

      expect(
        identical(layerAnywhereOrNull(project, const LayerId('shared')), own),
        isTrue,
      );
      expect(layerAnywhereOrNull(project, const LayerId('gone')), isNull);
    });

    test('a project made anew is walked anew', () {
      final first = _project([
        _cut('a', ['row']),
      ]);
      expect(layerAnywhereOrNull(first, const LayerId('row')), isNotNull);

      final again = _project([
        _cut('b', ['other']),
      ]);

      expect(layerAnywhereOrNull(again, const LayerId('row')), isNull);
      expect(layerAnywhereOrNull(again, const LayerId('other')), isNotNull);
    });
  });

  test('🚨asked again — whichever cut is stood in — a project is walked no '
      'more', () {
    final reads = _Reads();
    final project = _project([
      for (var i = 0; i < 600; i += 1) _CountedCut('c$i', ['c$i-a'], reads),
    ]);
    reads.count = 0;

    rowInHandIn(project, const LayerId('c599-a'), standingIn: null);
    final walked = reads.count;
    expect(
      walked,
      greaterThanOrEqualTo(600),
      reason: '⛔CONTROL: one walk reads every cut',
    );

    for (var i = 0; i < 600; i += 3) {
      expect(
        rowInHandIn(
          project,
          LayerId('c$i-a'),
          standingIn: CutId('c${599 - i}'),
        )?.cut.id,
        CutId('c$i'),
      );
    }
    expect(reads.count, walked, reason: 'read off the one walk');
  });

  test('the cut stood in answers where it holds the row; else the first that '
      'does; a row no cut holds, none', () {
    final project = _project([
      _cut('a', ['shared', 'a-own']),
      _cut('b', ['shared']),
      _cut('c', ['c-own']),
    ]);

    expect(
      rowInHandIn(
        project,
        const LayerId('shared'),
        standingIn: const CutId('b'),
      )?.cut.id,
      const CutId('b'),
    );
    expect(
      rowInHandIn(
        project,
        const LayerId('shared'),
        standingIn: const CutId('c'),
      )?.cut.id,
      const CutId('a'),
      reason: 'c holds no such row: the first that does',
    );
    expect(
      rowInHandIn(project, const LayerId('a-own'), standingIn: null)?.row.id,
      const LayerId('a-own'),
    );
    expect(
      rowInHandIn(project, const LayerId('gone'), standingIn: null),
      isNull,
    );
  });

  test('a project made anew is walked anew — what was found of the old one '
      'does not answer for it', () {
    final first = _project([
      _cut('a', ['row']),
    ]);
    expect(
      rowInHandIn(first, const LayerId('row'), standingIn: null)?.cut.id,
      const CutId('a'),
    );

    final again = _project([
      _cut('b', ['row']),
    ]);

    expect(
      rowInHandIn(again, const LayerId('row'), standingIn: null)?.cut.id,
      const CutId('b'),
    );
  });
}

Project _project(List<Cut> cuts) => Project(
  id: const ProjectId('project'),
  name: 'Project',
  tracks: [Track(id: const TrackId('t'), name: 't', cuts: cuts)],
  createdAt: DateTime.utc(2026),
);

Cut _cut(String id, List<String> rows) => Cut(
  id: CutId(id),
  name: id,
  duration: 12,
  canvasSize: const CanvasSize(width: 8, height: 8),
  layers: [for (final row in rows) _row(row)],
);

Layer _row(String id) => Layer(id: LayerId(id), name: id, frames: const []);

final class _Reads {
  int count = 0;
}

/// A cut that counts each read of its layers.
class _CountedCut extends Cut {
  _CountedCut(String id, List<String> rows, this._reads)
    : super(
        id: CutId(id),
        name: id,
        duration: 12,
        canvasSize: const CanvasSize(width: 8, height: 8),
        layers: [for (final row in rows) _row(row)],
      );

  final _Reads _reads;

  @override
  List<Layer> get layers {
    _reads.count += 1;
    return super.layers;
  }
}
