import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/panel_finders.dart' show visibleCanvasPoint;

/// 🗣️F-666 (유저 2026-12-08 「지우개로 아무것도 없는곳 지워도 초록띠
/// 사라졋다 다시차는거보니 다시 굽는거같은데 바뀐게 없으면?」, 관제 the same
/// day ①②): an eraser over a part of the cel that holds no tile leaves the
/// cel as it was — so the cel is not marked edited (the active cut does not
/// bake again), and no undo step is made of it (the redo line stays).
/// ↩️Till then pen-up handed the engine's tiles there over as a change.
void main() {
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  Future<EditorWorkspace> openApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));
  }

  Future<void> stroke(WidgetTester tester, Offset from) async {
    final pen = await tester.startGesture(
      visibleCanvasPoint(tester, offset: from),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    for (var step = 0; step < 4; step += 1) {
      await pen.moveBy(const Offset(12, 6));
      await tester.pump();
    }
    await pen.up();
    await tester.pumpAndSettle();
  }

  testWidgets('an eraser where the cel holds nothing marks nothing edited '
      'and makes no step', (tester) async {
    final workspace = await openApp(tester);
    final session = workspace.session;
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    // Two lines on the left; the second undone, so a redo stands.
    const left = Offset(-300, 0);
    await stroke(tester, left);
    await stroke(tester, left + const Offset(0, 30));
    final history = session.historyManager;
    history.undo();
    await tester.pumpAndSettle();
    final store = session.pixelEditing.coordinator!.frameStore;
    final edits = store.celPixelRevision.value;
    final steps = history.undoCount;
    expect(history.canRedo, isTrue, reason: '⛔premise: a redo stands');

    final tool = workspace.brushTool!;
    tool.value = tool.value.copyWith(tool: CanvasTool.eraser);
    await tester.pumpAndSettle();
    // Far from the ink: tiles the cel does not hold.
    await stroke(tester, const Offset(300, 0));

    expect(
      store.celPixelRevision.value,
      edits,
      reason: 'the cel is as it was — nothing to bake again',
    );
    expect(history.undoCount, steps, reason: 'no step for nothing');
    expect(history.canRedo, isTrue, reason: 'and the redo line stays');

    // ⚠️The same eraser over the ink still erases, as one step.
    await stroke(tester, left);
    expect(history.undoCount, steps + 1);
    expect(store.celPixelRevision.value, greaterThan(edits));
  });
}
