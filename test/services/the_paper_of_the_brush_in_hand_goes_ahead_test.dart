// The paper of the brush in hand goes on the engine once the hand rests
// from picking it, ahead of its first dab (card the-first-stroke-after-
// launch-holds-one-screen-61-ms-on-the-surface): the engine's side is
// pinned in rust/src/kernels/dab/stroke_tests.rs.
import 'dart:typed_data';

import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/brush_mixing_method.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/native/engine_strokes.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:flutter_test/flutter_test.dart';

BrushTipMask _paper(String id) =>
    BrushTipMask(id: id, size: 4, alpha: Uint8List(16)..fillRange(0, 16, 9));

BrushEditCanvasInputSettings _brush(
  BrushTipMask? paper, {
  bool rubs = false,
}) => BrushEditCanvasInputSettings.fromShape(
  BrushShape(
    textureMaskSource: paper,
    mixesGroundColor: rubs,
    mixingMethod: rubs ? BrushMixingMethod.blur : BrushMixingMethod.mix,
  ),
);

void main() {
  setUp(() {
    BrushLiveStrokeRasterizer.papersAtRest = true;
    EngineStrokes.debugForgetPaper();
  });
  tearDown(() {
    BrushLiveStrokeRasterizer.papersAtRest = false;
    EngineStrokes.debugForgetPaper();
  });

  const justShort = Duration(milliseconds: 1);

  testWidgets('the paper the hand rests on goes ahead, once it rests', (
    tester,
  ) async {
    final first = _paper('first');
    final second = _paper('second');
    BrushLiveStrokeRasterizer.readyThePaperOf(() => _brush(first));
    await tester.pump(EngineTileLedger.rest - justShort);
    BrushLiveStrokeRasterizer.readyThePaperOf(() => _brush(second));
    await tester.pump(EngineTileLedger.rest - justShort);
    expect(EngineStrokes.debugPaperAhead, isNull, reason: 'still picking');

    await tester.pump(justShort);
    final ahead = EngineStrokes.debugPaperAhead;
    expect(ahead, isNotNull, reason: 'the hand rested');
    expect(ahead!.blurs, isFalse);

    BrushLiveStrokeRasterizer.readyThePaperOf(() => _brush(first));
    await tester.pump(EngineTileLedger.rest);
    expect(
      identical(EngineStrokes.debugPaperAhead!.paper, ahead.paper),
      isFalse,
      reason: 'the second was the one rested on, then the first',
    );
    BrushLiveStrokeRasterizer.readyThePaperOf(() => _brush(second));
    await tester.pump(EngineTileLedger.rest);
    expect(
      identical(EngineStrokes.debugPaperAhead!.paper, ahead.paper),
      isTrue,
      reason: "a mask's texture is made once",
    );
  });

  testWidgets("a blur brush's paper goes on what rubs", (tester) async {
    BrushLiveStrokeRasterizer.readyThePaperOf(
      () => _brush(_paper('rubbed'), rubs: true),
    );
    await tester.pump(EngineTileLedger.rest);
    expect(EngineStrokes.debugPaperAhead?.blurs, isTrue);
  });

  testWidgets('a brush of no paper leaves none ahead', (tester) async {
    BrushLiveStrokeRasterizer.readyThePaperOf(() => _brush(_paper('gone')));
    await tester.pump(EngineTileLedger.rest);
    expect(EngineStrokes.debugPaperAhead, isNotNull);
    BrushLiveStrokeRasterizer.readyThePaperOf(() => _brush(null));
    await tester.pump(EngineTileLedger.rest);
    expect(EngineStrokes.debugPaperAhead, isNull);
  });

  testWidgets('no launch said so: no timer, no paper', (tester) async {
    BrushLiveStrokeRasterizer.papersAtRest = false;
    BrushLiveStrokeRasterizer.readyThePaperOf(() => _brush(_paper('none')));
    await tester.pump(EngineTileLedger.rest);
    expect(EngineStrokes.debugPaperAhead, isNull);
  });
}
