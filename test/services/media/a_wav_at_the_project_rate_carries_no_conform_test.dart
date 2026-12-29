import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart'
    show MediaAsset, MediaCarry;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/audio/wav16_header.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/media/project_media_sources.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/media_blob_codec.dart';
import 'package:anicel/src/services/persistence/media_staging_store.dart';
import 'package:anicel/src/services/project_lookup.dart'
    show projectMediaCarries;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/foreign_wav.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/whole_carry.dart';

/// 🗣️keep-every-save-light-and-every-file-small-Q4 (유저 2026-12-03, 「같은
/// 소리인 WAV 만 변환본을 안 싣는다」): a 16-bit WAV at the project's rate is
/// its own conform, so a save carries the WAV alone — and every other sound
/// keeps the conform that spares a decoder and a resample.
void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('anicel-own-conform');
  });

  tearDown(() => deleteTempQuietly(root));

  String path(String name) => '${root.path}/$name'.replaceAll(r'\', '/');

  String writeFile(String name, List<int> bytes) {
    final at = path(name);
    File(at).writeAsBytesSync(bytes);
    return at;
  }

  Uint8List wavAt(int rate, {int frames = 4800}) =>
      wav16Bytes(Int16List(frames * 2), sampleRate: rate, channels: 2);

  bool own(MediaByteSource stored, {int rate = 48000, int speed = 1}) =>
      conformIsItsSound(
        stored,
        sampleRate: rate,
        speedNumerator: speed,
        speedDenominator: 1,
      );

  group('a sound is its own conform', () {
    test('when it is a 16-bit PCM WAV at the project\'s rate, at its own '
        'speed', () {
      final wav = MediaFileBytes(writeFile('a.wav', wavAt(48000)));
      expect(own(wav), isTrue);
      expect(own(wav, rate: 44100), isFalse, reason: 'another rate');
      expect(own(wav, speed: 2), isFalse, reason: 'played faster');
    });

    test('read through the blocks it is stored framed in', () {
      final plain = wavAt(48000, frames: 1 << 17);
      final written = writeMediaBlob(
        basePath: path('framed'),
        length: plain.length,
        readInto: mediaBytesReader(plain),
        framing: const MediaFraming(pcm16Channels: 2),
      );
      expect(written.framed, isTrue, reason: '⛔premise: it is framed');
      expect(
        own(MediaAppFileBytes(path: written.path, framed: true)),
        isTrue,
      );
    });

    test('past the chunks a recorder lays before the samples', () {
      final recorded = foreignWav([
        ('LIST', List<int>.filled(4000, 1)),
        ('fmt ', fmtChunk(channels: 2)),
        ('bext', List<int>.filled(602, 2)),
        ('data', List<int>.filled(16, 0)),
      ]);
      expect(own(MediaFileBytes(writeFile('rec.wav', recorded))), isTrue);
    });

    test('and not when its samples are not 16-bit PCM, it is no WAV, or '
        'its bytes cannot be read', () {
      final deep = foreignWav([
        ('fmt ', fmtChunk(channels: 2, bits: 24)),
        ('data', List<int>.filled(12, 0)),
      ]);
      expect(own(MediaFileBytes(writeFile('deep.wav', deep))), isFalse);
      final notWav = List<int>.generate(4096, (i) => i * 7 & 0xFF);
      expect(own(MediaFileBytes(writeFile('a.mp3', notWav))), isFalse);
      expect(own(MediaFileBytes(path('gone.wav'))), isFalse);
    });
  });

  group('a save carries no conform for it', () {
    MediaAsset carried(String at) => MediaAsset(
      path: at,
      name: at,
      carriedAs: (token: wholeCarry(at, 'c1').token, modified: null),
    );

    String conformName(String at) => anicelConformEntryName(
      at,
      sampleRate: 48000,
      speedNumerator: 1,
      speedDenominator: 1,
    );

    ProjectConforms conforms(
      Project project,
      Map<MediaCarry, MediaByteSource> sounds,
    ) => projectConformSources(
      carries: {...projectMediaCarries(project).keys},
      projectFile: () => null,
      // Every sound has a conform built on this machine — the one a save
      // carries unless the rule says otherwise.
      conformBasePathFor: (pool) =>
          writeFile('${pool.hashCode}.conform', const [1, 2, 3]),
      sounds: sounds,
      sampleRate: 48000,
      speedNumerator: 1,
      speedDenominator: 1,
    );

    test('🎯the WAV at the project\'s rate goes without; one at another '
        'rate keeps its conform', () {
      final same = writeFile('same.wav', wavAt(48000));
      final other = writeFile('other.wav', wavAt(44100));
      final project = createDefaultProject().copyWith(
        mediaAssets: [carried(same), carried(other)],
      );

      final found = conforms(project, {
        wholeCarry(same, 'c1'): MediaFileBytes(same),
        wholeCarry(other, 'c1'): MediaFileBytes(other),
      });

      expect(found.entries.keys, [conformName(other)]);
    });

    test('a sound the save has no bytes for keeps its conform — then it may '
        'be the only copy', () {
      final same = writeFile('same.wav', wavAt(48000));
      final project = createDefaultProject().copyWith(
        mediaAssets: [carried(same)],
      );

      expect(conforms(project, const {}).entries.keys, [conformName(same)]);
    });
  });

  group('🚨and the file a save writes holds none for it', () {
    late EditorSessionManager session;
    final planted = <String>[];

    setUp(() {
      session = EditorSessionManager(
        initialProject: createDefaultProject(),
        mediaStagingStore: MediaStagingStore(directoryPath: path('room')),
      );
    });

    tearDown(() {
      session.dispose();
      for (final at in planted) {
        try {
          File(at).deleteSync();
        } on Object {
          // Never written.
        }
      }
      planted.clear();
    });

    /// A conform where this machine's cache keeps one — what a save carries
    /// unless the rule says otherwise.
    void plantConform(String sound) {
      final base = session.projectFile.conformPathFor(sound)!;
      final onDisk = mediaFramedOrPlainPaths(base).last;
      File(onDisk)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(const [1, 2, 3]);
      planted.add(onDisk);
    }

    test('a carried WAV at the project\'s rate goes in alone; one at '
        'another rate brings its conform', () async {
      await session.mediaPool.addMediaAssets([
        writeFile('same.wav', wavAt(48000)),
        writeFile('other.wav', wavAt(44100)),
      ], carried: true);
      String pooled(String name) => session.mediaPool.mediaAssets
          .singleWhere((asset) => asset.path.endsWith('/$name'))
          .path;
      final same = pooled('same.wav');
      final other = pooled('other.wav');
      plantConform(same);
      plantConform(other);
      final saved = path('saved.anicel');

      await session.projectDoor.saveProjectToFile(
        saved,
        asked: SaveAsked.byAPerson,
      );

      final layout = carriedAnicelLayout(saved)!;
      bool holdsAConformOf(String sound) => anicelConformEntryNames(
        sound,
        sampleRate: 48000,
        speedNumerator: 1,
        speedDenominator: 1,
      ).any((name) => layout.entryNamed(name) != null);
      expect(holdsAConformOf(other), isTrue, reason: '⛔premise: it carries');
      expect(holdsAConformOf(same), isFalse);
    });
  });
}
