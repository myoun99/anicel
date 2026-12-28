// The blur kernels compile on a machine this busy for seconds.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuDabTexture;

import 'package:anicel/src/native/app_gpu_engine.dart' show AppKernels;
import 'package:anicel/src/native/engine_strokes.dart';

GpuDabTexture _paper() =>
    GpuDabTexture(Uint8List(16)..fillRange(0, 16, 9), 4, 4);

/// The paper of the brush in hand is on the engine before its first dab
/// (card the-first-stroke-after-launch-holds-one-screen-61-ms-on-the-
/// surface): on what the next stroke piles or rubs with. That a pile then
/// writes none of it is the engine's (rust/src/kernels/dab/stroke_tests.rs).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => AppKernels.debugCompileHere = false);
  tearDown(() {
    EngineStrokes.debugForgetAhead();
    EngineStrokes.debugForgetBlurs();
  });

  test('the strokes at rest hold the paper picked', () async {
    await EngineStrokes.warm();
    final stroke = EngineStrokes.take();
    EngineStrokes.giveBack(stroke);
    final paper = _paper();
    expect(stroke.debugHolds(paper), isFalse, reason: '⛔premise');

    EngineStrokes.placeAhead([paper], blurs: false);

    expect(stroke.debugHolds(paper), isTrue);
  });

  test('all it reads is held together, however little it held before', () async {
    await EngineStrokes.warm();
    final stroke = EngineStrokes.take();
    EngineStrokes.giveBack(stroke);
    final paper = _paper();
    final tip = GpuDabTexture(Uint8List(1024 * 1024), 1024, 1024);

    EngineStrokes.placeAhead([paper, tip], blurs: false);

    expect(stroke.debugHolds(tip), isTrue);
    expect(stroke.debugHolds(paper), isTrue);
  });

  test('a stroke in hand holds it as it comes to rest', () async {
    await EngineStrokes.warm();
    final stroke = EngineStrokes.take();
    final paper = _paper();
    EngineStrokes.placeAhead([paper], blurs: false);
    expect(stroke.debugHolds(paper), isFalse, reason: 'none is handed one');

    EngineStrokes.giveBack(stroke);

    expect(stroke.debugHolds(paper), isTrue);
  });

  test("a blur brush's goes on the blurs, compiled after it or before",
      () async {
    final before = _paper();
    EngineStrokes.placeAhead([before], blurs: true);
    await EngineStrokes.warmBlurs();
    expect(EngineStrokes.blurs.debugHolds(before), isTrue);

    final after = _paper();
    EngineStrokes.placeAhead([after], blurs: true);
    expect(EngineStrokes.blurs.debugHolds(after), isTrue);
  });
}
