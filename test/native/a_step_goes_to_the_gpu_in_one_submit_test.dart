import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuEngine;

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/an_app_on_the_glass.dart';

/// 🚨★★★A STEP OF A STROKE GOES TO THE GPU IN ONE SUBMIT, from the pen's
/// sample to the picture seen beneath the window: its dabs, the cel's tiles
/// they land on, the canvas composed again where it moved and shown
/// (`GpuEngine.inOneSubmit`).
///
/// 🗣️유저 2026-12-25 (card the-line-stands-within-ten-ms-of-the-pen): 「펜
/// 따라오는거 1자리수도 가능한가? 진짜 극한으로하면」. ↩️It went in three,
/// each 0.6 to 0.7 ms of the engine's thread on a busy main PC, of the 5.0
/// a step has it: one where the engine was through with the dabs before the
/// app had handed over what comes next, and one for the done a compose asks.
///
/// ⛔Where it is said to be one, and it is not as the app comes
/// ([GpuEngine.saysAsOne] has why, 2026-12-26).
void main() {
  opensTheEnginesScreens();

  setUp(() {
    expect(GpuEngine.saysAsOne, isFalse, reason: 'off as the app comes');
    GpuEngine.saysAsOne = true;
  });
  tearDown(() => GpuEngine.saysAsOne = false);

  testWidgets('🎯each step of a stroke, whatever it reaches', (tester) async {
    final app = await AppOnTheGlass.open(tester, beneath: true);
    // The first makes what the rest are laid on.
    final first = await app.aLine(const Offset(-60, -20));
    await app.frames(2);
    await first.up();
    await app.inRealTime(4);

    final pen = await app.aLine(const Offset(-40, 10));
    app.submitsOfEach.clear();
    for (var move = 0; move < 6; move += 1) {
      await pen.moveBy(
        Offset(move.isEven ? 30 : 3, 4),
        timeStamp: Duration(seconds: 2, milliseconds: 16 * move),
      );
      await tester.idle();
    }

    expect(app.submitsOfEach, List.filled(6, 1));
    await pen.up();
    await app.frames(4);
    await tester.pumpWidget(const SizedBox());
  });
}
