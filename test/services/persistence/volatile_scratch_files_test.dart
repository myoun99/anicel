import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/persistence/scratch_cel_files.dart';
import 'package:anicel/src/services/persistence/scratch_file.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/services/persistence/volatile_scratch_files.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨THE TWO ROOMS MUST NOT BECOME ONE. A cooled cel is unsaved work
/// waiting to move into the project file; an undo payload names a history
/// that dies with its isolate. They share the file MECHANISM and nothing
/// else — and the day something deletes "the scratch" instead of naming
/// what it deletes is the day an undo silently stops working.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Uint8List bytes(int n) => Uint8List.fromList(List<int>.filled(n, 7));

  test('an undo payload lands in the VOLATILE room, a cel in the staged '
      'one — the save deletes one and must not reach the other', () async {
    final undo = await VolatileScratchFiles.write(bytes(16));
    final cel = ScratchCelFiles.write(bytes(16));

    expect(undo, isNotNull);
    expect(cel, isNotNull);
    expect(undo, contains('/Volatile/'));
    expect(cel, contains('/Staged/'));
    expect(
      File(undo!).parent.path,
      isNot(File(cel!).parent.path),
      reason: 'one verb that emptied a shared folder would take both',
    );
  });

  // 🗣️(판단 = 관제 2026-12-22): 「칸 이름의 폴더 위가 숫자뿐이면(컷 번호) 세지
  // 않고 그 위 하나를 묻는다」 — a studio's 05_仕上げ/14/A.
  test('🎯the folder over a picture\'s is asked past a cut\'s number: one, and '
      'nothing further', () {
    for (final (path, above) in [
      ('/s/05_仕上げ/A/A1.tga', '05_仕上げ'),
      ('/s/05_仕上げ/14/A/A1.tga', '05_仕上げ'),
      ('/s/05_仕上げ/１４/A/A1.tga', '05_仕上げ'),
      ('/s/05_仕上げ/c14/A/A1.tga', 'c14'),
      ('/s/05_仕上げ/2/14/A/A1.tga', '2'),
      ('14/A/A1.tga', null),
    ]) {
      expect(SessionScratch.personsFoldersOf(path), (
        folder: 'A',
        above: above,
      ), reason: path);
    }
  });

  test('a stretch its file ends within is refused, whoever reads it, and '
      'nothing of it is kept', () async {
    final path = ScratchCelFiles.write(bytes(16))!;
    final held = AppFile.openSync(path);
    addTearDown(held.closeSync);
    final refused = throwsA(isA<FileSystemException>());

    expect(ScratchCelFiles.stretchOf(path, 12, 4), bytes(4));
    expect(() => ScratchCelFiles.stretchOf(path, 12, 5), refused);
    for (final through in [null, held]) {
      final to = ScratchCelFiles.newPath();
      await expectLater(
        ScratchCelFiles.bringOnAWorker(
          (path: path, offset: 12, length: 5),
          to: to,
          held: through,
        ),
        refused,
      );
      expect(File(to).existsSync(), isFalse, reason: '$through');
    }
  });

  test('what was written reads back byte for byte', () async {
    final payload = Uint8List.fromList([1, 2, 3, 250, 0, 99]);
    final path = (await VolatileScratchFiles.write(payload))!;
    expect(ScratchFile.read(path), payload);
  });

  test('every payload gets its own file — one run parks many', () async {
    final first = (await VolatileScratchFiles.write(bytes(4)))!;
    final second = (await VolatileScratchFiles.write(bytes(4)))!;
    expect(first, isNot(second));
    expect(File(first).existsSync(), isTrue);
    expect(File(second).existsSync(), isTrue);
  });

  test('a payload that is gone reads as null rather than a blank', () async {
    final path = (await VolatileScratchFiles.write(bytes(8)))!;
    ScratchFile.remove(path);
    // 🚨Null is a LOST STEP the caller has to report, not a cache miss it
    // may paper over: whatever was parked here is already dropped.
    expect(ScratchFile.read(path), isNull);
  });

  test('removing what is not there is silent — the room outlives the file',
      () {
    expect(
      () => ScratchFile.remove(
        '${SessionScratch.volatileFolder()}/never-written.undo',
      ),
      returnsNormally,
    );
  });

  group('the mechanism refuses rather than throws', () {
    test('a write with nowhere to land answers null, so the caller can '
        'KEEP what it was going to park', () {
      // A path whose parent cannot be made: an existing FILE stands where
      // the folder would go.
      final blocker = File('${SessionScratch.volatileFolder()}/blocker')
        ..writeAsBytesSync(bytes(1));
      expect(ScratchFile.write('${blocker.path}/child.undo', bytes(4)), isNull);
    });

    test('a read of a folder answers null', () {
      expect(ScratchFile.read(SessionScratch.volatileFolder()), isNull);
    });

    test('the write leaves no .part behind on success', () async {
      final path = (await VolatileScratchFiles.write(bytes(32)))!;
      expect(File('$path.part').existsSync(), isFalse);
    });
  });

  // 🗣️Card an-edit-of-a-kept-cel-writes-its-room-copy-on-the-ui-thread
  // (저장 2026-12-01): a payload is written on a worker, and the room asks
  // its ceiling as a write begins — of what lies in it and what is on its
  // way to it, each once.
  group('the write, on a worker', () {
    late int ceiling;
    setUp(() => ceiling = VolatileScratchFiles.ceilingBytes);
    tearDown(() => VolatileScratchFiles.ceilingBytes = ceiling);

    int lying() {
      final room = Directory(SessionScratch.volatileFolder())
        ..createSync(recursive: true);
      return room.listSync().whereType<File>().fold(
        0,
        (sum, file) => sum + file.lengthSync(),
      );
    }

    test('🚨nothing of it on this thread — and one under way is weighed: of '
        'two begun together where the room has space for one, the second is '
        'refused', () async {
      final writtenHere = <String>[];
      ScratchFile.debugWritten = writtenHere.add;
      addTearDown(() => ScratchFile.debugWritten = null);
      debugWorkersRunHere = false;
      addTearDown(() => debugWorkersRunHere = true);
      VolatileScratchFiles.ceilingBytes = lying() + 150;

      final first = VolatileScratchFiles.write(bytes(100));
      final second = VolatileScratchFiles.write(bytes(100));

      final written = await first;
      expect(written, isNotNull);
      expect(await second, isNull);
      expect(writtenHere, isEmpty);
      expect(ScratchFile.read(written!), bytes(100));
    });

    test('one that lies whole in the room while it is on its way still is '
        'weighed once', () async {
      VolatileScratchFiles.ceilingBytes = lying() + 250;

      final first = VolatileScratchFiles.write(bytes(100));
      final second = VolatileScratchFiles.write(bytes(100));

      expect(await first, isNotNull);
      expect(await second, isNotNull);
    });
  });

  test('🚨I-7: the room weighs what EVERY open stack may park — the sum of '
      'the budgets — and a stack that goes takes its share with it', () {
    // A room sized for one stack let one tab's parking crowd the others',
    // and a stack refused by a full room drops entries: one tab's history
    // spent on another's. 유저 확정 2026-09-10 made the room the undo
    // budget; with a stack per project that is every stack's budget.
    final before = VolatileScratchFiles.ceilingBytes;
    final a = HistoryManager()..byteBudget = 1000;
    final b = HistoryManager()..byteBudget = 500;
    expect(VolatileScratchFiles.ceilingBytes, before + 1500);

    b.byteBudget = 700;
    expect(
      VolatileScratchFiles.ceilingBytes,
      before + 1700,
      reason: 'a budget that moves moves the room',
    );

    b.dispose();
    expect(VolatileScratchFiles.ceilingBytes, before + 1000);
    a.dispose();
    expect(VolatileScratchFiles.ceilingBytes, before);
  });
}
