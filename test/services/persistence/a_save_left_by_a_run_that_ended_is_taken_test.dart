import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';

/// 🗣️a-picker-over-the-app-crashes-the-gles-raster-on-1103-Q1 (유저
/// 2026-11-25): 「앱죽으면 권고대로. 열겟습니까? 예 아니오. 아니오하면
/// 버리게?」 — what a Save As staged in its run's outbox before the window
/// that places it answered outlives that run: the next launch takes it out
/// of the room it sweeps, and asks about it.
///
/// ⚠️A run that ended is a room no lock holds — the shape a crashed run
/// leaves (`a_run_that_ended_leaves_its_room_test.dart` says why a lock a
/// live process holds is out of this corpus's reach).
void main() {
  Directory root() => Directory(SessionScratch.rootFolder());

  setUp(() {
    if (root().existsSync()) {
      root().deleteSync(recursive: true);
    }
  });

  tearDown(() {
    SessionScratch.deleteThisRunsFolder();
    try {
      root().deleteSync(recursive: true);
    } on Object {
      // A handle this test failed to release keeps Windows from deleting
      // the folder; the test that failed is the report.
    }
  });

  /// A run that ended with [outbox] — paths under its `Outbox`, each
  /// holding its own name.
  Directory endedRun(String name, List<String> outbox) {
    final folder = Directory('${SessionScratch.rootFolder()}/$name');
    for (final path in outbox) {
      File('${folder.path}/Outbox/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(path);
    }
    File('${folder.path}/run.lock').writeAsStringSync(name);
    return folder;
  }

  test('🚨a project file a run that ended was saving comes out of its room '
      'into this run\'s outbox, whole — and the room goes as before', () {
    final ended = endedRun('4312-1', [
      'stage-1/cut12.anicel',
      'stage-2/frame.png',
    ]);

    final taken = SessionScratch.takeSavesLeftByRunsThatEnded();
    SessionScratch.deleteFoldersOfRunsThatEnded();

    expect(taken, hasLength(1));
    expect(
      File(taken.single).parent.parent.path,
      Directory(SessionScratch.outboxFolder()).path,
    );
    expect(taken.single, endsWith('cut12.anicel'));
    expect(File(taken.single).readAsStringSync(), 'stage-1/cut12.anicel');
    expect(
      ended.existsSync(),
      isFalse,
      reason: 'what an export staged goes with its room, as before',
    );
  });

  test('two runs that ended, each with one, give two — each in a room of '
      'its own, so the same name is no clash', () {
    endedRun('4312-1', ['stage-1/cut12.anicel']);
    endedRun('4313-2', ['stage-9/cut12.anicel']);

    final taken = SessionScratch.takeSavesLeftByRunsThatEnded();

    expect(taken, hasLength(2));
    expect(taken.toSet(), hasLength(2));
    for (final path in taken) {
      expect(File(path).existsSync(), isTrue, reason: path);
    }
  });

  test('this run\'s own outbox is not a run that ended: what it is saving '
      'now stays where it is', () {
    final mine = File('${SessionScratch.outboxFolder()}/stage-1/cut12.anicel')
      ..createSync(recursive: true)
      ..writeAsStringSync('mine');

    expect(SessionScratch.takeSavesLeftByRunsThatEnded(), isEmpty);
    expect(mine.existsSync(), isTrue);
  });

  test('아니오: the save and the room it was moved into are gone', () {
    endedRun('4312-1', ['stage-1/cut12.anicel']);
    final taken = SessionScratch.takeSavesLeftByRunsThatEnded().single;

    SessionScratch.discardLeftSave(taken);

    expect(File(taken).existsSync(), isFalse);
    expect(File(taken).parent.existsSync(), isFalse);
    expect(Directory(SessionScratch.outboxFolder()).existsSync(), isTrue);
  });
}
