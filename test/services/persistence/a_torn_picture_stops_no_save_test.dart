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
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_cels_stream.dart';
import '../../helpers/a_picture_kept_nowhere.dart';
import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/shells_with_no_bytes.dart';
import '../../helpers/temp_dir.dart';

/// 관제 2026-12-25: 「까닭이 무엇이든 한 그림 때문에 나머지 전부를 못
/// 저장하는 일은 없어야 한다」. A picture whose bytes in the project file are
/// no cel's any more — a disk that rotted, a copy cut short — stops a save
/// as any picture that would not read does, named; saved without, the rest
/// is in the file, the torn one as it lay, and the file opens.
///
/// ↩️Each whole write of such a project threw a raw FormatException, naming
/// nothing, and nothing of it could be saved.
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
  // Written in this order: the torn one between two that read.
  final before = key('before');
  final torn = key('torn');
  final after = key('after');
  final moved = key('moved');

  BitmapSurface ink(int seed) => aCelOfManyColours(canvas, seed);
  Uint8List pixelsOf(BitmapSurface surface) => surface.tiles[origin]!
      .readPixels((_, pixels) => Uint8List.fromList(pixels));

  late Directory directory;
  late String path;
  late String elsewhere;
  late Project project;
  late BrushFrameStore store;
  late List<CelUnreadableNow> leftOut;

  setUp(() {
    leftOut = [];
    directory = Directory.systemTemp.createTempSync('anicel-torn');
    path = '${directory.path}/project.anicel';
    elsewhere = '${directory.path}/elsewhere.anicel';
    project = showingCels(createDefaultProject(), [
      before,
      torn,
      after,
      moved,
    ]);
  });

  tearDown(() => deleteTempQuietly(directory));

  Future<Map<BrushFrameKey, CelKeptIn>> save(
    String filePath, {
    bool goingWithout = false,
    bool rewriteWhole = false,
    void Function(AnicelWrittenSpans wrote)? onWrote,
  }) => service.save(
    project: project,
    brushFrameStore: store,
    // A sheet's, as a session's save has: nothing on it.
    auxCelStores: [BrushFrameStore()],
    filePath: filePath,
    rewriteWhole: rewriteWhole,
    onLeftOut: goingWithout ? leftOut.add : null,
    lastSavedIn: path,
    onWrote: onWrote,
  );

  Future<BrushFrameStore> opened(String filePath) async {
    final cels = (await service.open(filePath: filePath)).cels;
    return BrushFrameStore()..restoreFromFile(cels);
  }

  AnicelZipEntry entryOf(String filePath, BrushFrameKey cel) =>
      parseAnicelZipLayoutFile(filePath).entryNamed(anicelCelEntryName(cel))!;

  Uint8List bytesOf(String filePath, BrushFrameKey cel) {
    final entry = entryOf(filePath, cel);
    return Uint8List.sublistView(
      File(filePath).readAsBytesSync(),
      entry.dataOffset,
      entry.dataOffset + entry.length,
    );
  }

  /// [bytes] put where [cel]'s lie in the file at [filePath].
  void lay(String filePath, BrushFrameKey cel, Uint8List bytes) {
    final entry = entryOf(filePath, cel);
    expect(bytes.length, entry.length, reason: '⛔premise');
    final raf = File(filePath).openSync(mode: FileMode.append);
    raf
      ..setPositionSync(entry.dataOffset)
      ..writeFromSync(bytes)
      ..closeSync();
  }

  /// The three saved in [path] and opened from it, [torn]'s head written
  /// over since: what it was before.
  Future<Uint8List> openedWithOneTorn() async {
    store = BrushFrameStore()
      ..storeBakedSurface(before, ink(1))
      ..storeBakedSurface(torn, ink(2))
      ..storeBakedSurface(after, ink(3));
    await save(path);
    final whole = Uint8List.fromList(bytesOf(path, torn));
    lay(path, torn, Uint8List.fromList(whole)..fillRange(0, 64, 0xEE));
    store = await opened(path);
    return whole;
  }

  Matcher unreadAs(BrushFrameKey cel) => throwsA(
    isA<CelUnreadableNow>()
        .having((miss) => miss.cel, 'cel', cel)
        .having((miss) => miss.why, 'why', CelReadMiss.torn)
        .having((miss) => miss.keptIn, 'keptIn', CelKeptIn.projectFile),
  );

  test('bytes that are no cel\'s, and a head cut short anywhere, read as one '
      'thing', () {
    final whole = AnicelCelBlob.ofSurface(torn, ink(2)).bytes;
    final head = AnicelCelBlob.headerLengthOf(whole);
    // ⛔Mutation: a cut head let through as the reader's own RangeError →
    // an error no reader of a cel catches.
    for (var length = 0; length < head; length += 1) {
      expect(
        () => AnicelCelBlob(Uint8List.sublistView(whole, 0, length)),
        throwsFormatException,
        reason: 'cut at $length of $head',
      );
    }
    expect(AnicelCelBlob(whole).key, torn);
  });

  test('🚨a look at it says it is torn, and the file it is kept in — till '
      'its bytes read', () async {
    final whole = await openedWithOneTorn();

    expect(() => store.bakedSurfaceOrNone(torn), unreadAs(torn));
    expect(store.celsRefusedThisMoment, [torn]);
    // ⛔Mutation: its file asked why → 「busy」, and the person waits for it.
    expect(store.unreadNow(torn).why, CelReadMiss.torn);
    expect(await store.readAgain(torn), isFalse);
    expect(pixelsOf(store.bakedSurfaceOrNull(after)!), pixelsOf(ink(3)));

    lay(path, torn, whole);
    expect(await store.readAgain(torn), isTrue);
    expect(store.celsRefusedThisMoment, isEmpty);
    expect(pixelsOf(store.bakedSurfaceOrNull(torn)!), pixelsOf(ink(2)));
  });

  test('🚨and one torn past its head, wherever, reads as it was or is said '
      'torn — never an error no reader catches', () async {
    final whole = await openedWithOneTorn();
    final head = AnicelCelBlob.headerLengthOf(whole);
    final step = (whole.length - head) ~/ 60 + 1;
    final cels = (await service.open(filePath: path)).cels;
    var said = 0;
    for (var at = head; at < whole.length; at += step) {
      for (final bytes in [
        Uint8List.fromList(whole)..[at] ^= 0x55,
        Uint8List.fromList(whole)..fillRange(at, whole.length, 0),
      ]) {
        lay(path, torn, bytes);
        // One that never read it: what a look held is no read.
        store = BrushFrameStore()..restoreFromFile(cels);
        // ⛔Mutation: only its head read inside the door → the thaw's own
        // error, out of a paint.
        try {
          store.bakedSurfaceOrNone(torn);
        } on CelUnreadableNow catch (unread) {
          said += 1;
          expect(unread.why, CelReadMiss.torn);
          expect(store.celsRefusedThisMoment, [torn]);
          expect(await store.readAgain(torn), isFalse);
        }
      }
    }
    expect(said, greaterThan(60), reason: 'each whose rest is gone, at least');
    store = BrushFrameStore()..restoreFromFile(cels);
    expect(() => store.bakedSurfaceOrNull(torn), unreadAs(torn));
    // Copied onto a canvas of another size: decoded on the way.
    expect(
      () => store.copyCel(
        torn,
        moved,
        canvasSize: const CanvasSize(width: 64, height: 64),
      ),
      unreadAs(torn),
    );
  });

  test('a stream cut short anywhere, or a count in it torn, is one '
      'refusal', () {
    final stream = celStreamOf(torn, ink(2));
    for (var length = 0; length < stream.length; length += 97) {
      expect(
        () => decodeCelEntry(Uint8List.sublistView(stream, 0, length)),
        throwsFormatException,
        reason: 'cut at $length of ${stream.length}',
      );
    }
    expect(decodeCelEntry(stream).key, torn);
  });

  test('so does one shown by the engine alone, its bytes waiting in the '
      'file', () async {
    final whole = await openedWithOneTorn();
    lay(path, torn, whole);
    final engine = ShellsWithNoBytes();
    store = BrushFrameStore(shells: engine)
      ..restoreFromFile((await service.open(filePath: path)).cels);
    expect(store.bakedSurfaceOrNull(torn), isNotNull);
    store.letGoOfBytesTheEngineHolds();
    engine
      ..slots = false
      ..whole = false;
    lay(path, torn, Uint8List.fromList(whole)..fillRange(0, 64, 0xEE));

    final shell = store.bakedSnapshotForSave().hot[torn]!;
    expect(() => pixelsOf(shell), unreadAs(torn));

    expect(store.celsRefusedThisMoment, [torn]);
    expect(store.unreadNow(torn).why, CelReadMiss.torn);
  });

  test('🚨a whole write stops at it, named, and no file comes of it', () async {
    await openedWithOneTorn();

    await expectLater(save(elsewhere), unreadAs(torn));

    expect(File(elsewhere).existsSync(), isFalse);
  });

  for (final (:to, :rewriteWhole) in [
    (to: 'another file', rewriteWhole: false),
    (to: 'its own file', rewriteWhole: true),
  ]) {
    test('🚨saved without it to $to, the rest is there and the file opens; '
        'the torn one lies there as it was, and its cel follows it', () async {
      final whole = await openedWithOneTorn();
      final asItLay = Uint8List.fromList(bytesOf(path, torn));
      final filePath = rewriteWhole ? path : elsewhere;
      store.storeBakedSurface(before, ink(4));

      final lost = await save(
        filePath,
        goingWithout: true,
        rewriteWhole: rewriteWhole,
      );

      expect(lost, isEmpty);
      expect([for (final miss in leftOut) miss.cel], [torn]);
      // ⛔Mutation: its record told nothing → the open refuses the project.
      final again = await opened(filePath);
      expect(pixelsOf(again.bakedSurfaceOrNull(before)!), pixelsOf(ink(4)));
      expect(pixelsOf(again.bakedSurfaceOrNull(after)!), pixelsOf(ink(3)));
      expect(bytesOf(filePath, torn), asItLay);
      expect(() => again.bakedSurfaceOrNone(torn), unreadAs(torn));

      // ⛔Mutation: its cel left with the ref it had → what lies there now,
      // another cel's picture, shown as its own.
      expect(() => store.bakedSurfaceOrNone(torn), unreadAs(torn));
      lay(filePath, torn, whole);
      expect(pixelsOf(store.bakedSurfaceOrNull(torn)!), pixelsOf(ink(2)));
      // It is in the file: the next save has nothing to ask of it.
      expect(store.dirtyCelKeysSinceSave, isEmpty);
      leftOut.clear();
      store.storeBakedSurface(after, ink(5));
      await save(filePath);
      expect(
        pixelsOf((await opened(filePath)).bakedSurfaceOrNull(torn)!),
        pixelsOf(ink(2)),
      );
    });
  }

  test('🚨moved to another row, a save in place stops at it too — and made '
      'without it, carries it to its new name', () async {
    await openedWithOneTorn();
    final asItLay = Uint8List.fromList(bytesOf(path, torn));
    store
      ..rekeyFrames([(torn, moved)])
      ..storeBakedSurface(before, ink(4));

    await expectLater(save(path), unreadAs(moved));

    AnicelWrittenSpans? inPlace;
    // ⛔Mutation: left out with no entry of its own → the push-down has no
    // place to send its ref to, and the save throws.
    final lost = await save(
      path,
      goingWithout: true,
      onWrote: (wrote) => inPlace = wrote,
    );

    expect(inPlace, isNotNull, reason: '⛔premise: it saved in place');
    expect(lost, isEmpty);
    expect([for (final miss in leftOut) miss.cel], [moved]);
    expect(bytesOf(path, moved), asItLay);
    expect(store.dirtyCelKeysSinceSave, isEmpty);
    expect(() => store.bakedSurfaceOrNone(moved), unreadAs(moved));
    final again = await opened(path);
    expect(again.isCelFileBacked(moved), isTrue);
    expect(again.isCelFileBacked(torn), isFalse);
    expect(pixelsOf(again.bakedSurfaceOrNull(before)!), pixelsOf(ink(4)));
    expect(pixelsOf(again.bakedSurfaceOrNull(after)!), pixelsOf(ink(3)));
  });

  test('🚨a cel left out whose last saved picture is the torn one: the file '
      'keeps that as it lay', () async {
    await openedWithOneTorn();
    final asItLay = Uint8List.fromList(bytesOf(path, torn));
    store.storeBakedSurface(torn, aPictureKeptNowhere(ink(6)));

    // ⛔Mutation: read as a cel first → dropped from the new file, where the
    // window said the last saved one stays.
    await save(elsewhere, goingWithout: true);

    expect([for (final miss in leftOut) miss.why], [CelReadMiss.gone]);
    expect(bytesOf(elsewhere, torn), asItLay);
    final again = await opened(elsewhere);
    expect(pixelsOf(again.bakedSurfaceOrNull(after)!), pixelsOf(ink(3)));
    expect(store.dirtyCelKeysSinceSave, {torn});
  });

  test('⛔a copy torn in the run\'s room is left out, never written over what '
      'the file last held', () async {
    store = BrushFrameStore()
      ..storeBakedSurface(torn, ink(1))
      ..storeBakedSurface(after, ink(3));
    await save(path);
    store
      ..storeBakedSurface(torn, ink(2))
      ..storeBakedSurface(after, ink(4))
      ..hotCelByteBudget = 0
      ..coolToBudget();
    await store.drainCooling();
    final parked = store.bakedSnapshotForSave().cold[torn]!;
    final park = File(parked.filePath);
    park.writeAsBytesSync(
      Uint8List.fromList(park.readAsBytesSync())..fillRange(0, 64, 0xEE),
    );

    for (final to in [path, elsewhere]) {
      leftOut.clear();
      await save(to, goingWithout: true);

      expect([for (final miss in leftOut) miss.cel], [torn], reason: to);
      expect(leftOut.single.why, CelReadMiss.torn);
      expect(leftOut.single.keptIn, CelKeptIn.runsRoom);
      expect(
        pixelsOf((await opened(to)).bakedSurfaceOrNull(torn)!),
        pixelsOf(ink(1)),
        reason: to,
      );
      expect(store.dirtyCelKeysSinceSave, {torn});
    }
  });

  test('⛔one whose record tells nothing either is not carried: an open reads '
      'its head, and would refuse the whole project', () async {
    await openedWithOneTorn();
    final asItLay = Uint8List.fromList(bytesOf(path, torn));
    store.storeBakedSurface(torn, aPictureKeptNowhere(ink(6)));
    final untold = '${directory.path}/untold.anicel';
    writeAnicelArchiveFile(
      path: untold,
      entries: [(name: anicelCelEntryName(torn), bytes: asItLay)],
    );
    expect(entryOf(untold, torn).summary, isNull, reason: '⛔premise');

    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: elsewhere,
      onLeftOut: leftOut.add,
      lastSavedIn: untold,
    );

    final again = await opened(elsewhere);
    expect(again.isCelFileBacked(torn), isFalse);
    expect(pixelsOf(again.bakedSurfaceOrNull(after)!), pixelsOf(ink(3)));
  });

  // 🗣️a-torn-picture-in-the-project-file-stops-every-save-Q1 (유저
  // 2026-12-25): 「보여 주고 알린다」 — ↩️a byte changed past its head, 229
  // of 315 read all the same, and nothing said so.
  group('one whose bytes changed and still read as a picture', () {
    /// [whole] with one byte past its head changed, a picture still —
    /// another one.
    Uint8List changedOf(Uint8List whole) {
      final was = pixelsOf(AnicelCelBlob(whole).toSurface());
      final head = AnicelCelBlob.headerLengthOf(whole);
      for (var at = head; at < whole.length; at += 1) {
        final bytes = Uint8List.fromList(whole)..[at] ^= 0x55;
        try {
          final now = pixelsOf(AnicelCelBlob(bytes).toSurface());
          if (!listEquals(now, was)) {
            return bytes;
          }
        } on FormatException {
          continue;
        }
      }
      fail('⛔premise: no byte of it changes the picture');
    }

    late Uint8List changed;

    /// [openedWithOneTorn], the one changed in place of torn.
    Future<void> openedWithOneChanged() async {
      changed = changedOf(await openedWithOneTorn());
      lay(path, torn, changed);
      store = await opened(path);
    }

    Uint8List asItReads() => pixelsOf(AnicelCelBlob(changed).toSurface());

    test('🎯is shown as it reads, and told — it alone, once it is read', () async {
      await openedWithOneChanged();
      var told = 0;
      store.notAsSavedMoved.addListener(() => told += 1);
      expect(store.bakedSurfaceOrNull(after), isNotNull);
      expect((store.anyCelIsNotAsSaved, told), (false, 0));

      expect(pixelsOf(store.bakedSurfaceOrNull(torn)!), asItReads());

      expect(
        [for (final cel in [before, torn, after]) store.isNotAsSaved(cel)],
        [false, true, false],
      );
      expect(told, 1);
      expect(store.celsRefusedThisMoment, isEmpty, reason: 'it did read');
    });

    for (final (road, read) in <(String, Future<void> Function())>[
      ('a look', () async => store.bakedSurfaceOrNull(torn, read: CelRead.look)),
      ('a thaw ahead', () async => store.thawAhead(torn, canvasSize: canvas)),
      ('a look ahead', () async => store.lookAhead(torn, canvasSize: canvas)),
      ('a read again', () async => store.readAgain(torn)),
    ]) {
      test('$road tells it too', () async {
        await openedWithOneChanged();
        await read();
        expect(store.isNotAsSaved(torn), isTrue);
      });
    }

    test('🚨a save keeps it told in the file it writes, whole or in place — '
        'one nobody read, too', () async {
      await openedWithOneChanged();
      final counted = entryOf(path, torn).crc32;
      expect(counted, isNot(anicelCrc32(changed)), reason: '⛔premise');

      // ⛔Mutation: counted anew as it is written → a changed picture made
      // the saved one, and never told of again.
      expect(await save(elsewhere), isEmpty);
      expect(entryOf(elsewhere, torn).crc32, counted);
      expect(bytesOf(elsewhere, torn), changed);
      final again = await opened(elsewhere);
      expect(pixelsOf(again.bakedSurfaceOrNull(torn)!), asItReads());
      expect(again.isNotAsSaved(torn), isTrue);

      store
        ..rekeyFrames([(torn, moved)])
        ..storeBakedSurface(before, ink(4));
      AnicelWrittenSpans? inPlace;
      await save(elsewhere, onWrote: (wrote) => inPlace = wrote);
      expect(inPlace, isNotNull, reason: '⛔premise: it saved in place');
      final third = await opened(elsewhere);
      expect(pixelsOf(third.bakedSurfaceOrNull(moved)!), asItReads());
      expect(third.isNotAsSaved(moved), isTrue);
      third.bakedSurfaceOrNull(after);
      third.bakedSurfaceOrNull(before);
      expect(third.isNotAsSaved(after), isFalse);
      expect(third.isNotAsSaved(before), isFalse);
    });

    test('one torn, saved as it lay, says still what was saved', () async {
      await openedWithOneTorn();
      final counted = entryOf(path, torn).crc32;
      await save(elsewhere, goingWithout: true);
      expect(entryOf(elsewhere, torn).crc32, counted);
    });

    test('🚨and so does the last saved picture of a cel a save went '
        'without', () async {
      await openedWithOneChanged();
      final counted = entryOf(path, torn).crc32;
      store.storeBakedSurface(torn, aPictureKeptNowhere(ink(6)));

      await save(elsewhere, goingWithout: true);

      expect([for (final miss in leftOut) miss.cel], [torn]);
      expect(entryOf(elsewhere, torn).crc32, counted);
      expect(bytesOf(elsewhere, torn), changed);
    });

    test('drawn on, it is told still; settled, no more — and saved, it is '
        'what was saved', () async {
      await openedWithOneChanged();
      store.bakedSurfaceOrNull(torn);
      store.storeBakedSurface(torn, ink(6));
      expect(store.isNotAsSaved(torn), isTrue);

      var told = 0;
      store.notAsSavedMoved.addListener(() => told += 1);
      store.settleAsItIs(torn);
      expect((store.isNotAsSaved(torn), told), (false, 1));
      store.settleAsItIs(torn);
      expect(told, 1, reason: 'nothing moved');

      await save(elsewhere);
      final again = await opened(elsewhere);
      expect(pixelsOf(again.bakedSurfaceOrNull(torn)!), pixelsOf(ink(6)));
      expect(again.isNotAsSaved(torn), isFalse);
    });

    /// What a save of [store] made as it stands says of [cel], opened.
    Future<bool> toldOnceSaved(BrushFrameKey cel) async {
      await save(elsewhere);
      final again = await opened(elsewhere);
      expect(again.bakedSurfaceOrNull(cel), isNotNull);
      return again.isNotAsSaved(cel);
    }

    for (final (what, make) in <(String, Future<void> Function())>[
      ('a copy of it, in hand', () async => store.copyCel(torn, moved)),
      (
        'a copy of it laid on another canvas',
        () async => store.copyCel(
          torn,
          moved,
          canvasSize: const CanvasSize(width: 64, height: 64),
        ),
      ),
      (
        'a copy of it parked in the run\'s room',
        () async {
          store
            ..copyCel(torn, moved)
            // The cel used last is not parked.
            ..storeBakedSurface(before, ink(4))
            ..hotCelByteBudget = 0
            ..coolToBudget();
          await store.drainCooling();
          expect(store.isCelCold(moved), isTrue, reason: '⛔premise');
        },
      ),
      (
        'a copy of it being parked as the save takes it',
        () async {
          store
            ..copyCel(torn, moved)
            ..parkBehind();
          expect(store.isBeingParked(moved), isTrue, reason: '⛔premise');
        },
      ),
      (
        'a copy of it from another project',
        () async {
          final there = store;
          store = await opened(path);
          store.storeCopiedPicture(
            moved,
            there.pictureForACopy(torn)!,
            source: null,
          );
        },
      ),
    ]) {
      test('🚨$what is told of in the file a save writes', () async {
        await openedWithOneChanged();
        store.bakedSurfaceOrNull(torn);
        await make();
        expect(store.isNotAsSaved(moved), isTrue);
        // ⛔Mutation: its bytes counted as they are written → the copy says
        // it is what was saved, and is told of nowhere once it is opened.
        expect(await toldOnceSaved(moved), isTrue);
      });
    }

    test('🚨drawn on and saved, the file goes on telling of it', () async {
      await openedWithOneChanged();
      store
        ..bakedSurfaceOrNull(torn)
        ..storeBakedSurface(torn, ink(6));
      expect(await toldOnceSaved(torn), isTrue);
    });

    test('a copy of one that is as saved is told of nowhere', () async {
      await openedWithOneChanged();
      store
        ..bakedSurfaceOrNull(torn)
        ..storeCopiedPicture(moved, store.pictureForACopy(after)!, source: torn);
      expect(store.isNotAsSaved(moved), isFalse);
      expect(await toldOnceSaved(moved), isFalse);
    });

    test('nobody having read it, a copy laid on a canvas of another size '
        'is told as it is made', () async {
      await openedWithOneChanged();
      store.copyCel(
        torn,
        moved,
        canvasSize: const CanvasSize(width: 64, height: 64),
      );
      expect(store.isNotAsSaved(moved), isTrue);
    });

    test('a file moved whole tells it where it lies now', () async {
      await openedWithOneChanged();
      File(path).copySync(elsewhere);
      store.repointFileRefs(path, elsewhere);
      expect(pixelsOf(store.bakedSurfaceOrNull(torn)!), asItReads());
      expect(store.isNotAsSaved(torn), isTrue);
    });

    test('a picture of the run, read back out of its room, is told of '
        'nothing', () async {
      store = BrushFrameStore()
        ..storeBakedSurface(torn, ink(2))
        ..storeBakedSurface(after, ink(3))
        ..hotCelByteBudget = 0
        ..coolToBudget();
      await store.drainCooling();
      expect(store.isCelCold(torn), isTrue, reason: '⛔premise');
      expect(pixelsOf(store.bakedSurfaceOrNull(torn)!), pixelsOf(ink(2)));
      expect(store.isNotAsSaved(torn), isFalse);
    });

    test('it goes with the picture: to where it is moved, and to a copy — '
        'and what lands on it is itself', () async {
      await openedWithOneChanged();
      store
        ..bakedSurfaceOrNull(torn)
        ..rekeyFrames([(torn, moved)]);
      expect((store.isNotAsSaved(torn), store.isNotAsSaved(moved)), (
        false,
        true,
      ));

      store.copyCel(moved, torn);
      expect(store.isNotAsSaved(torn), isTrue, reason: 'a copy of it, hot');
      store.copyCel(after, torn);
      expect(store.isNotAsSaved(torn), isFalse, reason: 'another, hot or kept');
      store.rekeyFrames([(after, moved)]);
      expect(store.isNotAsSaved(moved), isFalse);
    });

    test('a store laid in anew tells nothing of the one before', () async {
      await openedWithOneChanged();
      store.bakedSurfaceOrNull(torn);
      expect(store.anyCelIsNotAsSaved, isTrue, reason: '⛔premise');
      store.restoreFromFile((await service.open(filePath: path)).cels);
      expect(store.anyCelIsNotAsSaved, isFalse);
    });
  });
}
