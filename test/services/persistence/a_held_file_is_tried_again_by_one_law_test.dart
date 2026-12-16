import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/busy_file.dart';

/// 🚨One law for a file refused this moment (card
/// an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read, 관제
/// ②): four tries, 80 ms apart — a save's read of a cel, its swap onto the
/// project file and a cel read again by the hand alike. ↩️The save's read
/// and its swap each wrote the loop.
void main() {
  FileSystemException refused() =>
      const FileSystemException('refused', 'a', OSError('held', 32));

  /// [BusyFile.retried] or [BusyFile.retriedAwaited], by [awaited].
  Future<int> tried(
    int Function() attempt, {
    required bool awaited,
    bool Function(FileSystemException)? busy,
  }) async => awaited
      ? await BusyFile.retriedAwaited(attempt, busy: busy ?? (_) => true)
      : BusyFile.retried(attempt, busy: busy ?? (_) => true);

  for (final awaited in [false, true]) {
    final how = awaited ? 'awaited' : 'slept';
    test('$how: a file held through every try is tried four times, and its '
        'last refusal thrown', () async {
      var tries = 0;
      await expectLater(
        tried(() {
          tries += 1;
          throw refused();
        }, awaited: awaited),
        throwsA(isA<FileSystemException>()),
      );
      expect(tries, BusyFile.tries);
      expect(BusyFile.tries, 4);
    });

    test('$how: one let go meanwhile answers', () async {
      var tries = 0;
      final answer = await tried(() {
        tries += 1;
        if (tries < 3) {
          throw refused();
        }
        return 7;
      }, awaited: awaited);
      expect(answer, 7);
      expect(tries, 3);
    });

    test('$how: one the asker says is not held — gone — is tried once',
        () async {
      var tries = 0;
      await expectLater(
        tried(() {
          tries += 1;
          throw refused();
        }, awaited: awaited, busy: (_) => false),
        throwsA(isA<FileSystemException>()),
      );
      expect(tries, 1);
    });
  }

  test('the tries are 80 ms apart', () {
    expect(BusyFile.apart, const Duration(milliseconds: 80));
  });
}
