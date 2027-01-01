import 'dart:async';

import 'package:flutter/material.dart';

import '../brush/brush_bar.dart';
import '../brush/brush_tool_state.dart';
import '../brush/brush_value_group.dart';
import '../brush/tools_panel.dart' show RailButton;
import '../text/app_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/anchored_popup.dart';
import '../widgets/setting_source_button.dart';
import '../widgets/strip_pill.dart';

/// The brush's bar as the strip shows it: its grip, and its values in a row
/// — or, where not even the narrowest bars fit, the button that opens them.
class StripBrushGroup extends StatelessWidget {
  const StripBrushGroup({
    super.key,
    required this.bar,
    required this.brushTool,
    required this.bars,
  });

  final BrushBar bar;
  final ValueNotifier<BrushToolState> brushTool;

  /// How wide the two bars stand — null where they do not fit
  /// ([BrushValueBars.widthsIn]).
  final BrushBarWidths? bars;

  static const double _gripGap = 2;

  /// Everything of the group that is not a bar.
  static const double fixedWidth =
      (StripPill.pad + StripPill.rowEnd) * 2 +
      BrushBarGrip.run +
      _gripGap +
      BrushValuesRow.fixedWidth;

  /// The group with its bars whole.
  static const double fullWidth = fixedWidth + BrushValueBars.fullBar * 2;

  /// The group as its button.
  static const double buttonWidth =
      StripPill.pad * 2 +
      StripPill.rowEnd +
      BrushBarGrip.run +
      _gripGap +
      AppShapes.controlLarge;

  /// How far in from the group's start a hand on its grip holds it.
  static const double heldAt =
      StripPill.pad + StripPill.rowEnd + BrushBarGrip.run / 2;

  @override
  Widget build(BuildContext context) => StripPill(
    debugLabel: 'strip:brush',
    child: SizedBox(
      height: AppShapes.controlLarge,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: StripPill.rowEnd),
          BrushBarGrip(bar: bar, axis: Axis.horizontal),
          const SizedBox(width: _gripGap),
          switch (bars) {
            final bars? => SizedBox(
              height: BrushValueBars.barHeight,
              child: BrushValuesRow(brushTool: brushTool, bars: bars),
            ),
            null => _GroupButton(brushTool: brushTool),
          },
          if (bars != null) const SizedBox(width: StripPill.rowEnd),
        ],
      ),
    ),
  );
}

/// The brush's group as ONE button, for a strip with no room for the group:
/// pressed, the same controls open under it, one to a line — a window this
/// narrow has no width to lay them side by side in.
///
/// ⚠️The bars' own note stands (below): a popover closes on the first press
/// outside it, so here a value is set by open → set → close → draw. That is
/// the cost the answer was shown and took, for windows too narrow for the
/// narrowed bars.
class _GroupButton extends StatelessWidget {
  const _GroupButton({required this.brushTool});

  final ValueNotifier<BrushToolState> brushTool;

  static const double _padding = 8;
  static const double _lineGap = BrushValueBars.lineGap;

  @override
  Widget build(BuildContext context) {
    // The names of what is under it, in the words those controls wear —
    // what the button says, and what its popover is called (the popover's
    // name is read out, so it is words and not a key).
    final name =
        '${AppText.strings.brBlend} · ${AppText.strings.brSize} · '
        '${AppText.strings.brOpacity}';
    return RailButton(
      keyValue: 'top-strip-brush-group-button',
      tooltip: name,
      icon: const Icon(Icons.more_horiz),
      selected: false,
      onPressed: () => unawaited(
        showAnchoredPopup<void>(
          context,
          label: name,
          width:
              _padding * 2 +
              BrushValueBars.fullBar +
              BrushValueBars.gap +
              SettingSourceButton.slotWidth,
          height:
              _padding * 2 + BrushValueBars.barHeight * 3 + _lineGap * 2,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.all(_padding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: BrushValueBars.barHeight,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: BrushBlendModeControl(brushTool: brushTool),
                  ),
                ),
                const SizedBox(height: _lineGap),
                BrushValueBars(
                  brushTool: brushTool,
                  widths: BrushValueBars.full,
                  layout: BrushValuesLayout.popover,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
