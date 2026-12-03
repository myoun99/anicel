import 'dart:async';
import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/frame_stats_readout.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_shown_surface.dart';

/// 🔬How many frames of the app's after the one that asked for it a
/// screen's frame is first laid ([ScreenFramesLate]): a frame put up
/// once the GPU has finished it is heard only after the frame that asked
/// has been built, so a step of a stroke laid in a frame shows in the next
/// (브러시/렌더링 12-03, card push-every-hot-path-to-the-gpus-limit 07:3x)
/// — the SCREEN line says it of the device.
void main() {
  opensTheEnginesScreens();

  const shownFirst = 10;
  final surfaces = <GpuSurface>[];

  setUp(() {
    ScreenTexture.debugForgetUps();
    surfaces
      ..clear()
      ..addAll([for (var i = 0; i < 3; i += 1) shownSurfaceOf(4, 4)]);
  });
  tearDown(() {
    ScreenTexture.debugForgetUps();
    FrameStats.reset();
    for (final surface in surfaces) {
      surface.free();
    }
  });

  /// A screen of three surfaces in turn — its frames finished by the GPU as
  /// the test says, each its [gates] in order, or as soon as drawn where
  /// [waits] is false.
  ({ScreenTexture screen, List<Completer<GpuWaited?>> gates}) aScreen({
    bool waits = true,
  }) {
    final gates = <Completer<GpuWaited?>>[];
    final screen = ScreenTexture.debugInTurn(
      {
        for (var i = 0; i < surfaces.length; i += 1)
          shownFirst + i: surfaces[i],
      },
      done: waits
          ? () {
              final gate = Completer<GpuWaited?>();
              gates.add(gate);
              return gate.future;
            }
          : null,
    );
    return (screen: screen, gates: gates);
  }

  test('a frame the GPU finished after its paint is laid by the next frame '
      '— one late', () async {
    final (:screen, :gates) = aScreen();

    screen.present((_) {}, drawnFor: 'here');
    expect(ScreenFramesLate.newest, isEmpty, reason: 'not up yet');
    gates.single.complete();
    await pumpEventQueue();

    expect(ScreenFramesLate.newest, [1]);
  });

  testWidgets('a frame up in the paint that asked for it is laid by that '
      'frame — none late', (tester) async {
    final (:screen, gates: _) = aScreen(waits: false);

    await tester.pumpWidget(
      CustomPaint(painter: _PresentsInItsPaint(screen)),
    );

    expect(ScreenFramesLate.newest, [0]);
  });

  // 🗣️a-block-edge-hover-jumps-its-pictures-near-the-cursor-Q3 (유저
  // 2026-12-04, 「(가) 상한까지만 기다린다」): a frame its paint names a
  // bound for is waited for that long on the thread that paints.
  for (final within in [true, false]) {
    testWidgets('a frame the GPU finishes ${within ? 'within' : 'past'} the '
        'bound its paint names is laid by '
        '${within ? 'that frame — none late, and nobody told' : 'the next — '
                  'one late, and told'}', (tester) async {
      final gates = <Completer<GpuWaited?>>[];
      final bounds = <Duration>[];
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
        doneWithin: (bound) {
          bounds.add(bound);
          return within;
        },
      );
      var told = 0;
      screen.putUp = ({required behind}) => told += 1;
      const bound = Duration(milliseconds: 4);

      await tester.pumpWidget(
        CustomPaint(painter: _PresentsInItsPaint(screen, upWithin: bound)),
      );
      if (!within) {
        expect(screen.showsAFrame, isFalse, reason: 'not up in its paint');
        gates.single.complete();
        await tester.pump();
      }

      expect(bounds, [bound], reason: 'waited for, that long');
      expect(gates, hasLength(within ? 0 : 1));
      expect(screen.showsAFrame, isTrue);
      expect(ScreenFramesLate.newest, [if (within) 0 else 1]);
      expect(told, within ? 0 : 1);
    });
  }

  test('a frame drawn ahead — asked for by no frame — says no '
      'lateness', () async {
    final (:screen, :gates) = aScreen();
    screen.present((_) {}, drawnFor: 'here');
    gates.single.complete();
    await pumpEventQueue();
    final counted = ScreenFramesLate.newest.length;

    expect(screen.drawAhead((_) {}, drawnFor: 'there'), isTrue);
    gates.last.complete();
    await pumpEventQueue();
    expect(screen.putUpAhead(), isTrue, reason: '⛔premise: it went up');

    expect(ScreenFramesLate.newest, hasLength(counted));
  });

  test('a frame let go unseen — one drawn ahead stood up while it was laid '
      '— says no lateness', () async {
    final (:screen, :gates) = aScreen();
    screen.present((_) {}, drawnFor: 'here');
    gates.single.complete();
    await pumpEventQueue();
    final counted = ScreenFramesLate.newest.length;

    expect(screen.drawAhead((_) {}, drawnFor: 'ahead'), isTrue);
    gates.last.complete();
    await pumpEventQueue();
    screen.present((_) {}, drawnFor: 'there');
    expect(gates, hasLength(3), reason: '⛔premise: it is being laid');
    expect(screen.putUpAhead(), isTrue, reason: '⛔premise: it stood up');
    gates.last.complete();
    await pumpEventQueue();

    expect(screen.shownFor, 'ahead', reason: '⛔premise: let go unseen');
    expect(ScreenFramesLate.newest, hasLength(counted));
  });

  testWidgets('the SCREEN line says the p50 and the most of it', (
    tester,
  ) async {
    final (screen: inPaint, gates: _) = aScreen(waits: false);
    await tester.pumpWidget(
      CustomPaint(painter: _PresentsInItsPaint(inPaint)),
    );
    await tester.pumpWidget(
      CustomPaint(painter: _PresentsInItsPaint(inPaint)),
    );
    final (screen: after, :gates) = aScreen();
    after.present((_) {}, drawnFor: 'here');
    gates.single.complete();
    await tester.pump();
    expect(ScreenFramesLate.newest, [0, 0, 1], reason: '⛔premise');

    FrameStats.debugFeed([
      FrameTiming(
        vsyncStart: 0,
        buildStart: 0,
        buildFinish: 1000,
        rasterStart: 1000,
        rasterFinish: 2000,
        rasterFinishWallTime: 2000,
      ),
    ]);
    FrameStats.publish();
    final stats = FrameStats.latest.value!;

    expect((stats.screenLateP50, stats.screenLateMax), (0, 1));
    expect(
      FrameStatsLines.screen(stats).first,
      contains('late p50 0f max 1f'),
    );
  });
}

/// Presents a frame on [screen] as it paints — a box laying its screen —
/// up in that paint where the GPU finishes it [upWithin].
class _PresentsInItsPaint extends CustomPainter {
  _PresentsInItsPaint(this.screen, {this.upWithin});

  final ScreenTexture screen;
  final Duration? upWithin;

  @override
  void paint(Canvas canvas, Size size) =>
      screen.present((_) {}, drawnFor: Object(), upWithin: upWithin);

  @override
  bool shouldRepaint(_PresentsInItsPaint oldDelegate) => true;
}
