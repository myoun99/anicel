import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/direction_spans_normalize.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_basis.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/services/brush_frame_store.dart' show CelRead;
import 'package:anicel/src/services/commands/convert_to_linked_cut_plan.dart'
    show planConvertToLinkedCut;
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:anicel/src/services/persistence/direction_rows_linked_on_open.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cel_text_fixture.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🗣️F-744 (유저 2026-12-22): 「겸용컷 디렉션레이어가 링크안되있음」. The
/// 겸용 cuts of a file from before v43 hold their direction rows apart, so
/// they are linked as it opens — once, by the file's format, and with
/// nothing drawn let go of: nobody is asked.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const track = TrackId('v');

  ExposureInstruction pan(String from, String to) =>
      ExposureInstruction(instructionId: 'pan', valueA: from, valueB: to);

  /// [cut]'s direction row [name], whose blocks — by their first frame —
  /// show a drawing each and say something of it.
  Layer directions(
    String cut,
    Map<int, (String, ExposureInstruction?)> blocks, {
    String name = 'D',
  }) => directionDrawingsNamed(
    Layer(
      id: LayerId('$cut-$name'),
      name: name,
      kind: LayerKind.instruction,
      frames: [
        for (final drawing in {for (final (id, _) in blocks.values) id})
          Frame(id: FrameId(drawing), duration: 1),
      ],
      timeline: {
        for (final MapEntry(key: at, value: (id, said)) in blocks.entries)
          at: TimelineExposure.drawing(
            FrameId(id),
            length: 2,
          ).copyWith(instruction: () => said),
      },
    ),
    defById: (_) => null,
  );

  /// The cuts [rows] names, each with a drawing row that is one row of all
  /// of them — 겸용 — and the direction rows given, linked nowhere.
  Project before(Map<String, List<Layer>> rows) => Project(
    id: const ProjectId('before'),
    name: 'Before',
    createdAt: DateTime.utc(2026, 12),
    tracks: [
      Track(
        id: track,
        name: 'V',
        cuts: [
          for (final MapEntry(key: cut, value: directionRows) in rows.entries)
            Cut(
              id: CutId(cut),
              name: cut,
              duration: 12,
              canvasSize: celTextTestCanvas,
              layers: [
                Layer(
                  id: LayerId('$cut-A'),
                  name: 'A',
                  frames: const [],
                  timeline: const {},
                ),
                ...directionRows,
              ],
            ),
        ],
      ),
    ],
    linkRegistry: LayerLinkRegistry(
      groups: [
        LayerLinkGroup(
          id: 'link-A',
          members: [
            for (final cut in rows.keys)
              LayerLinkMember(
                trackId: track,
                cutId: CutId(cut),
                layerId: LayerId('$cut-A'),
              ),
          ],
        ),
      ],
    ),
  );

  /// Where [cut]'s direction row keeps [drawing].
  BrushFrameKey celOf(String cut, FrameId drawing, {String row = 'D'}) =>
      BrushFrameKey(
        projectId: const ProjectId('before'),
        trackId: track,
        cutId: CutId(cut),
        layerId: LayerId('$cut-$row'),
        pictureId: PictureId.first(drawing),
      );
  BrushFrameKey cel(String cut, String drawing, {String row = 'D'}) =>
      celOf(cut, FrameId(drawing), row: row);

  Layer rowOf(Project project, String cut, {String row = 'D'}) => project
      .tracks
      .single
      .cuts
      .singleWhere((each) => each.id == CutId(cut))
      .layers
      .singleWhere((layer) => layer.id == LayerId('$cut-$row'));

  bool linked(Project project, String a, String b, {String row = 'D'}) =>
      project.linkRegistry
          .groupOf(cutId: CutId(a), layerId: LayerId('$a-$row'))
          ?.contains(cutId: CutId(b), layerId: LayerId('$b-$row')) ??
      false;

  /// [project]'s direction rows linked, with [pictures] on its cels — cels
  /// of one number hold one picture.
  DirectionRowsLinked? linking(
    Project project, [
    Map<BrushFrameKey, int> pictures = const {},
  ]) => projectWithItsDirectionRowsLinked(
    project,
    shows: pictures.containsKey,
    samePicture: (a, b) => pictures[a] == pictures[b],
  );

  List<(int, String)> shownBy(Layer row) => [
    for (final MapEntry(key: at, value: block) in row.timeline.entries)
      (at, block.frameId!.spelling),
  ];

  List<String> bankOf(Layer row) => [
    for (final frame in row.frames) frame.id.spelling,
  ];

  group('two direction rows that say the same', () {
    Project apart() => before({
      'c1': [
        directions('c1', {0: ('one', pan('A', 'B')), 4: ('x', pan('B', 'C'))}),
      ],
      'c2': [
        directions('c2', {3: ('two', pan('A', 'B')), 7: ('y', pan('Q', 'R'))}),
      ],
    });

    test('🚨are one row, and what says the same is one drawing — each cut '
        'keeping its own timing', () {
      final result = linking(apart())!;

      expect(linked(result.project, 'c1', 'c2'), isTrue);
      expect(bankOf(rowOf(result.project, 'c1')), ['one', 'x', 'y']);
      expect(bankOf(rowOf(result.project, 'c2')), ['one', 'x', 'y']);
      expect(shownBy(rowOf(result.project, 'c1')), [(0, 'one'), (4, 'x')]);
      expect(shownBy(rowOf(result.project, 'c2')), [(3, 'one'), (7, 'y')]);
      expect(result.rekeys, isEmpty);
      expect(result.superseded, isEmpty);
    });

    test('a picture only one of the two drew is the drawing\'s, whichever '
        'cut drew it', () {
      final second = linking(apart(), {cel('c2', 'two'): 1})!;
      expect(second.rekeys, [(cel('c2', 'two'), cel('c1', 'one'))]);
      expect(second.superseded, isEmpty);
      expect(shownBy(rowOf(second.project, 'c2')).first, (3, 'one'));

      final first = linking(apart(), {cel('c1', 'one'): 1})!;
      expect(first.rekeys, isEmpty);
      expect(first.superseded, isEmpty);
      expect(shownBy(rowOf(first.project, 'c2')).first, (3, 'one'));
    });

    test('one picture on both is one drawing\'s, and the second copy goes', () {
      final result = linking(apart(), {
        cel('c1', 'one'): 1,
        cel('c2', 'two'): 1,
      })!;
      expect(shownBy(rowOf(result.project, 'c2')).first, (3, 'one'));
      expect(result.rekeys, isEmpty);
      expect(result.superseded, {cel('c2', 'two')});
    });

    test('🚨two different pictures stay two drawings, each on its own '
        'block', () {
      final result = linking(apart(), {
        cel('c1', 'one'): 1,
        cel('c2', 'two'): 2,
      })!;
      expect(linked(result.project, 'c1', 'c2'), isTrue);
      expect(shownBy(rowOf(result.project, 'c1')).first, (0, 'one'));
      expect(shownBy(rowOf(result.project, 'c2')).first, (3, 'two'));
      expect(
        bankOf(rowOf(result.project, 'c1')),
        unorderedEquals(['one', 'x', 'two', 'y']),
      );
      expect(result.rekeys, contains((cel('c2', 'two'), cel('c1', 'two'))));
      expect(result.superseded, isEmpty);
    });
  });

  test('a drawing the second cut alone has brings its picture to the bank '
      'they share', () {
    final result = linking(
      before({
        'c1': [directions('c1', const {})],
        'c2': [directions('c2', {3: ('two', pan('A', 'B'))})],
      }),
      {cel('c2', 'two'): 1},
    )!;
    expect(bankOf(rowOf(result.project, 'c1')), ['two']);
    expect(shownBy(rowOf(result.project, 'c1')), isEmpty);
    expect(result.rekeys, [(cel('c2', 'two'), cel('c1', 'two'))]);
  });

  test('🚨one id in both cuts, drawn differently in each, is two drawings '
      '— a copied cut kept the ids of what it copied', () {
    final result = linking(
      before({
        'c1': [directions('c1', {0: ('one', pan('A', 'B'))})],
        'c2': [directions('c2', {0: ('one', pan('A', 'B'))})],
      }),
      {cel('c1', 'one'): 1, cel('c2', 'one'): 2},
    )!;
    final own = rowOf(result.project, 'c2').timeline[0]!.frameId!;
    expect(own, isNot(const FrameId('one')));
    expect(bankOf(rowOf(result.project, 'c1')), ['one', own.spelling]);
    expect(shownBy(rowOf(result.project, 'c1')), [(0, 'one')]);
    expect(result.rekeys, [(cel('c2', 'one'), celOf('c1', own))]);
  });

  test('blocks that say nothing are no one drawing', () {
    final result = linking(
      before({
        'c1': [directions('c1', {0: ('one', null)})],
        'c2': [directions('c2', {0: ('two', null)})],
      }),
    )!;
    expect(shownBy(rowOf(result.project, 'c1')), [(0, 'one')]);
    expect(shownBy(rowOf(result.project, 'c2')), [(0, 'two')]);
    expect(bankOf(rowOf(result.project, 'c1')), ['one', 'two']);
  });

  test('several direction rows pair by name, and one only one cut holds '
      'stays its own', () {
    final result = linking(
      before({
        'c1': [
          directions('c1', const {}, name: 'pan'),
          directions('c1', const {}, name: 'book'),
        ],
        'c2': [
          directions('c2', const {}, name: 'book'),
          directions('c2', const {}, name: 'late'),
        ],
      }),
    )!;
    expect(linked(result.project, 'c1', 'c2', row: 'book'), isTrue);
    final groups = result.project.linkRegistry.groups;
    expect(groups, hasLength(2), reason: 'the drawing row\'s, and one more');
    expect(
      result.project.tracks.single.cuts.last.layers.map((row) => row.name),
      ['A', 'book', 'late'],
    );
  });

  test('every cut of a family shares the one row', () {
    final result = linking(
      before({
        for (final cut in ['c1', 'c2', 'c3'])
          cut: [
            directions(cut, {0: ('$cut-1', pan('A', 'B'))}),
          ],
      }),
      {cel('c3', 'c3-1'): 7},
    )!;
    for (final cut in ['c2', 'c3']) {
      expect(linked(result.project, 'c1', cut), isTrue, reason: cut);
      expect(shownBy(rowOf(result.project, cut)), [(0, 'c1-1')], reason: cut);
    }
    expect(result.rekeys, [(cel('c3', 'c3-1'), cel('c1', 'c1-1'))]);
  });

  group('two direction rows that wear effects', () {
    LayerEffect bright(String id, double value) => LayerEffect.defaults(
      id: EffectId(id),
      kind: EffectKind.brightnessContrast,
    ).withParameter('brightness', EffectParameter(value: value));
    Project wearing(List<LayerEffect> c1, List<LayerEffect> c2) => before({
      'c1': [directions('c1', const {}).copyWith(effects: c1)],
      'c2': [directions('c2', const {}).copyWith(effects: c2)],
    });

    test('🚨of their own stay two rows, each with its effects: linked, the '
        'first edit of one would take the other\'s away', () {
      for (final (c1, c2) in [
        ([bright('one', 3)], [bright('two', 9)]),
        ([bright('one', 3)], <LayerEffect>[]),
        (<LayerEffect>[], [bright('two', 9)]),
        ([bright('one', 3)], [bright('one', 3).copyWith(enabled: false)]),
      ]) {
        expect(linking(wearing(c1, c2)), isNull, reason: '$c1 · $c2');
      }
    });

    test('🚨and so do two laid otherwise: linked, one of them would be drawn '
        'as the other is', () {
      final laid = <String, Layer Function(Layer row)>{
        'blend': (row) => row.copyWith(blendMode: LayerBlendMode.multiply),
        'strength': (row) => row.copyWith(opacity: 0.5),
        'colour': (row) => row.copyWith(
          layerColor: const LayerColor(main: 0xFFFF0000, sub: 0xFFFFFFFF),
        ),
        'clip': (row) => row.copyWith(clipsToBelow: true),
        'transform switch': (row) => row.copyWith(transformEnabled: false),
        'transform basis': (row) => row.copyWith(transformBasis: FxBasis.block),
        'sheet': (row) => row.copyWith(onTimesheet: !row.onTimesheet),
        'matte': (row) => row.copyWith(
          matte: const TrackMatte(row: LayerId('c1-A')),
        ),
      };
      for (final MapEntry(key: what, value: change) in laid.entries) {
        for (final (c1, c2) in [(true, false), (false, true)]) {
          final rows = {
            for (final (cut, changed) in [('c1', c1), ('c2', c2)])
              cut: [
                if (changed)
                  change(directions(cut, const {}))
                else
                  directions(cut, const {}),
              ],
          };
          expect(linking(before(rows)), isNull, reason: '$what · $c1 $c2');
        }
      }
    });

    test('a label and a fold are the origin\'s from then on, and keep no two '
        'apart', () {
      final result = linking(
        before({
          'c1': [
            directions(
              'c1',
              const {},
            ).copyWith(mark: const LayerMark.paper(LayerProcess.layout)),
          ],
          'c2': [
            directions('c2', const {}).copyWith(lanesExpanded: true),
          ],
        }),
      )!;
      expect(linked(result.project, 'c1', 'c2'), isTrue);
      expect(
        rowOf(result.project, 'c2').mark,
        const LayerMark.paper(LayerProcess.layout),
      );
    });

    test('the same ones are one row, each cut keeping its own numbers — a '
        'copied cut kept the effects of what it copied', () {
      final result = linking(wearing([bright('one', 3)], [bright('one', 9)]))!;
      expect(linked(result.project, 'c1', 'c2'), isTrue);
      expect(rowOf(result.project, 'c1').effects, [bright('one', 3)]);
      expect(rowOf(result.project, 'c2').effects, [bright('one', 9)]);
    });

    test('a pair left apart keeps none of the others from being one', () {
      final result = linking(
        before({
          for (final cut in ['c1', 'c2', 'c3'])
            cut: [
              directions(cut, const {}).copyWith(
                effects: [if (cut == 'c2') bright('two', 9)],
              ),
            ],
        }),
      )!;
      expect(linked(result.project, 'c1', 'c3'), isTrue);
      expect(linked(result.project, 'c1', 'c2'), isFalse);
      expect(rowOf(result.project, 'c2').effects, [bright('two', 9)]);
    });

    test('and a 겸용 변경 pressed on the two makes them one, naming what '
        'goes', () {
      final project = wearing([bright('one', 3)], [bright('two', 9)]);
      final [c1, c2] = project.tracks.single.cuts;
      final plan = planConvertToLinkedCut(
        project: project,
        originCut: c1,
        targetCut: c2,
      );
      expect(plan.layerPairs, [
        (
          originLayerId: const LayerId('c1-D'),
          targetLayerId: const LayerId('c2-D'),
        ),
      ]);
      expect(plan.replacedEffects, {
        const LayerId('c2-D'): [bright('two', 9)],
      });
    });
  });

  test('nothing to link is null: rows already one, and cuts that are no '
      '겸용', () {
    final once = linking(
      before({
        'c1': [directions('c1', const {})],
        'c2': [directions('c2', const {})],
      }),
    )!;
    expect(linking(once.project), isNull);

    final alone = before({
      'c1': [directions('c1', const {})],
      'c2': [directions('c2', const {})],
    });
    expect(
      linking(
        alone.copyWith(linkRegistry: alone.linkRegistry.copyWith(groups: [])),
      ),
      isNull,
    );
  });

  group('a file', () {
    late Directory folder;
    late String path;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('qa-direction-rows-');
      deleteAfterSessionEnds(folder);
      path = '${folder.path}/before.anicel';
    });

    final origin = TileCoord(x: 0, y: 0);
    final red = drawingOf({
      origin: tileOf({
        (1, 1): [200, 0, 0, 255],
      }),
    });
    final blue = drawingOf({
      origin: tileOf({
        (1, 1): [0, 0, 200, 255],
      }),
    });

    /// c1 and c2, 겸용, their direction rows apart — each saying A→B over a
    /// picture of its own colour, and C→D with a picture in c2 alone — as a
    /// build of [format] saved it.
    void write(int format) {
      final project = before({
        'c1': [
          directions('c1', {
            0: ('one', pan('A', 'B')),
            8: ('bare', pan('C', 'D')),
          }),
        ],
        'c2': [
          directions('c2', {
            3: ('two', pan('A', 'B')),
            6: ('y', pan('Q', '')),
            9: ('drawn', pan('C', 'D')),
          }),
        ],
      });
      writeAnicelArchiveFile(
        path: path,
        entries: [
          (
            name: anicelProjectEntryName,
            bytes: utf8.encode(
              jsonEncode({
                'formatVersion': format,
                'readableFrom': anicelReadableFromFormatVersion,
                'project': project.toJson(),
              }),
            ),
          ),
          for (final (key, picture) in [
            (cel('c1', 'one'), red),
            (cel('c2', 'two'), blue),
            (cel('c2', 'y'), red),
            (cel('c2', 'drawn'), blue),
          ])
            (
              name: anicelCelEntryName(key),
              bytes: Uint8List.fromList(
                AnicelCelBlob.ofSurface(key, picture).bytes,
              ),
            ),
        ],
      );
    }

    /// The pixel [s] shows on [cut]'s direction row at the block at [at].
    List<int>? inkAt(EditorSessionManager s, String cut, int at) {
      final row = rowOf(s.repository.requireProject(), cut);
      final surface = s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
        celOf(cut, row.timeline[at]!.frameId!),
        read: CelRead.look,
      );
      return surface == null ? null : pixelOf(surface, origin, 1, 1);
    }

    void expectEveryPicture(EditorSessionManager s) {
      expect(inkAt(s, 'c1', 0), [200, 0, 0, 255]);
      expect(inkAt(s, 'c2', 3), [0, 0, 200, 255]);
      expect(inkAt(s, 'c2', 6), [200, 0, 0, 255]);
      expect(inkAt(s, 'c2', 9), [0, 0, 200, 255]);
    }

    test('🚨from before v43 opens with them one row and every picture where '
        'it was, unsaved — and saved, it opens so again', () async {
      write(42);

      final s = await openedSession(path);
      expect(linked(s.repository.requireProject(), 'c1', 'c2'), isTrue);
      expectEveryPicture(s);
      expect(
        inkAt(s, 'c1', 8),
        [0, 0, 200, 255],
        reason: 'what says the same is one drawing: the picture c2 alone had',
      );
      expect(s.projectFile.hasUnsavedChanges, isTrue);

      await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
      s.dispose();
      final again = await openedSession(path);
      expect(linked(again.repository.requireProject(), 'c1', 'c2'), isTrue);
      expectEveryPicture(again);
      expect(again.projectFile.hasUnsavedChanges, isFalse);
      again.dispose();
    });

    test('of v43 opens with the rows as it holds them: one a person let go '
        'of its link stays let go of', () async {
      write(anicelFormatVersion);

      final s = await openedSession(path);
      expect(linked(s.repository.requireProject(), 'c1', 'c2'), isFalse);
      expectEveryPicture(s);
      expect(s.projectFile.hasUnsavedChanges, isFalse);
      s.dispose();
    });
  });
}
