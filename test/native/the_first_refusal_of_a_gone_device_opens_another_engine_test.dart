import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_refusals.dart';

import '../helpers/poll_until.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
/// 않고 새 장치를 열어 사본으로 되살린다」 — the first refusal heard of a
/// device that is gone is where the app learns that it went
/// ([EngineRefusals]): it opens another engine in its place, once a
/// device, and says that the device started again and why
/// (🗣️a-lost-gpu-device-keeps-the-unsaved-tiles-Q1, 유저 2026-11-11) in
/// place of a refusal.
///
/// Told as a refusal is — 🗣️gpu-canonical-store-Q14: once a cause — are a
/// device that goes within a minute of the last opening
/// (🗣️a-lost-gpu-device-keeps-the-unsaved-tiles-Q2, 유저 2026-11-13: 「1분
/// 안에 또 꺼지면 되살리지 않는다」) and one in whose place no engine stands.
///
/// How the app opens one is stood in for ([EngineRefusals.install]): the
/// launch's own path is pinned where a session goes on by it
/// (`a_session_goes_on_once_the_app_opens_another_engine_test.dart`).
///
/// On the app's own engine, which each test loses: the one after it finds
/// the next.
void main() {
  late int tellings;
  late int startedAgain;
  late int asked;
  late DateTime now;
  void countATelling() => tellings += 1;
  void countAStart() => startedAgain += 1;

  setUp(() {
    (tellings, startedAgain, asked) = (0, 0, 0);
    now = DateTime(2026, 11, 13, 12);
    final reported = FlutterError.onError;
    final uncaught = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = reported;
      PlatformDispatcher.instance.onError = uncaught;
      EngineRefusals.told.removeListener(countATelling);
      EngineRefusals.openedAnother.removeListener(countAStart);
      EngineRefusals.debugClockOverride = null;
      EngineRefusals.debugForget();
      // No test leaves the app on a device that is gone.
      letTheGoneAppGpuEngineGo();
    });
    FlutterError.onError = (_) {};
    PlatformDispatcher.instance.onError = (_, _) => true;
    EngineRefusals.debugClockOverride = () => now;
    EngineRefusals.told.addListener(countATelling);
    EngineRefusals.openedAnother.addListener(countAStart);
  });

  /// Both doors watched, the app opening another engine as [open] does —
  /// once the one that is gone is let go, as the launch's path lets it.
  void opening(Future<void> Function() open) => EngineRefusals.install(
    openAnother: () {
      asked += 1;
      letTheGoneAppGpuEngineGo();
      return open();
    },
  );

  /// The app's device gone for want of memory — the one cause a test can
  /// name — and the word of it heard already.
  GpuEngine theAppsDeviceGone() {
    final gone = appGpuEngine..debugLose(forMemory: true);
    expect(appGpuEngineIsGone, isTrue, reason: '⛔premise: it is gone');
    return gone;
  }

  void report(Object refused) =>
      FlutterError.reportError(FlutterErrorDetails(exception: refused));

  /// [refused] reported as what caught it reports it, and all it set off
  /// through.
  Future<void> heard(Object refused) async {
    report(refused);
    await pumpEventQueue();
  }

  test('the first refusal heard of a device that is gone opens another '
      'engine in its place — once, after the turn it is heard in — and '
      'the app says that it stands on it, and why the one before went: no '
      'refusal is told, nor of what is refused meanwhile', () async {
    final mayStand = Completer<void>();
    opening(() async {
      await mayStand.future;
      await openAppGpuEngine();
    });
    final gone = theAppsDeviceGone();

    report(GpuReadFailed('a read'));
    expect(asked, 0, reason: 'heard in a paint, as well');
    await null;
    expect(asked, 1);
    expect(isTheAppsEngine(gone), isFalse, reason: '⛔premise: let go');

    // What was on its way on the engine let go is refused as it ends, at
    // either door: that one loss.
    await heard(GpuRefused('a landing'));
    PlatformDispatcher.instance.onError!(
      GpuReadFailed('a copy'),
      StackTrace.empty,
    );
    await pumpEventQueue();
    expect(asked, 1);
    expect(startedAgain, 0, reason: 'not before it stands');

    mayStand.complete();
    await untilTheNextIsOpen();
    expect(startedAgain, 1);
    expect(
      EngineRefusals.wentBy,
      GpuDeviceWent.memory,
      reason: 'asked of the engine that went, before it was let go',
    );
    expect(tellings, 0);

    // The device the app stands on is there: what it refuses is told.
    await heard(GpuRefused('no room'));
    expect((asked, startedAgain, tellings), (1, 1, 1));
  });

  // 🗣️a-late-refusal-of-a-let-go-engine-shows-the-restart-window: a job on
  // the engine let go that ends after the app stands on the next — an
  // import's cut, a bake, a save's read — is refused as it ends, and the
  // app has said it started again: two answers of the user's say once
  // (gpu-canonical-store-Q14 · (C3)-Q1).
  test('a refusal of the device that went, heard once the app stands on '
      'another — a job of the engine let go, ending late — is told of no '
      'more: the app said it started again, and says nothing else', () async {
    opening(openAppGpuEngine);
    final gone = theAppsDeviceGone();
    await heardTillTheNextIsOpen(GpuReadFailed('a read'));
    expect((asked, startedAgain, tellings), (1, 1, 0), reason: '⛔premise');
    expect(isTheAppsEngine(gone), isFalse, reason: '⛔premise: let go');

    Object? late;
    try {
      GpuStampPicture(gone, Uint8List(4), 1, 1).pixels();
    } on GpuRefused catch (refused) {
      late = refused;
    }
    // Of a gone device: its read, or — the engine closed once its ledger
    // was through — the closed engine's refusal, which says so as well.
    expect(
      late,
      isA<GpuRefused>().having((r) => r.ofAGoneDevice, 'ofAGoneDevice', true),
      reason: '⛔premise: refused',
    );
    await heard(late!);
    expect((asked, startedAgain, tellings), (1, 1, 0));

    // The device the app stands on is there: what it refuses is told.
    await heard(GpuRefused('no room'));
    expect((asked, startedAgain, tellings), (1, 1, 1));
  });

  test('a device that goes within a minute of that opening is told as a '
      'refusal is — one cause, whatever is refused for it, and a cause of '
      'its own — and the app opens none more for it till the minute is '
      'through; the cause is told of the next device again', () async {
    opening(openAppGpuEngine);
    await heard(GpuReadFailed('a read the device refused'));
    expect(tellings, 1, reason: '⛔premise: a cause by its type');

    theAppsDeviceGone();
    await heardTillTheNextIsOpen(GpuReadFailed('a read'));
    expect((asked, startedAgain, tellings), (1, 1, 1));

    now = now.add(
      EngineRefusals.openAnotherApart - const Duration(seconds: 1),
    );
    final lost = theAppsEngineLost();
    await heard(GpuReadFailed('a read'));
    expect(asked, 1, reason: 'none more');
    expect(tellings, 2, reason: 'not the cause its type was');
    await heard(GpuRefused('a landing'));
    await heard(GpuReadFailed('a save'));
    expect(tellings, 2, reason: 'one cause');
    expect(isTheAppsEngine(lost), isTrue, reason: 'the app stays on it');
    // What a lost device raises is no test's to answer for: each use of
    // what was made on it raises one.
    expect(debugTakeAppGpuEngineNoted(), isNull);
    expect(lost.debugTakeNoted(), isNotNull, reason: '⛔premise');

    now = now.add(const Duration(seconds: 1));
    await heardTillTheNextIsOpen(GpuRefused('a frame'));
    expect((asked, startedAgain, tellings), (2, 2, 2));
    expect(EngineRefusals.wentBy, GpuDeviceWent.unsaid, reason: 'destroyed');

    now = now.add(const Duration(seconds: 59));
    theAppsDeviceGone();
    await heard(GpuRefused('a frame'));
    expect(asked, 2);
    expect(tellings, 3, reason: 'another device: its cause is told again');
  });

  test('a device in whose place no engine stands is told as a refusal is, '
      'and the app does not say it started again: where none was opened, '
      'and where the one opened went as it was made ready', () async {
    var opensOne = false;
    opening(() async {
      if (opensOne) {
        (await openAppGpuEngine()).debugLose(forMemory: true);
      }
    });
    theAppsDeviceGone();
    await heard(GpuReadFailed('a read'));
    expect((asked, startedAgain, tellings), (1, 0, 1));
    expect(EngineRefusals.wentBy, GpuDeviceWent.unsaid);

    now = now.add(EngineRefusals.openAnotherApart);
    opensOne = true;
    theAppsDeviceGone();
    await heardTillTheNextIsOpen(GpuReadFailed('a read'));
    expect(appGpuEngineIsGone, isTrue, reason: '⛔premise: gone as made');
    expect((asked, startedAgain), (2, 0));
    expect(tellings, 1, reason: 'the one cause, told already');
    expect(EngineRefusals.wentBy, GpuDeviceWent.unsaid);
  });

  // 🗣️관제 2026-12-01 16:51 (card the-screen-stands-again-but-the-apps-
  // own-pictures-do-not): 「Q2 는 되살아난 직후에 또 꺼지는 경우의 법이다
  // … 시계는 선 때에 찍는다」. ↩️The minute was counted from the ask: an
  // opening that was refused, no device made, kept the next device that
  // went from being brought back.
  test('an ask that opened no engine does not count for the minute: a '
      'device that goes after it is brought back, and the minute is '
      'counted from the engine that opened', () async {
    var opensOne = false;
    opening(() async {
      if (opensOne) {
        await openAppGpuEngine();
      }
    });
    theAppsDeviceGone();
    await heard(GpuReadFailed('a read'));
    expect(
      (asked, startedAgain, tellings),
      (1, 0, 1),
      reason: '⛔premise: none opened',
    );

    // The clock stands: the app comes by an engine another way — what
    // asks for it opens one —, and that one goes.
    opensOne = true;
    theAppsDeviceGone();
    await heardTillTheNextIsOpen(GpuReadFailed('a read'));
    expect((asked, startedAgain), (2, 1));

    final lost = theAppsEngineLost();
    await heard(GpuReadFailed('a read'));
    expect(asked, 2, reason: 'within the minute of one that opened');
    expect(isTheAppsEngine(lost), isTrue);
    expect(lost.debugTakeNoted(), isNotNull, reason: '⛔premise');
  });

  // ⚠️What the minute is there to stop: the app stays on an engine gone
  // as it was made ready, and every refusal after would open the next —
  // a wait window and a device at each.
  test('an engine whose device went as it was made ready counts for '
      'the minute: that is a device gone again', () async {
    opening(() async {
      (await openAppGpuEngine()).debugLose(forMemory: true);
    });
    theAppsDeviceGone();
    await heardTillTheNextIsOpen(GpuReadFailed('a read'));
    expect(appGpuEngineIsGone, isTrue, reason: '⛔premise: gone as made');
    expect((asked, startedAgain), (1, 0));

    await heard(GpuRefused('a frame'));
    await heard(GpuReadFailed('a read'));
    expect(asked, 1, reason: 'no more within the minute');
  });

  test('an opening that fails leaves the door hearing', () async {
    final escaped = <Object>[];
    var fails = true;
    opening(() async {
      if (fails) {
        throw StateError('no path');
      }
      await openAppGpuEngine();
    });
    theAppsDeviceGone();
    await runZonedGuarded(
      () => heard(GpuReadFailed('a read')),
      (error, _) => escaped.add(error),
    );
    expect(escaped.single, isStateError);
    expect((asked, startedAgain, tellings), (1, 0, 0));

    now = now.add(EngineRefusals.openAnotherApart);
    fails = false;
    theAppsDeviceGone();
    await heardTillTheNextIsOpen(GpuReadFailed('a read'));
    expect((asked, startedAgain), (2, 1));
  });

  // 🗣️a-lost-gpu-leaves-the-window-unpainted-Q1: the save of 「저장하고 다시
  // 시작」 reads the drawings back from the canvas engine, whose device a
  // reset takes with the screen's — and it cannot wait to hear a refusal.
  test('what cannot wait to hear a refusal stands on an engine not gone: '
      'another opened in place of the gone one, as a refusal opens it, '
      'and awaited till it stands — the one opening, never a second; on '
      'an engine not gone it opens none', () async {
    final mayStand = Completer<void>();
    opening(() async {
      await mayStand.future;
      await openAppGpuEngine();
    });
    await EngineRefusals.standOnAnEngineNotGone();
    expect(asked, 0, reason: 'not gone');

    final gone = theAppsDeviceGone();
    var stood = false;
    unawaited(
      EngineRefusals.standOnAnEngineNotGone().then((_) => stood = true),
    );
    // Asked again in the same turn — the next project's save — while the
    // gone engine is still the app's: the one opening.
    var alsoStood = false;
    unawaited(
      EngineRefusals.standOnAnEngineNotGone().then((_) => alsoStood = true),
    );
    expect(asked, 0, reason: 'not in the turn it is asked in');
    await null;
    expect(asked, 1, reason: 'after the turn, as a refusal opens one');
    expect(isTheAppsEngine(gone), isFalse, reason: '⛔premise: let go');
    await heard(GpuReadFailed('a read on the way'));
    var thenStood = false;
    unawaited(
      EngineRefusals.standOnAnEngineNotGone().then((_) => thenStood = true),
    );
    await pumpEventQueue();
    expect(asked, 1, reason: 'the one opening');
    expect(
      (stood, alsoStood, thenStood),
      (false, false, false),
      reason: 'not before it stands',
    );

    mayStand.complete();
    await untilTheNextIsOpen();
    expect((stood, alsoStood, thenStood), (true, true, true));
    expect((asked, startedAgain, tellings), (1, 1, 0));
    expect(appGpuEngineIsGone, isFalse);
  });

  test('within a minute of the last opening it opens none, and the app '
      'stays on the gone engine, as a refusal leaves it', () async {
    opening(openAppGpuEngine);
    theAppsDeviceGone();
    await heardTillTheNextIsOpen(GpuReadFailed('a read'));
    expect(asked, 1, reason: '⛔premise');

    now = now.add(const Duration(seconds: 30));
    final lost = theAppsEngineLost();
    await EngineRefusals.standOnAnEngineNotGone();
    expect(asked, 1);
    expect(isTheAppsEngine(lost), isTrue);
    expect(lost.debugTakeNoted(), isNotNull, reason: '⛔premise');
  });
}

/// Once the app's next engine is open and all that sets off is through —
/// an engine opens off this isolate, in its own time.
Future<void> untilTheNextIsOpen() async {
  expect(
    await pollUntil(() => appGpuEngineOpen.value != null),
    isTrue,
    reason: 'never open',
  );
  await pumpEventQueue();
}

/// [refused] reported as what caught it reports it, and the engine that
/// sets off open ([untilTheNextIsOpen]).
Future<void> heardTillTheNextIsOpen(Object refused) async {
  FlutterError.reportError(FlutterErrorDetails(exception: refused));
  await pumpEventQueue();
  await untilTheNextIsOpen();
}
