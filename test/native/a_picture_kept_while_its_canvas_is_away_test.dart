import 'dart:async';

import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart' show PicturesLeftUp;

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_shown_surface.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// A screen, the gates its frames finish at, and what it told of each put
/// up.
typedef _FramesTheTestFinishes = ({
  ScreenTexture screen,
  List<Completer<GpuWaited?>> gates,
  List<bool> told,
});

/// 🗣️유저 2026-12-01 (card a-dark-grey-frame-shows-for-a-moment-on-coming-
/// back-to-a-tab, Q1): 「떠날 때의 캔버스 그림 한 장을 쥐고 있다가 돌아오면
/// 그 위에 선다」 — the picture the canvas left as its tab was left is kept
/// till the canvas is back, and as ONE picture: the surface up of the
/// screen's three (🔬the Surface's canvas maximized: 36.7 MB of 110.1).
/// The canvas taken down and built again, whole, is
/// `a_canvas_come_back_to_stands_on_what_it_left_test.dart`.
void main() {
  opensTheEnginesScreens();

  const side = 4;
  const sheet = side * side * 4;
  final surfaces = <GpuSurface>[];
  setUp(surfaces.clear);
  tearDown(() {
    for (final surface in surfaces) {
      surface.free();
    }
  });

  /// A screen of three surfaces — shown by the texture ids 7, 8 and 9 in
  /// turn — whose frames the GPU finishes as [done] says, at once where
  /// none is named.
  ScreenTexture aScreen({Future<GpuWaited?> Function()? done}) {
    final three = [for (var i = 0; i < 3; i += 1) shownSurfaceOf(side, side)];
    surfaces.addAll(three);
    return ScreenTexture.debugInTurn({
      for (var i = 0; i < 3; i += 1) 7 + i: three[i],
    }, done: done);
  }

  group('a screen kept to what is up', () {
    test('holds the one surface up: its bytes counted down to it, the '
        'frame up still shown', () {
      final before = ScreenTexture.liveBytes;
      final screen = aScreen()..present((_) {});
      expect(
        (ScreenTexture.liveBytes - before, screen.textureId.value),
        (3 * sheet, 7),
        reason: '⛔premise: three surfaces, the first frame up on the first',
      );

      screen.keepOnlyWhatIsUp();
      expect(
        (ScreenTexture.liveBytes - before, screen.textureId.value),
        (sheet, 7),
        reason: '(bytes held, texture shown)',
      );
      screen.keepOnlyWhatIsUp();
      expect(
        ScreenTexture.liveBytes - before,
        sheet,
        reason: 'kept again, it is counted down once',
      );

      unawaited(screen.free());
      expect(ScreenTexture.liveBytes, before, reason: 'freed, it holds none');
    });

    test('freed, it is kept to nothing', () {
      final before = ScreenTexture.liveBytes;
      final screen = aScreen()..present((_) {});
      unawaited(screen.free());
      screen.keepOnlyWhatIsUp();
      expect(ScreenTexture.liveBytes, before);
    });

    /// A screen whose frames the GPU finishes as the test completes its
    /// [gates] in order, telling [told] of each put up — its first frame
    /// up.
    Future<_FramesTheTestFinishes> aScreenWithAFrameUp() async {
      final gates = <Completer<GpuWaited?>>[];
      final told = <bool>[];
      final screen = aScreen(
        done: () {
          final gate = Completer<GpuWaited?>();
          gates.add(gate);
          return gate.future;
        },
      )..putUp = ({required behind}) => told.add(behind);
      screen.present((_) {});
      gates.single.complete();
      await pumpEventQueue();
      expect(
        (screen.textureId.value, told.length),
        (7, 1),
        reason: '⛔premise: the first frame up',
      );
      return (screen: screen, gates: gates, told: told);
    }

    test('puts up nowhere a frame the GPU was drawing as it was kept — '
        'nor names the surface it was drawn on', () async {
      final (:screen, :gates, :told) = await aScreenWithAFrameUp();
      screen
        ..present((_) {})
        ..keepOnlyWhatIsUp();
      expect(screen.drawnOnLast, isNull);

      gates.last.complete();
      await pumpEventQueue();
      expect(
        (screen.textureId.value, told.length),
        (7, 1),
        reason: 'the frame up stays, the one drawn meanwhile goes up nowhere',
      );
      unawaited(screen.free());
    });

    test('tells no one of a frame the GPU gave up on as it was '
        'kept', () async {
      final reportTo = FlutterError.onError;
      final reported = <FlutterErrorDetails>[];
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = reportTo);
      final (:screen, :gates, :told) = await aScreenWithAFrameUp();
      screen
        ..present((_) {})
        ..keepOnlyWhatIsUp();

      gates.last.completeError(StateError('the device is gone'));
      await pumpEventQueue();
      expect(
        (told.length, reported.length),
        (1, 1),
        reason: '(frames told of, reported)',
      );
      unawaited(screen.free());
    });

    test('draws nothing more — neither a frame asked for nor one '
        'ahead', () {
      final screen = aScreen()
        ..present((_) {})
        ..keepOnlyWhatIsUp();
      final drawn = <String>[];
      screen.present((_) => drawn.add('asked'));
      final ahead = screen.drawAhead(
        (_) => drawn.add('ahead'),
        drawnFor: 'there',
      );
      expect(drawn, isEmpty);
      expect(ahead, isFalse, reason: 'no surface held for one ahead');
      unawaited(screen.free());
    });

    test('lets go of a frame drawn ahead, which was never up: it goes up '
        'nowhere, the frame up still shown', () {
      final screen = aScreen()..present((_) {}, drawnFor: 'here');
      expect(
        (screen.drawAhead((_) {}, drawnFor: 'there'), screen.aheadFor),
        (true, 'there'),
        reason: '⛔premise: a frame drawn ahead, the GPU done with it',
      );

      screen.keepOnlyWhatIsUp();
      expect(
        (
          screen.aheadFor,
          screen.putUpAhead(),
          screen.shownFor,
          screen.textureId.value,
        ),
        (null, false, 'here', 7),
        reason: '(held ahead, put up, shown for, texture shown)',
      );
      unawaited(screen.free());
    });
  });

  group('the canvas\'s picture left up', () {
    /// A frame of the app's drawn — as every call here comes in one: a
    /// screen leaves its picture as its box is taken off, the canvas goes
    /// as its tree is let go of and is back as it is built.
    Future<void> aFrame(WidgetTester tester) {
      tester.binding.scheduleFrame();
      return tester.pump();
    }

    testWidgets('🚨the one left as the canvas went is kept — as the surface '
        'up — till the frame the canvas is back in, and freed after it '
        'where no screen took it', (tester) async {
      final before = ScreenTexture.liveBytes;
      final leftUp = PicturesLeftUp();
      leftUp
        ..left(aScreen()..present((_) {}))
        ..wentAway();
      await aFrame(tester);
      await aFrame(tester);
      expect(
        ScreenTexture.liveBytes - before,
        sheet,
        reason: 'while the canvas is away: the one surface up',
      );

      leftUp.isBack();
      await aFrame(tester);
      expect(
        ScreenTexture.liveBytes,
        before,
        reason: 'the canvas back and no screen of it took the picture: freed '
            'after that frame — not kept for a screen made later',
      );
    });

    testWidgets('taken in the frame the canvas is back in, it is the '
        'taker\'s', (tester) async {
      final before = ScreenTexture.liveBytes;
      final leftUp = PicturesLeftUp();
      final screen = aScreen()..present((_) {});
      leftUp
        ..left(screen)
        ..wentAway();
      await aFrame(tester);

      leftUp.isBack();
      expect(leftUp.take(), same(screen));
      await aFrame(tester);
      expect(
        ScreenTexture.liveBytes - before,
        sheet,
        reason: 'not freed by the frame it was taken in',
      );
      unawaited(screen.free());
    });

    testWidgets('left as the canvas stays, it is freed after the frame it '
        'was left in, whole', (tester) async {
      final before = ScreenTexture.liveBytes;
      PicturesLeftUp().left(aScreen()..present((_) {}));
      await aFrame(tester);
      expect(ScreenTexture.liveBytes, before);
    });

    testWidgets('two left as the canvas went: neither is kept — which stands '
        'for which is not known', (tester) async {
      final before = ScreenTexture.liveBytes;
      PicturesLeftUp()
        ..left(aScreen()..present((_) {}))
        ..left(aScreen()..present((_) {}))
        ..wentAway();
      await aFrame(tester);
      expect(ScreenTexture.liveBytes, before);
    });

    testWidgets('let go of by what held it, what it kept is freed at once — '
        'and what is left in it after', (tester) async {
      final before = ScreenTexture.liveBytes;
      final leftUp = PicturesLeftUp();
      leftUp
        ..left(aScreen()..present((_) {}))
        ..wentAway();
      await aFrame(tester);

      leftUp.dispose();
      expect(ScreenTexture.liveBytes, before, reason: 'what it kept');
      leftUp.left(aScreen()..present((_) {}));
      expect(ScreenTexture.liveBytes, before, reason: 'what is left after');
    });

    testWidgets('gone and back in one frame — the canvas moved —, what no '
        'screen of it took is not kept', (tester) async {
      final before = ScreenTexture.liveBytes;
      PicturesLeftUp()
        ..isBack()
        ..left(aScreen()..present((_) {}))
        ..wentAway();
      await aFrame(tester);
      expect(ScreenTexture.liveBytes, before);
    });

    testWidgets('🚨a picture kept for another canvas lets go of the one kept '
        'before — never two kept at once, whichever projects they are of '
        '(유저 Q2: 「창 전체에 한 장만」)', (tester) async {
      final before = ScreenTexture.liveBytes;
      final first = PicturesLeftUp();
      final second = PicturesLeftUp();
      first
        ..left(aScreen()..present((_) {}))
        ..wentAway();
      await aFrame(tester);
      expect(
        ScreenTexture.liveBytes - before,
        sheet,
        reason: '⛔premise: the first canvas\'s, kept',
      );

      second
        ..left(aScreen()..present((_) {}))
        ..wentAway();
      await aFrame(tester);
      expect(
        ScreenTexture.liveBytes - before,
        sheet,
        reason: 'the second\'s kept, the first\'s let go of',
      );

      first.isBack();
      expect(first.take(), isNull, reason: 'its canvas back on its floor');
      await aFrame(tester);
      second.isBack();
      await aFrame(tester);
      expect(ScreenTexture.liveBytes, before);
    });

    testWidgets('told again that its canvas went, it keeps the one it '
        'keeps', (tester) async {
      final before = ScreenTexture.liveBytes;
      final leftUp = PicturesLeftUp();
      addTearDown(leftUp.dispose);
      leftUp
        ..left(aScreen()..present((_) {}))
        ..wentAway();
      await aFrame(tester);

      leftUp.wentAway();
      await aFrame(tester);
      expect(ScreenTexture.liveBytes - before, sheet);
    });

    // ⚠️Last: it loses the app's engine, and what follows finds the next.
    testWidgets('🚨kept while the canvas is away, it is let go of as the app '
        'lets go of the engine it was left on — as a screen\'s own texture '
        'is', (tester) async {
      final before = ScreenTexture.liveBytes;
      final leftUp = PicturesLeftUp();
      addTearDown(leftUp.dispose);
      leftUp
        ..left(aScreen()..present((_) {}))
        ..wentAway();
      await aFrame(tester);
      expect(
        ScreenTexture.liveBytes - before,
        sheet,
        reason: '⛔premise: kept while the canvas is away',
      );

      theAppsEngineLostAndLetGo();
      expect(ScreenTexture.liveBytes, before);
    });
  });
}
