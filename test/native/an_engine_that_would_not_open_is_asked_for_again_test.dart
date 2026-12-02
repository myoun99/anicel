import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/app_kernels_ahead.dart';

import '../helpers/poll_until.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🗣️유저 2026-12-01 (card the-screen-stands-again-but-the-apps-own-
/// pictures-do-not): 「고쳣으면 메시지안뜨고 알아서 재개하는 방향성아닌가?」
/// — the engine the app asks for in place of one whose device went is
/// asked for again where it would not open ([openTheAppsEngineAgain]),
/// the app held behind its wait window all the while, and what each ask
/// was refused by is kept for the file a loss is written in
/// ([appGpuEngineLossLines]).
///
/// 🔬The Surface, a driver reset, 12-01 16:22: the one ask was refused,
/// nothing said by what, and the canvas and the brush's preview never came
/// back — the app stood on no engine for the rest of the run.
///
/// A driver that refuses a device has nothing to stand in for it but an
/// opener that throws ([debugAppGpuEngineOpener]), on this isolate: a
/// test's own closure is no other isolate's to run.
void main() {
  const refusedBy = 'no device today';
  final refusedLine = RegExp(
    r'^engine not opened \d\d:\d\d:\d\d\.\d{3}: Bad state: no device today$',
  );

  /// The lines of what the app's engine says as a device goes that say an
  /// ask to open it was refused.
  List<String> refusals() => [
    for (final line in appGpuEngineLossLines)
      if (line.startsWith('engine not opened ')) line,
  ];

  setUp(() {
    theAppHasNoEngineYet();
    debugOpenAppGpuEngineHere = true;
    addTearDown(() {
      debugAppGpuEngineOpener = null;
      debugOpenAppGpuEngineHere = false;
      debugLetTheAppGo();
      // No test leaves the app on a device that is gone, nor on an
      // opening that was refused: the file after finds none asked for.
      theAppHasNoEngineYet();
    });
  });

  group('the app asking again for an engine in place of one that went', () {
    testWidgets('an engine that would not open is asked for again each '
        'second, the app held all the while — and only once ten seconds of '
        'asks are refused is it let go, on none, the last refusal thrown on '
        'and each one kept', (tester) async {
      var second = 0;
      final askedAt = <int>[];
      debugAppGpuEngineOpener = () {
        askedAt.add(second);
        throw GpuRefused(refusedBy);
      };
      final held = <bool>[];
      void note() => held.add(appEngineGetsReady.value);
      appEngineGetsReady.addListener(note);
      addTearDown(() => appEngineGetsReady.removeListener(note));
      final thrownOn = <Object>[];

      runZonedGuarded(
        () => unawaited(openTheAppsEngineAgain()),
        (error, _) => thrownOn.add(error),
      );
      await tester.pump();
      expect(askedAt, [0]);
      for (second = 1; second < 10; second += 1) {
        await tester.pump(openAskedAgainApart);
        expect(appEngineGetsReady.value, isTrue, reason: 'held at $second s');
      }
      expect(askedAt, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
      expect(held, [true], reason: 'one hold, never let go between asks');
      expect(thrownOn, isEmpty);

      await tester.pump(openAskedAgainApart);
      expect(held, [true, false], reason: 'let go at $openAskedAgainFor');
      expect(askedAt, hasLength(10), reason: 'none asked past it');
      expect(
        thrownOn.single,
        isA<GpuRefused>().having((r) => r.message, 'message', refusedBy),
      );
      expect(appGpuEngineOpen.value, isNull);
      expect(appGpuEngineOpeningsRefused, 10);
      expect(appGpuEngineLossLines.first, 'engine none open');
      expect(refusals(), hasLength(10));
      expect(refusals(), everyElement(matches(refusedLine)));
    });

    test('the ask that opens it ends the asking: the app stands on that '
        'engine, let go once its kernels are compiled, and the engine says '
        'what the asks before it were refused by', () async {
      var asks = 0;
      debugAppGpuEngineOpener = () {
        asks += 1;
        if (asks < 3) {
          throw GpuRefused(refusedBy);
        }
        return GpuEngine.onFirstAdapter();
      };
      final held = <bool>[];
      void note() => held.add(appEngineGetsReady.value);
      appEngineGetsReady.addListener(note);
      addTearDown(() => appEngineGetsReady.removeListener(note));

      await patiently(openTheAppsEngineAgain());
      expect(asks, 3);
      expect(held, [true, false], reason: 'one hold through all three');
      final engine = appGpuEngineOpen.value;
      expect(engine, isNotNull);
      expect(isTheAppsEngine(engine!), isTrue);
      expect(appGpuEngineIsGone, isFalse);
      expect(appGpuEngineOpeningsRefused, 2);
      expect(appGpuEngineLossLines.first, startsWith('engine gone=false '));
      expect(refusals(), hasLength(2));
      expect(refusals(), everyElement(matches(refusedLine)));
    });

    // ⚠️By the clock, and the one pin here that is: an engine that opened
    // is opened by no later ask, so nothing counts the asks past it. Let
    // go in milliseconds where the refusal is thrown on — in ten seconds
    // and more where it is asked again.
    test('a refusal with an engine open is not an opening\'s to ask '
        'again: the app is let go at once', () async {
      final sinceItOpened = Stopwatch();
      // One that refuses all asked of it, by name, from the first: closed.
      // (A device a test marks lost compiles its kernels all the same.)
      debugAppGpuEngineOpener = () {
        final engine = GpuEngine.onFirstAdapter()..close();
        sinceItOpened.start();
        return engine;
      };
      // Before the file's own: what is closed is not lost again.
      addTearDown(letTheGoneAppGpuEngineGo);
      final thrownOn = <Object>[];

      await runZonedGuarded(
        () => patiently(openTheAppsEngineAgain()),
        (error, _) => thrownOn.add(error),
      );
      sinceItOpened.stop();
      await pumpEventQueue();
      expect(appGpuEngineOpen.value, isNotNull, reason: '⛔premise: open');
      expect(
        thrownOn.single,
        isA<GpuRefused>(),
        reason: '⛔premise: its kernels refused',
      );
      expect(sinceItOpened.elapsed, lessThan(openAskedAgainFor ~/ 2));
    });
  });

  group('an opening of the app\'s engine that was refused', () {
    test('is told to each ask after it — and, forgotten, the next ask opens '
        'anew, what the one before was refused by kept', () async {
      var refuses = true;
      var asks = 0;
      debugAppGpuEngineOpener = () {
        asks += 1;
        if (refuses) {
          throw GpuRefused(refusedBy);
        }
        return GpuEngine.onFirstAdapter();
      };

      await expectLater(openAppGpuEngine(), throwsA(isA<GpuRefused>()));
      expect(appGpuEngineOpeningsRefused, 1);
      refuses = false;
      await expectLater(
        openAppGpuEngine(),
        throwsA(isA<GpuRefused>()),
        reason: '⛔premise: kept, as an engine is',
      );
      expect(asks, 1);
      expect(appGpuEngineOpeningsRefused, 1, reason: 'one refusal, told twice');

      forgetTheAppsEngineWouldNotOpen();
      final engine = await openAppGpuEngine();
      expect(asks, 2);
      expect(appGpuEngineOpen.value, same(engine));
      expect(isTheAppsEngine(engine), isTrue);
      expect(appGpuEngineOpeningsRefused, 1);
      expect(refusals().single, matches(refusedLine));
    });

    test('is not forgotten where an engine is there all the same — one '
        'opened by what asked for it without a word', () async {
      var refuses = true;
      debugAppGpuEngineOpener = () =>
          refuses ? throw GpuRefused(refusedBy) : GpuEngine.onFirstAdapter();
      await expectLater(openAppGpuEngine(), throwsA(isA<GpuRefused>()));
      refuses = false;
      final engine = appGpuEngine;

      forgetTheAppsEngineWouldNotOpen();
      expect(isTheAppsEngine(engine), isTrue, reason: 'the app keeps it');
    });

    test('and an opening on its way, refused by nothing, is none to '
        'forget', () async {
      debugAppGpuEngineOpener = GpuEngine.onFirstAdapter;
      final opening = openAppGpuEngine();

      forgetTheAppsEngineWouldNotOpen();
      final engine = await opening;
      expect(isTheAppsEngine(engine), isTrue);
      expect(appGpuEngineOpen.value, same(engine));
      expect(appGpuEngineOpeningsRefused, 0);
    });
  });
}
