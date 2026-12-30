import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/services/round_tip_profile.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';

import '../helpers/brush_canvas_fixture.dart';

/// The brush in hand has its small circles made ahead of its first stroke
/// (`penTipsMadeAhead`): as the canvas comes up, and as the brush changes.
void main() {
  testWidgets('🚨a canvas asks for the brush in hand\'s small circles, and '
      'for the next brush\'s as it changes', (tester) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    // Hardnesses on the stamp cache's 128ths no other pin asks for.
    final brush = ValueNotifier(
      BrushToolState.defaults.copyWith(
        hardness: 83 / 128,
        antiAlias: BrushAntiAlias.low,
      ),
    );
    addTearDown(brush.dispose);
    final away = RoundTipProfile.debugMadeAway;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: BrushCanvasFixture.createCoordinator(
              frameKeys: frameKeys,
            ),
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            brushToolState: brush,
            openColourSampler: () => (_, _) => 0x336699,
            onEyedropperPick: (_) {},
          ),
        ),
      ),
    );
    expect(
      RoundTipProfile.debugMadeAway - away,
      65,
      reason: 'the brush in hand as the canvas came up',
    );

    brush.value = brush.value.copyWith(hardness: 84 / 128);
    await tester.pump();
    expect(
      RoundTipProfile.debugMadeAway - away,
      130,
      reason: 'the brush that took its place',
    );
  });
}
