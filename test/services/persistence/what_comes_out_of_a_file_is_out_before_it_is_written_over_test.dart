import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/core/worker_count.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/coordinated_project_swap.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:anicel/src/services/persistence/worker_file_reads.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/moved_as_the_platform_moves_it.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/shells_with_no_bytes.dart';
import '../../helpers/workers_that_sit.dart';

/// 🚨Card the-app-halts-for-two-seconds-just-after-the-pen-is-down (유저
/// 2026-12-24): an edit of a cel the project file keeps leaves the bytes its
/// other tiles wait in to a worker (`BrushFrameStore._heldReadBehind`), and
/// no ref names their stretch from then on. So whoever writes over that
/// file, or puts another in its place, waits till they are out of it
/// (`BrushFrameStore.comingOutOf`; 저장 2026-12-25 on the places).
///
/// Here the file answers when a test lets it
/// (`BrushFrameStore.debugComesOutAfter`), and the engine holds no slot of
/// the tiles by the end: what they read is what was brought out.
void main() {
  const side = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * side, height: 2 * side);
  const service = AnicelFileService();
  final origin = TileCoord(x: 0, y: 0);

  late Directory directory;
  late ShellsWithNoBytes engine;
  late BrushFrameStore store;
  late Completer<void> theFileAnswers;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-coming-out');
    engine = ShellsWithNoBytes();
    store = BrushFrameStore(shells: engine);
    theFileAnswers = Completer();
    deleteAfterSessionEnds(directory);
    addTearDown(() => BrushFrameStore.debugComesOutAfter = null);
  });

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  BitmapSurface inked(int seed) {
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < pixels.length; i += 1) {
      pixels[i] = (i * seed * 31 + seed) & 0xFF;
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: side,
      tiles: {origin: BitmapTile(size: side, pixels: pixels)},
    );
  }

  Uint8List pixelsOf(int seed) => inked(seed).tiles[origin]!.pixels;

  /// The one tile of [frame]'s cel, used as the shell a look left of it: no
  /// byte of it here.
  Future<BitmapTile> aTileTaken(String frame) async {
    final looked = (await store.lookAhead(
      key(frame),
      canvasSize: canvasSize,
    ))!;
    store.keepShellOf(
      key(frame),
      looked,
      canvasSize: canvasSize,
      revision: store.sourceRevisionOf(key(frame)),
    );
    final tile = store.bakedSurfaceOrNull(key(frame))!.tiles[origin]!;
    expect(tile.hasItsBytesHere, isFalse, reason: '⛔premise');
    return tile;
  }

  /// [frame]'s cel drawn on, the file its bytes are in answering only once
  /// [theFileAnswers].
  void drawnOnWhileTheFileIsSlow(String frame) {
    BrushFrameStore.debugComesOutAfter = theFileAnswers.future;
    store.storeBakedSurface(key(frame), inked(51));
    BrushFrameStore.debugComesOutAfter = null;
  }

  /// Whether [what] came in the time given it, where nothing it waits for
  /// has.
  Future<bool> comesMeanwhile(bool Function() what) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return what();
  }

  Future<void> reads(BitmapTile tile, int seed) async {
    await store.drainTiering();
    engine.slots = false;
    expect(tile.hasItsBytesHere, isFalse, reason: 'read from the room');
    expect(tile.pixels, pixelsOf(seed));
  }

  final project = showingCels(createDefaultProject(), [
    for (var i = 0; i < 6; i += 1) key('f$i'),
  ]);

  /// Six cels in a file with a hole in front of the last five, opened: a
  /// save past the garbage ratio, which moves every one of the five.
  Future<String> openedOverAHole() async {
    final path = '${directory.path}/project.anicel';
    final first = BrushFrameStore()..storeBakedSurface(key('f0'), inked(1));
    Future<void> save() => service.save(
      project: project,
      brushFrameStore: first,
      filePath: path,
    );
    await save();
    appendAnicelEntries(
      path: path,
      newEntries: {'junk.bin': Uint8List(64 * 1024)},
    );
    for (var i = 1; i < 6; i += 1) {
      first.storeBakedSurface(key('f$i'), inked(i + 1));
    }
    await save();
    store.restoreFromFile((await service.open(filePath: path)).cels);
    return path;
  }

  group('a save', () {
    test('🚨of a session writes the project as it is once that is out: what '
        'was changed while it waited is in the file with its pictures',
        () async {
      final path = await openedOverAHole();
      final tile = await aTileTaken('f1');
      drawnOnWhileTheFileIsSlow('f1');
      final session = EditorSessionManager(initialProject: project);
      addTearDown(session.dispose);
      var over = false;

      final saving = session.projectDoor
          .saveProjectToFile(path, asked: SaveAsked.byAPerson)
          .whenComplete(() => over = true);

      expect(await comesMeanwhile(() => over), isFalse);
      session.cutVerbs.createCut();
      theFileAnswers.complete();
      await saving;
      await reads(tile, 2);

      final written = (await service.open(filePath: path)).project;
      expect(
        written.tracks.first.cuts,
        hasLength(project.tracks.first.cuts.length + 1),
      );
    });

    test('🚨begins once what an edit left on its way out of the file is out — '
        'what it writes goes where the old copies lie, and asks nobody',
        () async {
      final path = await openedOverAHole();
      final tile = await aTileTaken('f1');
      drawnOnWhileTheFileIsSlow('f1');
      final wrote = <SaveStretch>[];

      final saving = service.save(
        project: project,
        brushFrameStore: store,
        filePath: path,
        onStretch: wrote.add,
      );

      expect(await comesMeanwhile(() => wrote.isNotEmpty), isFalse);
      // Another, while it waits for the first.
      final next = await aTileTaken('f2');
      final late = Completer<void>();
      BrushFrameStore.debugComesOutAfter = late.future;
      store.storeBakedSurface(key('f2'), inked(52));
      theFileAnswers.complete();
      expect(await comesMeanwhile(() => wrote.isNotEmpty), isFalse);
      late.complete();
      await saving;

      await reads(tile, 2);
      expect(next.pixels, pixelsOf(3));
    });

    test('🚨moves no cel over what an edit left where it lay while the save '
        'ran', () async {
      final path = await openedOverAHole();
      final tile = await aTileTaken('f5');
      store.storeBakedSurface(key('f0'), inked(50));
      var saved = false;

      final saving = service
          .save(
            project: project,
            brushFrameStore: store,
            filePath: path,
            onStretch: (stretch) {
              if (stretch == SaveStretch.compacting) {
                drawnOnWhileTheFileIsSlow('f5');
              }
            },
          )
          .then((_) => saved = true);

      expect(
        await pollUntil(() => !store.isCelFileBacked(key('f5'))),
        isTrue,
        reason: '⛔premise: drawn on as the push-down begins',
      );
      expect(await comesMeanwhile(() => saved), isFalse);
      theFileAnswers.complete();
      await saving;

      await reads(tile, 6);
    });

    // Its writer waits in a seat the read behind it may need (card
    // opening-a-clip-stalls-the-ui-at-its-two-ends).
    test('🚨leaves its writer\'s seat to the worker that brings it out, where '
        'every other is taken', () async {
      final path = await openedOverAHole();
      await aTileTaken('f5');
      store.storeBakedSurface(key('f0'), inked(50));
      final others = WorkersThatSit(workerSeats - 1);
      addTearDown(others.free);
      final sitting = [
        for (var i = 0; i < others.count; i += 1)
          onAnIsolateOfItsOwn(others.job(i)),
      ];
      expect(await pollUntil(() => others.sat == others.count), isTrue);

      await patiently(
        service.save(
          project: project,
          brushFrameStore: store,
          filePath: path,
          onStretch: (stretch) {
            if (stretch == SaveStretch.compacting) {
              drawnOnWhileTheFileIsSlow('f5');
              unawaited(
                onAnIsolateOfItsOwn(() => null).then(theFileAnswers.complete),
              );
            }
          },
        ),
      );
      others.letGo();

      expect(theFileAnswers.isCompleted, isTrue, reason: '⛔premise');
      expect(
        await Future.wait(sitting),
        everyElement(isTrue),
        reason: 'saved with every other seat still taken',
      );
    });
  });

  group('another file in its place', () {
    late String path;
    late File temp;
    late BitmapTile tile;

    setUp(() async {
      path = keepInAFile(store, {key('f'): inked(4)})[key('f')]!.filePath;
      temp = File('$path.new')
        ..writeAsBytesSync(Uint8List(File(path).lengthSync()));
      tile = await aTileTaken('f');
    });

    test('🚨comes once what is on its way out of it is out', () async {
      drawnOnWhileTheFileIsSlow('f');

      final replaced = AnicelFileService.replaceWithRetry(temp, path);

      expect(await comesMeanwhile(() => !temp.existsSync()), isFalse);
      theFileAnswers.complete();
      await replaced;
      expect(temp.existsSync(), isFalse);
      await reads(tile, 4);
    });

    test('🚨and what an edit leaves while the readers of it end is waited '
        'for too', () async {
      debugWorkersRunHere = false;
      addTearDown(() => debugWorkersRunHere = true);
      final reading = WorkerFileReads.read(path, 0, 8);
      final replaced = AnicelFileService.replaceWithRetry(temp, path);
      drawnOnWhileTheFileIsSlow('f');
      (await reading).giveBack();

      expect(await comesMeanwhile(() => !temp.existsSync()), isFalse);
      theFileAnswers.complete();
      await replaced;
      expect(temp.existsSync(), isFalse);
      await reads(tile, 4);
    });

    test('🚨cut short under it: what waits in it is read where the engine '
        'holds it', () async {
      OpenProjectFile.instance.hold(path);
      drawnOnWhileTheFileIsSlow('f');
      File(path).writeAsBytesSync(Uint8List(8));

      expect(tile.pixels, pixelsOf(4), reason: 'asked for before it is out');
      theFileAnswers.complete();
      await store.drainTiering();
      expect(tile.pixels, pixelsOf(4));
    });

    test('🚨cut short within it, and no slot of it on the engine: refused, '
        'not read short', () async {
      OpenProjectFile.instance.hold(path);
      drawnOnWhileTheFileIsSlow('f');
      File(path).writeAsBytesSync(File(path).readAsBytesSync().sublist(0, 64));
      engine.slots = false;

      expect(() => tile.pixels, throwsA(isA<CelUnreadableNow>()));
      theFileAnswers.complete();
      await store.drainTiering();
    });

    test('🚨put there by somebody else, is not read for it: the file is the '
        'one the session held, whatever has its name — and its project '
        'closed meanwhile', () async {
      final away = File(path).renameSync('$path.away').path;
      OpenProjectFile.instance.debugHoldAs(away, path);
      // Another cel's bytes, of its very size.
      final other = keepInAFile(
        BrushFrameStore(shells: ShellsWithNoBytes()),
        {key('f'): inked(7)},
      )[key('f')]!;
      File(other.filePath).copySync(path);

      drawnOnWhileTheFileIsSlow('f');
      OpenProjectFile.instance.releaseFor(path);
      engine.slots = false;
      expect(tile.pixels, pixelsOf(4), reason: 'asked for before it is out');
      theFileAnswers.complete();

      await reads(tile, 4);
      // Held no more once it is out: Windows deletes no file that is.
      File(away).deleteSync();
    });
  });

  group('a swap the platform makes', () {
    late String from;
    late String to;
    late void Function() asItIsAsked;
    var asked = false;

    setUp(() {
      asked = false;
      asItIsAsked = () {};
      final refs = keepInAFile(store, {key('f'): inked(4), key('g'): inked(5)});
      from = refs[key('f')]!.filePath;
      to = refs[key('g')]!.filePath;
      FolderPicker.debugCoordinatedReplacer = ({
        required sourcePath,
        required destinationPath,
      }) async {
        asked = true;
        asItIsAsked();
        movedAsThePlatformMovesIt(sourcePath, destinationPath);
        return true;
      };
    });

    Future<void> swap() =>
        replaceProjectFileCoordinated(from: from, to: to, stores: [store]);

    for (final (frame, seed, file) in [
      ('f', 4, 'the archive that goes there'),
      ('g', 5, 'the file it goes over'),
    ]) {
      test('🚨is asked for once what is on its way out of $file is out',
          () async {
        final tile = await aTileTaken(frame);
        drawnOnWhileTheFileIsSlow(frame);

        final swapped = swap();

        expect(await comesMeanwhile(() => asked), isFalse);
        theFileAnswers.complete();
        await swapped;
        expect(asked, isTrue);
        await reads(tile, seed);
      });
    }

    test('🚨moves the archive from under its name while it is held: what an '
        'edit leaves in it meanwhile is read all the same', () async {
      final tile = await aTileTaken('f');
      final held = <String, bool>{};
      asItIsAsked = () {
        held.addAll({
          for (final path in [from, to])
            path: OpenProjectFile.instance.isHolding(path),
        });
        drawnOnWhileTheFileIsSlow('f');
      };

      await swap();

      expect(held, {from: true, to: false});
      expect(OpenProjectFile.instance.isHolding(from), isFalse);
      expect(OpenProjectFile.instance.isHolding(to), isTrue);
      theFileAnswers.complete();
      await reads(tile, 4);
    });
  });

  test('🚨a file is held once for all that is on its way out of it: a project '
      'closed leaves hundreds of cels at once, and a phone lets an app hold '
      '256 files', () async {
    final path = await openedOverAHole();
    final tiles = [for (var i = 0; i < 6; i += 1) await aTileTaken('f$i')];
    final held = OpenProjectFile.debugHeldAgain;

    for (var i = 0; i < 6; i += 1) {
      drawnOnWhileTheFileIsSlow('f$i');
    }

    expect(OpenProjectFile.debugHeldAgain, held + 1);
    expect(BrushFrameStore.comingOutOf(path), isNotNull);
    theFileAnswers.complete();
    for (final (i, tile) in tiles.indexed) {
      await reads(tile, i + 1);
    }
  });

  test('a stray a cel\'s bytes are on their way out of is the next sweep\'s',
      () async {
    final project = '${directory.path.replaceAll('\\', '/')}/scene.anicel';
    final kept = keepInAFile(store, {key('f'): inked(4)})[key('f')]!;
    final stray = File(kept.filePath).copySync('$project.tmp-1');
    store.restoreFromFile({key('f'): kept.movedTo(filePath: stray.path)});
    final tile = await aTileTaken('f');
    drawnOnWhileTheFileIsSlow('f');

    await AnicelFileService.sweepStaleSaveTemps(project);
    expect(stray.existsSync(), isTrue);

    theFileAnswers.complete();
    await reads(tile, 4);
    OpenProjectFile.instance.releaseAll();
    await AnicelFileService.sweepStaleSaveTemps(project);
    expect(stray.existsSync(), isFalse);
  });
}
