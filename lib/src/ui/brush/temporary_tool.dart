import 'brush_tool_state.dart';
import 'paint_tool_state_notifier.dart';

/// Switches the tool while an input is HELD, and back when it lets go.
///
/// 🗣️I-15 (유저 2026-09-11): 「스포이드는 그대로 해서 누르는동안 툴
/// 바뀌도록. 툴 바껴서 해당툴을 사용한다는 심플한 규칙이 되도록」, and 「법
/// 하나로 통일」. A pen or mouse button mapped to a tool (PEN-7a) and a held
/// key are ONE law, so they are one piece of code: this. The canvas's mapped
/// holds and the shell's held keys both come here.
///
/// 🗣️A HOLD PUTS NOTHING DOWN (a-lone-alt-tap-leaves-the-held-range-deaf-Q1,
/// 유저 2026-12-11: 「누르는 동안만 바뀌는 도구는 내려놓기가 아니다」): what
/// the tool it sprang from holds open — the trace, the range held for a
/// gradient, the transform box, the text in hand — stays through it, so the
/// tool is only [spring]ed to and back. ↩️It came as a press does (F-615-Q2,
/// 「착지하고 나서 바꾼다」, which was asked of a tool PICKED): Alt pressed
/// and let go over an open box landed the box, past Esc's reach.
///
/// The tool it replaced lives in a [ToolHoldMemory] rather than here, so a
/// panel that remounts mid-hold still springs back. `??=` keeps the FIRST
/// original when two holds overlap — the later release then has nothing to
/// put back.
final class TemporaryTool {
  const TemporaryTool({
    required this.memory,
    required this.pressed,
    required this.spring,
    required this.bring,
  });

  /// A hold over [tools], the app's tool in hand.
  TemporaryTool.over(PaintToolStateNotifier tools, {required this.memory})
    : pressed = (() => tools.pressed),
      spring = tools.spring,
      bring = tools.bringTool;

  final ToolHoldMemory memory;

  /// The tool in hand, or on its way there
  /// ([PaintToolStateNotifier.pressed]).
  final CanvasTool Function() pressed;

  /// Puts a tool in hand and nothing down
  /// ([PaintToolStateNotifier.spring]).
  final void Function(CanvasTool tool) spring;

  /// Brings a tool to hand as a press brings one
  /// ([PaintToolStateNotifier.bringTool]) — a hold let go with its tool
  /// KEPT, which is that tool picked.
  final void Function(CanvasTool tool) bring;

  void hold(CanvasTool tool) {
    memory.sprangFrom ??= pressed();
    spring(tool);
  }

  /// [keep] leaves the held tool in hand — a mapping's 「keep」 release: the
  /// hold let go, and its tool picked.
  void release({required bool keep}) {
    final original = memory.sprangFrom;
    memory.sprangFrom = null;
    if (original == null) {
      return;
    }
    final held = pressed();
    spring(original);
    if (keep) {
      bring(held);
    }
  }
}

/// The tool a temporary hold sprang FROM; null = no hold live.
///
/// It lives outside the canvas area's State because the PEN TAIL holds for
/// as long as the pen stays flipped — across strokes, panel rebuilds and
/// tab switches — where a barrel hold lasted one press. A State that
/// unmounted mid-hold would lose the tool to spring back to, and leave the
/// user holding an eraser with nothing to undo it. Not a listenable: only
/// the release path reads it.
///
/// 🚨ONE per app, made by the shell beside the tool it remembers (I-7). It
/// sat on the session while a session outlived everything that remounts;
/// with a project per tab the session is what changes under a switch, and
/// the tool — the app's, shared by every project — does not.
final class ToolHoldMemory {
  CanvasTool? sprangFrom;
}
