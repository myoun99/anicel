import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/busy_file.dart';

import '../../helpers/temp_dir.dart';

/// 🚨One law for a file refused this moment (card
/// an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read, 관제
/// ②): four tries, 80 ms apart — a save's read of a cel, its swap onto the
/// project file and a cel read again by the hand alike. ↩️The save's read
/// and its swap each wrote the loop.
///
/// 🚨And a file gone is tried once (관제 12-16, 검증/메인PC): tried four
/// times, a gone cel held a save's walk 240 ms and every pin stayed green —
/// only the clock saw it. So a read's tries are counted here, not timed.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-busy-file');
  });

  tearDown(() => deleteTempQuietly(directory));

  FileSystemException refused(String path) =>
      FileSystemException('refused', path, const OSError('held', 32));

  /// A file that stands — refused by whoever holds it.
  String standing() =>
      (File('${directory.path}/held.bin')..writeAsBytesSync([1])).path;

  /// Where no file stands.
  String gone() => '${directory.path}/gone.bin';

  /// [read] tried by [BusyFile.refusalAwaited]: its refusal answered, not
  /// thrown — thrown here, so the four forms answer alike.
  Future<int> byItsRefusal(String path, int Function() read) async {
    int? answer;
    final refusal = await BusyFile.refusalAwaited<FileSystemException>(
      () {
        try {
          answer = read();
          return null;
        } on FileSystemException catch (refused) {
          return refused;
        }
      },
      busy: (_) => BusyFile.stands(path),
    );
    if (refusal != null) {
      throw refusal;
    }
    return answer!;
  }

  /// [BusyFile.retried], [BusyFile.retriedAwaited] or
  /// [BusyFile.refusalAwaited] — a cel in hand read again
  /// (`BrushFrameStore.readAgain`, 검증/서피스 12-18 19:59) —, by [how].
  Future<int> tried(
    String path,
    int Function() read, {
    required String how,
  }) async => switch (how) {
    'slept' => BusyFile.retried(path, read),
    'awaited' => await BusyFile.retriedAwaited(path, read),
    _ => await byItsRefusal(path, read),
  };

  for (final how in ['slept', 'awaited', 'by its refusal']) {
    test('$how: a file held through every try is tried four times, and its '
        'last refusal thrown', () async {
      final path = standing();
      var tries = 0;
      await expectLater(
        tried(path, () {
          tries += 1;
          throw refused(path);
        }, how: how),
        throwsA(isA<FileSystemException>()),
      );
      expect(tries, BusyFile.tries);
      expect(BusyFile.tries, 4);
    });

    test('$how: one let go meanwhile answers', () async {
      final path = standing();
      var tries = 0;
      final answer = await tried(path, () {
        tries += 1;
        if (tries < 3) {
          throw refused(path);
        }
        return 7;
      }, how: how);
      expect(answer, 7);
      expect(tries, 3);
    });

    test('🚨$how: a file gone is tried once, its refusal thrown at once',
        () async {
      final path = gone();
      var tries = 0;
      await expectLater(
        tried(path, () {
          tries += 1;
          return File(path).readAsBytesSync().length;
        }, how: how),
        throwsA(isA<FileSystemException>()),
      );
      expect(tries, 1);
    });

    test('$how: one that goes between tries is tried no more', () async {
      final path = standing();
      var tries = 0;
      await expectLater(
        tried(path, () {
          tries += 1;
          File(path).deleteSync();
          throw refused(path);
        }, how: how),
        throwsA(isA<FileSystemException>()),
      );
      expect(tries, 1);
    });
  }

  test('a file stands where it is, and not where it is not — nor where it '
      'cannot be asked', () {
    expect(BusyFile.stands(standing()), isTrue);
    expect(BusyFile.stands(gone()), isFalse);
    expect(BusyFile.stands('${gone()}/under/a/file/gone'), isFalse);
  });

  test('the tries are 80 ms apart', () {
    expect(BusyFile.apart, const Duration(milliseconds: 80));
  });

  // 🚨Timed, where the reads above are counted: a swap's try is its own
  // rename, and the sleeps between its tries are all a held one leaves.
  // A sleep is never short, so this is never red by a slow machine — a
  // swap tried once throws at once (🔬검증/메인PC 12-17: its retry turned
  // off, every pin stayed green).
  test('🚨a save\'s swap onto a file held through every try is tried as a '
      'read is, and its last refusal thrown', () {
    final to = standing();
    final temp = File('${directory.path}/swapped.bin')..writeAsBytesSync([2]);
    // Held as the session holds its project file ([OpenProjectFile]):
    // a rename onto it is refused as a scanner's hold refuses it.
    final holding = File(to).openSync();
    final took = Stopwatch()..start();
    try {
      expect(
        () => BusyFile.renamed(temp, to),
        throwsA(isA<FileSystemException>()),
      );
    } finally {
      holding.closeSync();
    }
    expect(
      took.elapsed,
      greaterThanOrEqualTo(BusyFile.apart * (BusyFile.tries - 1)),
      reason: 'slept between its four tries',
    );
    expect(File(to).readAsBytesSync(), [1], reason: 'what stood stays');
  }, skip: Platform.isWindows ? false : 'a rename onto a file held open is '
      'refused on Windows alone');
}
