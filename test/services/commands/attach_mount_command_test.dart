import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/editing/editing_session_state.dart';
import 'package:anicel/src/models/attached_layer_mount.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/commands/cut_command_coordinator.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/services/project_repository.dart';

/// 장착·분리 through the coordinator: the MODE decided across every 겸용 use,
/// the per-cut links and per-cut bake, and one undo step for the group.

const _track = TrackId('track-1');
const _cut1 = CutId('cut-1');
const _cut2 = CutId('cut-2');

Layer _row(
  String id, {
  List<(int start, int length, String cel)> blocks = const [],
  Map<String, String> links = const {},
  String? attachedTo,
  AttachedMode mode = AttachedMode.synced,
}) {
  final cels = <String>{for (final block in blocks) block.$3, ...links.values};
  return Layer(
    id: LayerId(id),
    name: id,
    frames: [
      for (final cel in cels)
        Frame(id: FrameId(cel), duration: 1),
    ],
    timeline: {
      for (final block in blocks)
        block.$1: TimelineExposure.drawing(FrameId(block.$3), length: block.$2),
    },
    attachedToLayerId: attachedTo == null ? null : LayerId(attachedTo),
    attachedMode: mode,
    baseFrameLinks: {
      for (final entry in links.entries)
        FrameId(entry.key): FrameId(entry.value),
    },
  );
}

Cut _cut(CutId id, List<Layer> layers) => Cut(
  id: id,
  name: id.value,
  layers: layers,
  duration: 8,
  canvasSize: const CanvasSize(width: 1280, height: 720),
);

LayerLinkRegistry _registry(List<(String, String, String)> pairs) {
  return LayerLinkRegistry(
    groups: [
      for (final (group, a, b) in pairs)
        LayerLinkGroup(
          id: group,
          members: [
            LayerLinkMember(trackId: _track, cutId: _cut1, layerId: LayerId(a)),
            LayerLinkMember(trackId: _track, cutId: _cut2, layerId: LayerId(b)),
          ],
        ),
    ],
  );
}

class _Fixture {
  _Fixture(Project project)
    : repository = ProjectRepository(initialProject: project),
      history = HistoryManager() {
    coordinator = CutCommandCoordinator(
      repository: repository,
      editingSession: EditingSessionState(activeCutId: _cut1),
      historyManager: history,
    );
  }

  final ProjectRepository repository;
  final HistoryManager history;
  late final CutCommandCoordinator coordinator;

  Project get project => repository.requireProject();

  Layer layer(CutId cutId, String id) =>
      requireLayer(project, cutId: cutId, layerId: LayerId(id));

  List<(int, int, String)> blocks(CutId cutId, String id) => [
    for (final entry in layer(cutId, id).timeline.entries)
      if (!entry.value.ghost)
        (entry.key, entry.value.length!, entry.value.frameId!.spelling),
  ];
}

_Fixture _fixture({
  required List<Layer> cut1,
  List<Layer>? cut2,
  LayerLinkRegistry? registry,
}) {
  return _Fixture(
    Project(
      id: const ProjectId('project-1'),
      name: 'Project',
      createdAt: DateTime.utc(2024),
      linkRegistry: registry ?? LayerLinkRegistry.empty,
      tracks: [
        Track(
          id: _track,
          name: 'Video',
          cuts: [
            _cut(_cut1, cut1),
            if (cut2 != null) _cut(_cut2, cut2),
          ],
        ),
      ],
    ),
  );
}

LayerAttachDrop _mount(String row, String base, [AttachedPlacement? side]) =>
    LayerAttachDrop(
      // ⑦ made this a list — a folder drop mounts every member it carries.
      // One rider is still the ordinary case.
      mounts: [
        (
          layerId: LayerId(row),
          baseId: LayerId(base),
          placement: side ?? AttachedPlacement.above,
        ),
      ],
    );

void main() {
  // 🗣️I-229 (유저 2026-12-20): 「어태치 화살표아이콘 눌러서 어태치타입(프리,
  // 싱크) 변경가능하게. 변경시 규칙은 기존 관련 어태치규칙 참고해서 통일」.
  group('a row turned on the base it rides', () {
    /// [fixture]'s `row` mounted on `base` of every cut, as a drag mounts it.
    void mounted(_Fixture fixture) => fixture.coordinator.setLayerAttachment(
      cutId: _cut1,
      attach: _mount('row', 'base', AttachedPlacement.below),
    );

    bool turn(_Fixture fixture, AttachedMode mode) =>
        fixture.coordinator.turnAttachment(
          cutId: _cut1,
          layerId: const LayerId('row'),
          mode: mode,
        );

    test('🎯synced → free: the blocks it was seen with are its own, on the '
        'same base and side — and back again', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1'), (2, 1, 'b2')]),
          _row('row', blocks: [(0, 2, 'r1'), (2, 1, 'r2')]),
        ],
      );
      mounted(fixture);
      final synced = fixture.layer(_cut1, 'row');
      expect(synced.attachedMode, AttachedMode.synced, reason: '⛔premise');

      expect(turn(fixture, AttachedMode.free), isTrue);
      final free = fixture.layer(_cut1, 'row');
      expect(free.attachedMode, AttachedMode.free);
      expect(free.attachedToLayerId, const LayerId('base'));
      expect(free.attachedPlacement, AttachedPlacement.below);
      expect(free.baseFrameLinks, isEmpty);
      expect(fixture.blocks(_cut1, 'row'), [(0, 2, 'r1'), (2, 1, 'r2')]);

      expect(turn(fixture, AttachedMode.synced), isTrue);
      final again = fixture.layer(_cut1, 'row');
      expect(again.attachedMode, AttachedMode.synced);
      expect(again.attachedPlacement, AttachedPlacement.below);
      expect(again.timeline, isEmpty);
      expect(again.baseFrameLinks, synced.baseFrameLinks);
      expect(again.frames, synced.frames, reason: 'no cel came or went');

      fixture.history.undo();
      expect(fixture.layer(_cut1, 'row').attachedMode, AttachedMode.free);
      fixture.history.undo();
      expect(fixture.layer(_cut1, 'row'), synced);
    });

    test('⛔free → synced is refused where its blocks are not the base\'s, '
        'and nothing is written', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1'), (2, 1, 'b2')]),
          _row('row', blocks: [(4, 3, 'r1')]),
        ],
      );
      mounted(fixture);
      final before = fixture.project;

      expect(turn(fixture, AttachedMode.synced), isFalse);
      expect(fixture.project, same(before));
    });

    test('🎯an empty free row turns synced, a cel of its own for each of '
        'the base\'s', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1'), (2, 1, 'b2')]),
          _row('row'),
        ],
      );
      mounted(fixture);
      expect(
        fixture.layer(_cut1, 'row').attachedMode,
        AttachedMode.free,
        reason: '⛔premise: an empty row mounts free',
      );

      expect(turn(fixture, AttachedMode.synced), isTrue);
      final row = fixture.layer(_cut1, 'row');
      expect(row.attachedMode, AttachedMode.synced);
      expect(row.baseFrameLinks.keys, [
        const FrameId('b1'),
        const FrameId('b2'),
      ]);

    });

    test('🎯every 겸용 cut turns with it, each by its own base — and one that '
        'cannot holds them all', () {
      _Fixture linked((int, int, String) inTheSecond) {
        final fixture = _fixture(
          cut1: [
            _row('base', blocks: [(0, 2, 'b1')]),
            _row('row', blocks: [(0, 2, 'r1')]),
          ],
          cut2: [
            _row('base2', blocks: [(0, 5, 'b1')]),
            _row('row2', blocks: [inTheSecond]),
          ],
          registry: _registry([
            ('g-base', 'base', 'base2'),
            ('g-row', 'row', 'row2'),
          ]),
        );
        mounted(fixture);
        return fixture;
      }

      final agreed = linked((0, 5, 'r1'));
      expect(
        agreed.layer(_cut2, 'row2').attachedMode,
        AttachedMode.synced,
        reason: '⛔premise',
      );
      expect(turn(agreed, AttachedMode.free), isTrue);
      expect(agreed.layer(_cut2, 'row2').attachedMode, AttachedMode.free);
      expect(agreed.blocks(_cut1, 'row'), [(0, 2, 'r1')]);
      expect(agreed.blocks(_cut2, 'row2'), [(0, 5, 'r1')]);
      expect(turn(agreed, AttachedMode.synced), isTrue);
      expect(agreed.layer(_cut2, 'row2').attachedMode, AttachedMode.synced);

      final apart = linked((3, 1, 'r1'));
      expect(turn(apart, AttachedMode.synced), isFalse);
      expect(apart.layer(_cut1, 'row').attachedMode, AttachedMode.free);
    });

    test('⛔free → synced is refused where a linked cut\'s row has another '
        'picture on the same cel of the base, in both', () {
      final f = _fixture(
        cut1: [
          _row('base', blocks: [(0, 4, 'b')]),
          _row(
            'fx',
            blocks: [(0, 4, 'one')],
            attachedTo: 'base',
            mode: AttachedMode.free,
          ),
        ],
        cut2: [
          _row('base-2', blocks: [(0, 8, 'b')]),
          _row(
            'fx-2',
            blocks: [(0, 8, 'other')],
            attachedTo: 'base-2',
            mode: AttachedMode.free,
          ),
        ],
        registry: _registry([('g1', 'base', 'base-2'), ('g2', 'fx', 'fx-2')]),
      );

      expect(
        f.coordinator.turnAttachment(
          cutId: _cut1,
          layerId: const LayerId('fx'),
          mode: AttachedMode.synced,
        ),
        isFalse,
      );
      expect(f.blocks(_cut1, 'fx'), [(0, 4, 'one')]);
      expect(f.blocks(_cut2, 'fx-2'), [(0, 8, 'other')]);
    });

    test('a row that rides no base does not turn, nor one already so', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1')]),
          _row('row', blocks: [(0, 2, 'r1')]),
        ],
      );
      expect(turn(fixture, AttachedMode.free), isFalse);
      mounted(fixture);
      final before = fixture.project;
      expect(turn(fixture, AttachedMode.synced), isFalse);
      expect(fixture.project, same(before));
    });
  });

  group('the MODE is decided across every use', () {
    test('SYNCED when the row already exposes what the base does — and the '
        'links are COMPLETE, so the always-mirror pass publishes no empty '
        'cel', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1'), (2, 1, 'b2')]),
          _row('row', blocks: [(0, 2, 'r1'), (2, 1, 'r2')]),
        ],
      );
      final celsBefore = fixture.layer(_cut1, 'row').frames.length;

      fixture.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: _mount('row', 'base'),
      );

      final row = fixture.layer(_cut1, 'row');
      expect(row.attachedToLayerId, const LayerId('base'));
      expect(row.attachedMode, AttachedMode.synced);
      expect(row.timeline, isEmpty, reason: 'the base owns the timing now');
      expect(row.baseFrameLinks, {
        const FrameId('b1'): const FrameId('r1'),
        const FrameId('b2'): const FrameId('r2'),
      });
      // THE oracle for completeness: a forgotten link does not stay
      // forgotten — the repository mints `attach-mirror-…` for it.
      expect(row.frames, hasLength(celsBefore));
      expect(
        row.frames.where((frame) => frame.id.spelling.startsWith('attach-mirror')),
        isEmpty,
      );
    });

    test('FREE when the row has timing of its own — and that timing survives', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1'), (2, 1, 'b2')]),
          _row('row', blocks: [(4, 3, 'r1')]),
        ],
      );

      fixture.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: _mount('row', 'base'),
      );

      final row = fixture.layer(_cut1, 'row');
      expect(row.attachedMode, AttachedMode.free);
      expect(row.baseFrameLinks, isEmpty);
      expect(fixture.blocks(_cut1, 'row'), [(4, 3, 'r1')]);
    });

    test('an EMPTY row on an EMPTY base is SYNCED — nothing to lose', () {
      final fixture = _fixture(
        cut1: [_row('base'), _row('row')],
      );
      fixture.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: _mount('row', 'base'),
      );
      expect(fixture.layer(_cut1, 'row').attachedMode, AttachedMode.synced);
    });

    test('ONE 겸용 sibling disagreeing makes the WHOLE mount free — the cut '
        'where the row has real work does not get it replaced', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1')]),
          _row('row', blocks: [(0, 2, 'r1')]), // agrees here
        ],
        cut2: [
          _row('base2', blocks: [(0, 2, 'b1')]),
          _row('row2', blocks: [(3, 1, 'r1')]), // its own rhythm
        ],
        registry: _registry([
          ('g-base', 'base', 'base2'),
          ('g-row', 'row', 'row2'),
        ]),
      );

      fixture.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: _mount('row', 'base'),
      );

      expect(fixture.layer(_cut1, 'row').attachedMode, AttachedMode.free);
      expect(fixture.layer(_cut2, 'row2').attachedMode, AttachedMode.free);
      expect(fixture.blocks(_cut2, 'row2'), [(3, 1, 'r1')]);
    });

    // ↩️Each was synced with the cel it had there: one cel of the base had
    // two on one row, and a copy of the two cuts showed the one's in both
    // (2027-01-02).
    test('🎯the two cuts show another picture each over one cel of the base: '
        'FREE, each with its own', () {
      final f = _fixture(
        cut1: [
          _row('base', blocks: [(0, 4, 'b')]),
          _row('fx', blocks: [(0, 4, 'one')]),
        ],
        cut2: [
          _row('base-2', blocks: [(0, 8, 'b')]),
          _row('fx-2', blocks: [(0, 8, 'other')]),
        ],
        registry: _registry([('g1', 'base', 'base-2'), ('g2', 'fx', 'fx-2')]),
      );

      f.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: _mount('fx', 'base'),
      );

      expect(f.layer(_cut1, 'fx').attachedToLayerId, const LayerId('base'));
      expect(f.layer(_cut2, 'fx-2').attachedToLayerId, const LayerId('base-2'));
      expect(f.layer(_cut1, 'fx').attachedMode, AttachedMode.free);
      expect(f.layer(_cut2, 'fx-2').attachedMode, AttachedMode.free);
      expect(f.blocks(_cut1, 'fx'), [(0, 4, 'one')]);
      expect(f.blocks(_cut2, 'fx-2'), [(0, 8, 'other')]);
    });

    test('…and the same one, or none on the same: SYNCED', () {
      for (final (base, cel) in [('b', 'one'), ('b2', 'other')]) {
        final f = _fixture(
          cut1: [
            _row('base', blocks: [(0, 4, 'b')]),
            _row('fx', blocks: [(0, 4, 'one')]),
          ],
          cut2: [
            _row('base-2', blocks: [(0, 8, base)]),
            _row('fx-2', blocks: [(0, 8, cel)]),
          ],
          registry: _registry([('g1', 'base', 'base-2'), ('g2', 'fx', 'fx-2')]),
        );

        f.coordinator.setLayerAttachment(
          cutId: _cut1,
          attach: _mount('fx', 'base'),
        );

        expect(f.layer(_cut1, 'fx').attachedMode, AttachedMode.synced);
        expect(f.layer(_cut2, 'fx-2').attachedMode, AttachedMode.synced);
        expect(f.layer(_cut2, 'fx-2').baseFrameLinks[FrameId(base)]?.spelling, cel);
      }
    });

    test('the relation MIRRORS onto the sibling — pointing at the sibling\'s '
        'own base — as ONE undo step', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1')]),
          _row('row', blocks: [(0, 2, 'r1')]),
        ],
        cut2: [
          _row('base2', blocks: [(0, 2, 'b1')]),
          _row('row2', blocks: [(0, 2, 'r1')]),
        ],
        registry: _registry([
          ('g-base', 'base', 'base2'),
          ('g-row', 'row', 'row2'),
        ]),
      );

      fixture.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: _mount('row', 'base', AttachedPlacement.below),
      );

      expect(fixture.history.undoCount, 1);
      expect(fixture.layer(_cut2, 'row2').attachedToLayerId, const LayerId('base2'));
      expect(
        fixture.layer(_cut2, 'row2').attachedPlacement,
        AttachedPlacement.below,
      );
      expect(fixture.layer(_cut1, 'row').attachedMode, AttachedMode.synced);
      expect(fixture.layer(_cut2, 'row2').attachedMode, AttachedMode.synced);

      fixture.history.undo();

      expect(fixture.layer(_cut1, 'row').attachedToLayerId, isNull);
      expect(fixture.layer(_cut2, 'row2').attachedToLayerId, isNull);
      expect(fixture.blocks(_cut1, 'row'), [(0, 2, 'r1')]);
      expect(fixture.blocks(_cut2, 'row2'), [(0, 2, 'r1')]);
    });

    test('a sibling the BASE does not reach is left alone and does not vote', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1')]),
          _row('row', blocks: [(0, 2, 'r1')]),
        ],
        cut2: [
          // No counterpart for the base here, and this row's own rhythm
          // would have forced FREE if the cut counted as a use.
          _row('row2', blocks: [(5, 1, 'r1')]),
        ],
        registry: _registry([('g-row', 'row', 'row2')]),
      );

      fixture.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: _mount('row', 'base'),
      );

      expect(fixture.layer(_cut1, 'row').attachedMode, AttachedMode.synced);
      expect(fixture.layer(_cut2, 'row2').attachedToLayerId, isNull);
    });
  });

  group('detaching', () {
    test('BAKES each cut against ITS OWN base — one cut\'s rhythm is never '
        'dressed onto another', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1'), (2, 1, 'b2')]),
          _row('row', attachedTo: 'base', links: {'b1': 'r1', 'b2': 'r2'}),
        ],
        cut2: [
          // Same cel bank, re-exposed to a different rhythm (겸용).
          _row('base2', blocks: [(1, 1, 'b1'), (4, 3, 'b2')]),
          _row('row2', attachedTo: 'base2', links: {'b1': 'r1', 'b2': 'r2'}),
        ],
        registry: _registry([
          ('g-base', 'base', 'base2'),
          ('g-row', 'row', 'row2'),
        ]),
      );

      fixture.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: LayerAttachDrop(detachIds: {const LayerId('row')}),
        description: 'Detach layer',
      );

      expect(fixture.layer(_cut1, 'row').attachedToLayerId, isNull);
      expect(fixture.layer(_cut2, 'row2').attachedToLayerId, isNull);
      expect(fixture.blocks(_cut1, 'row'), [(0, 2, 'r1'), (2, 1, 'r2')]);
      expect(fixture.blocks(_cut2, 'row2'), [(1, 1, 'r1'), (4, 3, 'r2')]);
      expect(fixture.history.undoCount, 1);
    });

    test('undo puts the row back on the base, mirror and all', () {
      final fixture = _fixture(
        cut1: [
          _row('base', blocks: [(0, 2, 'b1'), (2, 1, 'b2')]),
          _row('row', attachedTo: 'base', links: {'b1': 'r1', 'b2': 'r2'}),
        ],
      );

      fixture.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: LayerAttachDrop(detachIds: {const LayerId('row')}),
      );
      fixture.history.undo();

      final row = fixture.layer(_cut1, 'row');
      expect(row.attachedToLayerId, const LayerId('base'));
      expect(row.attachedMode, AttachedMode.synced);
      expect(row.timeline, isEmpty);
      expect(row.baseFrameLinks, hasLength(2));
      expect(
        row.frames.where((frame) => frame.id.spelling.startsWith('attach-mirror')),
        isEmpty,
        reason: 'the links were complete, so nothing had to be minted',
      );
    });

    test('a row that rides nothing is not an undo entry', () {
      final fixture = _fixture(cut1: [_row('base'), _row('row')]);
      fixture.coordinator.setLayerAttachment(
        cutId: _cut1,
        attach: LayerAttachDrop(detachIds: {const LayerId('row')}),
      );
      expect(fixture.history.undoCount, 0);
    });
  });

  test('a move and the attach change it made are ONE undo step', () {
    final fixture = _fixture(
      cut1: [
        _row('base', blocks: [(0, 2, 'b1')]),
        _row('over', attachedTo: 'base', links: {'b1': 'o1'}),
        _row('row', blocks: [(0, 2, 'r1')]),
      ],
    );

    // What a drop strictly inside the group commits: the order AND the mount.
    fixture.coordinator.setLayerPlacement(
      cutId: _cut1,
      order: const [LayerId('base'), LayerId('row'), LayerId('over')],
      movedIds: {const LayerId('row')},
      attach: _mount('row', 'base'),
      description: 'Move layer',
    );

    expect(fixture.history.undoCount, 1);
    expect(
      requireCut(fixture.project, _cut1).layers.map((layer) => layer.id.value),
      ['base', 'row', 'over'],
    );
    expect(fixture.layer(_cut1, 'row').attachedToLayerId, const LayerId('base'));

    fixture.history.undo();

    expect(
      requireCut(fixture.project, _cut1).layers.map((layer) => layer.id.value),
      ['base', 'over', 'row'],
    );
    expect(fixture.layer(_cut1, 'row').attachedToLayerId, isNull);
  });
}
