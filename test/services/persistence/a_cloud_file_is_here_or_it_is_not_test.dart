import 'dart:io';

import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/cloud_wait_line.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/temp_dir.dart';

/// F-142 · F-141 (유저 2026-09-16).
///
/// > 「드라이브에 있던 파일 열때, 드라이브프로그램에서 아직 다운로드가
/// > 안됬는데(속도가 느림) 그냥 열려버렸거든? … 다 다운 안했는데 그냥
/// > 열어버린 느낌이 있음. 제대로 확인.」
///
/// > 「클라우드에서 내려받는중 표시가 1,2,3초가 아니라 1,3,5초마다? 보임.」
///
/// Both came out of ONE function and ONE habit: a value that answered two
/// questions. The probe asked 「can I read a byte」 and was believed to have
/// answered 「is it all here」; the wait's accumulator answered 「how often
/// do I ask」 and was drawn as 「how long has it been」.
void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('anicel-arrival');
  });

  tearDown(() {
    FolderPicker.debugArrival = null;
    FolderPicker.debugDownloadRequester = null;
    FolderPicker.debugCoordinatedReader = null;
    FolderPicker.debugOperatingSystem = null;
    FolderPicker.debugWaitClock = null;
    deleteTempQuietly(temp);
  });

  String at(String name) => '${temp.path}${Platform.pathSeparator}$name';

  test('🎯the LAST byte is what says it is all here', () async {
    final whole = at('whole.anicel');
    File(whole).writeAsBytesSync(const [1, 2, 3]);
    final empty = at('placeholder.anicel');
    File(empty).writeAsBytesSync(const <int>[]);

    expect(await FolderPicker.arrivalOf(whole), FileArrival.whole);
    expect(
      await FolderPicker.arrivalOf(empty),
      FileArrival.nothing,
      reason: 'it exists and reads as nothing — the placeholder case',
    );
    expect(await FolderPicker.arrivalOf(at('gone.anicel')), FileArrival.nothing);
  });

  /// 🚨★★★THE ONE THE USER HIT. A placeholder fills from the FRONT, so the
  /// first byte lands long before the file does — and Windows has no
  /// coordinator to appeal to, which makes this probe the whole answer
  /// there.
  test('🚨a file only PARTWAY here is NOT opened — the open waits for the '
      'tail', () async {
    FolderPicker.debugOperatingSystem = 'windows';
    final path = at('coming-down.anicel');
    File(path).writeAsBytesSync(const [1, 2, 3]);
    var probes = 0;
    FolderPicker.debugArrival = (_) async =>
        ++probes < 3 ? FileArrival.partway : FileArrival.whole;
    FolderPicker.debugDownloadRequester = (_) async {};

    final source = await FolderPicker.materializeOpenedFile(
      path,
      within: const Duration(seconds: 5),
      step: const Duration(milliseconds: 1),
    );

    expect(
      probes,
      greaterThanOrEqualTo(3),
      reason: 'it kept asking while the tail was still in the cloud',
    );
    expect(source.path, path, reason: 'and then opened the pick itself');
    expect(source.staged, isFalse, reason: 'no copy was made to wait');
  });

  /// 🚨THE BEAT. Measured on this machine before the change, at the
  /// product's own 250ms step: the window was shown seconds
  /// **[0, 0, 1, 3, 5]** (250 · 750 · 1750 · 3750 · 5750 ms) — the probe
  /// spacing's running total, doubling as it went.
  ///
  /// Counted on the wait's own clock, held here. ↩️The same wait ran four
  /// real seconds, and a busy machine slipped its timers past a second —
  /// the true clock then skipped one, and the pin went red for a beat the
  /// product kept (board
  /// `the-cloud-wait-clock-pin-skips-a-second-under-load`).
  ///
  /// Of both kinds of machine: one with a coordinator asks it first, and its
  /// seconds are told that much later. ↩️It asked the machine it ran on, and
  /// was red on a Mac (2027-01-02).
  for (final (machine, seconds) in [
    ('windows', [0, 0, 1, 2, 3, 4]),
    ('macos', [0, 1, 2, 3, 4, 5]),
  ]) {
    test('🚨the window is shown a CLOCK, not the probe spacing — no second '
        'is skipped ($machine)', () async {
      FolderPicker.debugOperatingSystem = machine;
      final path = at('never.anicel');
      File(path).writeAsBytesSync(const <int>[]);
      FolderPicker.debugDownloadRequester = (_) async {};
      var now = Duration.zero;
      FolderPicker.debugWaitClock = () => (
        elapsed: () => now,
        sleep: (slice, _) async {
          now += slice;
        },
      );
      final seen = <Duration>[];
      final real = Stopwatch()..start();

      await expectLater(
        FolderPicker.materializeOpenedFile(
          path,
          within: const Duration(milliseconds: 4200),
          onWaiting: (waited, {required fromTheCloud}) => seen.add(waited),
        ),
        throwsA(isA<FileSystemException>()),
      );

      expect(
        [for (final waited in seen) waited.inSeconds],
        seconds,
        reason: 'every second, none skipped, all the way to the deadline — '
            'while the probes backed off to two seconds apart',
      );
      expect(
        real.elapsed,
        lessThan(const Duration(seconds: 2)),
        reason: 'counted on the clock held here, not four real seconds',
      );
    });
  }

  test('the real clock sleeps its slices — a short wait is told the time a '
      'handful of times, not on every turn of the loop', () async {
    final path = at('never-either.anicel');
    File(path).writeAsBytesSync(const <int>[]);
    FolderPicker.debugDownloadRequester = (_) async {};
    var told = 0;

    await expectLater(
      FolderPicker.materializeOpenedFile(
        path,
        within: const Duration(milliseconds: 300),
        step: const Duration(milliseconds: 100),
        onWaiting: (_, {required fromTheCloud}) => told += 1,
      ),
      throwsA(isA<FileSystemException>()),
    );

    // At 100 and 300 ms by the schedule — a slow machine only tells it
    // fewer times. A slice that did not sleep tells it on every turn.
    expect(told, inInclusiveRange(1, 4));
  });

  /// The wait's own clock, held here as THE BEAT above holds it — and read
  /// back, so a probe can say when the bytes stop coming.
  Duration Function() holdTheClock() {
    var now = Duration.zero;
    FolderPicker.debugWaitClock = () => (
      elapsed: () => now,
      sleep: (slice, _) async {
        now += slice;
      },
    );
    return () => now;
  }

  /// 🪦🗣️F-608 (유저 2026-11-23, a Galaxy Tab on build 1098: 「그냥
  /// 도착안했다고 안뜨게하는게 젤 확실할거같은데」). Here a file comes partway
  /// for six seconds and then not at all for twenty-five — the case the
  /// stalled words were made for, and where they were said of a file that
  /// then opened. ↩️F-141 · F-608 ① pinned that they said it from the last
  /// arrival; now they are not said at all.
  test('🚨a wait counts on in its own words to the end — past ten seconds, '
      'with nothing coming, never 「nothing has arrived」', () async {
    FolderPicker.debugOperatingSystem = 'windows';
    final path = at('stopped-halfway.anicel');
    File(path).writeAsBytesSync(const [1, 2, 3]);
    final now = holdTheClock();
    FolderPicker.debugArrival = (_) async => now() < const Duration(seconds: 6)
        ? FileArrival.partway
        : FileArrival.nothing;
    FolderPicker.debugDownloadRequester = (_) async {};
    final told = <(Duration, String)>[];

    await expectLater(
      FolderPicker.materializeOpenedFile(
        path,
        within: const Duration(seconds: 30),
        onWaiting: (waited, {required fromTheCloud}) => told.add((
          waited,
          cloudWaitLine(waited, fromTheCloud: fromTheCloud),
        )),
      ),
      throwsA(isA<FileSystemException>()),
    );

    expect(
      told.last.$1,
      greaterThan(const Duration(seconds: 30)),
      reason: '⛔premise: the wait ran on long after the last arrival',
    );
    expect(told, [
      for (final (waited, _) in told)
        (
          waited,
          AppText.strings.openWaitingCloudTemplate.replaceAll(
            '{sec}',
            '${waited.inSeconds}',
          ),
        ),
    ]);
  });

  /// 🚨★★★THE LAW ITSELF, with nothing to imitate.
  ///
  /// Every test above either goes through [FolderPicker.debugArrival] or
  /// uses a whole file, so a probe that quietly stopped asking the LAST
  /// byte would sail through all of them — and that is exactly the bug
  /// F-142 was. Here the ends answer for themselves.
  test('🚨the front alone is PARTWAY — only the last byte says whole', () async {
    final asked = <int>[];
    Future<FileArrival> arrival({
      required int length,
      required Set<int> here,
    }) => FolderPicker.arrivalFrom(
      length: () async => length,
      byteAt: (offset) async {
        asked.add(offset);
        return here.contains(offset);
      },
    );

    expect(await arrival(length: 900, here: const {0}), FileArrival.partway);
    expect(
      asked,
      const [0, 899],
      reason: 'both ends are asked, and the second one is the TAIL',
    );

    asked.clear();
    expect(await arrival(length: 900, here: const {0, 899}), FileArrival.whole);

    asked.clear();
    expect(
      await arrival(length: 900, here: const <int>{}),
      FileArrival.nothing,
    );
    expect(
      asked,
      const [0],
      reason: 'nothing at the front ends the question there',
    );
  });
}
