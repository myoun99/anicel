import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_file_a_public_release_saved.dart';
import '../../helpers/a_picture_kept_nowhere.dart';
import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/os_file_modes.dart';
import '../../helpers/shells_with_no_bytes.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
/// closes-Q1 a (유저 2026-12-23): 「저장이 그 셀에서 멈추면 어느 그림인지
/// 이름을 대고 … 묻습니다. … 빠진 셀은 저장 안 된 것으로 남아 다음 저장 때
/// 다시 시도합니다」. A save met with a picture that would not read says which
/// cel's it is, nothing written; made to go without those, it saves the
/// rest in the one run, and what the file last held of each stays in it —
/// whichever way the save writes.
void main() {
  const service = AnicelFileService();
  const canvas = CanvasSize(
    width: defaultCelTileSize,
    height: defaultCelTileSize,
  );
  final origin = TileCoord(x: 0, y: 0);

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );
  final pasted = key('pasted');
  final drawn = key('drawn');
  final moved = key('moved');

  /// [pasted]'s cel on another row: a block moved there keeps its drawing.
  final onAnotherRow = BrushFrameKey(
    projectId: pasted.projectId,
    trackId: pasted.trackId,
    cutId: pasted.cutId,
    layerId: const LayerId('another'),
    pictureId: pasted.pictureId,
  );

  BitmapSurface ink(int seed) => aCelOfManyColours(canvas, seed);
  Uint8List pixelsOf(BitmapSurface surface) => surface.tiles[origin]!
      .readPixels((_, pixels) => Uint8List.fromList(pixels));

  late Directory directory;
  late String path;
  late Project project;
  late BrushFrameStore store;

  /// What the saves of a test said they went without.
  late List<CelUnreadableNow> leftOut;

  setUp(() {
    leftOut = [];
    directory = Directory.systemTemp.createTempSync('anicel-goes-without');
    path = '${directory.path}/project.anicel';
    project = showingCels(createDefaultProject(), [pasted, drawn, moved]);
    store = BrushFrameStore();
  });

  tearDown(() => deleteTempQuietly(directory));

  Future<Map<BrushFrameKey, CelKeptIn>> save(
    String filePath, {
    bool goingWithout = false,
    String? lastSavedIn,
    void Function(AnicelWrittenSpans wrote)? onWrote,
    void Function(SaveStretch stretch)? onStretch,
  }) => service.save(
    project: project,
    brushFrameStore: store,
    filePath: filePath,
    onLeftOut: goingWithout ? leftOut.add : null,
    lastSavedIn: lastSavedIn,
    onWrote: onWrote,
    onStretch: onStretch,
  );

  /// The cels the saves went without, in the order they said them.
  List<BrushFrameKey> goneWithout() => [for (final miss in leftOut) miss.cel];

  /// What the file at [filePath] shows of [cel], opened: its picture's
  /// bytes, or null where it holds none.
  Future<Uint8List?> opened(String filePath, BrushFrameKey cel) async {
    final cels = (await service.open(filePath: filePath)).cels;
    final read = (BrushFrameStore()..restoreFromFile(cels))
        .bakedSurfaceOrNull(cel);
    return read == null ? null : pixelsOf(read);
  }

  /// Both cels saved in [path] — and since then [drawn] drawn again, and
  /// [pasted] shown a picture whose bytes are kept nowhere any more.
  Future<void> savedThenPastedOver() async {
    store
      ..storeBakedSurface(pasted, ink(1))
      ..storeBakedSurface(drawn, ink(2));
    await save(path);
    store
      ..storeBakedSurface(drawn, ink(3))
      ..storeBakedSurface(pasted, aPictureKeptNowhere(ink(4)));
  }

  final unreadPasted = throwsA(
    isA<CelUnreadableNow>()
        .having((miss) => miss.cel, 'cel', pasted)
        .having((miss) => miss.why, 'why', CelReadMiss.gone)
        .having((miss) => miss.keptIn, 'keptIn', CelKeptIn.runsRoom),
  );

  test('🚨the save says whose picture it is — the cel it was writing, not '
      'the one its bytes were — and touches nothing of the file', () async {
    await savedThenPastedOver();
    final before = File(path).readAsBytesSync();

    // ⛔Mutation: said of the cel its bytes were kept as → a name no row of
    // this project has.
    await expectLater(save(path), unreadPasted);

    expect(File(path).readAsBytesSync(), before);
    expect(
      [for (final left in directory.listSync()) left.path],
      hasLength(1),
      reason: 'nothing left beside it',
    );
    expect(store.dirtyCelKeysSinceSave, {pasted, drawn});
  });

  test('🚨so does a whole write, and no file comes of it', () async {
    await savedThenPastedOver();
    final elsewhere = '${directory.path}/elsewhere.anicel';

    await expectLater(save(elsewhere), unreadPasted);

    expect(File(elsewhere).existsSync(), isFalse);
  });

  test('🚨made without it, a save in place writes the rest: what the file '
      'last held of it stays, and it stays unsaved', () async {
    await savedThenPastedOver();
    AnicelWrittenSpans? inPlace;

    final lost = await save(
      path,
      goingWithout: true,
      lastSavedIn: path,
      onWrote: (wrote) => inPlace = wrote,
    );

    expect(inPlace, isNotNull, reason: '⛔premise: it saved in place');
    expect(lost, isEmpty, reason: 'left out is not lost');
    expect(goneWithout(), [pasted]);
    expect(await opened(path, drawn), pixelsOf(ink(3)));
    // ⛔Mutation: the entry swept with those no cel holds → the picture
    // saved before gone from the file.
    expect(await opened(path, pasted), pixelsOf(ink(1)));
    expect(store.dirtyCelKeysSinceSave, {pasted});
  });

  test('🚨and so does a whole write: the picture is carried over from the '
      'file the project was last saved in', () async {
    await savedThenPastedOver();
    final elsewhere = '${directory.path}/elsewhere.anicel';

    final lost = await save(
      elsewhere,
      goingWithout: true,
      lastSavedIn: path,
    );

    expect(lost, isEmpty);
    expect(goneWithout(), [pasted]);
    expect(await opened(elsewhere, drawn), pixelsOf(ink(3)));
    expect(await opened(elsewhere, pasted), pixelsOf(ink(1)));
    // ⛔Mutation: adopted with the rest → its cel said saved, and shown the
    // old picture.
    expect(store.dirtyCelKeysSinceSave, {pasted});
    expect(store.isCelFileBacked(pasted), isFalse);
  });

  // Card a-cel-pasted-over-then-moved-and-left-out-of-a-save-drops-its-
  // older-picture: the save takes the name it had out of the file.
  for (final whole in [false, true]) {
    test('🚨one moved to another row since keeps what the file last held of '
        'it, under the name it has now — '
        '${whole ? 'a whole write' : 'in place'}', () async {
      await savedThenPastedOver();
      store.rekeyFrames([(pasted, onAnotherRow)]);
      project = showingCels(createDefaultProject(), [onAnotherRow, drawn]);
      final to = whole ? '${directory.path}/elsewhere.anicel' : path;
      AnicelWrittenSpans? inPlace;

      await save(
        to,
        goingWithout: true,
        lastSavedIn: path,
        onWrote: (wrote) => inPlace = wrote,
      );

      expect(inPlace == null, whole, reason: '⛔premise: how it saved');
      expect(goneWithout(), [onAnotherRow]);
      // ⛔Mutation: asked by the name it has now → in no file any more.
      expect(await opened(to, onAnotherRow), pixelsOf(ink(1)));
      expect(await opened(to, pasted), isNull);
      expect(await opened(to, drawn), pixelsOf(ink(3)));
      expect(
        (BrushFrameStore()
              ..restoreFromFile((await service.open(filePath: to)).cels))
            .isNotAsSaved(onAnotherRow),
        isFalse,
        reason: 'it is what was saved, relabelled',
      );
      // The name it left too: no row shows it, so no save wrote it.
      expect(store.dirtyCelKeysSinceSave, {onAnotherRow, pasted});

      // The file has it under the name it has now: moved back, it is asked
      // by that one.
      store.rekeyFrames([(onAnotherRow, pasted)]);
      project = showingCels(createDefaultProject(), [pasted, drawn]);
      await save(to, goingWithout: true, lastSavedIn: to);

      expect(await opened(to, pasted), pixelsOf(ink(1)));
      expect(await opened(to, onAnotherRow), isNull);
    });
  }

  // 관제 2026-12-31: a file that went public names its cels as it did then.
  for (final sample in publicSamplesIn('test/fixtures/public_files')) {
    for (final whole in [false, true]) {
      test('🚨so of a cel in a file a public release saved, format '
          '${formatSavedIn(sample)} — ${whole ? 'whole' : 'to its place'}',
          () async {
        sample.copySync(path);
        final file = await service.open(filePath: path);
        store.restoreFromFile(file.cels);
        final was = file.cels.keys.first;
        final before = store.bakedSurfaceOrNull(was)!;
        final now = BrushFrameKey(
          projectId: was.projectId,
          trackId: was.trackId,
          cutId: was.cutId,
          layerId: const LayerId('another'),
          pictureId: was.pictureId,
        );
        store
          ..storeBakedSurface(was, aPictureKeptNowhere(ink(4)))
          ..rekeyFrames([(was, now)]);
        project = showingCels(file.project, [now]);
        final to = whole ? '${directory.path}/elsewhere.anicel' : path;

        await save(to, goingWithout: true, lastSavedIn: path);

        expect(goneWithout(), [now]);
        final after = await service.open(filePath: to);
        expect(
          after.cels.keys.toSet(),
          {...file.cels.keys.where((key) => key != was), now},
        );
        final read = (BrushFrameStore()..restoreFromFile(after.cels))
            .bakedSurfaceOrNull(now)!;
        expect(read.tiles.keys.toSet(), before.tiles.keys.toSet());
        for (final MapEntry(key: at, value: tile) in before.tiles.entries) {
          expect(read.tiles[at]!.pixels, tile.pixels, reason: '$at');
        }
      });
    }
  }

  test('one never saved before is in no file, and the rest is', () async {
    store
      ..storeBakedSurface(drawn, ink(2))
      ..storeBakedSurface(pasted, aPictureKeptNowhere(ink(4)));

    await save(path, goingWithout: true);

    expect(goneWithout(), [pasted]);
    expect(await opened(path, drawn), pixelsOf(ink(2)));
    expect(await opened(path, pasted), isNull);
    expect(store.dirtyCelKeysSinceSave, {pasted});
  });

  test('the next save writes it, once it reads', () async {
    await savedThenPastedOver();
    await save(path, goingWithout: true, lastSavedIn: path);
    store.storeBakedSurface(pasted, ink(5));
    leftOut.clear();

    await save(path, goingWithout: true, lastSavedIn: path);

    expect(goneWithout(), isEmpty, reason: 'only what would not read');
    expect(await opened(path, pasted), pixelsOf(ink(5)));
    expect(await opened(path, drawn), pixelsOf(ink(3)));
    expect(store.dirtyCelKeysSinceSave, isEmpty);
  });

  for (final (:written, :savedBefore) in [
    (written: 'whole', savedBefore: false),
    (written: 'in place', savedBefore: true),
  ]) {
    test('🚨a park another program holds is said of its cel too, and the save '
        'goes without it — $written', () async {
      if (savedBefore) {
        store
          ..storeBakedSurface(pasted, ink(1))
          ..storeBakedSurface(drawn, ink(3));
        await save(path);
      }
      store
        ..storeBakedSurface(pasted, ink(4))
        ..storeBakedSurface(drawn, ink(2))
        ..hotCelByteBudget = 0
        ..coolToBudget();
      await store.drainCooling();
      final letGo = holdUnread(
        store.bakedSnapshotForSave().cold[pasted]!.filePath,
      );
      var let = false;
      addTearDown(() => let ? null : letGo());

      await expectLater(
        save(path),
        throwsA(
          isA<CelUnreadableNow>()
              .having((miss) => miss.cel, 'cel', pasted)
              .having((miss) => miss.why, 'why', CelReadMiss.busy)
              .having((miss) => miss.keptIn, 'keptIn', CelKeptIn.runsRoom),
        ),
      );
      await save(path, goingWithout: true);
      expect(goneWithout(), [pasted]);
      expect(await opened(path, drawn), pixelsOf(ink(2)));
      expect(
        await opened(path, pasted),
        savedBefore ? pixelsOf(ink(1)) : isNull,
      );

      letGo();
      let = true;
      await save(path);
      expect(await opened(path, pasted), pixelsOf(ink(4)));
    }, skip: nothingIsHeldHere);
  }

  /// The whole save's runs, by the stretch each names once.
  var runs = 0;
  void counted(SaveStretch stretch) =>
      runs += stretch == SaveStretch.project ? 1 : 0;

  for (final (:written, :whole) in [
    (written: 'in place', whole: false),
    (written: 'whole', whole: true),
  ]) {
    test('🚨however many would not read, and from wherever, one run $written '
        'goes without them all and says each', () async {
      runs = 0;
      final parked = key('parked');
      project = showingCels(createDefaultProject(), [
        pasted,
        drawn,
        moved,
        parked,
      ]);
      store
        ..storeBakedSurface(pasted, ink(1))
        ..storeBakedSurface(drawn, ink(2));
      await save(path);
      // Cooled into the room, as a cel the budget holds no more is.
      store
        ..storeBakedSurface(parked, ink(7))
        ..storeBakedSurface(drawn, ink(3))
        ..hotCelByteBudget = 0
        ..coolToBudget();
      await store.drainCooling();
      expect(store.isCelParked(parked), isTrue, reason: '⛔premise');
      store
        ..hotCelByteBudget = 1 << 30
        ..storeBakedSurface(pasted, aPictureKeptNowhere(ink(4)))
        ..storeBakedSurface(moved, aPictureKeptNowhere(ink(6)));
      final letGo = holdUnread(
        store.bakedSnapshotForSave().cold[parked]!.filePath,
      );
      addTearDown(letGo);
      final to = whole ? '${directory.path}/elsewhere.anicel' : path;

      // ⛔Mutation: made again a cel at a time → a run for each of them.
      await save(to, goingWithout: true, lastSavedIn: path, onStretch: counted);

      expect(runs, 1);
      expect(goneWithout(), unorderedEquals([pasted, moved, parked]));
      expect(store.dirtyCelKeysSinceSave, {pasted, moved, parked});
      expect(await opened(to, drawn), pixelsOf(ink(3)));
      expect(await opened(to, pasted), pixelsOf(ink(1)));
      expect(await opened(to, moved), isNull);
    }, skip: nothingIsHeldHere);
  }

  test('🚨a whole write that cannot read what the file last held of it stops: '
      'a file held is not one that holds nothing', () async {
    await savedThenPastedOver();
    final elsewhere = '${directory.path}/elsewhere.anicel';
    final letGo = holdUnread(path);
    var let = false;
    addTearDown(() => let ? null : letGo());

    // ⛔Mutation: its refusal taken for no such entry → a file with no
    // picture of it, where the window said the old one stays.
    await expectLater(
      save(elsewhere, goingWithout: true, lastSavedIn: path),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(elsewhere).existsSync(), isFalse);
    expect(leftOut, isEmpty, reason: 'nothing landed');

    letGo();
    let = true;
    await save(elsewhere, goingWithout: true, lastSavedIn: path);
    expect(await opened(elsewhere, pasted), pixelsOf(ink(1)));
  }, skip: nothingIsHeldHere);

  test('one whose file is gone, or is no archive, has nothing to carry over '
      '— and one torn there is carried as it lies, told torn', () async {
    await savedThenPastedOver();
    final noArchive = File('${directory.path}/none.anicel')
      ..writeAsStringSync('no archive');
    final torn = File('${directory.path}/torn.anicel');
    final its = readAnicelZipLayoutFile(path)
        .entryNamed(anicelCelEntryName(pasted))!;
    torn.writeAsBytesSync(
      File(path).readAsBytesSync()
        ..fillRange(its.dataOffset, its.dataOffset + its.length, 0xff),
    );
    for (final (index, last) in [
      '${directory.path}/gone.anicel',
      noArchive.path,
    ].indexed) {
      final to = '${directory.path}/to$index.anicel';
      await save(to, goingWithout: true, lastSavedIn: last);
      expect(await opened(to, pasted), isNull);
      expect(await opened(to, drawn), pixelsOf(ink(3)));
    }

    // Card a-torn-picture-in-the-project-file-stops-every-save: whether
    // its bytes come back is not this save's to say.
    final to = '${directory.path}/of-torn.anicel';
    await save(to, goingWithout: true, lastSavedIn: torn.path);
    expect(await opened(to, drawn), pixelsOf(ink(3)));
    await expectLater(
      opened(to, pasted),
      throwsA(
        isA<CelUnreadableNow>().having(
          (miss) => miss.why,
          'why',
          CelReadMiss.torn,
        ),
      ),
    );
  });

  /// [drawn] saved in [path] and opened from it, its picture handed to the
  /// engine and let go of there — its bytes wait in that very file —, then
  /// moved to [moved]'s row.
  Future<void> movedAsAShell() async {
    store.storeBakedSurface(drawn, ink(1));
    await save(path);
    final engine = ShellsWithNoBytes();
    store = BrushFrameStore(shells: engine)
      ..restoreFromFile((await service.open(filePath: path)).cels);
    expect(store.bakedSurfaceOrNull(drawn), isNotNull);
    store.letGoOfBytesTheEngineHolds();
    engine
      ..slots = false
      ..whole = false;
    store.rekeyFrames([(drawn, moved)]);
    expect(
      store.bakedSnapshotForSave().hot[moved]!.tiles.values.any(
        (tile) => tile.hasItsBytesHere,
      ),
      isFalse,
      reason: '⛔premise: in RAM as a shell alone',
    );
    expect(store.dirtyCelKeysSinceSave, contains(moved));
  }

  test('🚨a saved cel moved to another row is read from the file it is in: '
      'one held for a moment is no picture to go without', () async {
    await movedAsAShell();
    final letGo = holdUnread(path);
    var let = false;
    addTearDown(() => let ? null : letGo());

    // ⛔Mutation: pressed from RAM, where it waits on that file → said of
    // the cel, and the append writes over the one place its picture was.
    await save(
      path,
      goingWithout: true,
      lastSavedIn: path,
      onStretch: (stretch) {
        if (stretch == SaveStretch.project && !let) {
          let = true;
          letGo();
        }
      },
    );

    expect(let, isTrue, reason: '⛔premise: held till the writer began');
    expect(goneWithout(), isEmpty);
    expect(await opened(path, moved), pixelsOf(ink(1)));
    expect(await opened(path, drawn), isNull);
    // And the picture in hand reads where it went.
    expect(pixelsOf(store.bakedSurfaceOrNull(moved)!), pixelsOf(ink(1)));
    await save(path);
    expect(await opened(path, moved), pixelsOf(ink(1)));
  }, skip: nothingIsHeldHere);

  test('🚨held throughout, it is the file that would not read, and nothing '
      'is written', () async {
    await movedAsAShell();
    final elsewhere = '${directory.path}/elsewhere.anicel';
    final letGo = holdUnread(path);
    addTearDown(letGo);

    await expectLater(
      save(elsewhere, goingWithout: true, lastSavedIn: path),
      throwsA(isA<FileSystemException>()),
    );

    expect(leftOut, isEmpty);
    expect(File(elsewhere).existsSync(), isFalse);
  }, skip: nothingIsHeldHere);

  test('⛔the project file held is no picture to leave out: a whole write '
      'is refused as it was — that file is the one place its cels '
      'are', () async {
    store.storeBakedSurface(drawn, ink(2));
    await save(path);
    store.storeBakedSurface(pasted, ink(1));
    final letGo = holdUnread(path);
    addTearDown(letGo);

    await expectLater(
      save('${directory.path}/elsewhere.anicel', goingWithout: true),
      throwsA(isA<FileSystemException>()),
    );
    expect(leftOut, isEmpty);
  }, skip: nothingIsHeldHere);
}
