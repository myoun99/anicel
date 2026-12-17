// The brush in hand is the home page's, every surface's: a paper picked
// on it goes on the engine once the hand rests
// (test/services/the_paper_of_the_brush_in_hand_goes_ahead_test.dart pins
// the rest; card the-first-stroke-after-launch-holds-one-screen-61-ms-on-
// the-surface).
import 'dart:typed_data';

import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/native/engine_strokes.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a paper picked on the home page goes ahead once the hand '
      'rests', (tester) async {
    BrushLiveStrokeRasterizer.papersAtRest = true;
    addTearDown(() {
      BrushLiveStrokeRasterizer.papersAtRest = false;
      EngineStrokes.debugForgetPaper();
    });
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    await tester.pump(EngineTileLedger.rest);
    EngineStrokes.debugForgetPaper();

    final brush = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .brushTool!;
    brush.value = brush.value.copyWith(
      textureMaskSource: BrushTipMask(
        id: 'paper',
        size: 4,
        alpha: Uint8List(16)..fillRange(0, 16, 9),
      ),
    );
    await tester.pump(EngineTileLedger.rest - const Duration(milliseconds: 1));
    expect(EngineStrokes.debugPaperAhead, isNull, reason: 'still picking');
    await tester.pump(const Duration(milliseconds: 1));
    expect(EngineStrokes.debugPaperAhead, isNotNull);
  });
}
