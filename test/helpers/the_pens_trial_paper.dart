import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/ui/brush/brush_preset_library.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/temporary_tool.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart'
    show debugStrokeDabsLaid;
import 'package:anicel/src/ui/dialogs/pen_trial_canvas.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

/// The paper of the first launch's window, with [hand]'s tool — the one the
/// app opens with unless said.
PenTrialCanvas trialPaper({ValueListenable<BrushToolState>? hand}) =>
    PenTrialCanvas(
      brushToolState: hand ?? ValueNotifier(handBeforeTheLibrary),
      colorBackground: ValueNotifier(0xFFFFFFFF),
      toolHold: ToolHoldMemory(),
    );

/// The dabs of a stroke down the paper on screen, pressed as hard as
/// [pressure] says.
Future<List<BrushDab>> strokeOnTheTrialPaper(
  WidgetTester tester,
  double pressure, {
  PointerDeviceKind kind = PointerDeviceKind.stylus,
  int pointer = 7,
}) async {
  final laid = debugStrokeDabsLaid = <BrushDab>[];
  final from = tester.getTopLeft(find.byType(PenTrialCanvas));
  Offset at(double y) => from + Offset(150, y);
  final binding = tester.binding;
  binding.handlePointerEvent(
    PointerDownEvent(
      pointer: pointer,
      kind: kind,
      position: at(40),
      pressure: pressure,
      pressureMin: 0,
      pressureMax: 1,
    ),
  );
  for (var y = 50.0; y <= 160; y += 10) {
    binding.handlePointerEvent(
      PointerMoveEvent(
        pointer: pointer,
        kind: kind,
        position: at(y),
        delta: const Offset(0, 10),
        pressure: pressure,
        pressureMin: 0,
        pressureMax: 1,
      ),
    );
    await tester.pump(const Duration(milliseconds: 8));
  }
  binding.handlePointerEvent(
    PointerUpEvent(pointer: pointer, kind: kind, position: at(160)),
  );
  await tester.pump();
  debugStrokeDabsLaid = null;
  return laid;
}

double widestOf(List<BrushDab> dabs) =>
    dabs.map((dab) => dab.size).reduce((a, b) => a > b ? a : b);
