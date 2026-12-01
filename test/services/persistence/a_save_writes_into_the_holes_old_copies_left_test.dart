import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/save_crash_replay.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️유저 2026-11-30 (card the-next-save-writes-new-cels-into-the-holes-old-
/// ones-left): 「쓰레기 이거 그냥 매번 밀어내리기는 힘들단 결론이었나?
/// 못하는건가? 프로들은?」 — the old copy of a cel edited near the front is
/// not left dead until the ratio's save packs the whole file: what a save
/// wrote goes into it. Each save here is the one `AnicelFileService` makes
/// below the ratio: the append, then the push-down of what it wrote
/// (H110, [planAnicelPushDown]).
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-holes');
  });

  tearDown(() => deleteTempQuietly(directory));

  Uint8List filled(int length, int seed) => Uint8List.fromList(
    List<int>.generate(length, (i) => (i * seed + 7) & 0xFF),
  );

  Future<AnicelZipLayout> save(
    String path,
    Map<String, Uint8List> entries, {
    Set<String> remove = const {},
    Future<void> Function(Map<int, AnicelRelocation> moved)? move,
  }) async {
    final found = parseAnicelZipLayoutFile(path);
    final appended = appendAnicelEntries(
      path: path,
      newEntries: entries,
      removeNames: remove,
    );
    return compactAnicelInPlace(
      path: path,
      layout: appended,
      readers: (move: move ?? (_) async {}, holding: const {}),
      from: found.centralDirectoryOffset,
    );
  }

  test('🎯a cel edited again goes where the copy it supersedes lay — the '
      'file does not grow by it', () async {
    final path = '${directory.path}/project.anicel';
    writeAnicelArchiveFile(
      path: path,
      entries: [
        (name: 'cels/a', bytes: filled(400, 3)),
        (name: 'cels/b', bytes: filled(400, 5)),
        (name: 'project.json', bytes: filled(60, 9)),
      ],
    );
    final whole = File(path).lengthSync();

    for (var round = 0; round < 4; round += 1) {
      final packed = await save(path, {
        'cels/a': filled(380 + round % 2 * 20, 20 + round),
        'project.json': filled(60, 40 + round),
      });

      expect(
        packed.entryNamed('cels/a')!.localHeaderOffset,
        0,
        reason: 'save $round: the copy it superseded lay at the front',
      );
      expect(File(path).lengthSync(), lessThanOrEqualTo(whole));
      expect(
        openedAsTheAppWould(File(path).readAsBytesSync())['cels/a'],
        filled(380 + round % 2 * 20, 20 + round),
      );
    }
  });

  test('🚨🚨save after save, no write lands on bytes the file opens to at '
      'that moment — and every name, and every ref that moved with its '
      'bytes, reads what was last saved under it', () async {
    for (final seed in [1, 2, 3]) {
      final random = Random(seed);
      Uint8List any() =>
          filled(60 + random.nextInt(500), 1 + random.nextInt(250));
      final path = '${directory.path}/p$seed.anicel';
      final expected = <String, Uint8List>{
        for (var i = 0; i < 12; i += 1) 'cels/c$i': any(),
      };
      writeAnicelArchiveFile(
        path: path,
        entries: [
          for (final MapEntry(:key, :value) in expected.entries)
            (name: key, bytes: value),
        ],
      );
      var inFront = 0;
      for (var round = 0; round < 30; round += 1) {
        final found = parseAnicelZipLayoutFile(path);
        final names = expected.keys.toList();
        final count = 1 + random.nextInt(4);
        final edits = <String, Uint8List>{
          for (var k = 0; k < count; k += 1)
            names[random.nextInt(names.length)]: any(),
          if (random.nextInt(4) == 0) 'cels/n$round': any(),
        };
        final removed = {
          if (random.nextInt(5) == 0) names[random.nextInt(names.length)],
        }..removeAll(edits.keys);
        // What the session would hold: a ref into every entry it keeps.
        final refs = {
          for (final entry in found.entries)
            if (!edits.containsKey(entry.name) &&
                !removed.contains(entry.name))
              entry.name: entry.dataOffset,
        };
        final writes = _WritesOverNothingNamed(File(path).readAsBytesSync());
        anicelDebugWriteWatcher = writes;
        final AnicelZipLayout packed;
        try {
          packed = await save(
            path,
            edits,
            remove: removed,
            move: (moved) async {
              for (final name in refs.keys) {
                if (moved[refs[name]] case final to?) {
                  refs[name] = to.dataOffset;
                }
              }
            },
          );
        } finally {
          anicelDebugWriteWatcher = null;
        }

        expect(writes.trespasses, isEmpty, reason: 'seed $seed, save $round');
        expected
          ..addAll(edits)
          ..removeWhere((name, _) => removed.contains(name));
        final bytes = File(path).readAsBytesSync();
        expect(
          sameContents(openedAsTheAppWould(bytes), expected),
          isTrue,
          reason: 'seed $seed, after save $round',
        );
        for (final MapEntry(key: name, value: at) in refs.entries) {
          expect(
            bytes.sublist(at, at + expected[name]!.length),
            expected[name],
            reason: 'seed $seed, save $round: the ref into $name',
          );
        }
        final lastStaying = [
          for (final name in refs.keys) found.entryNamed(name)!.dataOffset,
        ].fold(0, max);
        inFront += [
          for (final name in edits.keys)
            if (packed.entryNamed(name)!.dataOffset < lastStaying) name,
        ].length;
      }
      expect(
        inFront,
        greaterThan(0),
        reason: 'fixture: seed $seed wrote into holes in front of what '
            'stayed',
      );
    }
  });
}

/// Every write of a save, checked against what the file opens as at that
/// moment ([openedAsTheAppWould]'s reading): no write may land on bytes an
/// entry of it lies in.
class _WritesOverNothingNamed implements AnicelWriteWatcher {
  _WritesOverNothingNamed(Uint8List before) : _file = [...before];

  final List<int> _file;
  final trespasses = <String>[];

  @override
  void wrote(int at, List<int> bytes) {
    final state = Uint8List.fromList(_file);
    AnicelZipLayout layout;
    try {
      layout = parseAnicelZipLayout(state);
    } on FormatException {
      layout = recoverAnicelZipLayout(state);
    }
    for (final entry in layout.entries) {
      final start = entry.localHeaderOffset;
      final end = entry.dataOffset + entry.length;
      if (at < end && start < at + bytes.length) {
        trespasses.add(
          '${bytes.length} bytes at $at over ${entry.name} [$start, $end)',
        );
      }
    }
    for (var i = 0; i < bytes.length; i += 1) {
      if (at + i == _file.length) {
        _file.add(bytes[i]);
      } else {
        _file[at + i] = bytes[i];
      }
    }
  }

  @override
  void cut(int length) => _file.length = length;
}
