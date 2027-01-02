import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/commands/convert_to_linked_cut_command.dart';
import 'package:anicel/src/services/commands/convert_to_linked_cut_plan.dart';
import 'package:anicel/src/services/commands/cut_command_input_planner.dart'
    show planConvertToLinkedCutCommandInput;
import 'package:anicel/src/services/project_repository.dart';

import '../../helpers/attached_run.dart';

/// 겸용 변경 unions a row only ONE cut holds into the other. A row that
/// rides a base is nothing without it (`planAddLayerCommandInput`: 「an
/// attach row without its base is not a row at all」) — but the union copied
/// an attach row with its link still naming the base in the cut it came
/// from, and appended it on top of the other cut's stack: a row with no
/// base there, which the rail and the composite both skip (found 2026-10-04,
/// measured, while F-278 was on the bench).
///
/// The copy rides its base's COUNTERPART — the row the base is paired with,
/// or the base's own union copy — and sits where a new attach row is added:
/// the outer end of that base's group, on its own side.
///
/// Any other row stands in the other cut where it stands in its own, by the
/// law of a row added to a 겸용 cut (`mirroredInsertionIndex`), in the folder
/// it is in. ↩️It went on top of the stack, out of its folder; and an
/// adjustment row, which grades what it stands above, was kept out of the
/// conversion for it (F-744, 유저 2026-12-22: 「글로벌아닌이상
/// 링크되야하고」).
void main() {
  const originId = CutId('origin');
  const targetId = CutId('target');

  Layer cel(String id, String name, {String? folder}) => Layer(
    id: LayerId(id),
    name: name,
    frames: const [],
    timeline: const {},
    folderId: folder == null ? null : LayerId(folder),
  );

  Layer rider(
    String id,
    String name, {
    required String on,
    AttachedPlacement placement = AttachedPlacement.above,
  }) => Layer(
    id: LayerId(id),
    name: name,
    frames: const [],
    timeline: const {},
    onTimesheet: false,
    attachedToLayerId: LayerId(on),
    attachedPlacement: placement,
  );

  Layer folder(String id, String name, {String? within}) => createFolderLayer(
    id: LayerId(id),
    name: name,
    parentId: within == null ? null : LayerId(within),
  );

  Layer graded(String id, String name, List<LayerEffect> effects) => Layer(
    id: LayerId(id),
    name: name,
    kind: LayerKind.adjustment,
    frames: const [],
    timeline: const {},
    effects: effects,
  );

  /// The brightness effect [id], turned to [value].
  LayerEffect brightness(String id, double value) => LayerEffect.defaults(
    id: EffectId(id),
    kind: EffectKind.brightnessContrast,
  ).withParameter('brightness', EffectParameter(value: value));

  /// A lens blur reading its depth off [row].
  LayerEffect lensOn(String row) => LayerEffect.defaults(
    id: const EffectId('lens'),
    kind: EffectKind.cameraLensBlur,
  ).withLayer('blurMapLayer', LayerId(row));

  double brightnessOf(Layer row) =>
      row.effects.single.parameterOf('brightness').value;

  /// Two cuts holding [origin] and [target] (bottom row first), converted
  /// origin → target.
  ({
    ProjectRepository repository,
    ConvertToLinkedCutCommand convert,
    ConvertToLinkedCutPlan plan,
  })
  converted({
    required List<Layer> origin,
    required List<Layer> target,
  }) {
    Cut cut(CutId id, String name, List<Layer> layers) => Cut(
      id: id,
      name: name,
      duration: 4,
      canvasSize: const CanvasSize(width: 8, height: 8),
      layers: layers,
    );
    final repository = ProjectRepository(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'T',
            cuts: [
              cut(originId, '1', origin),
              cut(targetId, '2', target),
            ],
          ),
        ],
      ),
    );
    final project = repository.requireProject();
    final cuts = project.tracks.single.cuts;
    final plan = planConvertToLinkedCut(
      project: project,
      originCut: cuts.first,
      targetCut: cuts.last,
    );
    final input = planConvertToLinkedCutCommandInput(
      project: project,
      originCut: cuts.first,
      targetCut: cuts.last,
    );
    final convert = ConvertToLinkedCutCommand(
      repository: repository,
      brushFrameStore: BrushFrameStore(),
      originCutId: originId,
      targetCutId: targetId,
      unionLayerIdMap: input.unionLayerIdMap,
      newGroupIdBySource: input.newGroupIdBySource,
      coveringFrameIdBySource: input.coveringFrameIdBySource,
    )..execute();
    return (repository: repository, convert: convert, plan: plan);
  }

  List<Layer> rowsOf(ProjectRepository repository, CutId cutId) => repository
      .requireProject()
      .tracks
      .single
      .cuts
      .firstWhere((cut) => cut.id == cutId)
      .layers;

  /// The row of [cutId] linked to ([fromCut], [id]).
  Layer counterpart(
    ProjectRepository repository,
    CutId fromCut,
    String id,
    CutId cutId,
  ) {
    final group = repository.requireProject().linkRegistry.groupOf(
      cutId: fromCut,
      layerId: LayerId(id),
    )!;
    final there = group.members.firstWhere((member) => member.cutId == cutId);
    return rowsOf(
      repository,
      cutId,
    ).firstWhere((layer) => layer.id == there.layerId);
  }

  List<String> names(List<Layer> rows) => [for (final row in rows) row.name];

  // The rows stand the other way round there: what it stands by in its own
  // cut is out of the base's run in the other.
  test('🎯a row that rides its base stands by it, on its own side, in a cut '
      'whose rows stand the other way round', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('b', 'B'),
        rider('a-1', 'under A', on: 'a', placement: AttachedPlacement.below),
        cel('a', 'A'),
        rider('a+1', 'over A', on: 'a'),
        cel('c', 'C'),
      ],
      target: [cel('tc', 'C'), cel('ta', 'A'), cel('tb', 'B')],
    );

    expect(
      names(rowsOf(repository, targetId)),
      ['C', 'under A', 'A', 'over A', 'B'],
    );
  });

  test('an attach row only the origin holds rides the TARGET\'s base, right '
      'above it — and undo takes it back out', () {
    final (:repository, :convert, plan: _) = converted(
      origin: [cel('a', 'A'), rider('a+1', 'A+1', on: 'a'), cel('b', 'B')],
      target: [cel('ta', 'A'), cel('tb', 'B')],
    );

    final target = rowsOf(repository, targetId);
    final copy = counterpart(repository, originId, 'a+1', targetId);
    expect(copy.attachedToLayerId, const LayerId('ta'));
    expect(
      attachedBaseOf(copy, target)?.name,
      'A',
      reason: 'a row with its base in the cut it lives in',
    );
    expect(names(target), ['A', 'A+1', 'B'], reason: 'in its base\'s group');

    convert.undo();
    expect(names(rowsOf(repository, targetId)), ['A', 'B']);
  });

  test('…and one only the TARGET holds rides the origin\'s base, below it '
      'when it sits below', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [cel('x', 'X'), cel('a', 'A')],
      target: [
        cel('tx', 'X'),
        rider('ta-1', 'A-1', on: 'ta', placement: AttachedPlacement.below),
        cel('ta', 'A'),
      ],
    );

    final origin = rowsOf(repository, originId);
    final copy = counterpart(repository, targetId, 'ta-1', originId);
    expect(copy.attachedToLayerId, const LayerId('a'));
    expect(names(origin), ['X', 'A-1', 'A']);
  });

  test('a base only one cut holds takes its attach rows with it: they ride '
      'the base\'s own copy, in the order they stood', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('a', 'A'),
        rider('c-2', 'C-2', on: 'c', placement: AttachedPlacement.below),
        rider('c-1', 'C-1', on: 'c', placement: AttachedPlacement.below),
        cel('c', 'C'),
        rider('c+1', 'C+1', on: 'c'),
        rider('c+2', 'C+2', on: 'c'),
      ],
      target: [cel('ta', 'A')],
    );

    final target = rowsOf(repository, targetId);
    final base = counterpart(repository, originId, 'c', targetId);
    expect(names(target), ['A', 'C-2', 'C-1', 'C', 'C+1', 'C+2']);
    for (final id in ['c-2', 'c-1', 'c+1', 'c+2']) {
      expect(
        counterpart(repository, originId, id, targetId).attachedToLayerId,
        base.id,
        reason: id,
      );
    }
    expect(
      names(attachedRun(base.id, target)),
      ['C-2', 'C-1', 'C', 'C+1', 'C+2'],
      reason: 'one group, contiguous',
    );
  });

  test('new rows join the rows the group already has, at its outer end — '
      'where a new attach row is added', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('a', 'A'),
        rider('a+1', 'A+1', on: 'a'),
        rider('a+2', 'A+2', on: 'a'),
      ],
      target: [cel('ta', 'A'), rider('ta+1', 'A+1', on: 'ta'), cel('tb', 'B')],
    );

    expect(names(rowsOf(repository, targetId)), ['A', 'A+1', 'A+2', 'B']);
    expect(names(rowsOf(repository, originId)), ['A', 'A+1', 'A+2', 'B']);
  });

  test('the copy takes its base\'s folder there — a row with none inside a '
      'folder\'s run would break the run', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [cel('a', 'A'), rider('a+1', 'A+1', on: 'a')],
      // A folder row sits directly above its members' run.
      target: [
        cel('ta', 'A', folder: 'tf'),
        cel('tz', 'Z', folder: 'tf'),
        createFolderLayer(id: const LayerId('tf'), name: 'F'),
      ],
    );

    final target = rowsOf(repository, targetId);
    final copy = counterpart(repository, originId, 'a+1', targetId);
    expect(copy.folderId, const LayerId('tf'));
    expect(names(target), ['A', 'A+1', 'Z', 'F']);
    expect(folderStructureProblem(target), isNull);
  });

  // The two halves of the union ran as one loop written twice until this
  // round; these two say what each way round still does.
  test('the side a row comes from is canonical for it — it holds the '
      'pixels — whichever cut that is', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [cel('a', 'A'), cel('o', 'OnlyHere')],
      target: [cel('ta', 'A'), cel('t', 'OnlyThere')],
    );
    final registry = repository.requireProject().linkRegistry;

    expect(
      registry.groupOf(cutId: originId, layerId: const LayerId('o'))!.canonical,
      isA<LayerLinkMember>()
          .having((member) => member.cutId, 'cut', originId)
          .having((member) => member.layerId, 'row', const LayerId('o')),
    );
    expect(
      registry.groupOf(cutId: targetId, layerId: const LayerId('t'))!.canonical,
      isA<LayerLinkMember>()
          .having((member) => member.cutId, 'cut', targetId)
          .having((member) => member.layerId, 'row', const LayerId('t')),
    );
  });

  /// [cut]'s rows, bottom first, each with the folder it stands in — and the
  /// stack is whole.
  List<(String, String?)> standing(ProjectRepository repository, CutId cut) {
    final rows = rowsOf(repository, cut);
    expect(folderStructureProblem(rows), isNull);
    return [
      for (final row in rows) (row.name, rows.folderById(row.folderId)?.name),
    ];
  }

  test('🚨a row that rides nothing stands in the other cut where it stands in '
      'its own: right above the nearest row below it that both hold', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [cel('c', 'C'), cel('a', 'A'), cel('d', 'D'), cel('b', 'B')],
      target: [cel('ta', 'A'), cel('tx', 'X'), cel('tb', 'B')],
    );

    const both = ['C', 'A', 'D', 'X', 'B'];
    expect(names(rowsOf(repository, targetId)), both);
    expect(names(rowsOf(repository, originId)), both);
  });

  test('🚨a folder only one cut holds arrives with what it holds in it, a '
      'folder in a folder too', () {
    final rows = [
      cel('a', 'A'),
      cel('m', 'M', folder: 'g'),
      folder('g', 'G', within: 'f'),
      cel('n', 'N', folder: 'f'),
      folder('f', 'F'),
      cel('b', 'B'),
    ];
    final (:repository, convert: _, plan: _) = converted(
      origin: rows,
      target: [cel('ta', 'A'), cel('tb', 'B')],
    );

    const whole = [
      ('A', null),
      ('M', 'G'),
      ('G', 'F'),
      ('N', 'F'),
      ('F', null),
      ('B', null),
    ];
    expect(standing(repository, originId), whole);
    expect(standing(repository, targetId), whole);
  });

  test('a row of a folder both cuts hold lands in it, however the other cut '
      'filled it', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('a', 'A', folder: 'f'),
        cel('n', 'N', folder: 'f'),
        folder('f', 'F'),
      ],
      // A stands outside F here, over it: no place to stand by.
      target: [
        cel('tk', 'K', folder: 'tf'),
        folder('tf', 'F'),
        cel('ta', 'A'),
      ],
    );

    expect(standing(repository, targetId), [
      ('N', 'F'),
      ('K', 'F'),
      ('F', null),
      ('A', null),
    ]);
  });

  test('a row in no folder stands above the folder its neighbour is in there, '
      'never in the middle of it', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [cel('a', 'A'), cel('n', 'N'), cel('b', 'B')],
      target: [
        cel('ta', 'A', folder: 'tf'),
        cel('tk', 'K', folder: 'tf'),
        folder('tf', 'F'),
        cel('tb', 'B'),
      ],
    );

    expect(standing(repository, targetId), [
      ('A', 'F'),
      ('K', 'F'),
      ('F', null),
      ('N', null),
      ('B', null),
    ]);
  });

  test('…nor in the middle of an attach group', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [cel('a', 'A'), cel('n', 'N')],
      target: [cel('ta', 'A'), rider('ta+1', 'A+1', on: 'ta')],
    );

    expect(names(rowsOf(repository, targetId)), ['A', 'A+1', 'N']);
    expect(names(rowsOf(repository, originId)), ['A', 'A+1', 'N']);
  });

  test('an attach group\'s own folder arrives in the group, its rows in it', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('a', 'A'),
        rider('a+1', 'A+1', on: 'a').copyWith(folderId: const LayerId('o')),
        folder('o', 'O'),
        cel('b', 'B'),
      ],
      target: [cel('ta', 'A'), cel('tb', 'B')],
    );

    expect(standing(repository, targetId), [
      ('A', null),
      ('A+1', 'O'),
      ('O', null),
      ('B', null),
    ]);
    expect(
      counterpart(repository, originId, 'a+1', targetId).attachedToLayerId,
      const LayerId('ta'),
    );
  });

  // A folder let go empty on a row rides it itself (F-139).
  Layer ridingFolder(
    String id,
    String name, {
    required String on,
    AttachedPlacement placement = AttachedPlacement.above,
  }) => folder(id, name).copyWith(
    attachedToLayerId: LayerId(on),
    attachedPlacement: placement,
  );

  test('🎯a folder that rides a base arrives once, among the rows that ride '
      'it, with what it holds', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('a', 'A'),
        rider('a+1', 'A+1', on: 'a'),
        folder('i', 'I', within: 'o'),
        rider('a+2', 'A+2', on: 'a').copyWith(folderId: const LayerId('o')),
        ridingFolder('o', 'O', on: 'a'),
        rider('a+3', 'A+3', on: 'a'),
        cel('b', 'B'),
      ],
      target: [cel('ta', 'A'), cel('tb', 'B')],
    );

    final target = rowsOf(repository, targetId);
    expect(standing(repository, targetId), [
      ('A', null),
      ('A+1', null),
      ('I', 'O'),
      ('A+2', 'O'),
      ('O', null),
      ('A+3', null),
      ('B', null),
    ]);
    expect(
      counterpart(repository, originId, 'o', targetId).attachedToLayerId,
      const LayerId('ta'),
    );
    expect(rowsStandWhole(target), isTrue);
  });

  test('🎯…below its base too', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('b', 'B'),
        ridingFolder('o', 'O', on: 'a', placement: AttachedPlacement.below),
        rider('a-1', 'A-1', on: 'a', placement: AttachedPlacement.below),
        cel('a', 'A'),
      ],
      target: [cel('ta', 'A'), cel('tb', 'B')],
    );

    final target = rowsOf(repository, targetId);
    expect(names(target), ['O', 'A-1', 'A', 'B']);
    expect(rowsStandWhole(target), isTrue);
  });

  test('🎯a folder that rides a base arrives in the one it is in, which rides '
      'that base too', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('a', 'A'),
        rider('a+1', 'A+1', on: 'a').copyWith(folderId: const LayerId('i')),
        ridingFolder('i', 'I', on: 'a').copyWith(folderId: const LayerId('o')),
        ridingFolder('o', 'O', on: 'a'),
      ],
      target: [cel('ta', 'A')],
    );

    expect(standing(repository, targetId), [
      ('A', null),
      ('A+1', 'I'),
      ('I', 'O'),
      ('O', null),
    ]);
  });

  test('🎯the folder of the rows under a base arrives under it, and one in it '
      'in it', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        rider('b-1', 'B-1', on: 'b', placement: AttachedPlacement.below)
            .copyWith(folderId: const LayerId('g')),
        folder('g', 'G', within: 'f'),
        folder('f', 'F'),
        cel('b', 'B'),
      ],
      target: [cel('tb', 'B')],
    );

    expect(standing(repository, targetId), [
      ('B-1', 'G'),
      ('G', 'F'),
      ('F', null),
      ('B', null),
    ]);
  });

  test('🎯…and the folder of the rows over it over it', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('a', 'A'),
        rider('a+1', 'A+1', on: 'a').copyWith(folderId: const LayerId('g')),
        folder('g', 'G', within: 'f'),
        folder('f', 'F'),
      ],
      target: [cel('ta', 'A')],
    );

    expect(standing(repository, targetId), [
      ('A', null),
      ('A+1', 'G'),
      ('G', 'F'),
      ('F', null),
    ]);
  });

  group('of a folder that files a base\'s rows in one cut and others in the '
      'other', () {
    late ProjectRepository repository;

    void convert({
      required List<Layer> origin,
      required List<Layer> target,
    }) {
      repository = converted(origin: origin, target: target).repository;
      for (final cut in [originId, targetId]) {
        expect(rowsStandWhole(rowsOf(repository, cut)), isTrue);
      }
    }

    test('🎯neither cut\'s rows are put in it with the other\'s', () {
      convert(
        origin: [
          cel('n', 'N', folder: 'f'),
          folder('f', 'F'),
          cel('b', 'B'),
        ],
        target: [
          rider('tb-1', 'B-1', on: 'tb', placement: AttachedPlacement.below)
              .copyWith(folderId: const LayerId('tf')),
          folder('tf', 'F'),
          cel('tb', 'B'),
        ],
      );

      expect(standing(repository, originId), [
        ('N', 'F'),
        ('F', null),
        ('B-1', null),
        ('B', null),
      ]);
      expect(standing(repository, targetId), [
        ('N', null),
        ('B-1', 'F'),
        ('F', null),
        ('B', null),
      ]);
    });

    // The conte's structure gives a cut a folder riding none, by a name one
    // of the cut's own may have.
    test('🎯the folder of a base\'s rows is the one that holds them there, and '
        'no other of its name', () {
      convert(
        origin: [
          cel('b', 'B'),
          rider('b+1', 'B+1', on: 'b')
              .copyWith(folderId: const LayerId('f')),
          folder('f', 'F').copyWith(attachedToLayerId: const LayerId('b')),
        ],
        target: [
          folder('own', 'F'),
          cel('tb', 'B'),
          rider('tb+1', 'B+1', on: 'tb')
              .copyWith(folderId: const LayerId('tf')),
          folder('tf', 'F'),
        ],
      );

      expect(
        repository.requireProject().linkRegistry.counterpartIn(
          cutId: originId,
          layerId: const LayerId('f'),
          targetCutId: targetId,
        ),
        const LayerId('tf'),
      );
    });

    test('🎯nor a base\'s rows over it in the folder of those under it', () {
      convert(
        origin: [
          cel('b', 'B'),
          rider('b+1', 'B+1', on: 'b')
              .copyWith(folderId: const LayerId('f')),
          folder('f', 'F'),
        ],
        target: [
          rider('tb-1', 'B-1', on: 'tb', placement: AttachedPlacement.below)
              .copyWith(folderId: const LayerId('tf')),
          folder('tf', 'F'),
          cel('tb', 'B'),
        ],
      );

      expect(standing(repository, originId), [
        ('B-1', null),
        ('B', null),
        ('B+1', 'F'),
        ('F', null),
      ]);
      expect(standing(repository, targetId), [
        ('B-1', 'F'),
        ('F', null),
        ('B', null),
        ('B+1', null),
      ]);
    });

    test('🎯nor in an empty one that stands apart from the base, or on its '
        'other side', () {
      for (final target in [
        [cel('tb', 'B'), cel('tn', 'N'), folder('tf', 'F')],
        [folder('tf', 'F'), cel('tb', 'B'), cel('tn', 'N')],
      ]) {
        convert(
          origin: [
            cel('b', 'B'),
            rider('b+1', 'B+1', on: 'b')
                .copyWith(folderId: const LayerId('f')),
            folder('f', 'F'),
            cel('n', 'N'),
          ],
          target: target,
        );

        expect(standing(repository, targetId), [
          for (final row in target) ...[
            (row.name, null),
            if (row.name == 'B') ('B+1', null),
          ],
        ]);
      }
    });

    test('🎯nor in one that is in it', () {
      convert(
        origin: [
          cel('n', 'N', folder: 'g'),
          folder('g', 'G', within: 'f'),
          folder('f', 'F'),
          cel('b', 'B'),
        ],
        target: [
          rider('tb-1', 'B-1', on: 'tb', placement: AttachedPlacement.below)
              .copyWith(folderId: const LayerId('tf')),
          folder('tg', 'G', within: 'tf'),
          folder('tf', 'F'),
          cel('tb', 'B'),
        ],
      );

      expect(standing(repository, targetId).first, ('N', null));
    });
  });

  test('🚨an adjustment row is linked as every row is, and grades the rows '
      'its twin does', () {
    final (:repository, convert: _, plan: _) = converted(
      origin: [
        cel('a', 'A'),
        graded('g', 'Grade', [brightness('e', 30)]),
        cel('b', 'B'),
      ],
      target: [cel('ta', 'A'), cel('tb', 'B')],
    );

    expect(names(rowsOf(repository, targetId)), ['A', 'Grade', 'B']);
    expect(
      brightnessOf(counterpart(repository, originId, 'g', targetId)),
      30,
    );
  });

  group('two rows made one wear the origin\'s effects', () {
    test('🚨an adjustment row its very chain — and the plan names the one '
        'the target lets go of', () {
      final (:repository, :convert, :plan) = converted(
        origin: [
          graded('g', 'Grade', [brightness('e', 30)]),
        ],
        target: [
          graded('tg', 'Grade', [brightness('te', -10)]),
        ],
      );

      expect(brightnessOf(rowsOf(repository, targetId).single), 30);
      expect(brightnessOf(rowsOf(repository, originId).single), 30);
      expect(plan.replacedEffects, {
        const LayerId('tg'): [brightness('te', -10)],
      });

      convert.undo();
      expect(brightnessOf(rowsOf(repository, targetId).single), -10);
    });

    test('an adjustment row whose twin was a copy of it lists what was '
        'turned since, and nothing where nothing was', () {
      ConvertToLinkedCutPlan planOf(double there) => converted(
        origin: [
          graded('g', 'Grade', [brightness('e', 30)]),
        ],
        target: [
          graded('tg', 'Grade', [brightness('e', there)]),
        ],
      ).plan;

      expect(planOf(-10).replacedEffects.values.single, [
        brightness('e', -10),
      ]);
      expect(planOf(30).replacedEffects, isEmpty);
    });

    test('and takes its numbers with it: its chain is the row', () {
      final (:repository, convert: _, plan: _) = converted(
        origin: [
          graded('g', 'Grade', [brightness('e', 30)]),
        ],
        target: [
          graded('tg', 'Grade', [brightness('e', -10)]),
        ],
      );

      expect(brightnessOf(rowsOf(repository, targetId).single), 30);
    });

    test('🚨an effect that names a row names the target cut\'s own', () {
      final (:repository, convert: _, plan: _) = converted(
        origin: [
          cel('map', 'Map'),
          cel('a', 'A').copyWith(effects: [lensOn('map')]),
        ],
        target: [cel('tmap', 'Map'), cel('ta', 'A')],
      );

      final lens = counterpart(repository, originId, 'a', targetId).effects;
      expect(lens.single.layers['blurMapLayer'], const LayerId('tmap'));
    });

    test('…and one that named it there all along is not one that goes', () {
      final (repository: _, convert: _, :plan) = converted(
        origin: [
          cel('map', 'Map'),
          graded('g', 'Grade', [lensOn('map')]),
        ],
        target: [
          cel('tmap', 'Map'),
          graded('tg', 'Grade', [lensOn('tmap')]),
        ],
      );

      expect(plan.replacedEffects, isEmpty);
    });

    test('its matte too — but one lent by a row neither cut holds leaves the '
        'row its own', () {
      for (final (lent, kept) in [('m', 'tm'), ('gone', 'tn')]) {
        final (:repository, convert: _, plan: _) = converted(
          origin: [
            cel('m', 'M'),
            cel('n', 'N'),
            cel('a', 'A').copyWith(matte: TrackMatte(row: LayerId(lent))),
          ],
          target: [
            cel('tm', 'M'),
            cel('tn', 'N'),
            cel('ta', 'A').copyWith(
              matte: const TrackMatte(row: LayerId('tn')),
            ),
          ],
        );
        expect(
          rowsOf(repository, targetId).last.matte?.row,
          LayerId(kept),
          reason: lent,
        );
      }
    });

    test('any other row the chain\'s shape: an effect both hold keeps each '
        'cut\'s own numbers, one the origin has not goes, and one it has '
        'comes', () {
      final (:repository, convert: _, :plan) = converted(
        origin: [
          cel('a', 'A').copyWith(
            effects: [brightness('shared', 30), brightness('new', 5)],
          ),
        ],
        target: [
          cel('ta', 'A').copyWith(
            effects: [brightness('gone', 1), brightness('shared', -10)],
          ),
        ],
      );

      expect(rowsOf(repository, targetId).single.effects, [
        brightness('shared', -10),
        brightness('new', 5),
      ]);
      expect(plan.replacedEffects, {
        const LayerId('ta'): [brightness('gone', 1)],
      });
    });
  });
}
