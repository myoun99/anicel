// A PICTURE ALONE IS NAMED AS ITS RUN WOULD BE.
//
// 🗣️유저 2026-12-20: 「B1.png라는 이름이면 B1이라는 레이어가 되는거같은데,
// 숫자면 우리 규칙대로 프레임이름을 변경해야지. 레이어이름 B 프레임이름 1
// 이런식으로. 이미지레이어 되는건 문제없고. 아무튼 다른 연번소재 들어올때
// 프레임이름 지정하는것이랑 같이 법 통일」.
//
// What a name says is `pictureNamesOf`'s, and its own test's; here, that
// every way a picture alone comes in asks it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/import/import_layer_spot.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';

import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/three_frame_gif.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-one-picture');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  Future<String> picture(WidgetTester tester, String name) async =>
      (await tester.runAsync(
        () => writeSolidPng(tempDir, name, rgba: 0x778899FF),
      ))!;

  /// The one row [path] makes in the cut in hand — by id: the default
  /// project has an `A` of its own.
  Future<Layer> placed(
    WidgetTester tester,
    EditorSessionManager s,
    String path, {
    LayerKind pictureKind = LayerKind.bornOfOnePicture,
    LayerMark mark = LayerMark.none,
    bool rasterize = false,
  }) async {
    final before = {for (final layer in s.requireActiveCut.layers) layer.id};
    final landed = await tester.runAsync(
      () => s.importDoors.importImageFile(
        path: path,
        destination: ImportDestination.activeCutLayer,
        copyIntoProject: false,
        pictureKind: pictureKind,
        mark: mark,
        rasterize: rasterize,
      ),
    );
    expect(landed, isTrue);
    await tester.pumpAndSettle();
    return s.requireActiveCut.layers.singleWhere(
      (layer) => !before.contains(layer.id),
    );
  }

  List<String?> framesOf(Layer layer) => [
    for (final frame in layer.frames) frame.name,
  ];

  /// [layer]'s name, then each of its frames', as one word.
  String namesOf(Layer layer) => '${layer.name} ${framesOf(layer)}';

  testWidgets('🎯B1.png is the row B holding its frame 1 — whichever kind of '
      'row, shown from its file or baked', (tester) async {
    final s = session();
    final path = await picture(tester, 'B1.png');

    for (final kind in [LayerKind.image, LayerKind.animation]) {
      for (final rasterize in [false, true]) {
        final row = await placed(
          tester,
          s,
          path,
          pictureKind: kind,
          rasterize: rasterize,
        );
        expect(
          (row.kind, namesOf(row)),
          (kind, 'B [1]'),
          reason: 'baked: $rasterize',
        );
      }
    }
  });

  testWidgets('its row is the one its run\'s would be, label and all', (
    tester,
  ) async {
    final s = session();
    final path = await picture(tester, 'A3e.png');
    const direction = LayerMark(
      process: LayerProcess.layout,
      revise: LayerRevise.direction,
    );

    final row = await placed(tester, s, path, mark: direction);

    expect((namesOf(row), row.mark), ('A [3]', direction));
  });

  testWidgets('the name read is the POOL\'s: renamed there, the row and the '
      'frame are the new name\'s', (tester) async {
    final s = session();
    final path = normalizedMediaPath(await picture(tester, 'B1.png'));
    await tester.runAsync(() => s.mediaPool.addMediaAssets([path]));
    s.mediaPool.renameMediaAsset(path, 'hero.v12');

    final row = await placed(tester, s, path);

    expect(namesOf(row), 'hero.v [12]');
  });

  testWidgets('a number alone names the frame, and the row is its folder\'s, '
      'as a run of numbers is', (tester) async {
    final s = session();
    final path = (await tester.runAsync(() async {
      final folder = await Directory(
        '${tempDir.path}${Platform.pathSeparator}walk',
      ).create();
      return writeSolidPng(folder, '7.png', rgba: 0x778899FF);
    }))!;

    final row = await placed(tester, s, path);

    expect(namesOf(row), 'walk [7]');
  });

  testWidgets('a file of MORE pictures keeps its whole name: its number is '
      'none of its frames\'', (tester) async {
    final s = session();
    final path = (await tester.runAsync(
      () => writeThreeFrameGif(tempDir, 'B1.gif'),
    ))!;

    final row = await placed(tester, s, path);

    expect(namesOf(row), 'B1 [null, null, null]');
  });

  testWidgets('a new cut is the file\'s by its whole name, and the row in it '
      'is B holding 1 — as a run\'s are', (tester) async {
    final s = session();
    final path = await picture(tester, 'B1.png');
    final before = {
      for (final cut in s.repository.requireProject().tracks.first.cuts)
        cut.id,
    };

    final landed = await tester.runAsync(
      () => s.importDoors.importImageFile(
        path: path,
        destination: ImportDestination.newCut,
        copyIntoProject: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(landed, isTrue);
    final made = s.repository
        .requireProject()
        .tracks
        .first
        .cuts
        .singleWhere((cut) => !before.contains(cut.id));
    expect(made.name, 'B1');
    final row = made.layers.singleWhere((layer) => layer.name == 'B');
    expect(framesOf(row), ['1']);
  });

  testWidgets('let go on a row\'s cells, it is the frame its run\'s would be '
      '— beside one of its name already there too', (tester) async {
    Future<List<String?>> dropped({required bool asARun}) async {
      final s = session();
      final row = s.requireActiveCut.layers
          .firstWhere((layer) => layer.kind == LayerKind.animation)
          .copyWith(
            frames: [Frame(id: const FrameId('held'), duration: 1, name: '1')],
            timeline: {
              0: const TimelineExposure.drawing(FrameId('held'), length: 1),
            },
          );
      s.repository.replaceLayer(layer: row);
      final path = await picture(tester, 'B1.png');
      final spot = RowFramesSpot(layerId: row.id, frameIndex: 3);
      final landed = await tester.runAsync(
        () => asARun
            ? s.importDoors.importPictureRun(
                files: [(path: path, label: '1')],
                name: 'B',
                settings: const ImportFileSettings(),
                spot: spot,
              )
            : s.importDoors.importImageFile(
                path: path,
                destination: ImportDestination.activeCutLayer,
                copyIntoProject: false,
                spot: spot,
              ),
      );
      await tester.pumpAndSettle();
      expect(landed, isTrue);
      final after = s.layerById(row.id)!;
      expect(after.name, row.name, reason: 'the row it fell on is itself');
      expect(after.frames, hasLength(2));
      return framesOf(after);
    }

    final alone = await dropped(asARun: false);
    expect(alone, await dropped(asARun: true));
    expect(alone.last, isNotNull);
  });
}
