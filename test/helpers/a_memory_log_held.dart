import 'dart:async';
import 'dart:io';

import 'package:anicel/src/services/diagnostics/memory_black_box.dart';
import 'package:flutter_test/flutter_test.dart';

import 'poll_until.dart';

/// The memory log's disk (`MemoryBlackBox`), which takes a line when the
/// test lands it: what waits for a line to be written is seen waiting.
final class MemoryLogHeld {
  /// In the log's place till the test ends.
  MemoryLogHeld() {
    MemoryBlackBox.debugWrite = _write;
    addTearDown(() async {
      MemoryBlackBox.debugWrite = null;
      while (open.isNotEmpty) {
        await land();
      }
    });
  }

  /// What each write asked and not landed yet carries, the oldest first.
  final List<String> open = [];
  final List<Completer<void>> _done = [];

  /// What the disk holds.
  String held = '';

  /// Whether what lands now fails instead.
  bool failing = false;

  Future<void> _write(String lines) {
    open.add(lines);
    final done = Completer<void>();
    _done.add(done);
    return done.future;
  }

  /// Lands the oldest write, and gives who waited for it their turn.
  Future<void> land() async {
    final lines = open.removeAt(0);
    final done = _done.removeAt(0);
    if (failing) {
      done.completeError(const FileSystemException('a disk that is full'));
    } else {
      held += lines;
      done.complete();
    }
    await pumpEventQueue();
  }

  /// [work], which says a line at each of its ends, seen waiting for both:
  /// [begun] tells whether any of it is done. Answers what [work] does.
  Future<T> seenWaitedFor<T>(
    Future<T> Function() work, {
    required bool Function() begun,
  }) async {
    var over = false;
    final doing = work().whenComplete(() => over = true);
    await _aLineIsAsked();
    expect(open.single, contains(' BEGIN '));
    // Real time: work begun too soon opens files and asks workers before
    // any of it is done.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(
      begun(),
      isFalse,
      reason: 'the work begun before its line is written is work a kill takes '
          'with nothing said of it',
    );

    await land();
    await _aLineIsAsked();
    expect(open.single, contains(' END '));
    expect(begun(), isTrue, reason: 'premise: that is what tells it');
    expect(
      over,
      isFalse,
      reason: 'an app that closes on the work it asked for would leave the '
          'entry open, which says a kill',
    );
    await land();
    return doing;
  }

  Future<void> _aLineIsAsked() async => expect(
    await pollUntil(() => open.isNotEmpty),
    isTrue,
    reason: 'no line was asked of the log',
  );
}
