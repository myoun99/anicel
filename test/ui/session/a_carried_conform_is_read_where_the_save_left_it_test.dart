import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart' show normalizedMediaPath;
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/audio/audio_conform_pipeline.dart';
import 'package:anicel/src/services/audio/audio_conform_runner.dart'
    show runConformHere;
import 'package:anicel/src/services/audio/conform_pcm_codec.dart'
    show encodeConform;
import 'package:anicel/src/services/audio/conform_pcm_stream.dart';
import 'package:anicel/src/services/audio/conform_wav_export.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart'
    show AnicelRelocation;
import 'package:anicel/src/services/persistence/anicel_project_archive.dart'
    show anicelConformEntryNames;
import 'package:anicel/src/services/persistence/conforms_in_the_file.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart'
    show FolderPicker;
import 'package:anicel/src/services/persistence/media_blob_codec.dart'
    show mediaFramedOrPlainPaths;
import 'package:anicel/src/services/persistence/media_staging_store.dart';
import 'package:anicel/src/services/persistence/worker_file_reads.dart';
import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_audio_mix.dart';
import 'package:anicel/src/ui/playback/audio_playback_schedule.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;

import '../../helpers/carried_media_fixture.dart' show tearTheTail;
import '../../helpers/foreign_wav.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/temp_dir.dart';

/// 🚨★★★**A CONFORM READ OUT OF THE PROJECT FILE FOLLOWS ITS BYTES**
/// ([ConformsInTheFile]; card a-carried-sounds-conform-is-read-where-it-lay-
/// before-a-save-packed-the-file). A long carried sound is read where the
/// file holds its conform for as long as the project is open, and a save
/// moves it. 🔬Before (2026-12-27): 0 of 4,096 samples came after a save
/// that packed the file or wrote it whole, and the sound played, and was
/// exported, as silence.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Low, so that a sound past the streaming threshold is small.
  const rate = 8000;
  const long = conformStreamingThresholdSeconds + 10;

  late Directory directory;
  late String file;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-conform-moves');
    file = normalizedMediaPath('${directory.path}/project.anicel');
  });

  tearDown(() => deleteTempQuietly(directory));

  /// [seconds] of noise in a 24-bit WAV — never its own conform, and its
  /// conform does not compress, but where the noise is [faint].
  String sound(String name, {required int seconds, bool faint = false}) {
    final random = math.Random(name.length);
    final data = Uint8List(seconds * rate * 3);
    for (var i = 0; i < seconds * rate; i += 1) {
      final sample = random.nextInt(faint ? 1 << 6 : 1 << 16);
      data[i * 3 + 1] = sample & 0xFF;
      data[i * 3 + 2] = sample >> 8;
    }
    final path = normalizedMediaPath('${directory.path}/$name');
    File(path).writeAsBytesSync(
      foreignWav([
        ('fmt ', fmtChunk(channels: 1, bits: 24, rate: rate)),
        ('data', data),
      ]),
    );
    return path;
  }

  Int16List windowOf(EditorSessionManager session, String path) =>
      Int16List.fromList(
        session.audioConformStore
            .streamReaderFor(path)!
            .readInt16Window(rate * 60, 4096)
            .samples,
      );

  MediaArchiveBytes? inTheFile(EditorSessionManager session, String path) =>
      MediaArchiveBytes.within(
        session.audioConformStore.resultFor(path)?.conformBytes,
      );

  Future<void> save(EditorSessionManager session, [String? to]) =>
      session.projectDoor.saveProjectToFile(
        to ?? file,
        asked: SaveAsked.byAPerson,
      );

  /// A project carrying a very long sound and a long one behind it, opened
  /// on a run that has made nothing of them yet — and what the second one
  /// [played] when it was saved, [faint] where it is to be stored pressed.
  Future<
    ({EditorSessionManager session, String first, String kept, Int16List played})
  >
  opened({bool faint = false}) async {
    EditorSessionManager sessionIn(String room, project) =>
        EditorSessionManager(
          initialProject: project,
          mediaStagingStore: MediaStagingStore(
            directoryPath: '${directory.path}/$room',
          ),
        );
    final first = sound('dropped.wav', seconds: 400);
    final kept = sound('kept.wav', seconds: long, faint: faint);
    final before = sessionIn(
      'before',
      createDefaultProject().copyWith(audioSampleRate: rate),
    );
    await before.mediaPool.importMediaFiles([
      first,
      kept,
    ], copyIntoProject: true);
    for (final path in [first, kept]) {
      await before.audioConformStore.ensureFor(path);
    }
    final played = windowOf(before, kept);
    await save(before);
    // As on another run: what this one made of its sounds is gone.
    for (final path in [first, kept]) {
      final base = before.projectFile.conformPathFor(path)!;
      for (final made in mediaFramedOrPlainPaths(base)) {
        if (File(made).existsSync()) {
          File(made).deleteSync();
        }
      }
    }
    before.dispose();

    final session = await openedSession(
      file,
      make: (project) {
        late final EditorSessionManager opened;
        return opened = EditorSessionManager(
          initialProject: project,
          mediaStagingStore: MediaStagingStore(
            directoryPath: '${directory.path}/after',
          ),
          audioConformStore: _Told(() => opened),
        );
      },
    );
    addTearDown(session.dispose);
    await session.audioConformStore.ensureFor(kept);
    expect(
      inTheFile(session, kept)?.archivePath,
      file,
      reason: 'it is read out of the project file, not made again',
    );
    expect(
      inTheFile(session, kept)?.storedIsFramed,
      faint,
      reason: '⛔premise',
    );
    expect(windowOf(session, kept), played, reason: '⛔premise');
    return (session: session, first: first, kept: kept, played: played);
  }

  for (final (whole, faint) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    test('🎯a long carried sound${faint ? ', its conform pressed,' : ''} '
        'reads as it did after a save that '
        '${whole ? 'wrote the file whole' : 'packed the file'}', () async {
      final (:session, :first, :kept, :played) = await opened(faint: faint);
      final lay = inTheFile(session, kept)!.dataOffset;
      session.mediaPool.removeMediaAsset(first);
      if (whole) {
        tearTheTail(file);
      }

      await save(session);

      expect(
        inTheFile(session, kept)?.dataOffset,
        lessThan(lay),
        reason: '⛔premise: the save moved it — and it is read in the file '
            'still, not made again',
      );
      expect(windowOf(session, kept), played);
    });
  }

  // A cel's refs are told so (`BrushFrameStore.relocateFileRefs`): the bytes
  // have gone, and where they lay is written over next.
  test('🚨it is told as its bytes go, before the save lands: what is read '
      'meanwhile is the sound', () async {
    final (:session, :first, :kept, :played) = await opened();
    final heard = <(String, Int16List)>[];
    (session.audioConformStore as _Told).onTold = (what) =>
        heard.add((what, windowOf(session, kept)));
    session.mediaPool.removeMediaAsset(first);

    await save(session);

    expect(heard.first.$1, 'moved');
    expect(heard.last.$1, 'landed');
    for (final (what, window) in heard) {
      expect(window, played, reason: what);
    }
  });

  test('…and where the platform puts the file written in its place', () async {
    final (:session, :first, :kept, :played) = await opened();
    session.mediaPool.removeMediaAsset(first);
    tearTheTail(file);
    FolderPicker.debugOperatingSystem = 'macos';
    addTearDown(() => FolderPicker.debugOperatingSystem = null);

    await save(session);

    expect(inTheFile(session, kept)?.archivePath, file);
    expect(windowOf(session, kept), played);
  });

  test('…and after a Save As, out of the file the project is in now', () async {
    final (:session, first: _, :kept, :played) = await opened();
    final elsewhere = normalizedMediaPath('${directory.path}/as.anicel');

    await save(session, elsewhere);
    File(file).deleteSync();

    expect(inTheFile(session, kept)?.archivePath, elsewhere);
    expect(windowOf(session, kept), played);
  });

  test('🚨a job that reads it out of the project file is a read of that file '
      'to a save that puts another in its place', () async {
    final (:session, first: _, :kept, played: _) = await opened();
    final inside = session.audioConformStore.streamReaderFor(kept)!;
    final apart = '${directory.path}/apart.conform';
    File(apart).writeAsBytesSync(
      encodeConform(samples: Float32List(8), channels: 1, sampleRate: rate),
    );
    final outside = ConformPcmStreamReader.open(apart)!;

    int reads() => WorkerFileReads.inFlight;
    expect(await onAWorkerReading([outside.source, inside.source], reads), 1);
    expect(await onAWorkerReading([outside.source], reads), 0);
  });

  test('a sound a save took out of the file is let go of, and made again '
      'once an undo brings it back', () async {
    final (:session, first: _, :kept, :played) = await opened();
    session.mediaPool.removeMediaAsset(kept);
    await save(session);

    session.historyManager.undo();

    await session.audioConformStore.ensureFor(kept);
    expect(inTheFile(session, kept), isNull);
    expect(windowOf(session, kept), played);
  });

  test('🎯an exported mix a save ran under is the mix with no save', () async {
    final (:session, :first, :kept, played: _) = await opened();
    final store = session.audioConformStore;
    Future<Uint8List> mixed(
      String name, {
      Future<void> Function()? onceBound,
    }) async {
      final path = '${directory.path}/$name.wav';
      final streams = exportStreamsOf(store);
      expect(
        await writeExportAudioMixWav(
          schedule: [
            ScheduledAudioClip(
              filePath: kept,
              startFrame: 0,
              endFrameExclusive: long * 10,
            ),
          ],
          rate: const ProjectFrameRate.integer(10),
          totalFrames: long * 10,
          sampleRate: rate,
          resolveSource: exportSourcesOf(store),
          resolveStreamReader: (source) async {
            final stream = await streams(source);
            final then = onceBound;
            onceBound = null;
            await then?.call();
            return stream;
          },
          outputPath: path,
          device: () => null,
        ),
        isTrue,
      );
      return File(path).readAsBytesSync();
    }

    final still = await mixed('still');
    session.mediaPool.removeMediaAsset(first);

    // The mix is bound to where the sound lies, and only then the save runs.
    final under = await mixed('under', onceBound: () => save(session));

    expect(under.length, still.length);
    expect(under, still);
  });

  for (final whole in [false, true]) {
    test('🎯a sound handed over as a WAV is the sound, though a save '
        '${whole ? 'wrote the file whole' : 'packed the file'} as it was '
        'copied', () async {
      final (:session, :first, :kept, played: _) = await opened();
      Future<Uint8List> handed(
        String name, {
        Future<void> Function()? onceAsked,
      }) async {
        final path = '${directory.path}/$name.wav';
        expect(
          await writeConformAsWav(
            conformNow: () async {
              final now = await session.mediaPool.conformBytesForExport(kept);
              final then = onceAsked;
              onceAsked = null;
              await then?.call();
              return now;
            },
            destinationPath: path,
          ),
          isTrue,
        );
        return File(path).readAsBytesSync();
      }

      final reads = <int>{};
      AppFile.debugWaitsHere = (_) => reads.add(WorkerFileReads.inFlight);
      addTearDown(() => AppFile.debugWaitsHere = null);
      final still = await handed('still');
      AppFile.debugWaitsHere = null;
      expect(
        reads,
        {1},
        reason: 'a read of the project file, to a save that puts another in '
            'its place',
      );
      session.mediaPool.removeMediaAsset(first);
      if (whole) {
        tearTheTail(file);
      }

      final under = await handed('under', onceAsked: () => save(session));

      expect(under.length, still.length);
      expect(under, still);
    });
  }

  group('the store', () {
    const at = MediaArchiveBytes(
      archivePath: 'C:/work/p.anicel',
      dataOffset: 900,
      length: 400,
      entryCrc32: 7,
    );
    bool everyFile(String path) => true;

    ({AudioConformStore store, List<Completer<void>> runs, List<int> asked})
    storeOf(MediaByteSource source, {MediaByteSource? conform}) {
      final runs = <Completer<void>>[];
      final asked = <int>[];
      final store = AudioConformStore(
        resolveConformPath: (_) => null,
        resolveBytes: (_) async =>
            (carry: null, source: source, conform: conform),
        runner: (request) async {
          asked.add(WorkerFileReads.inFlight);
          final run = Completer<void>();
          runs.add(run);
          await run.future;
          return ConformResult(
            outcome: ConformOutcome.built,
            conformBytes: request.carriedConform,
            sampleRate: 48000,
            channels: 1,
            frames: runs.length,
          );
        },
        log: (_) {},
      );
      addTearDown(store.dispose);
      return (store: store, runs: runs, asked: asked);
    }

    test('🚨a conform on its way out of the file as a save moves its bytes '
        'is asked for again', () async {
      final (:store, :runs, asked: _) = storeOf(at, conform: at);
      store.resultFor('a');
      await pumpEventQueue();
      expect(runs, hasLength(1), reason: '⛔premise');

      store.relocate(everyFile, {900: (dataOffset: 100, length: 400)});
      runs.single.complete();
      await pumpEventQueue();

      expect(runs, hasLength(2));
      expect(store.resultFor('a'), isNull, reason: 'on its way still');
      runs.last.complete();
      await pumpEventQueue();
      expect(store.resultFor('a')?.frames, 2);
    });

    test('one made of a file of its own is not — nor for a save that moved '
        'nothing', () async {
      final outside = storeOf(const MediaFileBytes('C:/work/a.wav'));
      final inside = storeOf(at);
      for (final (:store, :runs, asked: _) in [outside, inside]) {
        store.resultFor('a');
        await pumpEventQueue();
        store.relocate(everyFile, const {});
        if (identical(store, outside.store)) {
          store.relocate(everyFile, {900: (dataOffset: 100, length: 400)});
        }
        runs.single.complete();
        await pumpEventQueue();
        expect(runs, hasLength(1));
        expect(store.resultFor('a')?.frames, 1);
      }
    });

    test('🚨a conform read out of the project file is a read of it to a save '
        'that puts another in its place', () async {
      final inside = storeOf(at)..store.resultFor('a');
      final outside = storeOf(const MediaFileBytes('C:/work/a.wav'))
        ..store.resultFor('a');
      await pumpEventQueue();

      expect(inside.asked, [1]);
      expect(outside.asked, [1], reason: 'the other one\'s alone');
      inside.runs.single.complete();
      await pumpEventQueue();
      expect(WorkerFileReads.inFlight, 0);
      outside.runs.single.complete();
      await pumpEventQueue();
    });

    test('🚨a file saved with another conform under its name: the one it was '
        'is let go of', () async {
      final (:store, :runs, asked: _) = storeOf(at, conform: at);
      store.resultFor('a');
      await pumpEventQueue();
      runs.single.complete();
      await pumpEventQueue();
      final name = anicelConformEntryNames(
        'a',
        sampleRate: 48000,
        speedNumerator: 1,
        speedDenominator: 1,
      ).last;
      MediaArchiveBytes saved({int length = 400, int crc = 7}) =>
          MediaArchiveBytes(
            archivePath: at.archivePath,
            dataOffset: 100,
            length: length,
            entryCrc32: crc,
          );

      store.adoptSavedFile({name: saved()});
      expect(store.resultFor('a')?.conformBytes, saved());
      for (final other in [saved(length: 300), saved(crc: 8)]) {
        store.adoptSavedFile({name: other});
        expect(store.resultFor('a'), isNull, reason: '$other');
        await pumpEventQueue();
        runs.last.complete();
        await pumpEventQueue();
        expect(store.resultFor('a')?.conformBytes, at, reason: '⛔premise');
        store.adoptSavedFile({name: saved()});
      }
    });

    test('moved, a conform is read by a reader of its own — and one in '
        'another file, or at another place, stays as it was', () async {
      final (:store, :runs, asked: _) = storeOf(at, conform: at);
      store.resultFor('a');
      await pumpEventQueue();
      runs.single.complete();
      await pumpEventQueue();
      final held = store.resultFor('a');
      const moved = {900: (dataOffset: 100, length: 400)};

      store
        ..relocate((path) => false, moved)
        ..relocate(everyFile, {800: (dataOffset: 100, length: 400)})
        ..repoint('C:/work/other.anicel', 'C:/work/q.anicel');
      expect(store.resultFor('a'), same(held));

      store.relocate(everyFile, moved);
      expect(store.resultFor('a')?.conformBytes, at.movedTo(dataOffset: 100));
      store.repoint(at.archivePath, 'C:/work/q.anicel');
      expect(
        store.resultFor('a')?.conformBytes,
        at.movedTo(archivePath: 'C:/work/q.anicel', dataOffset: 100),
      );
    });
  });
}

/// The session's own store, saying what it was told of the project file once
/// it has done it.
class _Told extends AudioConformStore {
  _Told(EditorSessionManager Function() session)
    : super(
        resolveConformPath: (path) => session().projectFile.conformPathFor(path),
        resolveBytes: (path) => session().projectFile.soundBytesFor(path),
        resolveCarry: (path) => session().projectFile.mediaCarryFor(path),
        resolveProjectSampleRate: () =>
            session().repository.requireProject().audioSampleRate,
        runner: (request) => Future.value(runConformHere(request)),
      );

  void Function(String what)? onTold;

  @override
  void relocate(
    bool Function(String path) inFile,
    Map<int, AnicelRelocation> moved,
  ) {
    super.relocate(inFile, moved);
    if (moved.isNotEmpty) {
      onTold?.call('moved');
    }
  }

  @override
  void adoptSavedFile(Map<String, MediaArchiveBytes> conforms) {
    super.adoptSavedFile(conforms);
    onTold?.call('landed');
  }
}
