import '../widgets/app_icon_button.dart';
import 'package:flutter/material.dart';

import 'brush_tool_state.dart';
import 'tool_glyph.dart';
import 'tool_press.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionGlyph;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../theme/app_theme.dart' show AppShapes;
import '../widgets/strip_pill.dart';

/// The Photoshop/Clip-Studio style tool switcher (brush ⇄ eraser): a
/// dockable PANEL whose home is a slim vertical edge dock, so it lives on
/// the left OR right workspace edge (left-handed choice) — or in any wider
/// dock, where its tab shows the panel name. Content only: the hosting
/// dock draws the chrome. Both tools share the brush options (size,
/// hardness, tip) — the eraser only flips the dabs into destination-out.
class ToolsPanel extends StatelessWidget {
  const ToolsPanel({
    super.key,
    required this.tool,
    required this.onPress,
    this.historyControls,
  });

  final CanvasTool tool;

  /// A rail button's press, applied by the host through [pressTool]. Which
  /// tile a group re-enters on is the tool notifier's memory
  /// (`PaintToolStateNotifier.railEntry` — 유저 2026-08-15 「모드 선택한게
  /// 초기화됨」; CSP and Photoshop restore the last sub-tool the same way),
  /// asked at press time, so the button never has to be told.
  final ValueChanged<ToolPress> onPress;

  /// Undo / redo / onion — the things a hand reaches for BETWEEN strokes,
  /// which is what the rail is for. They sit above the tools, in a pill of
  /// their own ([StripPill]).
  ///
  /// A slot rather than built here so the panel stays session-free: the
  /// host owns the history manager these listen to. Null keeps the rail
  /// tools-only (passive hosts and the panel's own tests).
  final Widget? historyControls;

  /// The edge dock width this panel is designed for.
  ///
  /// R9 #17: 72 → 48, a third of the rail's width back to the canvas. The
  /// tool BUTTONS are what the old number was padding out; the compact
  /// tab strip scrolls, so its close/lock glyphs cost the rail nothing.
  /// 48 was chosen to HOLD a 42px stylus target rather than shrink the
  /// target to fit (the user's rule); the rail-and-strip round then handed
  /// the colour swatch to the top strip, and 42 is still the cell.
  /// 2px wider since the buttons stand in pills on the strip (F-750).
  static double get dockWidth => StripPill.stripExtent;

  /// How many tools the column holds — what its pill asks of a strip.
  static const int toolCount = 10;

  /// The rail's button box: a stylus-sized square that fits a [StripPill].
  static const double buttonExtent = AppShapes.controlLarge;

  /// A rail button: the entrance of its group's action, pressing what that
  /// action presses.
  ///
  /// 🗣️I-19: 「툴버튼도 … 툴팁으로 숏컷 키 보여주도록」. A button that IS one
  /// action's entrance takes that action's registry name — the shortcut list
  /// and the tooltip say one word — and names the action, so its key comes
  /// from the live bindings.
  Widget _toolButton({
    required String keyValue,
    required CanvasTool group,
    required bool selected,
    bool held = false,
  }) {
    final press = RailToolPress(group);
    final actionId = toolActionIdFor(press);
    // Its face is its action's ([editorActionGlyph]) — mirrored for the
    // hand that holds it where the tool is held ([HeldToolGlyph]).
    final glyph = editorActionGlyph(actionId)!;
    return RailButton(
      keyValue: keyValue,
      tooltip: editorActionLabel(actionId),
      shortcuts: [actionId],
      icon: held ? HeldToolGlyph(glyph) : glyph,
      selected: selected,
      onPressed: () => onPress(press),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tools = [
      _toolButton(
        keyValue: 'tool-brush-button',
        group: CanvasTool.brush,
        held: true,
        selected: tool == CanvasTool.brush,
      ),
      _toolButton(
        keyValue: 'tool-eraser-button',
        group: CanvasTool.eraser,
        held: true,
        selected: tool == CanvasTool.eraser,
      ),
      _toolButton(
        keyValue: 'tool-eyedropper-button',
        group: CanvasTool.eyedropper,
        held: true,
        selected: tool == CanvasTool.eyedropper,
      ),
      // ONE Fill button for both tiles — the bucket and the shapes.
      // It re-enters on the tile the fill was last left on, which is
      // the rule every multi-tile button now shares (see [onPress]).
      // It wears the fill tool's cursor glyph (F-645, [FillGlyph]).
      _toolButton(
        keyValue: 'tool-fill-button',
        group: CanvasTool.fill,
        held: true,
        selected: canvasToolFills(tool),
      ),
      // R9-rest: the text tool — after the fill, with the tools that
      // put something on the cel.
      _toolButton(
        keyValue: 'tool-text-button',
        group: CanvasTool.text,
        selected: tool == CanvasTool.text,
      ),
      // I-69: the shape tool — beside the text, with the tools that
      // put something on the cel.
      _toolButton(
        keyValue: 'tool-shape-button',
        group: CanvasTool.shape,
        selected: canvasToolDrawsShapes(tool),
      ),
      _toolButton(
        keyValue: 'tool-guide-button',
        group: CanvasTool.guide,
        selected: tool == CanvasTool.guide,
      ),
      // R17-U: ONE selection tool — the rectangle/lasso variant is a
      // tool SETTING, not a separate toolbar entry (유저 채택 설계).
      //
      // The button no longer has to be told which variant to restore:
      // the shape lives beside the tool now, so "select" already
      // means "select, with the outline I last used".
      _toolButton(
        keyValue: 'tool-select-button',
        group: CanvasTool.select,
        selected: tool == CanvasTool.select,
      ),
      _toolButton(
        keyValue: 'tool-move-button',
        group: CanvasTool.move,
        selected: tool == CanvasTool.move,
      ),
      // The CUT tool, one button for three tiles — same shape as the
      // Select button above it. It grabs a COPY of the pixels under
      // the drag and stamps them back elsewhere; the source is never
      // removed.
      //
      // Pressing it while the stamp is armed leaves the stamp alone,
      // and coming back from another tool lands on the tile it was left
      // on, the stamp included (I-53 — see
      // `PaintToolStateNotifier._rememberRailTile`). The grab wears
      // whatever outline it last wore either way, because that memory
      // is the shape's, not this button's.
      _toolButton(
        keyValue: 'tool-cut-button',
        group: CanvasTool.cut,
        selected: canvasToolUsesCutPiece(tool),
      ),
      // 유저 확정 (rail-and-strip): 「컬러 스와치는 레일에서 빠진다」 —
      // the top strip's colour button IS the swatch, so keeping one here
      // would be two places to read the same colour. The rail is
      // history + onion + the tools, and that is all.
    ];
    assert(tools.length == toolCount);
    // Left-aligned like a PS tool column: docked into a wide dock the
    // buttons must hug the panel's left edge, not float centered.
    // R26 #31: the library now shares the left wide dock with the tool
    // settings below it, so its column can be shorter than the buttons —
    // it scrolls instead of overflowing.
    return SingleChildScrollView(
      child: Column(
        key: const ValueKey<String>('tools-panel'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (historyControls case final historyControls?) ...[
            // 🚨A STILL REGION OF ITS OWN, as every pill is: undo, the onion
            // and 확정 answer from the stroke and the row stood on, and what
            // turns there takes these buttons' image, not the tools' (card
            // a-row-pick-breaks-the-timeline-dock-image, 12-19 — on the
            // Surface a pick took the whole strip again on 14 rows of 20).
            StripPill(debugLabel: 'strip:history', child: historyControls),
            SizedBox(height: StripPill.gap),
          ],
          StripPill(
            debugLabel: 'strip:tools',
            child: StripPillButtons(axis: Axis.vertical, children: tools),
          ),
        ],
      ),
    );
  }
}

/// One button on the tool rail: a stylus-sized circle that says its state
/// with colour, not size ([AppIconButtonSize.tool]).
///
/// Public because the rail is no longer only tools — undo, redo and the
/// onion toggle are handed in by the host and have to be the SAME button,
/// or the column stops reading as one grid.
///
/// 🔄A strip button that holds panels is LIFTED by being dragged — [lift]
/// (🗣️F-750 ①, 유저 2026-12-24) — with every panel it holds (I-147, 유저
/// 2026-10-30: 「해당 버튼들 패널들 통째로 옮길수있도록」). A button that
/// moves nothing is a switch alone: taken out of it, the press is dropped.
/// ⛔Do not make one liftable that lands nowhere (유저 정정, R2 #5).
/// ↩️A band along its top edge lifted it (I-147-Q1).
class RailButton extends StatelessWidget {
  const RailButton({
    super.key,
    required this.keyValue,
    required this.tooltip,
    required this.icon,
    required this.selected,
    required this.onPressed,
    this.looksOff = false,
    this.shortcuts = const [],
    this.lift,
  });

  final String keyValue;
  final String tooltip;
  final Widget icon;
  final bool selected;

  /// Null disables the button — a tool is always available, but undo and
  /// redo are not, and they wear this same square.
  final VoidCallback? onPressed;

  /// [AppIconButton.looksOff].
  final bool looksOff;

  /// The actions this square presses — [AppIconButton.shortcuts].
  final List<String> shortcuts;

  /// What makes the square's face the thing one drags, inside its press
  /// (`LiftingButton`) — null for a button that moves nothing.
  final Widget Function(Widget face)? lift;

  @override
  Widget build(BuildContext context) {
    // 「앱에 버튼은 한 종류」: the app's one button, at the strip's size —
    // whose ON state is the token's to say
    // ([AppIconButtonMetrics.fillsWhenOn]). ↩️From 유저 2026-08-28 to
    // 2026-12-25 it was an accent glyph on nothing, as everywhere else.
    return AppIconButton(
      keyValue: keyValue,
      tooltip: tooltip,
      isSelected: selected,
      size: AppIconButtonSize.tool,
      // The whole button is what one drags, not the glyph in it.
      icon: lift?.call(SizedBox.expand(child: Center(child: icon))) ?? icon,
      onPressed: onPressed,
      looksOff: looksOff,
      shortcuts: shortcuts,
    );
  }
}
