import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/tool_settings_panel.dart';

import '../helpers/boolean_dot_probe.dart';

/// R26 (C2): the Select tool's mask knobs — sliders/switch render and
/// plumb SelectionMaskOptions changes back out, on the tool state.
void main() {
  testWidgets('select tool settings expose grow/feather/AA and plumb '
      'changes', (tester) async {
    final changes = <SelectionMaskOptions>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ToolSettingsPanel(
            state: BrushToolState.defaults.copyWith(
              tool: CanvasTool.select,
              selectionMaskOptions: const SelectionMaskOptions(growPx: 3),
            ),
            onChanged: (state) => changes.add(state.selectionMaskOptions),
          ),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey<String>('selection-grow-slider')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('selection-feather-slider')),
      findsOneWidget,
    );
    expect(find.textContaining('+3 px'), findsOneWidget);

    await tester.pressRingIn(
      find.byKey(const ValueKey<String>('selection-anti-alias-switch')),
    );
    await tester.pump();
    expect(changes, hasLength(1));
    expect(changes.single.antiAlias, isTrue);
    expect(changes.single.growPx, 3, reason: 'other knobs carry over');
  });
}
