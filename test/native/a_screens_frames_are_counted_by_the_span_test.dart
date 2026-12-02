import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/stroke_by_the_span.dart';
import 'package:anicel/src/native/screen_texture.dart';

/// 🔬A SCREEN'S FRAMES ARE COUNTED BY THE SPAN OF THE NEWEST STROKE
/// ([StrokeByTheSpan]): each asked for, each begun, each put up — whether
/// or not anything times the engine or reads the frame statistics.
///
/// Card the-first-stroke-on-a-cel-just-moved-to-stalls-a-fifth-of-a-second
/// (검증/서피스 2026-12-01 21:38): a line stood at a quarter till its pen
/// lifted, the debug window shut — and whether the screen was asked for no
/// frame, began none, or put none up through those spans is what tells a
/// stroke that sent nothing from a screen that drew nothing.
///
/// ⛔One turned back for want of a surface is the turn rule's to count
/// (a_screen_draws_on_no_surface_flutter_may_still_read_test.dart): a
/// screen on a test's surface takes it always.
void main() {
  const span = StrokeByTheSpan.spanMicros;
  const pressedAt = 5000000;
  var now = pressedAt;
  late GpuEngine engine;

  setUp(() {
    engine = GpuEngine.onFirstAdapter();
    now = pressedAt;
    StrokeByTheSpan.debugMicros = () => now;
    StrokeByTheSpan.forget();
  });
  tearDown(() {
    StrokeByTheSpan.debugMicros = null;
    StrokeByTheSpan.forget();
    engine.close();
  });

  test('a frame asked for, begun and put up is counted at each, in the span '
      'it fell in — one asked while another is drawn begins none', () async {
    final surface = ScreenTexture.surfaceOf(engine, 4, 4);
    final finishes = <Completer<GpuWaited?>>[];
    final screen = ScreenTexture.debugOnSurface(
      surface,
      done: () {
        finishes.add(Completer<GpuWaited?>());
        return finishes.last.future;
      },
    );
    addTearDown(() async {
      await screen.free();
      surface.free();
    });
    final ups = <bool>[];
    screen.putUp = ({required behind}) => ups.add(behind);
    StrokeByTheSpan.pressed();

    screen.present((_) {});
    now = pressedAt + span;
    screen.present((_) {});
    expect(StrokeByTheSpan.counted(StrokeDid.asked).take(3), [1, 1, 0]);
    expect(StrokeByTheSpan.counted(StrokeDid.begun).take(3), [1, 0, 0]);
    expect(
      StrokeByTheSpan.counted(StrokeDid.up),
      everyElement(0),
      reason: 'the GPU has not finished it',
    );

    now = pressedAt + span * 2;
    finishes.single.complete(null);
    await pumpEventQueue();
    expect(ups, [true], reason: '⛔premise: up, another asked meanwhile');
    expect(StrokeByTheSpan.counted(StrokeDid.up).take(3), [0, 0, 1]);
  });
}
