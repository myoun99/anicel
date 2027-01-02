import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/commands/link_mirror.dart';

/// linkMirrorTargets is the mirror core four commands (name, mark, kind,
/// delete) fan out through, but no test named it directly — its two
/// branches were only reached, if at all, through those commands. Pin them.
Project _project(LayerLinkRegistry registry) => Project(
  id: const ProjectId('project'),
  name: 'Project',
  tracks: const [],
  createdAt: DateTime(2020),
  linkRegistry: registry,
);

const _track = TrackId('track');
const _cut1 = CutId('cut-1');
const _cut2 = CutId('cut-2');
const _layerA = LayerId('layer-a');
const _layerB = LayerId('layer-b');

void main() {
  test('an UNLINKED layer mirrors to itself only', () {
    final project = _project(LayerLinkRegistry.empty);

    final targets = linkMirrorTargets(
      project,
      cutId: _cut1,
      layerId: _layerA,
    );

    expect(targets, [(cutId: _cut1, layerId: _layerA)]);
  });

  test('a LINKED layer fans out to every member of its group', () {
    final project = _project(
      LayerLinkRegistry(
        groups: [
          LayerLinkGroup(
            id: 'group-1',
            members: const [
              LayerLinkMember(trackId: _track, cutId: _cut1, layerId: _layerA),
              LayerLinkMember(trackId: _track, cutId: _cut2, layerId: _layerB),
            ],
          ),
        ],
      ),
    );

    // Asked from either member, the fan-out is the whole group.
    expect(linkMirrorTargets(project, cutId: _cut1, layerId: _layerA), [
      (cutId: _cut1, layerId: _layerA),
      (cutId: _cut2, layerId: _layerB),
    ]);
    expect(linkMirrorTargets(project, cutId: _cut2, layerId: _layerB), [
      (cutId: _cut1, layerId: _layerA),
      (cutId: _cut2, layerId: _layerB),
    ]);
  });

  test('linkedCutSiblings: a sibling holding TWO members of ONE group is '
      'still a full match — link-duplicating inside a linked cut must '
      'not silently drop the 겸용 lockstep (a resize then split the '
      'sizes and the first stroke destroyed the shared cel bank)', () {
    Layer layer(String id) => Layer(
      id: LayerId(id),
      name: id,
      frames: const [],
      timeline: const {},
    );
    Cut cut(CutId id, List<Layer> layers) => Cut(
      id: id,
      name: id.value,
      duration: 8,
      canvasSize: const CanvasSize(width: 640, height: 360),
      layers: layers,
    );
    final project = Project(
      id: const ProjectId('project'),
      name: 'Project',
      createdAt: DateTime(2020),
      tracks: [
        Track(
          id: _track,
          name: 'T',
          cuts: [
            cut(_cut1, [layer('layer-a')]),
            cut(_cut2, [layer('layer-b'), layer('layer-b2')]),
          ],
        ),
      ],
      linkRegistry: LayerLinkRegistry(
        groups: [
          LayerLinkGroup(
            id: 'group-1',
            members: const [
              LayerLinkMember(trackId: _track, cutId: _cut1, layerId: _layerA),
              LayerLinkMember(trackId: _track, cutId: _cut2, layerId: _layerB),
              LayerLinkMember(
                trackId: _track,
                cutId: _cut2,
                layerId: LayerId('layer-b2'),
              ),
            ],
          ),
        ],
      ),
    );

    expect(
      linkedCutSiblings(project, cutId: _cut1),
      [_cut2],
      reason: 'counting MEMBERS instead of per-layer coverage read 2 '
          'against 1 and excluded the genuine sibling — asymmetrically',
    );
    expect(linkedCutSiblings(project, cutId: _cut2), [_cut1]);
  });

  group('of four cuts, the second with a row of each of the first and the '
      'third', () {
    Cut cut(CutId id, Map<String, String> celOfRow) => Cut(
      id: id,
      name: id.value,
      duration: 8,
      canvasSize: const CanvasSize(width: 640, height: 360),
      layers: [
        for (final MapEntry(key: row, value: cel) in celOfRow.entries)
          Layer(
            id: LayerId(row),
            name: row,
            frames: [Frame(id: FrameId(cel), duration: 1)],
          ),
      ],
    );
    const cut3 = CutId('cut-3');
    const cut4 = CutId('cut-4');
    LayerLinkMember row(CutId cut, String id) =>
        LayerLinkMember(trackId: _track, cutId: cut, layerId: LayerId(id));
    final project = Project(
      id: const ProjectId('project'),
      name: 'Project',
      createdAt: DateTime(2020),
      tracks: [
        Track(
          id: _track,
          name: 'V1',
          cuts: [
            cut(_cut1, {'a': 'cel', 'a-again': 'cel', 'b': 'beside'}),
            cut(_cut2, {'a-2': 'cel', 'c-2': 'beside there'}),
            cut(cut3, {'c-3': 'beside there', 'd': 'elsewhere'}),
            cut(cut4, {'e': 'apart'}),
          ],
        ),
      ],
      linkRegistry: LayerLinkRegistry(
        groups: [
          LayerLinkGroup(
            id: 'a',
            members: [
              row(_cut1, 'a'),
              row(_cut1, 'a-again'),
              row(_cut2, 'a-2'),
            ],
          ),
          LayerLinkGroup(
            id: 'c',
            members: [row(_cut2, 'c-2'), row(cut3, 'c-3')],
          ),
        ],
      ),
    );

    test('🎯the names beside a row are those of the other rows of every cut '
        'its cels are in — and none of its own, by whatever use of it', () {
      expect(
        celNamesBeside(project, cutId: _cut1, layerId: const LayerId('a')),
        {const FrameId('beside'), const FrameId('beside there')},
      );
    });

    test('🎯one paper lies under every cut joined by one with a row of '
        'both, itself first', () {
      expect(cutsOnOnePaper(project, cutId: _cut1), [_cut1, _cut2, cut3]);
      expect(cutsOnOnePaper(project, cutId: _cut2), [_cut2, _cut1, cut3]);
      expect(cutsOnOnePaper(project, cutId: cut3), [cut3, _cut2, _cut1]);
      expect(cutsOnOnePaper(project, cutId: cut4), [cut4]);
    });
  });

  test('a layer outside any group stands alone even when groups exist', () {
    final project = _project(
      LayerLinkRegistry(
        groups: [
          LayerLinkGroup(
            id: 'group-1',
            members: const [
              LayerLinkMember(trackId: _track, cutId: _cut1, layerId: _layerA),
              LayerLinkMember(trackId: _track, cutId: _cut2, layerId: _layerB),
            ],
          ),
        ],
      ),
    );

    expect(
      linkMirrorTargets(project, cutId: _cut1, layerId: const LayerId('solo')),
      [(cutId: _cut1, layerId: const LayerId('solo'))],
    );
  });

  /// F-343: a conte row is found by WHO IT RIDES, wherever its cut's stack
  /// has it — as the laying reads a conte group (`trackWithItsConteLaid`).
  /// Inside a step the structure waits for the step's last write
  /// (`asOneConteWrite`), so a verb can ask of a cut whose rows no laying
  /// has gathered yet.
  test('a conte row riding APART from the rest of its group walks its seat '
      'in every cut', () {
    Layer conte(String cut) => Layer(
      id: LayerId('$cut-conte'),
      name: 'Conte',
      kind: LayerKind.storyboard,
      frames: const [],
    );
    Layer x(String cut) => Layer(
      id: LayerId('$cut-x'),
      name: 'X',
      kind: LayerKind.storyboard,
      attachedToLayerId: LayerId('$cut-conte'),
      conteKey: const ConteKey('x'),
      frames: const [],
    );
    Cut cutOf(String id, List<Layer> layers) => Cut(
      id: CutId(id),
      name: id,
      duration: 12,
      canvasSize: const CanvasSize(width: 640, height: 360),
      layers: layers,
    );
    final project = Project(
      id: const ProjectId('project'),
      name: 'Project',
      createdAt: DateTime(2020),
      tracks: [
        Track(
          id: _track,
          name: 'V1',
          cuts: [
            // An ink a write stood between a's conte and the row riding it.
            cutOf('a', [
              conte('a'),
              Layer(id: const LayerId('a-ink'), name: 'Ink', frames: const []),
              x('a'),
            ]),
            cutOf('b', [conte('b'), x('b')]),
          ],
        ),
      ],
    );

    expect(conteHeadTargets(project, const LayerId('a-x')), [
      (cutId: const CutId('a'), layerId: const LayerId('a-x')),
      (cutId: const CutId('b'), layerId: const LayerId('b-x')),
    ]);
  });

  group('a conte family asked once a walk '
      '(a-shift-click-over-cuts-hangs-the-app-at-1500-cuts)', () {
    Layer conte(String cut) => Layer(
      id: LayerId('$cut-conte'),
      name: 'Conte',
      kind: LayerKind.storyboard,
      frames: const [],
    );
    Layer x(String id, String cut) => Layer(
      id: LayerId(id),
      name: 'X',
      kind: LayerKind.storyboard,
      attachedToLayerId: LayerId('$cut-conte'),
      conteKey: const ConteKey('x'),
      frames: const [],
    );
    Cut cutOf(String id, List<Layer> layers) => Cut(
      id: CutId(id),
      name: id,
      duration: 12,
      canvasSize: const CanvasSize(width: 640, height: 360),
      layers: layers,
    );
    // Cut a holds two rows of one key — a step's paste, before the laying
    // gives the second its own (`asOneConteWrite`).
    final project = Project(
      id: const ProjectId('project'),
      name: 'Project',
      createdAt: DateTime(2020),
      tracks: [
        Track(
          id: _track,
          name: 'V1',
          cuts: [
            cutOf('a', [conte('a'), x('a-x', 'a'), x('a-x-copy', 'a')]),
            cutOf('b', [conte('b'), x('b-x', 'b')]),
          ],
        ),
      ],
    );
    Set<LayerId> ids(List<({CutId cutId, LayerId layerId})> targets) => {
      for (final target in targets) target.layerId,
    };

    // The copy's place answers cut b's row, and b's place answers cut a's
    // FIRST row of the key: a row the copy's own answer never names.
    test('a head walked from the second row of a key in its cut reaches '
        'the first, as asking every row did', () {
      expect(
        ids(
          headMirrorTargets(
            project,
            cutId: const CutId('a'),
            layerId: const LayerId('a-x-copy'),
          ),
        ),
        {
          const LayerId('a-x-copy'),
          const LayerId('b-x'),
          const LayerId('a-x'),
        },
      );
    });

    test('a conte row deleted is its row in every cut', () {
      expect(
        ids(
          deleteMirrorTargets(
            project,
            cutId: const CutId('b'),
            layerId: const LayerId('b-x'),
          ),
        ),
        {const LayerId('b-x'), const LayerId('a-x')},
      );
    });
  });
}
