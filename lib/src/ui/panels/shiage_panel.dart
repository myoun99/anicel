import 'package:flutter/material.dart';

import '../brush/read_source_row.dart';
import '../brush/tool_setting_rows.dart';
import '../shiage/shiage_view.dart';
import '../text/app_strings.dart';
import '../widgets/color_swatch_button.dart';
import '../widgets/settings_rows.dart';
import 'editor_panel_frame.dart';

/// THE FINISHING PANEL — 🗣️I-213 (유저 2026-12-10, 「시아게 기능용 패널」):
/// what the canvas is shown as while a cut is finished ([ShiageView]) — the
/// drawing in one colour, the paper in another. Q1 a 「일곱 전부 · 보기
/// 먼저」: these views first; the marks of the semi-transparent pixels and
/// the trace colours, the colour list and the gaps after them.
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
    this.currentColorOf,
  });

  final ShiageView view;
  final ValueChanged<ShiageView> onChanged;

  /// The layers [ShiageView.source] reads now; null = every visible layer.
  final List<String>? readLayerNames;

  /// The colour in hand, for a swatch's eyedropper-less pick.
  final int Function()? currentColorOf;

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    final view = this.view;
    return EditorPanelFrame(
      title: strings.panelShiage,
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
                onChanged: (argb) =>
                    onChanged(view.copyWith(oneColourArgb: argb)),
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
          ],
        ),
      ),
    );
  }
}
