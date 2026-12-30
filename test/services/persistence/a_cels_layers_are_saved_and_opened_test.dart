import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_conte_laying.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show createBareCut;
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart'
    show AnicelCelBlob;
import 'package:anicel/src/services/persistence/cel_layers_as_rows.dart';
import 'package:anicel/src/services/persistence/cel_names_in_file.dart';
import 'package:anicel/src/services/persistence/rows_of_cel_layers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_picture_kept_nowhere.dart';
import '../../helpers/temp_dir.dart';

/// Card a-cel-holds-layers-of-its-own (유저 2026-12-29): a cel's layers are
/// saved with it and opened as they were, each picture in the file once —
/// and an Anicel from before opens the same file and shows them as attach
/// rows.
void main() {
  const service = AnicelFileService();
  const canvas = CanvasSize(
    width: defaultCelTileSize,
    height: defaultCelTileSize,
  );
  const first = CutId('c1');
  const second = CutId('c2');
  const inFirst = LayerId('a1');
  const inSecond = LayerId('a2');
  const x = FrameId('x');
  const y = FrameId('y');
  const plain = FrameId('plain');

  late Directory directory;
  late String path;
  late BrushFrameStore store;
  late List<CelUnreadableNow> leftOut;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-cel-layers');
    path = '${directory.path}/project.anicel';
    store = BrushFrameStore();
    leftOut = [];
  });

  tearDown(() => deleteTempQuietly(directory));

  const half = (
    opacity: 0.5,
    blendMode: LayerBlendMode.multiply,
    isVisible: true,
    clipsToBelow: false,
    layerColor: null,
  );

  /// A row of each of two 겸용 cuts, its cels [cels].
  Project showing(
    Map<FrameId, CelLayers> cels, {
    LayerKind kind = LayerKind.animation,
  }) {
    final base = createDefaultProject();
    Cut cut(CutId id, LayerId row) {
      final bare = createBareCut(
        cutId: id,
        name: id.value,
        canvasSize: canvas,
      );
      return bare.copyWith(
        layers: [
          ...bare.layers,
          Layer(
            id: row,
            name: 'A',
            kind: kind,
            frames: [
              for (final MapEntry(key: cel, value: layers) in cels.entries)
                Frame(id: cel, duration: 1, layers: layers),
            ],
            timeline: {
              for (final (at, cel) in cels.keys.indexed)
                at: TimelineExposure.drawing(cel, length: 1),
            },
          ),
        ],
      );
    }

    final track = base.tracks.first;
    LayerLinkMember member(CutId cut, LayerId row) =>
        LayerLinkMember(trackId: track.id, cutId: cut, layerId: row);
    return projectWithItsContesLaid(
      base.copyWith(
        tracks: [
          track.copyWith(cuts: [cut(first, inFirst), cut(second, inSecond)]),
        ],
        linkRegistry: LayerLinkRegistry(
          groups: [
            LayerLinkGroup(
              id: 'g',
              members: [member(first, inFirst), member(second, inSecond)],
            ),
          ],
        ),
      ),
      settledCut: (_) => null,
    );
  }

  /// [project], its links counting from the later cut: the pictures are kept
  /// at the row of the cut that comes last.
  Project keptInTheLaterCut(Project project) => project.copyWith(
    linkRegistry: LayerLinkRegistry(
      groups: [
        for (final group in project.linkRegistry.groups)
          LayerLinkGroup(id: group.id, members: [...group.members.reversed]),
      ],
    ),
  );

  final threeAndTwo = {
    x: CelLayers(
      nodes: [
        const CelLayer(number: 1, laying: half),
        CelFolder(nodes: const [CelLayer(number: 3, name: '그림자')]),
        const CelLayer(number: 2),
      ],
    ),
    y: CelLayers(nodes: const [CelLayer(number: 2), CelLayer.first]),
    plain: CelLayers.plain,
  };

  BrushFrameKey keyIn(Project project, PictureId picture) => BrushFrameKey(
    projectId: project.id,
    trackId: project.tracks.first.id,
    cutId: first,
    layerId: inFirst,
    pictureId: picture,
  );

  BitmapSurface ink(int seed) => aCelOfManyColours(canvas, seed);
  Uint8List? pixelsOf(BitmapSurface? surface) => surface
      ?.tiles[TileCoord(x: 0, y: 0)]
      ?.readPixels((_, pixels) => Uint8List.fromList(pixels));

  /// Which ink a picture is, or null where there is none.
  int? inkOf(BitmapSurface? surface) {
    final pixels = pixelsOf(surface);
    return pixels == null
        ? null
        : [
            for (var seed = 1; seed < 12; seed += 1)
              if (pixelsOf(ink(seed))![0] == pixels[0]) seed,
          ].single;
  }

  void draw(Project project, Map<PictureId, int> inks) {
    for (final MapEntry(key: picture, value: seed) in inks.entries) {
      store.storeBakedSurface(keyIn(project, picture), ink(seed));
    }
  }

  final inks = {
    PictureId.at(x, 1): 1,
    PictureId.at(x, 2): 2,
    PictureId.at(x, 3): 3,
    PictureId.at(y, 1): 4,
    PictureId.at(y, 2): 5,
    const PictureId.first(plain): 6,
  };

  Future<void> save(
    Project project, {
    String? to,
    bool goingWithout = false,
    String? lastSavedIn,
    void Function(AnicelWrittenSpans wrote)? onWrote,
  }) => service.save(
    project: project,
    brushFrameStore: store,
    filePath: to ?? path,
    onLeftOut: goingWithout ? leftOut.add : null,
    lastSavedIn: lastSavedIn,
    onWrote: onWrote,
  );

  /// The bytes of each picture the file at [from] holds, by its entry.
  Map<AnicelZipEntry, Uint8List> picturesIn(String from) {
    final bytes = File(from).readAsBytesSync();
    return {
      for (final entry in parseAnicelZipLayoutFile(from).entries)
        if (isAnicelCelEntryName(entry.name))
          entry: Uint8List.sublistView(
            bytes,
            entry.dataOffset,
            entry.dataOffset + entry.length,
          ),
    };
  }

  /// The file at [from] opened: its project, and the ink of each of [asked].
  /// Every picture in it is labelled as its entry is named.
  Future<({Project project, Map<PictureId, int?> inks})> opened(
    Iterable<PictureId> asked, {
    String? from,
  }) async {
    for (final MapEntry(key: entry, value: bytes)
        in picturesIn(from ?? path).entries) {
      expect(anicelCelEntryName(AnicelCelBlob(bytes).key), entry.name);
    }
    final result = await service.open(filePath: from ?? path);
    final read = BrushFrameStore()
      ..setLinkResolver(result.project.linkRegistry.canonicalCelKey)
      ..restoreFromFile(result.cels);
    return (
      project: result.project,
      inks: {
        for (final picture in asked)
          picture: inkOf(
            read.bakedSurfaceOrNull(keyIn(result.project, picture)),
          ),
      },
    );
  }

  /// Each picture the file at [path] holds, by its entry, and where it lies.
  Map<String, int> entries() => {
    for (final entry in parseAnicelZipLayoutFile(path).entries)
      if (isAnicelCelEntryName(entry.name)) entry.name: entry.dataOffset,
  };

  /// The project's document in the file at [path], as an Anicel from before
  /// cels held layers reads it: the word it does not know passed over.
  Project asAnOlderAnicelReadsIt() {
    final entry = parseAnicelZipLayoutFile(path).projectEntry()!;
    final bytes = File(path).readAsBytesSync();
    final document = jsonDecode(
      utf8.decode(
        decodeAnicelProjectEntryBytes(
          entry.name,
          Uint8List.sublistView(
            bytes,
            entry.dataOffset,
            entry.dataOffset + entry.length,
          ),
        ),
      ),
    ) as Map<String, dynamic>;
    void forget(Object? json) {
      switch (json) {
        case final Map<String, dynamic> map:
          map.remove('inner');
          map.values.forEach(forget);
        case final List<dynamic> list:
          list.forEach(forget);
      }
    }

    forget(document);
    return Project.fromJson(document['project'] as Map<String, dynamic>);
  }

  /// The file at [path] saved as another by such an Anicel: what it read, and
  /// the pictures under the names they have.
  Future<String> savedAsByAnOlderAnicel() async {
    final to = '${directory.path}/older.anicel';
    File(to).writeAsBytesSync(
      buildAnicelArchiveBytes(
        project: asAnOlderAnicelReadsIt(),
        cels: picturesIn(path).values.map(AnicelCelBlob.new).toList(),
      ),
    );
    return to;
  }

  /// What [cut] shows of the cel [cel] in the file at [from], the lowest row
  /// first: each row's name, the ink of the cel it shows there, and how it is
  /// laid.
  Future<List<(String, int?, double, LayerBlendMode)>> stackIn(
    String from,
    CutId cut,
    FrameId cel,
  ) async {
    final result = await service.open(filePath: from);
    final project = result.project;
    final read = BrushFrameStore()
      ..setLinkResolver(project.linkRegistry.canonicalCelKey)
      ..restoreFromFile(result.cels);
    final track = project.tracks.first;
    final shown = track.cuts.singleWhere((one) => one.id == cut);
    int? inkAt(Layer row, FrameId? cel) => cel == null
        ? null
        : inkOf(
            read.bakedSurfaceOrNull(
              BrushFrameKey(
                projectId: project.id,
                trackId: track.id,
                cutId: cut,
                layerId: row.id,
                pictureId: PictureId.first(cel),
              ),
            ),
          );
    return [
      for (final row in shown.layers)
        if (row.kind.isDrawingCel && !row.kind.carriesInstructions)
          (
            row.name,
            inkAt(row, isAttachedLayer(row) ? row.baseFrameLinks[cel] : cel),
            row.opacity,
            row.blendMode,
          ),
    ];
  }

  group('🎯saved and opened', () {
    test('every layer and every picture comes back, each in the file '
        'once', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);

      await save(project);

      expect(entries(), hasLength(inks.length));
      final back = await opened(inks.keys);
      expect(back.project, project);
      expect(back.inks, inks);
      expect(store.dirtyCelKeysSinceSave, isEmpty);
    });

    test('🚨and where the links count from the later of the cuts sharing '
        'them', () async {
      final project = keptInTheLaterCut(showing(threeAndTwo));
      store.setLinkResolver(project.linkRegistry.canonicalCelKey);
      draw(project, inks);

      await save(project);

      expect(entries(), hasLength(inks.length));
      final back = await opened(inks.keys);
      expect(back.project, project);
      expect(back.inks, inks);
    });

    test('a file read whole at once says the same, and so does one made '
        'whole at once', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);

      final read = parseAnicelArchiveBytes(File(path).readAsBytesSync());

      expect(read.project, project);
      expect(
        {for (final cel in read.cels) cel.key.pictureId},
        inks.keys.toSet(),
      );
      final made = parseAnicelZipLayout(
        buildAnicelArchiveBytes(project: project, cels: read.cels),
      );
      expect(
        {
          for (final entry in made.entries)
            if (isAnicelCelEntryName(entry.name)) entry.name,
        },
        entries().keys.toSet(),
      );
    });

    test('🚨a project whose cels hold one plain layer each is written as it '
        'was: nothing told beside it, no picture under another name', () {
      final project = showing({plain: CelLayers.plain, x: CelLayers.plain});
      final rows = CelLayersAsRows.of(project);

      expect(rows.toldIn(project), same(project));
      expect(rows.names(project), same(CelNamesInFile.none));
      for (final cut in project.tracks.first.cuts) {
        expect(cutJsonWithRowsOfCelLayers(cut), cut.toJson());
      }
    });
  });

  test('🚨a save names its pictures a stretch at a time, the screen\'s turn '
      'between, and tells the ones its file calls otherwise', () async {
    final project = showing(threeAndTwo);
    var named = false;
    bool? namedWhenTheScreenTurned;
    Timer.run(() => namedWhenTheScreenTurned = named);

    final (:names, :renamed) = await CelLayersAsRows.namesToSave(
      project,
      was: CelNamesInFile.none,
      stretch: Duration.zero,
    );
    named = true;

    expect(namedWhenTheScreenTurned, isFalse);
    // x's three and y's lower one: y's first layer stands in y's own place,
    // under the name it had.
    expect(
      {for (final picture in renamed) picture.pictureId},
      {...inks.keys}
        ..remove(PictureId.at(y, 1))
        ..remove(const PictureId.first(plain)),
    );
    final again = await CelLayersAsRows.namesToSave(project, was: names);
    expect(again.renamed, isEmpty);
    // x left with its first layer alone, in the cel's own place from now on.
    final alone = await CelLayersAsRows.namesToSave(
      showing({...threeAndTwo, x: CelLayers.plain}),
      was: names,
    );
    expect(
      {for (final picture in alone.renamed) picture.pictureId},
      contains(PictureId.at(x, 1)),
    );
    expect(
      {for (final MapEntry(:key, :value) in again.names.entries) key: value},
      {for (final MapEntry(:key, :value) in names.entries) key: value},
    );
  });

  group('🎯an Anicel from before', () {
    test('shows every layer of a cel as a row, in their order, in every cut '
        'sharing it', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);

      final older = await savedAsByAnOlderAnicel();

      const normal = LayerBlendMode.normal;
      for (final cut in [first, second]) {
        final ofX = await stackIn(older, cut, x);
        expect(
          [for (final row in ofX) if (row.$2 != null) row],
          [
            ('A-2', 1, 0.5, LayerBlendMode.multiply),
            ('A-1', 3, 1.0, normal),
            ('A', 2, 1.0, normal),
          ],
        );
        final ofY = await stackIn(older, cut, y);
        expect(
          [for (final row in ofY) if (row.$2 != null) row],
          [('A-1', 5, 1.0, normal), ('A', 4, 1.0, normal)],
        );
        final ofPlain = await stackIn(older, cut, plain);
        expect(
          [for (final row in ofPlain) if (row.$2 != null) row],
          [('A', 6, 1.0, normal)],
        );
      }
    });

    test('🚨looks for each picture where the file has it, whichever of the '
        'cuts sharing it its links count from', () {
      final project = keptInTheLaterCut(showing(threeAndTwo));
      BrushFrameKey keyOf(Cut cut, LayerId row, PictureId picture) =>
          BrushFrameKey(
            projectId: project.id,
            trackId: project.tracks.first.id,
            cutId: cut.id,
            layerId: row,
            pictureId: picture,
          );
      final rows = CelLayersAsRows.of(project);
      final names = rows.names(project);
      final older = rows.toldIn(project).linkRegistry;

      var asked = 0;
      for (final cut in project.tracks.first.cuts) {
        for (final (:of, line: _, :row) in rowsOfCelLayersIn(cut)) {
          for (final cel in row.frames) {
            asked += 1;
            expect(
              older.canonicalCelKey(
                keyOf(cut, row.id, PictureId.first(cel.id)),
              ),
              names.of(
                project.linkRegistry.canonicalCelKey(
                  keyOf(cut, of, layerShownBy(cel.id)!),
                ),
              ),
            );
          }
        }
      }
      expect(asked, 6, reason: '⛔premise: x\'s two and y\'s one, twice');
    });

    test('🚨what it saved as another opens here whole: the rows are rows of '
        'their own from then on', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);

      final result = await service.open(
        filePath: await savedAsByAnOlderAnicel(),
      );

      expect(result.project, asAnOlderAnicelReadsIt());
      expect(result.celNames.entries, isEmpty);
      expect(result.cels, hasLength(inks.length));
      expect(
        [
          for (final row in result.project.tracks.first.cuts.first.layers)
            if (isAttachedLayer(row)) row.name,
        ],
        ['A-2', 'A-1'],
      );
    });

    test('🚨finds a conte\'s in the structure of its track, and an Anicel '
        'that knows better none of them', () async {
      final project = showing(threeAndTwo, kind: LayerKind.storyboard);
      draw(project, inks);

      await save(project);

      final older = asAnOlderAnicelReadsIt().tracks.first;
      final keys = [
        for (final row in older.cuts.first.layers)
          if (isAttachedLayer(row)) row.conteKey,
      ];
      expect(keys, hasLength(2));
      expect([for (final entry in older.conte.below) entry.key], keys);
      final back = await opened(inks.keys);
      expect(back.project, project);
      expect(back.inks, inks);
    });
  });

  group('🚨a cel changed and saved again', () {
    Map<FrameId, CelLayers> turnedOver() => {
      ...threeAndTwo,
      y: CelLayers(nodes: const [CelLayer.first, CelLayer(number: 2)]),
    };

    test('its layers turned over: its pictures are found under their new '
        'names, and no other cel\'s is written', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);
      final before = entries();

      final turned = showing(turnedOver());
      AnicelWrittenSpans? inPlace;
      await save(turned, onWrote: (wrote) => inPlace = wrote);

      expect(inPlace, isNotNull, reason: '⛔premise: it saved in place');
      final after = entries();
      expect(after, hasLength(before.length));
      expect(
        [for (final name in after.keys) if (after[name] != before[name]) name],
        hasLength(2),
        reason: 'the two of y, and no other',
      );
      final back = await opened(inks.keys);
      expect(back.project, turned);
      expect(back.inks, inks);
      expect(
        {
          for (final picture in inks.keys)
            picture: inkOf(store.bakedSurfaceOrNull(keyIn(turned, picture))),
        },
        inks,
        reason: 'and in the session that saved them',
      );
    });

    test('opened, turned over and saved: the same', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);
      final result = await service.open(filePath: path);
      store = BrushFrameStore()
        ..restoreFromFile(
          result.cels,
          from: (path: path, names: result.celNames),
        );

      final turned = showing(turnedOver());
      await save(turned);

      expect((await opened(inks.keys)).inks, inks);
    });

    test('a layer deleted: its picture stays where it lies for an undo, '
        'written by no save, and the next open lets go of it', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);
      final before = entries();
      final deleted = PictureId.at(x, 1);

      final without = showing({
        ...threeAndTwo,
        x: CelLayers(
          nodes: const [
            CelLayer(number: 3, name: '그림자'),
            CelLayer(number: 2),
          ],
          made: 3,
        ),
      });
      await save(without);

      expect(entries(), before);
      expect(
        inkOf(store.bakedSurfaceOrNull(keyIn(without, deleted))),
        1,
      );
      final back = await opened(inks.keys);
      expect(back.inks, {...inks, deleted: null});
      await save(project);
      expect((await opened(inks.keys)).inks, inks, reason: 'undone');
    });

    test('🚨its first layer deleted: the one left stands in the cel\'s own '
        'place, and the first\'s picture is found by an undo', () async {
      final both = showing({
        x: CelLayers(nodes: const [CelLayer(number: 2), CelLayer.first]),
      });
      final left = showing({
        x: CelLayers(nodes: const [CelLayer(number: 2)]),
      });
      final two = {PictureId.at(x, 1): 1, PictureId.at(x, 2): 2};
      draw(both, two);
      await save(both);

      await save(left);

      final back = await opened([PictureId.at(x, 2)]);
      expect(back.project, left);
      expect(back.inks, {PictureId.at(x, 2): 2});
      final older = await savedAsByAnOlderAnicel();
      expect(
        [
          for (final row in await stackIn(older, second, x))
            if (row.$2 != null) (row.$1, row.$2),
        ],
        [('A', 2)],
      );
      await save(both);
      expect((await opened(two.keys)).inks, two);
    });

    for (final (which, before, after) in [
      ('the top of two', [1, 2], [1]),
      ('the top of three', [1, 2, 3], [1, 2]),
      ('the middle of three', [1, 2, 3], [1, 3]),
      ('the first of three', [1, 2, 3], [2, 3]),
      ('all but the middle', [1, 2, 3], [2]),
    ]) {
      test('$which deleted: the ones left are shown, the one gone is in no '
          'other\'s place, and an undo finds it', () async {
        Project holding(List<int> layers) => showing({
          x: CelLayers(
            nodes: [for (final number in layers) CelLayer(number: number)],
          ),
        });
        final all = {
          for (final number in before) PictureId.at(x, number): number,
        };
        draw(holding(before), all);
        await save(holding(before));

        await save(holding(after));

        expect((await opened(all.keys)).inks, {
          for (final MapEntry(key: picture, value: seed) in all.entries)
            picture: after.contains(seed) ? seed : null,
        });
        expect(
          [
            for (final row in await stackIn(
              await savedAsByAnOlderAnicel(),
              second,
              x,
            ))
              ?row.$2,
          ],
          after,
        );
        expect(
          {
            for (final picture in all.keys)
              picture: inkOf(
                store.bakedSurfaceOrNull(keyIn(holding(after), picture)),
              ),
          },
          all,
          reason: 'the session holds each still',
        );
        await save(holding(before));
        expect((await opened(all.keys)).inks, all);
      });
    }

    for (final (left, whole) in [
      for (final left in [1, 3])
        for (final whole in [false, true]) (left, whole),
    ]) {
      test('the layer in the cel\'s own place deleted, and no other put there: '
          'layer $left, the one left, is not shown the deleted one\'s picture '
          '(${whole ? 'written whole' : 'appended'})', () async {
        final both = {PictureId.at(x, 1): 1, PictureId.at(x, 2): 2};
        final before = showing({
          x: CelLayers(nodes: const [CelLayer.first, CelLayer(number: 2)]),
        });
        // Faint, so an older Anicel is shown it in a row of its own.
        final after = showing({
          x: CelLayers(nodes: [CelLayer(number: left, laying: half)]),
        });
        draw(before, both);
        await save(before);
        draw(after, {PictureId.at(x, left): left});

        await service.save(
          project: after,
          brushFrameStore: store,
          filePath: path,
          rewriteWhole: whole,
        );

        final back = await opened([
          PictureId.at(x, left),
          PictureId.at(x, 2),
        ]);
        expect(back.inks, {
          PictureId.at(x, left): left,
          PictureId.at(x, 2): null,
        });
        expect(
          [
            for (final row in await stackIn(
              await savedAsByAnOlderAnicel(),
              first,
              x,
            ))
              ?row.$2,
          ],
          [left],
        );
        await save(before);
        expect((await opened(both.keys)).inks, both, reason: 'undone');
      });
    }

    test('saved as another: the same', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);

      final elsewhere = '${directory.path}/elsewhere.anicel';
      await save(showing(turnedOver()), to: elsewhere);

      expect((await opened(inks.keys, from: elsewhere)).inks, inks);
    });
  });

  group('🚨a save going without a picture that would not read', () {
    final two = {PictureId.at(x, 1): 1, PictureId.at(x, 2): 2};
    final before = showing({
      x: CelLayers(nodes: const [CelLayer.first, CelLayer(number: 2)]),
    });
    final turned = showing({
      x: CelLayers(nodes: const [CelLayer(number: 2), CelLayer.first]),
    });
    final lost = PictureId.at(x, 1);

    Future<void> savedThenTurnedOver() async {
      draw(before, two);
      await save(before);
      store.storeBakedSurface(
        keyIn(turned, lost),
        aPictureKeptNowhere(ink(7)),
      );
    }

    for (final (how, elsewhere) in [('in place', false), ('whole', true)]) {
      test('$how: what the file last held of it goes under its new name, '
          'where another layer\'s picture was', () async {
        await savedThenTurnedOver();
        final to = elsewhere ? '${directory.path}/elsewhere.anicel' : path;

        await save(turned, to: to, goingWithout: true, lastSavedIn: path);

        expect([for (final miss in leftOut) miss.cel], [keyIn(turned, lost)]);
        expect((await opened(two.keys, from: to)).inks, two);
        expect(store.dirtyCelKeysSinceSave, {keyIn(turned, lost)});
      });

      test('$how: one torn in the file since is told torn under its new '
          'name too', () async {
        await savedThenTurnedOver();
        final was = parseAnicelZipLayoutFile(path).entryNamed(
          anicelCelEntryName(store.namesInFile.of(keyIn(before, lost))),
        )!;
        final file = File(path).openSync(mode: FileMode.append)
          ..setPositionSync(was.dataOffset + was.length - 20)
          ..writeFromSync(List.filled(8, 0));
        file.closeSync();
        final to = elsewhere ? '${directory.path}/elsewhere.anicel' : path;

        await save(turned, to: to, goingWithout: true, lastSavedIn: path);

        final pictures = picturesIn(to);
        final (torn, bytes) = [
          for (final MapEntry(key: entry, :value) in pictures.entries)
            if (entry.name == anicelCelEntryName(keyIn(turned, lost)))
              (entry, value),
        ].single;
        expect(torn.crc32, isNot(anicelCrc32(bytes)));
        expect(pictures, hasLength(2));
      });

      test('$how: one the file never held leaves its name empty, not '
          'another\'s picture under it', () async {
        final three = showing({
          x: CelLayers(
            nodes: const [
              CelLayer.first,
              CelLayer(number: 2),
              CelLayer(number: 3),
            ],
          ),
        });
        draw(before, two);
        await save(before);
        store.storeBakedSurface(
          keyIn(three, PictureId.at(x, 3)),
          aPictureKeptNowhere(ink(7)),
        );
        final to = elsewhere ? '${directory.path}/elsewhere.anicel' : path;

        await save(three, to: to, goingWithout: true, lastSavedIn: path);

        expect(
          (await opened([...two.keys, PictureId.at(x, 3)], from: to)).inks,
          {...two, PictureId.at(x, 3): null},
        );
      });
    }
  });

  group('🚨the picture a cel was last saved with is asked by the name its '
      'file has for it', () {
    Future<Map<PictureId, int?>> lastSaved(Project project) async => {
      for (final picture in inks.keys)
        picture: switch (await AnicelFileService.lastSavedOf(
          filePath: path,
          key: keyIn(project, picture),
          names: store.namesIn(path),
        )) {
          final saved? => inkOf(
            (await store.lastSavedPicture(saved))?.picture,
          ),
          null => null,
        },
    };

    test('the file the session saves into', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);

      expect(store.namesIn(path), isNotNull);
      expect(await lastSaved(project), inks);
    });

    test('one it has left for another since, its layers turned over '
        'there', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);
      await save(
        showing({
          ...threeAndTwo,
          y: CelLayers(nodes: const [CelLayer.first, CelLayer(number: 2)]),
        }),
        to: '${directory.path}/failed copy.anicel',
      );

      expect(store.namesIn(path), isNull);
      expect(await lastSaved(project), inks);
    });

    test('one its cels were rescued out of', () async {
      final project = showing(threeAndTwo);
      draw(project, inks);
      await save(project);
      final rescued = '${directory.path}/rescued.anicel';

      store.repointFileRefs(path, rescued);

      expect(store.namesIn(path), isNull);
      expect(
        [for (final entry in store.namesIn(rescued)!.entries) entry.value],
        isNotEmpty,
      );
    });
  });
}
