import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart';
import '../../models/brush_blend_mode.dart';
import '../sliced_value_listenable_builder.dart';
import '../text/app_strings.dart';
import '../widgets/field_slider.dart';
import 'brush_tool_state.dart';
import 'brush_value_group.dart' show BrushBlendModeButton, BrushValueBars;
import 'tool_setting_rows.dart' show ToolSettingRow;

/// What the brush's bars set — the size, the opacity and the blend — as
/// rows of the tool settings, for the tool in hand: the ones it has a use
/// for ([BrushToolState.supports]), in the order Clip Studio lists them.
///
/// 🗣️유저 2026-12-24: the bars can be put away
/// (the-brush-values-pill-stands-anywhere), and 「그렇게하고 없을때 합성모드
/// 툴설정에서 챙겨야하니까 클튜처럼 합성모드 두도록」 — so what they set is
/// set here too, for every tool they set it for. ↩️The three had left the
/// tool settings for the bars (rail-and-strip: 「two places showing one
/// number」), until the user took the two places (「네, 두 곳에 있다」).
///
/// A brush's own stand among its rows, each with its eye
/// (`BrushSettingsRow.size` and the two after it).
List<Widget> toolValueRows(
  BrushToolState state,
  ValueChanged<BrushToolState> onChanged,
) => [
  if (state.supports(ToolParameter.size))
    ToolSizeRow(
      value: state.activeSize,
      onChanged: (value) => onChanged(state.withActiveSize(value)),
    ),
  if (state.supports(ToolParameter.opacity))
    ToolOpacityRow(
      value: state.activeOpacity,
      onChanged: (value) => onChanged(state.withActiveOpacity(value)),
    ),
  if (state.toolHasBlendMode)
    ToolBlendRow(
      mode: state.activeBlendMode,
      enabled: state.blendIsAChoice,
      onPicked: (mode) => onChanged(state.withActiveBlendMode(mode)),
    ),
];

/// The size, stepping through the tool size panel's rack as the bars do.
class ToolSizeRow extends StatelessWidget {
  const ToolSizeRow({
    super.key,
    required this.value,
    required this.onChanged,
    this.trailing,
  });

  final double value;
  final ValueChanged<double> onChanged;

  /// The brush's curve button.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) =>
      SlicedValueListenableBuilder<AppInputSettings, List<double>>(
        valueListenable: AppInput.settings,
        slice: (settings) => settings.toolSizes,
        builder: (context, _) => ToolSettingRow.bar(
          label: AppText.strings.brSize,
          bar: BrushValueBars.sizeCell(
            value: BrushToolState.clampSize(value),
            onChanged: onChanged,
          ),
          trailing: trailing,
        ),
      );
}

/// The opacity, in whole per cent ([FieldSlider.opacity]) written with the
/// unit every row of the grid writes.
class ToolOpacityRow extends StatelessWidget {
  const ToolOpacityRow({
    super.key,
    required this.value,
    required this.onChanged,
    this.trailing,
  });

  final double value;
  final ValueChanged<double> onChanged;

  /// The brush's curve button.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ToolSettingRow.bar(
    label: AppText.strings.brOpacity,
    bar: FieldSlider.cell(
      key: const ValueKey<String>('tool-value-opacity-bar'),
      label: AppText.strings.brOpacity,
      value: BrushToolState.clampOpacity(value),
      min: 0,
      max: 1,
      divisions: 100,
      unit: '%',
      displayScale: 100,
      onChanged: onChanged,
    ),
    trailing: trailing,
  );
}

/// The blend — dimmed on its one mode under the eraser, as it stands in
/// the strip.
class ToolBlendRow extends StatelessWidget {
  const ToolBlendRow({
    super.key,
    required this.mode,
    required this.enabled,
    required this.onPicked,
  });

  final BrushBlendMode mode;
  final bool enabled;
  final ValueChanged<BrushBlendMode> onPicked;

  @override
  Widget build(BuildContext context) => ToolSettingRow(
    label: AppText.strings.toolBlend,
    child: BrushBlendModeButton(
      key: const ValueKey<String>('tool-value-blend-menu-button'),
      mode: mode,
      enabled: enabled,
      onPicked: onPicked,
    ),
  );
}
