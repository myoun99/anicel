import 'package:flutter/material.dart';

import '../../services/color_palette_file_service.dart';
import '../text/app_strings.dart';
import '../widgets/panel_flyout.dart';
import 'color_hsv_panel.dart';
import 'color_palettes.dart';
import 'color_rgb_panel.dart';
import 'color_square_panel.dart';
import 'color_status_bar.dart';
import 'color_wheel_panel.dart';

/// Which colour panel a [ColorPickerPanel] is: the colour, picked the way
/// its view says ([ColorPickerView]), or every palette.
///
/// ⛔These are PANELS, not tabs of a panel (유저, R2 #8). The picker used to
/// be one panel carrying Wheel / RGB / Palette as three tabs of its own —
/// so a rail group's icon strip sat directly above a second icon strip
/// belonging to the thing inside it, and "which panel am I in" and "how am
/// I picking" were asked in the same place twice. The group's strip is the
/// only strip, and moving the palette somewhere else is an ordinary tab
/// drag rather than an impossibility.
///
/// 🗣️F-684 (유저 2026-12-10): 「컬러휠패널과 RGB패널을 나누는게 아니라
/// 컬러패널(색 바꾸는 버튼의 근간이 되는 패널)에서 보기전환 설정버튼 둬서
/// RGB로 전환하는식으로」 · 「팔레트패널은 지금처럼 독립패널로 둔 상태로
/// ok」 — the wheel and the RGB bars are views of ONE colour panel, picked
/// in its ⋮ on the group's sill (no second strip: the ⋮ is the sill's);
/// the palette stays a panel. ↩️wheel · rgb · palette, a panel each.
enum ColorPickerKind { color, palette }

/// How the colour panel picks (F-684-Q1, 유저 2026-12-10: 「넷 — 휠 ·
/// 사각형 · RGB 막대 · HSV 막대」, the hex staying on the status bar).
enum ColorPickerView { wheel, square, rgb, hsv }

/// The colour panel's ⋮ (F-684): its four views, the one it shows current.
///
/// The app's one value picker ([PanelFlyoutChoices]) since F-691: ↩️its
/// own loop ticked the view in force ([PanelFlyoutItem.checked]), the
/// mark a toggle wears — 「선택 표시는 색상만」. A list, not the one row
/// two ways get ([PanelFlyoutSwitch]): F-691-Q1 (유저 2026-12-12) 「넷은
/// 목록 그대로」.
List<PanelFlyoutEntry> colorViewEntries(
  ColorPickerView now,
  ValueChanged<ColorPickerView> onChanged,
) {
  final strings = AppText.strings;
  return ColorPickerView.values.asFlyoutChoices(
    current: now,
    keyPrefix: 'color-view-',
    labelOf: (view) => switch (view) {
      ColorPickerView.wheel => strings.colorViewWheel,
      ColorPickerView.square => strings.colorViewSquare,
      ColorPickerView.rgb => strings.colorViewRgb,
      ColorPickerView.hsv => strings.colorViewHsv,
    },
    onPicked: onChanged,
  );
}

/// One colour panel: a way of picking, over the reading they all share.
///
/// The status bar (hex, and whatever else comes to live there) is the same
/// widget under every kind and view — 공통 로직 (유저) — so "what colour am
/// I on" never moves when you switch.
class ColorPickerPanel extends StatelessWidget {
  const ColorPickerPanel({
    super.key,
    required this.kind,
    this.view = ColorPickerView.wheel,
    required this.color,
    required this.palette,
    required this.onColorChanged,
    required this.onPaletteChanged,
  });

  final ColorPickerKind kind;

  /// How the colour panel picks; the palette panel reads none.
  final ColorPickerView view;

  /// CONTROLLED: the eyedropper, a preset and a recent colour recorded on
  /// stroke commit all have to land here while the panel is open. Live
  /// dragging does not snap back because the pickers that hold a hue keep
  /// it for a colour they already show (`HeldHsv`) — their own emission's
  /// echo among them.
  final int color;
  final ColorPaletteState palette;

  final ValueChanged<int> onColorChanged;
  final ValueChanged<ColorPaletteState> onPaletteChanged;

  /// What [kind] in [view] costs in a group that cannot shrink: the status
  /// bar every panel shares and, under the colour's pickers, the default
  /// palette (I-131) — with the bars themselves, the pickers with nothing
  /// that can give, and the margin round the wheel and the square, with
  /// the square's hue strip. Null for the palette, which scrolls its own.
  ///
  /// Published so the dock that hands out heights can honour it. The status
  /// bar is asked where the panel is shown: it grows with the OS text size.
  static double? contentExtentIn(
    BuildContext context,
    ColorPickerKind kind, {
    ColorPickerView view = ColorPickerView.wheel,
  }) {
    final fixed =
        PaletteUnderPicker.maxExtent + ColorStatusBar.heightIn(context);
    return switch ((kind, view)) {
      (ColorPickerKind.palette, _) => null,
      (_, ColorPickerView.wheel) => ColorWheelPanel.inset * 2 + fixed,
      (_, ColorPickerView.square) => ColorSquarePanel.fixedExtent + fixed,
      (_, ColorPickerView.rgb) =>
        ColorRgbPanel.contentHeight + _pickerPadding + fixed,
      (_, ColorPickerView.hsv) =>
        ColorHsvPanel.contentHeight + _pickerPadding + fixed,
    };
  }

  /// What every kind needs ACROSS: the readout laid out whole. Its cells are
  /// fixed on purpose (the digits must not move), so a group narrower than
  /// this scrolls sideways rather than cutting the blue channel off — and
  /// the readout widens with the OS text size.
  static double minContentWidthIn(BuildContext context) =>
      ColorStatusBar.naturalWidthIn(context);

  static const double _pickerPadding = 8 + 10;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _picker()),
        // I-131-Q2: 「고르개와 상태 바 사이에 기본 팔레트가 늘 「작게」로
        // 선다」 — under the colour's pickers, not in the palette panel,
        // which shows every palette itself.
        if (kind == ColorPickerKind.color)
          PaletteUnderPicker(
            palettes: palette,
            color: color,
            onColorChanged: onColorChanged,
            onPalettesChanged: onPaletteChanged,
          ),
        ColorStatusBar(color: color, onColorChanged: onColorChanged),
      ],
    );
  }

  Widget _picker() {
    return switch ((kind, view)) {
      (ColorPickerKind.palette, _) => ColorPalettesPanel(
        palettes: palette,
        color: color,
        onColorChanged: onColorChanged,
        onPalettesChanged: onPaletteChanged,
      ),
      (_, ColorPickerView.wheel) => ColorWheelPanel(
        color: color,
        onColorChanged: onColorChanged,
      ),
      (_, ColorPickerView.square) => ColorSquarePanel(
        color: color,
        onColorChanged: onColorChanged,
      ),
      (_, ColorPickerView.rgb) => _bars(
        ColorRgbPanel(color: color, onColorChanged: onColorChanged),
      ),
      (_, ColorPickerView.hsv) => _bars(
        ColorHsvPanel(color: color, onColorChanged: onColorChanged),
      ),
    };
  }

  /// The bars' room off the panel's edges ([_pickerPadding] is its height).
  static Widget _bars(Widget bars) =>
      Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 10), child: bars);
}
