import 'dart:async';

import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/native/screen_turns.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_shown_surface.dart';

/// 🚨A FRAME DRAWN AHEAD OF WHERE A SCREEN WILL STAND IS UP THE MOMENT IT
/// STANDS THERE — drawn on a surface Flutter does not show, held out of the
/// turn, and up only when told ([ScreenTexture.putUpAhead]).
///
/// 🔬Card a-page-turn-while-playing-takes-a-long-frame-on-the-surface
/// (관제 12-01): a playing run's page turn laid its page in the frame it
/// turned in, and every row of that frame drew its cells itself till the
/// GPU had finished it — 53–78 pictures sent up in one frame, 21–53 ms on
/// the Surface Pro 11.
void main() {
  opensTheEnginesScreens();

  group('a frame drawn ahead', () {
    const shownFirst = 10;
    final reportTo = FlutterError.onError;
    final reported = <FlutterErrorDetails>[];
    final surfaces = <GpuSurface>[];

    setUp(() {
      reported.clear();
      FlutterError.onError = reported.add;
      surfaces
        ..clear()
        ..addAll([for (var i = 0; i < 3; i += 1) shownSurfaceOf(4, 4)]);
    });
    tearDown(() {
      FlutterError.onError = reportTo;
      for (final surface in surfaces) {
        surface.free();
      }
    });

    /// A screen of three surfaces, shown by ids 10, 11 and 12, whose frames
    /// the GPU finishes as the test says — each its [gates] in order.
    ({ScreenTexture screen, List<Completer<GpuWaited?>> gates}) aScreen() {
      final gates = <Completer<GpuWaited?>>[];
      final screen = ScreenTexture.debugInTurn(
        {
          for (var i = 0; i < surfaces.length; i += 1)
            shownFirst + i: surfaces[i],
        },
        done: () {
          final gate = Completer<GpuWaited?>();
          gates.add(gate);
          return gate.future;
        },
      );
      return (screen: screen, gates: gates);
    }

    test('🎯is not shown till it is put up, and is up the moment it '
        'is', () async {
      final (:screen, :gates) = aScreen();
      screen.present((_) {}, drawnFor: 'here');
      gates.single.complete();
      await pumpEventQueue();
      final up = screen.textureId.value;
      GpuSurface? drawnOn;

      expect(
        screen.drawAhead((next) => drawnOn = next, drawnFor: 'there'),
        isTrue,
      );

      expect(drawnOn, isNotNull);
      expect(
        identical(drawnOn, surfaces[up - shownFirst]),
        isFalse,
        reason: 'not on the surface Flutter shows',
      );
      expect(screen.shownFor, 'here', reason: 'the frame up stands');
      expect(screen.textureId.value, up);
      expect(screen.aheadFor, isNull, reason: 'the GPU has not finished it');
      expect(screen.putUpAhead(), isFalse);
      expect(screen.shownFor, 'here');

      gates.last.complete();
      await pumpEventQueue();

      expect(screen.aheadFor, 'there');
      expect(screen.shownFor, 'here', reason: 'finished, and still not up');
      expect(screen.putUpAhead(), isTrue);
      expect(screen.shownFor, 'there');
      expect(
        identical(surfaces[screen.textureId.value - shownFirst], drawnOn),
        isTrue,
        reason: 'Flutter shows the surface it was drawn on',
      );
      expect(screen.aheadFor, isNull, reason: 'up, it is held no more');
    });

    test('a frame being laid as it is put up is let go of unseen once the '
        'GPU has finished it', () async {
      final (:screen, :gates) = aScreen();
      screen.drawAhead((_) {}, drawnFor: 'there');
      gates.single.complete();
      await pumpEventQueue();
      screen.present((_) {}, drawnFor: 'here');

      expect(screen.putUpAhead(), isTrue);
      final up = screen.textureId.value;
      gates.last.complete();
      await pumpEventQueue();

      expect(screen.shownFor, 'there');
      expect(screen.textureId.value, up);
    });

    test('none is drawn while a frame is being laid, nor while one is held, '
        'nor on a screen of one surface', () async {
      final (:screen, :gates) = aScreen();
      screen.present((_) {}, drawnFor: 'here');

      expect(screen.drawAhead((_) {}, drawnFor: 'there'), isFalse);

      gates.single.complete();
      await pumpEventQueue();
      expect(screen.drawAhead((_) {}, drawnFor: 'there'), isTrue);
      expect(screen.drawAhead((_) {}, drawnFor: 'further'), isFalse);

      final alone = ScreenTexture.debugOnSurface(surfaces.first);
      expect(alone.drawAhead((_) {}, drawnFor: 'there'), isFalse);
      unawaited(alone.free());
    });

    test('let go of, it is never up, and the next is drawn in its '
        'place', () async {
      final (:screen, :gates) = aScreen();
      screen.drawAhead((_) {}, drawnFor: 'there');
      gates.single.complete();
      await pumpEventQueue();

      screen.letGoOfAhead();

      expect(screen.aheadFor, isNull);
      expect(screen.putUpAhead(), isFalse);
      expect(screen.drawAhead((_) {}, drawnFor: 'further'), isTrue);
    });

    test('says when the GPU is through with it, or refused it', () async {
      final (:screen, :gates) = aScreen();
      var whole = 0;
      GpuSurface? drawnOn;
      screen.drawAhead(
        (next) => drawnOn = next,
        drawnFor: 'there',
        whole: () => whole += 1,
      );
      await pumpEventQueue();
      expect(whole, 0);
      expect(screen.aheadOn, isNull);

      gates.single.complete();
      await pumpEventQueue();
      expect(whole, 1);
      expect(screen.aheadOn, same(drawnOn));

      screen.letGoOfAhead();
      expect(screen.aheadOn, isNull);
      screen.drawAhead(
        (_) {},
        drawnFor: 'refused',
        whole: () => whole += 1,
      );
      gates.last.completeError(GpuRefused('the GPU did not finish'));
      await pumpEventQueue();
      expect(whole, 2);
      expect(reported, hasLength(1));
    });

    test('says when the frame being laid is laid no longer: up, or '
        'refused', () async {
      final (:screen, :gates) = aScreen();
      expect(screen.laidThen, isNull);
      for (final (index, refused) in [false, true].indexed) {
        screen.present((_) {}, drawnFor: 'here');
        var laid = false;
        unawaited(screen.laidThen!.then((_) => laid = true));
        await pumpEventQueue();
        expect(laid, isFalse);

        refused
            ? gates[index].completeError(
                GpuRefused('the GPU did not finish'),
              )
            : gates[index].complete();
        await pumpEventQueue();

        expect(laid, isTrue);
        expect(screen.laidThen, isNull);
      }
    });

    test('a screen let go of while a frame is laid has none to wait '
        'for', () async {
      final (:screen, :gates) = aScreen();
      screen.present((_) {}, drawnFor: 'here');
      unawaited(screen.free());
      gates.single.complete();
      await pumpEventQueue();

      expect(screen.laidThen, isNull);
    });

    test('a screen whose frames are shown as they are drawn says so at '
        'once', () {
      final screen = ScreenTexture.debugInTurn({
        for (var i = 0; i < surfaces.length; i += 1)
          shownFirst + i: surfaces[i],
      });
      var whole = 0;

      screen.drawAhead((_) {}, drawnFor: 'there', whole: () => whole += 1);

      expect(whole, 1);
      expect(screen.aheadFor, 'there');
    });

    test('put up, it is what the screen was drawn on last, and stands for '
        'what it is told', () async {
      final (:screen, :gates) = aScreen();
      GpuSurface? drawnOn;
      screen.drawAhead((next) => drawnOn = next, drawnFor: 'there');
      gates.single.complete();
      await pumpEventQueue();
      expect(screen.drawnOnLast, isNot(same(drawnOn)));

      expect(screen.putUpAhead(standingFor: 'there, by now'), isTrue);

      expect(screen.shownFor, 'there, by now');
      expect(screen.drawnOnLast, same(drawnOn));
    });

    test('one whose drawing throws is held no more', () {
      final (:screen, gates: _) = aScreen();

      expect(
        () => screen.drawAhead(
          (_) => throw StateError('no picture'),
          drawnFor: 'there',
        ),
        throwsStateError,
      );

      expect(screen.drawAhead((_) {}, drawnFor: 'further'), isTrue);
    });

    test('one the GPU could not finish is reported and let go of', () async {
      final (:screen, :gates) = aScreen();
      screen.drawAhead((_) {}, drawnFor: 'there');

      gates.single.completeError(GpuRefused('the GPU did not finish'));
      await pumpEventQueue();

      expect(reported, hasLength(1));
      expect(screen.aheadFor, isNull);
      expect(screen.putUpAhead(), isFalse);
      expect(screen.drawAhead((_) {}, drawnFor: 'again'), isTrue);
    });
  });

  group('the surface a frame ahead is on', () {
    test('🎯is drawn on by no frame of the turn till it is up or let go '
        'of', () {
      var now = 0;
      final turns = ScreenTurns(
        3,
        unread: (_) => 0,
        micros: () => now,
        counted: ScreenWaits(),
      )..shown(0, 0);
      final held = turns.take(1)!;
      turns.hold(held);
      var shown = 0;

      for (var frame = 3; frame <= 300; frame += 3) {
        now = frame * 16667;
        final next = turns.take(frame);
        expect(next, isNotNull, reason: 'two surfaces go on in turn: $frame');
        expect(next, isNot(held), reason: 'frame $frame');
        expect(next, isNot(shown));
        turns.shown(next!, frame);
        shown = next;
      }

      turns.shown(held, 303);
      expect(turns.held, isNull, reason: 'up, it is in the turn again');

      turns.hold(turns.take(306)!);
      turns.release();
      expect(turns.held, isNull);
    });
  });
}
