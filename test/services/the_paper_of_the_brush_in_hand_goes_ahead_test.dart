// The paper and the tips of the brush in hand go on the engine once the hand
// rests from picking it, ahead of its first dab (card the-first-stroke-after-
// launch-holds-one-screen-61-ms-on-the-surface): the engine's side is
// pinned in rust/src/kernels/dab/stroke_tests.rs.
import 'dart:typed_data';

import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/brush_mixing_method.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/native/engine_strokes.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuDabTexture;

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
    BrushLiveStrokeRasterizer.readsAtRest = true;
    EngineStrokes.debugForgetAhead();
  });
  tearDown(() {
    BrushLiveStrokeRasterizer.readsAtRest = false;
    EngineStrokes.debugForgetAhead();
  });

  const justShort = Duration(milliseconds: 1);

  testWidgets('the paper the hand rests on goes ahead, once it rests', (
    tester,
  ) async {
    final first = _paper('first');
    final second = _paper('second');
    BrushLiveStrokeRasterizer.readyTheReadsOf(() => _brush(first));
    await tester.pump(EngineTileLedger.rest - justShort);
    BrushLiveStrokeRasterizer.readyTheReadsOf(() => _brush(second));
    await tester.pump(EngineTileLedger.rest - justShort);
    expect(EngineStrokes.debugAhead, isNull, reason: 'still picking');

    await tester.pump(justShort);
    final ahead = EngineStrokes.debugAhead;
    expect(ahead, isNotNull, reason: 'the hand rested');
    expect(ahead!.blurs, isFalse);

    BrushLiveStrokeRasterizer.readyTheReadsOf(() => _brush(first));
    await tester.pump(EngineTileLedger.rest);
    expect(
      identical(EngineStrokes.debugAhead!.textures.single, ahead.textures.single),
      isFalse,
      reason: 'the second was the one rested on, then the first',
    );
    BrushLiveStrokeRasterizer.readyTheReadsOf(() => _brush(second));
    await tester.pump(EngineTileLedger.rest);
    expect(
      identical(EngineStrokes.debugAhead!.textures.single, ahead.textures.single),
      isTrue,
      reason: "a mask's texture is made once",
    );
  });

  testWidgets("a blur brush's paper goes on what rubs", (tester) async {
    BrushLiveStrokeRasterizer.readyTheReadsOf(
      () => _brush(_paper('rubbed'), rubs: true),
    );
    await tester.pump(EngineTileLedger.rest);
    expect(EngineStrokes.debugAhead?.blurs, isTrue);
  });

  testWidgets('a brush of no paper leaves none ahead', (tester) async {
    BrushLiveStrokeRasterizer.readyTheReadsOf(() => _brush(_paper('gone')));
    await tester.pump(EngineTileLedger.rest);
    expect(EngineStrokes.debugAhead, isNotNull);
    BrushLiveStrokeRasterizer.readyTheReadsOf(() => _brush(null));
    await tester.pump(EngineTileLedger.rest);
    expect(EngineStrokes.debugAhead, isNull);
  });

  // Card a-big-tip-picture-is-kept-at-256-and-lays-blurred-at-its-own-size
  // (2026-12-27): a tip kept at 1024 a side took a first pile 22 ms.
  group('its tips go with it', () {
    BrushTipMask tip(String id) => BrushTipMask(
      id: id,
      size: 16,
      alpha: Uint8List(16 * 16)..fillRange(0, 16 * 16, 9),
      lesser: BrushTipMask(
        id: id,
        size: 8,
        alpha: Uint8List(8 * 8)..fillRange(0, 8 * 8, 9),
      ),
    );

    Future<List<GpuDabTexture>> aheadOf(
      WidgetTester tester,
      List<BrushTipMask> tips, {
      double size = 16,
      BrushTipMask? paper,
      BrushAntiAlias antiAlias = BrushAntiAlias.none,
    }) async {
      BrushLiveStrokeRasterizer.readyTheReadsOf(
        () => BrushEditCanvasInputSettings.fromShape(
          BrushShape(
            tips: tips,
            size: size,
            textureMaskSource: paper,
            antiAlias: antiAlias,
          ),
        ),
      );
      await tester.pump(EngineTileLedger.rest);
      return EngineStrokes.debugAhead!.textures;
    }

    testWidgets('every one of them, and the paper', (tester) async {
      final ahead = await aheadOf(tester, [
        tip('one'),
        tip('two'),
      ], paper: _paper('under'));
      expect(ahead.length, 5, reason: 'a paper, and two tips at two sizes');
      expect(ahead.toSet().length, 5);
    });

    // A paper is tiled from its picture alone, a tip read as its square.
    testWidgets('one picture as both goes as what each reads', (tester) async {
      final both = tip('both');
      final ahead = await aheadOf(tester, [both], paper: both);
      expect(ahead.length, 3);
      expect(ahead.toSet().length, 3);
    });

    testWidgets('as large as the brush lays it, and each smaller', (
      tester,
    ) async {
      final one = tip('one');
      final whole = await aheadOf(tester, [one]);
      final small = await aheadOf(tester, [one], size: 8);
      expect(small, [whole.last]);
    });

    testWidgets('and under its own size as it is read there', (tester) async {
      final one = tip('one');
      final past = await aheadOf(tester, [one], size: 40);
      final under = await aheadOf(tester, [one], size: 12);
      expect(past.length, 3, reason: 'at its own, between, and read down');
      expect(past.sublist(1), under);
      final boxed = await aheadOf(tester, [
        one,
      ], size: 40, antiAlias: BrushAntiAlias.high);
      expect(boxed.length, 2, reason: 'under a box at both of the first');
    });

    testWidgets("as the brush's step reads it", (tester) async {
      final one = tip('one');
      final plain = await aheadOf(tester, [one]);
      final boxed = await aheadOf(tester, [
        one,
      ], antiAlias: BrushAntiAlias.high);
      expect(boxed.length, 2);
      expect(boxed.toSet().intersection(plain.toSet()), isEmpty);
    });
  });

  testWidgets('no launch said so: no timer, no paper', (tester) async {
    BrushLiveStrokeRasterizer.readsAtRest = false;
    BrushLiveStrokeRasterizer.readyTheReadsOf(() => _brush(_paper('none')));
    await tester.pump(EngineTileLedger.rest);
    expect(EngineStrokes.debugAhead, isNull);
  });
}
