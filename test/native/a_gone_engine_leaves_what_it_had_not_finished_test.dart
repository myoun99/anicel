import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_refusals.dart';
import 'package:anicel/src/services/diagnostics/gpu_loss_log.dart';

import '../helpers/poll_until.dart';

/// 🗣️H63 (관제 2026-11-18): a reset of the GPU leaves, in a file, why the
/// canvas engine's device went and what that engine had sent the GPU and
/// not had back. The app lets a gone engine go the turn after it first
/// hears of it ([EngineRefusals]) — so that engine's word is written
/// there, before it goes: what is written later is of the next.
///
/// And wherever else the app hears that the GPU stopped (board
/// a-real-gpu-reset-went-unheard-on-the-main-pc, 2026-11-22): a wait past
/// its limit with the device standing, and a device gone that the app
/// stays on — each once a cause, as a cause is told once.
void main() {
  late File log;

  void hear(Object refused) =>
      FlutterError.reportError(FlutterErrorDetails(exception: refused));

  /// What [job] is refused by.
  GpuRefused refusedBy(void Function() job) {
    try {
      job();
    } on GpuRefused catch (refused) {
      return refused;
    }
    fail('not refused');
  }

  /// The losses written, each by the line it opens with.
  List<String> written() => log.existsSync()
      ? log
            .readAsLinesSync()
            .where((line) => line.startsWith(GpuLossLog.opening))
            .toList()
      : const [];

  /// The losses written under [title], each by the line it opens with.
  List<String> writtenAs(String title) =>
      written().where((line) => line.endsWith(title)).toList();

  /// What is written under the loss whose opening line ends in [title].
  List<String> writtenUnder(String title) {
    final lines = log.readAsLinesSync();
    final from = lines.indexWhere((line) => line.endsWith(title));
    final next = lines.indexWhere(
      (line) => line.startsWith(GpuLossLog.opening),
      from + 1,
    );
    return lines.sublist(from, next < 0 ? lines.length : next);
  }

  setUp(() {
    log = File(GpuLossLog.logPath());
    if (log.existsSync()) {
      log.deleteSync();
    }
    final reported = FlutterError.onError;
    final uncaught = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = reported;
      PlatformDispatcher.instance.onError = uncaught;
      EngineRefusals.debugForget();
      // No test leaves the app on a device that is gone.
      letTheGoneAppGpuEngineGo();
      if (log.existsSync()) {
        log.deleteSync();
      }
    });
    FlutterError.onError = (_) {};
    PlatformDispatcher.instance.onError = (_, _) => true;
  });

  test("the app's engine let go as its device went leaves why it went and "
      'what it had sent the GPU — its own word, not the next\'s', () async {
    EngineRefusals.install(openAnother: () async => letTheGoneAppGpuEngineGo());
    final gone = appGpuEngine;
    final pool = GpuPool(gone, 1 << 30);
    addTearDown(pool.free);
    final tile = calloc<Uint8>(gpuTileBytes);
    addTearDown(() => calloc.free(tile));
    pool.store(pool.cel(), [tile], (tile) => tile);
    await gone.done();
    gone.debugLose(forMemory: true);
    final had = gone.unfinishedSubmits.trimRight().split('\n');
    expect(had.first, startsWith('submit #'), reason: '⛔premise: it sent');
    expect(appGpuEngineIsGone, isTrue, reason: '⛔premise: it is gone');

    FlutterError.reportError(
      FlutterErrorDetails(exception: GpuRefused('a landing')),
    );
    await pumpEventQueue();
    expect(isTheAppsEngine(gone), isFalse, reason: '⛔premise: let go');

    final lines = log.readAsLinesSync();
    expect(lines.first, startsWith(GpuLossLog.opening));
    expect(lines.first, endsWith("the canvas engine's device went"));
    expect(lines, contains('engine gone=true went=${gone.wentBy.name}'));
    expect(lines, containsAllInOrder(had));
  });

  test('a wait past its limit, its device standing, leaves what the engine '
      'had sent the GPU at the first refusal heard once one is — whatever '
      'that refusal says, once a run, and nothing before one', () async {
    EngineRefusals.install();
    final engine = appGpuEngine;
    // ⚠️An engine's waits past their limit stay counted: this one goes
    // with the test, so the next finds another.
    addTearDown(() => engine.debugLose(forMemory: true));
    expect(appGpuEngineIsGone, isFalse, reason: '⛔premise: it stands');

    const title = 'the GPU did not finish what the engine sent it';
    // What a body handed over unwaited says: no word of why.
    hear(GpuRefused('a landing was not finished'));
    await pumpEventQueue();
    expect(writtenAs(title), isEmpty, reason: 'no wait was late');
    final before = written().length;

    final late = refusedBy(engine.debugWaitPastItsLimit);
    expect(
      late.message,
      startsWith('the GPU did not finish within'),
      reason: '⛔premise: as the engine ends such a wait',
    );
    expect(appGpuEngineIsGone, isFalse, reason: '⛔premise: late, not gone');
    expect(
      written(),
      hasLength(before),
      reason: 'at a refusal heard, not before',
    );

    hear(GpuRefused('a landing was not finished'));
    await pumpEventQueue();
    expect(writtenAs(title), hasLength(1));
    expect(
      writtenUnder(title),
      containsAllInOrder([
        'engine gone=false went=${GpuDeviceWent.unsaid.name}',
        'engine waits past their limit=1',
      ]),
    );

    hear(late);
    hear(GpuReadFailed('a read'));
    await pumpEventQueue();
    expect(writtenAs(title), hasLength(1), reason: 'once a run');
  });

  // 관제 2026-11-26 (every-freed-handle-is-refused-by-name): where no
  // console is, the file is all that says which handle was asked.
  test('a handle asked of after it was freed is written by its name, its '
      'device standing — once a run, and nothing for another refusal',
      () async {
    EngineRefusals.install();
    expect(appGpuEngineIsGone, isFalse, reason: '⛔premise: it stands');

    const title = 'the app asked of what it had freed';
    hear(GpuRefused('a landing was not finished'));
    await pumpEventQueue();
    expect(
      writtenAs(title),
      isEmpty,
      reason: 'no handle was asked after its free',
    );

    final fold = GpuFold(appGpuEngine)..free();
    final freed = refusedBy(fold.free);
    expect(freed.ofAFreedHandle, isTrue, reason: '⛔premise: the words');
    hear(freed);
    await pumpEventQueue();
    expect(writtenAs(title), hasLength(1));
    expect(
      writtenUnder(title),
      containsAllInOrder([
        'a fold was asked after it was freed',
        'engine gone=false went=${GpuDeviceWent.unsaid.name}',
      ]),
    );

    final plan = GpuPlan(appGpuEngine)..free();
    hear(refusedBy(plan.free));
    await pumpEventQueue();
    expect(writtenAs(title), hasLength(1), reason: 'once a run');
  });

  // 캔버스 베이스 2026-12-08 (F-658, board a-lost-gpu-device-keeps-the-
  // unsaved-tiles): the user saw the refusal's window, and the main PC held
  // no block of it.
  test('a refusal told, its device standing, leaves what it was and what '
      'the engine had sent the GPU — once a cause, as its window is told',
      () async {
    EngineRefusals.install();
    var tellings = 0;
    void count() => tellings += 1;
    EngineRefusals.told.addListener(count);
    addTearDown(() => EngineRefusals.told.removeListener(count));
    expect(appGpuEngineIsGone, isFalse, reason: '⛔premise: it stands');
    const title = 'the GPU refused a job, its device standing';

    hear(GpuRefused('no room'));
    await pumpEventQueue();
    expect(tellings, 1, reason: '⛔premise: its window is told');
    expect(written().single, endsWith(title));
    expect(
      writtenUnder(title),
      containsAllInOrder([
        'GpuRefused: no room',
        'engine gone=false went=${GpuDeviceWent.unsaid.name}',
      ]),
    );

    hear(GpuRefused('no room, a stroke on'));
    await pumpEventQueue();
    expect(tellings, 1, reason: '⛔premise: its cause is told');
    expect(written(), hasLength(1), reason: 'its cause is written');

    hear(GpuReadFailed('a read'));
    await pumpEventQueue();
    expect(tellings, 2, reason: '⛔premise: another cause');
    expect(writtenAs(title), hasLength(2));
    expect(log.readAsLinesSync(), contains('GpuReadFailed: a read'));
  });

  test('a device gone that the app stays on — within a minute of the last '
      'opening — leaves what that engine had sent the GPU as well, once '
      'the one cause', () async {
    var now = DateTime(2026, 11, 22, 17);
    EngineRefusals.debugClockOverride = () => now;
    addTearDown(() => EngineRefusals.debugClockOverride = null);
    EngineRefusals.install(
      openAnother: () async {
        letTheGoneAppGpuEngineGo();
        await openAppGpuEngine();
      },
    );
    appGpuEngine.debugLose(forMemory: true);
    hear(GpuRefused('a landing'));
    await pumpEventQueue();
    expect(
      await pollUntil(() => appGpuEngineOpen.value != null),
      isTrue,
      reason: '⛔premise: the next is open',
    );
    await pumpEventQueue();
    expect(written(), hasLength(1), reason: '⛔premise: the first, let go');

    now = now.add(
      EngineRefusals.openAnotherApart - const Duration(seconds: 1),
    );
    final stayedOn = appGpuEngine..debugLose(forMemory: true);
    hear(GpuRefused('a landing'));
    await pumpEventQueue();
    expect(isTheAppsEngine(stayedOn), isTrue, reason: '⛔premise: stays');
    const title =
        "the canvas engine's device went, and none stands in its place";
    expect(written(), hasLength(2));
    expect(written().last, endsWith(title));
    expect(
      writtenUnder(title),
      contains('engine gone=true went=${stayedOn.wentBy.name}'),
    );

    hear(GpuReadFailed('a read'));
    hear(GpuRefused('a frame'));
    await pumpEventQueue();
    expect(written(), hasLength(2), reason: 'the one cause, written once');
  });

  // 🔬Card the-screen-stands-again-but-the-apps-own-pictures-do-not
  // (2026-12-01, the Surface, a driver reset): the engine asked for in place
  // of the one that went would not open, and the file said 「engine none
  // open」 and no more — what refused it went to the console alone.
  group('what an ask for the next engine was refused by is written', () {
    final refusedLine = RegExp(
      r'^engine not opened \d\d:\d\d:\d\d\.\d{3}: Bad state: no device today$',
    );

    /// The app's engine lost, and from then on an opener that refuses
    /// [refusing] asks and opens at the one after them.
    void theAppsEngineLostAndTheNextRefused(int refusing) {
      appGpuEngine.debugLose(forMemory: true);
      var asks = 0;
      debugOpenAppGpuEngineHere = true;
      debugAppGpuEngineOpener = () {
        asks += 1;
        if (asks <= refusing) {
          throw GpuRefused('no device today');
        }
        return GpuEngine.onFirstAdapter();
      };
      addTearDown(() {
        debugAppGpuEngineOpener = null;
        debugOpenAppGpuEngineHere = false;
        // No test leaves the app on an opening that was refused: each
        // ask after it would be told that refusal.
        forgetTheAppsEngineWouldNotOpen();
      });
    }

    test('with none standing, under that loss', () async {
      EngineRefusals.install(
        openAnother: () async {
          letTheGoneAppGpuEngineGo();
          try {
            await openAppGpuEngine();
          } on GpuRefused {
            // Thrown on to the door, on the launch's path: its own pin.
          }
        },
      );
      theAppsEngineLostAndTheNextRefused(1);
      hear(GpuRefused('a landing'));
      await pumpEventQueue();

      // That none opened is the loss's own first line, 「engine none
      // open」.
      const title =
          "the canvas engine's device went, and none stands in its place";
      expect(written().last, endsWith(title));
      expect(
        writtenUnder(title),
        containsAllInOrder(['engine none open', matches(refusedLine)]),
      );
    });

    test('and once one stands, as what it was refused before it stood — '
        'nothing where none was', () async {
      EngineRefusals.install(
        openAnother: () async {
          letTheGoneAppGpuEngineGo();
          try {
            await openAppGpuEngine();
          } on GpuRefused {
            forgetTheAppsEngineWouldNotOpen();
            await openAppGpuEngine();
          }
        },
      );
      theAppsEngineLostAndTheNextRefused(1);
      hear(GpuRefused('a landing'));
      await pumpEventQueue();
      expect(appGpuEngineOpen.value, isNotNull, reason: '⛔premise: it stands');

      const title = 'the next engine was refused before it stood';
      expect(written(), hasLength(2));
      expect(written().last, endsWith(title));
      expect(
        writtenUnder(title),
        containsAllInOrder([
          'engine gone=false went=${GpuDeviceWent.unsaid.name}',
          matches(refusedLine),
        ]),
      );

      // Another loss, a minute on, the next opening at its first ask.
      EngineRefusals.debugClockOverride = () =>
          DateTime.now().add(EngineRefusals.openAnotherApart);
      addTearDown(() => EngineRefusals.debugClockOverride = null);
      theAppsEngineLostAndTheNextRefused(0);
      hear(GpuRefused('a landing'));
      await pumpEventQueue();
      expect(appGpuEngineIsGone, isFalse, reason: '⛔premise: it stands');
      expect(written(), hasLength(3), reason: 'that loss, and no more');
      expect(written().last, endsWith("the canvas engine's device went"));
    });
  });
}
