import 'package:flutter/material.dart';

import '../brush/read_source_row.dart';
import '../brush/tool_setting_rows.dart';
import '../shiage/shiage_cels.dart';
import '../shiage/shiage_colour_list.dart';
import '../shiage/shiage_view.dart';
import '../text/app_strings.dart';
import '../widgets/color_swatch_button.dart';
import '../widgets/field_slider.dart';
import '../widgets/settings_rows.dart';
import 'editor_panel_frame.dart';

/// THE FINISHING PANEL — 🗣️I-213 (유저 2026-12-10, 「시아게 기능용 패널」):
/// what the canvas is shown as while a cut is finished ([ShiageView]) — the
/// drawing in one colour, the paper in another, the semi-transparent pixels
/// and the trace colours left marked, and the colours used listed. Q1 a
/// 「일곱 전부 · 보기 먼저」: these views first, the colour list next, the
/// gaps after them.
///
/// Its rows are the tool settings panel's own — the switches, the swatches
/// and the 「참조: 표시 | 레이어」 row the eyedropper asks with
/// ([ReadSourceRow], 🗣️I-213-Q2: 「이름도 스포이트같은거랑 통일해서」) — in
/// the brush settings panel's shell ([EditorPanelFrame] over a
/// [ToolSettingSurface]).
class ShiagePanel extends StatelessWidget {
  const ShiagePanel({
    super.key,
    required this.view,
    required this.onChanged,
    required this.readLayerNames,
    required this.cels,
    this.currentColorOf,
  });

  final ShiageView view;
  final ValueChanged<ShiageView> onChanged;

  /// The layers [ShiageView.source] reads now; null = every visible layer.
  final List<String>? readLayerNames;

  /// What its colour list counts.
  final ShiageCels cels;

  /// The colour in hand, for a swatch's eyedropper-less pick.
  final int Function()? currentColorOf;

  @override
  Widget build(BuildContext context) {
    final view = this.view;
    return EditorPanelFrame(
      title: AppText.strings.panelShiage,
      bodyLane: true,
      child: ToolSettingSurface(
        child: Column(
          key: const ValueKey<String>('shiage-panel'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ReadSourceRow(
              tool: 'shiage',
              source: view.source,
              onChanged: (source) => onChanged(view.copyWith(source: source)),
              readLayerNames: readLayerNames,
            ),
            ..._views(view),
            ..._checks(view),
            SettingsSectionHeading(label: AppText.strings.shiageColours),
            ShiageColourList(view: view, cels: cels, onChanged: onChanged),
          ],
        ),
      ),
    );
  }

  /// What the canvas is shown as: the drawing in one colour, the paper in
  /// another.
  List<Widget> _views(ShiageView view) {
    final strings = AppText.strings;
    return [
      SettingsSectionHeading(label: strings.shiageView),
      SettingsSwitchRow(
        tileKey: const ValueKey<String>('shiage-one-colour'),
        label: strings.shiageOneColour,
        value: view.oneColour,
        onChanged: (on) => onChanged(view.copyWith(oneColour: on)),
      ),
      ToolSettingRow.atEnd(
        label: strings.shiageOneColourSwatch,
        child: ColorSwatchButton(
          keyValue: 'shiage-one-colour-swatch',
          color: view.oneColourArgb,
          currentColorOf: currentColorOf,
          onChanged: (argb) => onChanged(view.copyWith(oneColourArgb: argb)),
        ),
      ),
      SettingsSwitchRow(
        tileKey: const ValueKey<String>('shiage-paper'),
        label: strings.shiagePaper,
        value: view.paper,
        onChanged: (on) => onChanged(view.copyWith(paper: on)),
      ),
      ToolSettingRow.atEnd(
        label: strings.shiagePaperSwatch,
        child: ColorSwatchButton(
          keyValue: 'shiage-paper-swatch',
          color: view.paperArgb,
          currentColorOf: currentColorOf,
          onChanged: (argb) => onChanged(view.copyWith(paperArgb: argb)),
        ),
      ),
    ];
  }

  /// The pixels its checks mark.
  List<Widget> _checks(ShiageView view) {
    final strings = AppText.strings;
    return [
      SettingsSectionHeading(label: strings.shiageCheck),
      SettingsSwitchRow(
        tileKey: const ValueKey<String>('shiage-semi-transparent'),
        label: strings.shiageSemiTransparent,
        value: view.semiTransparent,
        onChanged: (on) => onChanged(view.copyWith(semiTransparent: on)),
      ),
      SettingsSwitchRow(
        tileKey: const ValueKey<String>('shiage-trace-colours'),
        label: strings.shiageTraceColours,
        value: view.traceColours,
        onChanged: (on) => onChanged(view.copyWith(traceColours: on)),
      ),
      SettingsSwitchRow(
        tileKey: const ValueKey<String>('shiage-gaps'),
        label: strings.shiageGaps,
        value: view.gaps,
        onChanged: (on) => onChanged(view.copyWith(gaps: on)),
      ),
      ToolSettingRow.bar(
        label: strings.shiageGapThickness,
        bar: FieldSlider.cell(
          key: const ValueKey<String>('shiage-gap-thickness'),
          min: 1,
          max: ShiageView.mostGapThickness.toDouble(),
          divisions: ShiageView.mostGapThickness - 1,
          value: view.gapThickness.toDouble(),
          label: strings.shiageGapThickness,
          unit: ' px',
          onChanged: (thickness) =>
              onChanged(view.copyWith(gapThickness: thickness.round())),
        ),
      ),
    ];
  }
}
