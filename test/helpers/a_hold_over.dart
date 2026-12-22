import 'package:flutter/foundation.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/temporary_tool.dart';

/// The app's one hold over [tools] where a test has no
/// `PaintToolStateNotifier`: a tool sprung to and a tool brought are the
/// tool written, for nothing is open here that a pick would land.
TemporaryTool holdOver(
  ValueNotifier<BrushToolState> tools, {
  required ToolHoldMemory memory,
}) {
  void write(CanvasTool tool) => tools.value = tools.value.copyWith(tool: tool);
  return TemporaryTool(
    memory: memory,
    pressed: () => tools.value.tool,
    spring: write,
    bring: write,
  );
}
