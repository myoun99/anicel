import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/commands/link_mirror.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-658 (유저 2026-12-08): 「콘티패널 줌 조작할때 낮은줌에서 특히
/// 느리고」 — a big row's picture painter asks the cut holding a row of
/// every block in its window at every paint, and the conte rail asks each
/// seat's head wherever it lives several times a build; each ask walked
/// every row of every cut. Found by one walk a project now ([rowInHandIn]),
/// `cutPositionOf`'s law — and, of a layer anywhere ([layerAnywhereOrNull]),
/// by a look apiece until the looks have walked the project once: every
/// write makes a project anew, and a hand on a 1500-cut film put every row
/// of it by id to find the head of a seat (card a-cut-hand-still-walks-
/// every-cut-of-a-long-film, 2026-12-24).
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

      layerAnywhereOrNull(project, const LayerId('c599-a'));
      expect(reads.count, walked, reason: 'what was looked for is kept');

      for (var i = 0; i < 600; i += 3) {
        expect(
          layerAnywhereOrNull(project, LayerId('c$i-a'))?.id,
          LayerId('c$i-a'),
        );
      }
      expect(
        reads.count,
        2 * walked,
        reason: 'one look the whole way: the next puts every row by id, and '
            'the rest are read off that',
      );
    });

    test('🚨the cut a row stands in is found by the same looks', () {
      final reads = _Reads();
      final project = _project([
        for (var i = 0; i < 600; i += 1) _CountedCut('c$i', ['c$i-a'], reads),
      ]);
      reads.count = 0;

      for (var i = 599; i >= 0; i -= 1) {
        expect(
          cutIdOfLayer(project, LayerId('c$i-a'), standing: null),
          CutId('c$i'),
        );
        layerAnywhereOrNull(project, LayerId('c$i-a'));
      }

      expect(reads.count, 2 * 600);
      expect(
        cutIdOfLayer(project, const LayerId('gone'), standing: null),
        isNull,
      );
    });

    // A cut step late in a film: the rail asks of each row it shows.
    test('🚨a row of the cut stood in is looked for in no other', () {
      final reads = _Reads();
      final project = _project([
        for (var i = 0; i < 600; i += 1)
          _CountedCut('c$i', ['c$i-a', 'c$i-b'], reads),
      ]);
      const last = CutId('c599');
      cutPositionOf(project, last);
      reads.count = 0;

      for (final row in ['c599-a', 'c599-b']) {
        expect(cutWritingRow(project, LayerId(row), standing: last), last);
      }

      expect(reads.count, 2);

      // What was found there is kept, whoever asks for it next.
      layerAnywhereOrNull(project, const LayerId('c599-a'));
      expect(
        cutIdOfLayer(project, const LayerId('c599-b'), standing: null),
        last,
      );
      expect(reads.count, 2);
    });

    test('🚨whether a row wears its base\'s fx is read off the cut stood '
        'in', () {
      final reads = _Reads();
      Layer riding(String cut) => Layer(
        id: LayerId('$cut-a+1'),
        name: 'a+1',
        attachedToLayerId: LayerId('$cut-a'),
        frames: const [],
      );
      final project = _project([
        for (var i = 0; i < 600; i += 1)
          _CountedCut.of('c$i', [_row('c$i-a'), riding('c$i')], reads),
      ]);
      const last = CutId('c599');
      cutPositionOf(project, last);
      reads.count = 0;

      expect(
        rowWearsBaseComposite(project, riding('c599'), standing: last),
        isTrue,
      );
      expect(
        rowWearsBaseComposite(project, _row('c599-a'), standing: last),
        isFalse,
      );

      expect(reads.count, 2 * 2, reason: 'found, and then read');
    });

    test('🚨a row standing in the first cuts is looked for there, and no '
        'further', () {
      final reads = _Reads();
      final project = _project([
        for (var i = 0; i < 600; i += 1)
          _CountedCut('c$i', ['c$i-a', 'c$i-b'], reads),
      ]);
      reads.count = 0;

      for (final row in ['c0-a', 'c0-b', 'c2-a']) {
        expect(layerAnywhereOrNull(project, LayerId(row))?.id, LayerId(row));
      }

      expect(reads.count, 1 + 1 + 3);
    });

    test('however many are asked for, the looks walk the project twice at '
        'the most, and the putting once', () {
      final reads = _Reads();
      final project = _project([
        for (var i = 0; i < 600; i += 1) _CountedCut('c$i', ['c$i-a'], reads),
      ]);
      reads.count = 0;

      for (var i = 0; i < 600; i += 1) {
        layerAnywhereOrNull(project, LayerId('c$i-a'));
      }

      expect(reads.count, lessThanOrEqualTo(3 * 600));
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
      final transitions = project.tracks.single.transitionLayer;
      expect(layerAnywhereOrNull(project, transitions.id), same(transitions));
    });

    test('and so once every row is put by id', () {
      final own = _row('shared');
      final project = Project(
        id: const ProjectId('project'),
        name: 'Project',
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 't',
            seLayers: [own],
            cuts: [
              _cut('a', ['shared', 'twice']),
              _cut('b', ['twice']),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      );
      // A look the whole way: the next ask puts them all.
      expect(layerAnywhereOrNull(project, const LayerId('gone')), isNull);

      final [a, b] = project.tracks.single.cuts;
      expect(
        layerAnywhereOrNull(project, const LayerId('twice')),
        same(a.layers.last),
      );
      expect(a.layers.last, isNot(same(b.layers.single)), reason: '⛔전제');
      expect(layerAnywhereOrNull(project, const LayerId('shared')), same(own));
      expect(layerAnywhereOrNull(project, const LayerId('none')), isNull);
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

  // The rail asks it of each fx group it shows, at every cut stood in.
  group('the rows of a track one head is worn by', () {
    Layer conte(String cut) => Layer(
      id: LayerId('$cut-conte'),
      name: 'Conte',
      kind: LayerKind.storyboard,
      frames: const [],
    );
    Layer riding(String cut) => Layer(
      id: LayerId('$cut-x'),
      name: 'X',
      kind: LayerKind.storyboard,
      attachedToLayerId: LayerId('$cut-conte'),
      conteKey: const ConteKey('x'),
      frames: const [],
    );
    Project film(_Reads reads) => _project([
      for (var i = 0; i < 600; i += 1)
        _CountedCut.of('c$i', [
          _row('c$i-a'),
          conte('c$i'),
          riding('c$i'),
        ], reads),
    ]);
    const last = CutId('c599');

    test('🚨a row\'s place is asked of the cut holding it, and of no '
        'other', () {
      final reads = _Reads();
      final project = film(reads);
      const row = LayerId('c599-a');
      cutIdOfLayer(project, row, standing: last);
      reads.count = 0;

      expect(conteHeadTargets(project, row), isEmpty);
      expect(cameraHeadTargets(project, row), isEmpty);

      expect(reads.count, 2);
    });

    test('🚨the rows of a conte are read off each cut once', () {
      final reads = _Reads();
      final project = film(reads);
      const base = LayerId('c599-conte');
      const x = LayerId('c599-x');
      cutIdOfLayer(project, base, standing: last);
      cutIdOfLayer(project, x, standing: last);
      reads.count = 0;

      expect(
        conteHeadTargets(project, base).take(2),
        [
          (cutId: last, layerId: base),
          (cutId: const CutId('c0'), layerId: const LayerId('c0-conte')),
        ],
      );
      expect(reads.count, 600, reason: '⛔CONTROL: every cut has one');

      final heads = conteHeadTargets(project, x);
      expect(heads, hasLength(600));
      expect(heads.last.layerId, const LayerId('c598-x'));
      expect(reads.count, 600);
    });

    test('a row riding a conte and naming no row of it is worn by none, and '
        'is no conte', () {
      Layer keyless(String cut) => Layer(
        id: LayerId('$cut-new'),
        name: 'new',
        kind: LayerKind.storyboard,
        attachedToLayerId: LayerId('$cut-conte'),
        frames: const [],
      );
      final reads = _Reads();
      final project = _project([
        for (final cut in ['a', 'b'])
          _CountedCut.of(cut, [keyless(cut), conte(cut)], reads),
      ]);

      expect(conteHeadTargets(project, const LayerId('a-new')), isEmpty);
      expect(
        conteHeadTargets(project, const LayerId('a-conte')).last.layerId,
        const LayerId('b-conte'),
      );
    });

    test('a row of a timeline not open wears its own track\'s', () {
      final reads = _Reads();
      final closed = film(reads);
      final project = closed.copyWith(
        timelines: [
          closed.timelines.single,
          ProjectTimeline(
            id: const TimelineId('open'),
            number: 2,
            tracks: [
              Track(
                id: const TrackId('u'),
                name: 'u',
                cuts: [
                  _CountedCut.of('d', [conte('d')], reads),
                ],
              ),
            ],
          ),
        ],
        currentTimelineId: const TimelineId('open'),
      );

      expect(
        conteHeadTargets(project, const LayerId('c3-conte')),
        hasLength(600),
      );
      expect(
        conteHeadTargets(project, const LayerId('d-conte')),
        [(cutId: const CutId('d'), layerId: const LayerId('d-conte'))],
      );
    });
  });

  group('the cuts holding rows', () {
    test('🚨the rows of one ask are found by one walk, and asked again the '
        'project is walked no more', () {
      final reads = _Reads();
      final project = _project([
        for (var i = 0; i < 600; i += 1)
          _CountedCut('c$i', ['c$i-a', 'c$i-b'], reads),
      ]);
      reads.count = 0;
      Set<CutId> holding(List<String> rows) =>
          cutsHoldingAnyOf(project, [for (final row in rows) LayerId(row)]);

      expect(holding(['c599-a', 'c3-b']), {
        const CutId('c599'),
        const CutId('c3'),
      });
      final walked = reads.count;
      expect(walked, 600, reason: 'one walk for the two');

      expect(holding(['c3-b']), {const CutId('c3')});
      expect(holding(['c599-a', 'c3-b']), hasLength(2));
      expect(reads.count, walked, reason: 'what was looked for is kept');

      expect(holding(['c3-b', 'c4-a']), {const CutId('c3'), const CutId('c4')});
      expect(reads.count, 2 * walked, reason: 'a row not looked for yet');
    });

    test('every cut that holds one, none for a row no cut holds — and that '
        'is kept as well', () {
      final reads = _Reads();
      final project = _project([
        _CountedCut('a', ['shared', 'a-own'], reads),
        _CountedCut('b', ['shared'], reads),
        _CountedCut('c', ['c-own'], reads),
      ]);

      expect(cutsHoldingAnyOf(project, const [LayerId('shared')]), {
        const CutId('a'),
        const CutId('b'),
      });
      reads.count = 0;
      expect(cutsHoldingAnyOf(project, const [LayerId('gone')]), isEmpty);
      expect(cutsHoldingAnyOf(project, const [LayerId('gone')]), isEmpty);
      expect(reads.count, 3);
      expect(cutsHoldingAnyOf(project, const []), isEmpty);
    });

    test('a project made anew is walked anew', () {
      const row = [LayerId('row')];
      final first = _project([
        _cut('a', ['row']),
      ]);
      expect(cutsHoldingAnyOf(first, row), {const CutId('a')});

      final again = _project([
        _cut('b', ['row']),
      ]);

      expect(cutsHoldingAnyOf(again, row), {const CutId('b')});
      expect(cutsHoldingAnyOf(first, row), {const CutId('a')});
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
  _CountedCut(String id, List<String> rows, _Reads reads)
    : this.of(id, [for (final row in rows) _row(row)], reads);

  _CountedCut.of(String id, List<Layer> layers, this._reads)
    : super(
        id: CutId(id),
        name: id,
        duration: 12,
        canvasSize: const CanvasSize(width: 8, height: 8),
        layers: layers,
      );

  final _Reads _reads;

  @override
  List<Layer> get layers {
    _reads.count += 1;
    return super.layers;
  }
}
