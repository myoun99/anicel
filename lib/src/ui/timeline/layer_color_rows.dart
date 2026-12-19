import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../models/layer_color.dart';
import '../../models/layer_color_preset.dart';
import '../../models/layer_color_settings.dart';
import '../../models/layer_id.dart';
import '../dialogs/layer_color_preset_window.dart';
import '../editor_session_manager.dart';
import '../session/session_row_button_presses.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart';
import '../widgets/panel_flyout.dart';
import 'layer_color_dots.dart' show LayerColorOf;
import 'layer_color_window.dart';
import 'toolbar_panel_context.dart';

/// THE LAYER COLOUR'S ROW of the 「레이어」 button's list, for [panel]: its
/// body shows the selected rows in one colour, or as drawn again; its ▸ end
/// opens the two colours — each with its window —, the presets this device
/// keeps, and the one window those are kept in.
///
/// 🗣️a-row-shows-in-one-colour (유저 2026-12-20): 「레이어 컬러는 버튼이랑
/// 옆에 삼각형 버튼으로 색고르는 2중구조 좋은데, 위치만 레이어 버튼 안으로
/// 옮기자. 다른 공용 버튼처럼 리스트팝오버 내에서 양옆에 버튼 나누는거
/// 있잖아」 — the split row the list already has ([PanelFlyoutItem.splits]).
/// ↩️It stood on the layer pill, after the ＋, with a caret.
/// What it does is CLIP STUDIO's (the same day: 「판단 알아서 클튜기준으로
/// 해줘」).
class LayerColorRows {
  const LayerColorRows({required this.session, required this.panel});

  final EditorSessionManager session;
  final ToolbarPanelContext panel;

  SessionRowButtonPresses get _presses => SessionRowButtonPresses(session);

  /// The row. [context] is where a window it opens opens.
  PanelFlyoutItem row(BuildContext context) {
    final pressed = panel.layerColorRow;
    return PanelFlyoutItem(
      keyValue: 'layer-color-button',
      label: editorActionLabel(EditorActionIds.layerColorToggle),
      shortcuts: const [EditorActionIds.layerColorToggle],
      icon: editorActionIcon(EditorActionIds.layerColorToggle),
      checked:
          pressed != null &&
          session.layerSwitches.isLayerInItsColor(
            session.rowSelectionVerbs.layerActedOn(pressed),
          ),
      enabled: pressed != null,
      onSelected: () {
        if (pressed != null) {
          _presses.toggleColor(pressed);
        }
      },
      submenuBuilder: () => [
        if (pressed != null) ..._ofTheRow(context, pressed),
        PanelFlyoutItem(
          keyValue: 'layer-color-preset-manage',
          label: editorActionLabel(EditorActionIds.layerColorPresetsManage),
          shortcuts: const [EditorActionIds.layerColorPresetsManage],
          icon: editorActionIcon(EditorActionIds.layerColorPresetsManage),
          onSelected: () => unawaited(
            showLayerColorPresetWindow(
              context,
              presets: session.layerColorPresets,
              shown: pressed == null ? null : _presses.colorOf(pressed),
            ),
          ),
        ),
      ],
    );
  }

  /// What the level holds for [pressed]'s row: its two colours and the pair
  /// kept as the default, then the presets.
  List<PanelFlyoutEntry> _ofTheRow(BuildContext context, LayerId pressed) {
    final color = _presses.colorOf(pressed);
    final shown = color.copyWith(isOn: true);
    final kept = session.layerColorPresets.presets;
    return [
      for (final ofThePair in LayerColorOf.values)
        PanelFlyoutItem(
          keyValue: 'layer-color-${ofThePair.name}',
          label: ofThePair.label,
          swatch: switch (ofThePair) {
            LayerColorOf.main => _dots(main: color.main),
            LayerColorOf.sub => _dots(sub: color.sub),
          },
          onSelected: () =>
              openLayerColorWindow(context, session, pressed, ofThePair),
        ),
      PanelFlyoutItem(
        keyValue: 'layer-color-keep-as-default',
        label: AppText.strings.tlLayerColorKeepAsDefault,
        // No colour of its own, in line with the rows that show one.
        swatch: _dots(),
        enabled: shown != LayerColorSettings.settings.value.first,
        onSelected: () => session.appSettings.setLayerColorSettings(
          LayerColorSettings(first: shown),
        ),
      ),
      const PanelFlyoutDivider(),
      for (final preset in kept) _presetRow(pressed, preset, color: color),
      if (kept.isNotEmpty) const PanelFlyoutDivider(),
    ];
  }

  /// The level's two places, each colour in its own — the layer colour left,
  /// the sub colour right, as the row wears them (`LayerColorDots`).
  static PanelFlyoutSwatch _dots({int? main, int? sub}) =>
      PanelFlyoutSwatch.pair(
        main == null ? null : Color(main),
        sub == null ? null : Color(sub),
      );

  /// [preset] under its name and its colours: pressed, the rows show in its
  /// two at once, one undo step. Current while the row shows in just those,
  /// as the export window's presets tell the one in force.
  PanelFlyoutItem _presetRow(
    LayerId pressed,
    LayerColorPreset preset, {
    required LayerColor color,
  }) => PanelFlyoutItem(
    keyValue: 'layer-color-preset-${preset.id}',
    label: preset.name,
    swatch: _dots(main: preset.color.main, sub: preset.color.sub),
    selected: preset.color == color,
    onSelected: () => _presses.pickColor(
      pressed,
      main: preset.color.main,
      sub: preset.color.sub,
    ),
  );
}
