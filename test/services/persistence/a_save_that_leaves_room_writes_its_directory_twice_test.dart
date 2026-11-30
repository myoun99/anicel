import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/save_crash_replay.dart';
import '../../helpers/temp_dir.dart';

/// 🔬F-534 (card a-save-of-the-1500-cut-file-holds-the-hand-nine-seconds,
/// 11-30): a save that changed nothing wrote the 43.7 MB directory three
/// times — the append's, the push-down round's and the cut's. Where the
/// cut's directory lands clear of every byte the committed directory still
/// names, cutting the file behind it IS the last round's commit
/// ([compactAnicelInPlace]).
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-twice');
  });

  tearDown(() => deleteTempQuietly(directory));

  Uint8List filled(int length, int seed) => Uint8List.fromList(
    List<int>.generate(length, (i) => (i * seed + 3) & 0xFF),
  );

  String name(int i) => 'an-entry-whose-name-is-long-$i';

  /// Eight entries of long names: a directory big beside what one save
  /// writes.
  String fixture() {
    final path = '${directory.path}/project.anicel';
    writeAnicelArchiveFile(
      path: path,
      entries: [
        for (var i = 0; i < 8; i += 1)
          (name: name(i), bytes: filled(20 + i, i + 2)),
      ],
    );
    return path;
  }

  /// The save under test, as a save runs it (H110): one entry rewritten
  /// small and two taken out — so the directory it cuts to is smaller than
  /// the one it found by more than what it wrote — and only what it wrote
  /// packed down.
  Future<void> save(String path) async {
    final found = parseAnicelZipLayoutFile(path);
    final appended = appendAnicelEntries(
      path: path,
      newEntries: {name(3): filled(10, 99)},
      removeNames: {name(5), name(6)},
      found: found,
    );
    await compactAnicelInPlace(
      path: path,
      layout: appended,
      readers: (move: (_) async {}, holding: const {}),
      from: found.centralDirectoryOffset,
    );
  }

  Future<SaveRecording> recorded(Future<void> Function() run) async {
    final recording = SaveRecording();
    anicelDebugWriteWatcher = recording;
    try {
      await run();
    } finally {
      anicelDebugWriteWatcher = null;
    }
    return recording;
  }

  test('🎯the save writes its directory twice: the one that commits what it '
      'wrote, and the one under the bytes it packed down', () async {
    final path = fixture();
    final written = _Written();
    anicelDebugWriteWatcher = written;
    try {
      await save(path);
    } finally {
      anicelDebugWriteWatcher = null;
    }

    final after = parseAnicelZipLayoutFile(path);
    // Six records either way — the append's and the cut's read the same
    // length, wherever they start.
    final aDirectory = File(path).lengthSync() - after.centralDirectoryOffset;
    final entry = after.entryNamed(name(3))!;
    final aSpan = entry.dataOffset - entry.localHeaderOffset + entry.length;
    expect(after.entries, hasLength(6), reason: 'premise');
    expect(
      written.bytes,
      2 * aSpan + 2 * aDirectory,
      reason: 'the entry appended, the directory committing it, the entry '
          'packed down and the directory laid under it — no directory '
          'committed between',
    );
  });

  test('🚨🚨and a save stopped after ANY byte of it opens as before it or '
      'after it', () async {
    final path = fixture();
    final beforeBytes = File(path).readAsBytesSync();
    final before = openedAsTheAppWould(beforeBytes);
    final recording = await recorded(() => save(path));
    final afterBytes = File(path).readAsBytesSync();
    final after = openedAsTheAppWould(afterBytes);
    // The one blend recovery allows: every entry the save wrote, and the
    // names it removed back from the state before it.
    final committingDied = {
      ...after,
      name(5): before[name(5)]!,
      name(6): before[name(6)]!,
    };
    expect(sameContents(after, before), isFalse, reason: 'fixture');

    var states = 0;
    var sawBefore = 0;
    var sawAfter = 0;
    Uint8List? last;
    for (final state in recording.statesFrom(beforeBytes)) {
      final opened = openedAsTheAppWould(state);
      if (sameContents(opened, before)) {
        sawBefore += 1;
      } else if (sameContents(opened, after)) {
        sawAfter += 1;
      } else {
        expect(
          sameContents(opened, committingDied),
          isTrue,
          reason: 'stopped after byte $states the file opened as neither '
              'state: ${opened.keys.toList()..sort()}',
        );
      }
      states += 1;
      last = state;
    }

    expect(last, afterBytes, reason: 'every write the save made was heard');
    expect(sawBefore, greaterThan(0), reason: 'the sweep reached the start');
    expect(sawAfter, greaterThan(0), reason: 'the sweep reached the end');
  });
}

/// How many bytes a save writes into the file, all told.
class _Written implements AnicelWriteWatcher {
  int bytes = 0;

  @override
  void wrote(int at, List<int> bytes) => this.bytes += bytes.length;

  @override
  void cut(int length) {}
}
