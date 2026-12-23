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
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_picture_kept_nowhere.dart';
import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/os_file_modes.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
/// closes-Q1 a (유저 2026-12-23): 「저장이 그 셀에서 멈추면 어느 그림인지
/// 이름을 대고 … 묻습니다. … 빠진 셀은 저장 안 된 것으로 남아 다음 저장 때
/// 다시 시도합니다」. A save met with a picture that would not read says which
/// cel's it is, nothing written; made again without it, it saves the rest,
/// and what the file last held of the cel stays in it — whichever way the
/// save writes.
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
    frameId: FrameId(frame),
  );
  final pasted = key('pasted');
  final drawn = key('drawn');

  /// Not of one colour, so its bytes weigh.
  BitmapSurface ink(int seed) => aCelOfOneTile(canvas, (bytes) {
    for (var i = 0; i < bytes.length; i += 4) {
      bytes[i] = (seed * 20 + i ~/ 4) % 251;
      bytes[i + 3] = 255;
    }
  });
  Uint8List pixelsOf(BitmapSurface surface) => surface.tiles[origin]!
      .readPixels((_, pixels) => Uint8List.fromList(pixels));

  late Directory directory;
  late String path;
  late Project project;
  late BrushFrameStore store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-goes-without');
    path = '${directory.path}/project.anicel';
    project = showingCels(createDefaultProject(), [pasted, drawn]);
    store = BrushFrameStore();
  });

  tearDown(() => deleteTempQuietly(directory));

  Future<Map<BrushFrameKey, CelKeptIn>> save(
    String filePath, {
    Set<BrushFrameKey> leavingOut = const {},
    String? lastSavedIn,
    void Function(AnicelWrittenSpans wrote)? onWrote,
  }) => service.save(
    project: project,
    brushFrameStore: store,
    filePath: filePath,
    leavingOut: leavingOut,
    lastSavedIn: lastSavedIn,
    onWrote: onWrote,
  );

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
      leavingOut: {pasted},
      lastSavedIn: path,
      onWrote: (wrote) => inPlace = wrote,
    );

    expect(inPlace, isNotNull, reason: '⛔premise: it saved in place');
    expect(lost, isEmpty, reason: 'left out is not lost');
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
      leavingOut: {pasted},
      lastSavedIn: path,
    );

    expect(lost, isEmpty);
    expect(await opened(elsewhere, drawn), pixelsOf(ink(3)));
    expect(await opened(elsewhere, pasted), pixelsOf(ink(1)));
    // ⛔Mutation: adopted with the rest → its cel said saved, and shown the
    // old picture.
    expect(store.dirtyCelKeysSinceSave, {pasted});
    expect(store.isCelFileBacked(pasted), isFalse);
  });

  test('one never saved before is in no file, and the rest is', () async {
    store
      ..storeBakedSurface(drawn, ink(2))
      ..storeBakedSurface(pasted, aPictureKeptNowhere(ink(4)));

    await save(path, leavingOut: {pasted});

    expect(await opened(path, drawn), pixelsOf(ink(2)));
    expect(await opened(path, pasted), isNull);
    expect(store.dirtyCelKeysSinceSave, {pasted});
  });

  test('the next save writes it, once it reads', () async {
    await savedThenPastedOver();
    await save(path, leavingOut: {pasted}, lastSavedIn: path);
    store.storeBakedSurface(pasted, ink(5));

    await save(path);

    expect(await opened(path, pasted), pixelsOf(ink(5)));
    expect(await opened(path, drawn), pixelsOf(ink(3)));
    expect(store.dirtyCelKeysSinceSave, isEmpty);
  });

  test('🚨a park another program holds is said of its cel too, and the save '
      'goes without it', () async {
    parkCold(store, {pasted: ink(4), drawn: ink(2)});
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
    await save(path, leavingOut: {pasted});
    expect(await opened(path, drawn), pixelsOf(ink(2)));
    expect(await opened(path, pasted), isNull);

    letGo();
    let = true;
    await save(path);
    expect(await opened(path, pasted), pixelsOf(ink(4)));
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
      save('${directory.path}/elsewhere.anicel'),
      throwsA(isA<FileSystemException>()),
    );
  }, skip: nothingIsHeldHere);
}
