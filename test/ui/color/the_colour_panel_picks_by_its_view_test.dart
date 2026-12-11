import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/color_palette_file_service.dart';
import 'package:anicel/src/ui/color/color_hsv_panel.dart';
import 'package:anicel/src/ui/color/color_palettes.dart';
import 'package:anicel/src/ui/color/color_panels.dart';
import 'package:anicel/src/ui/color/color_rgb_panel.dart';
import 'package:anicel/src/ui/color/color_square_panel.dart';
import 'package:anicel/src/ui/color/color_status_bar.dart';
import 'package:anicel/src/ui/color/color_wheel_panel.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

/// The colour panel picks the way its view says, over the reading every
/// colour panel shares.
///
/// 🗣️F-684 (유저 2026-12-10): 「컬러휠패널과 RGB패널을 나누는게 아니라
/// 컬러패널에서 보기전환 설정버튼 둬서 RGB로 전환하는식으로」 — the wheel and
/// the RGB bars, with the square and the HSV bars (F-684-Q1), are views of
/// one panel; the palette stays a panel. ↩️One colour panel per way of
/// picking (R2 #8, 2026-09-05) — whose ⛔ on a strip inside a strip stands:
/// the views are picked in the ⋮ on the group's sill.
void main() {
  Future<void> pump(
    WidgetTester tester,
    ColorPickerKind kind, {
    ColorPickerView view = ColorPickerView.wheel,
    int color = 0xFF1A2B3C,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 400,
          child: ColorPickerPanel(
            kind: kind,
            view: view,
            color: color,
            palette: ColorPaletteState.starter('Palette 1'),
            onColorChanged: (_) {},
            onPaletteChanged: (_) {},
          ),
        ),
      ),
    ),
  );

  final pickers = {
    ColorPickerView.wheel: ColorWheelPanel,
    ColorPickerView.square: ColorSquarePanel,
    ColorPickerView.rgb: ColorRgbPanel,
    ColorPickerView.hsv: ColorHsvPanel,
  };

  testWidgets('🚨the status bar is the SAME widget under every view and the '
      'palette — "what colour am I on" never moves when you switch', (
    tester,
  ) async {
    for (final view in ColorPickerView.values) {
      await pump(tester, ColorPickerKind.color, view: view);
      expect(find.byType(ColorStatusBar), findsOneWidget, reason: '$view');
    }
    await pump(tester, ColorPickerKind.palette);
    expect(find.byType(ColorStatusBar), findsOneWidget);
  });

  testWidgets('each view shows its OWN picker and only that one', (
    tester,
  ) async {
    for (final view in ColorPickerView.values) {
      await pump(tester, ColorPickerKind.color, view: view);
      for (final MapEntry(key: other, value: type) in pickers.entries) {
        expect(
          find.byType(type),
          other == view ? findsOneWidget : findsNothing,
          reason: '$view shows $type?',
        );
      }
    }
  });

  testWidgets('⛔no view of the colour scrolls — the scroll view belongs to '
      'the palette', (tester) async {
    final scrollers = find.descendant(
      of: find.byType(ColorPickerPanel),
      matching: find.byType(Scrollable),
    );
    for (final view in ColorPickerView.values) {
      await pump(tester, ColorPickerKind.color, view: view);
      expect(scrollers, findsNothing, reason: '$view');
    }

    await pump(tester, ColorPickerKind.palette);
    expect(scrollers, findsOneWidget);
  });

  testWidgets('🚨each view PUBLISHES what it cannot shrink below, so the dock '
      'that hands out heights can honour it — the bars, the square\'s hue '
      'strip, and under every view the default palette (I-131)', (
    tester,
  ) async {
    late BuildContext at1x;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            at1x = context;
            return const SizedBox();
          },
        ),
      ),
    );
    // Its places stop at 24 a side: padding, the recent row, a gap and
    // the palette's three rows.
    const underPicker = 8 + 24 + 8 + (3 * 24 + 2 * 4) + 8;
    expect(PaletteUnderPicker.maxExtent, underPicker);
    double? extentOf(ColorPickerView view) =>
        ColorPickerPanel.contentExtentIn(
          at1x,
          ColorPickerKind.color,
          view: view,
        );
    const under = underPicker + ColorStatusBar.height;
    expect(ColorRgbPanel.contentHeight, 3 * 24 + 2 * 8);
    expect(ColorHsvPanel.contentHeight, 3 * 24 + 2 * 8);
    expect(
      extentOf(ColorPickerView.rgb),
      ColorRgbPanel.contentHeight + 18 + under,
      reason: 'at 1× the status bar is the height it was drawn at',
    );
    expect(
      extentOf(ColorPickerView.hsv),
      ColorHsvPanel.contentHeight + 18 + under,
    );
    expect(extentOf(ColorPickerView.wheel), 2 * ColorWheelPanel.inset + under);
    expect(
      extentOf(ColorPickerView.square),
      2 * ColorWheelPanel.inset + 8 + 18 + under,
      reason: 'the square shrinks; its hue strip and the gap over it do not',
    );
    expect(
      ColorPickerPanel.contentExtentIn(at1x, ColorPickerKind.palette),
      isNull,
      reason: 'the palette scrolls its own',
    );
  });

  testWidgets('the default palette stands under every view of the colour, '
      'and not in the palette panel, which shows every palette itself', (
    tester,
  ) async {
    for (final view in ColorPickerView.values) {
      await pump(tester, ColorPickerKind.color, view: view);
      expect(find.byType(PaletteUnderPicker), findsOneWidget, reason: '$view');
    }
    await pump(tester, ColorPickerKind.palette);
    expect(find.byType(PaletteUnderPicker), findsNothing);
  });

  test('the views are the four F-684-Q1 chose, the wheel first', () {
    expect(ColorPickerView.values, [
      ColorPickerView.wheel,
      ColorPickerView.square,
      ColorPickerView.rgb,
      ColorPickerView.hsv,
    ]);
  });

  test('the ⋮ shows the view the panel shows current — in colour, never '
      'ticked — and a row asks for its own', () {
    final asked = <ColorPickerView>[];
    PanelFlyoutItem row(ColorPickerView now, ColorPickerView view) =>
        colorViewEntries(now, asked.add)
            .whereType<PanelFlyoutItem>()
            .singleWhere((row) => row.keyValue == 'color-view-${view.name}');
    for (final now in ColorPickerView.values) {
      for (final view in ColorPickerView.values) {
        expect(row(now, view).selected, now == view, reason: '$now · $view');
        expect(row(now, view).checked, isNull, reason: '$now · $view');
      }
    }
    row(ColorPickerView.wheel, ColorPickerView.hsv).onSelected!();
    row(ColorPickerView.hsv, ColorPickerView.square).onSelected!();
    expect(asked, [ColorPickerView.hsv, ColorPickerView.square]);
  });

  testWidgets('the colour is CONTROLLED — an eyedropper landing while the '
      'panel is open moves what it shows', (tester) async {
    await pump(
      tester,
      ColorPickerKind.color,
      view: ColorPickerView.rgb,
      color: 0xFF102030,
    );
    expect(
      tester.widget<ColorRgbPanel>(find.byType(ColorRgbPanel)).color,
      0xFF102030,
    );

    await pump(
      tester,
      ColorPickerKind.color,
      view: ColorPickerView.rgb,
      color: 0xFF405060,
    );
    expect(
      tester.widget<ColorRgbPanel>(find.byType(ColorRgbPanel)).color,
      0xFF405060,
    );
  });
}
