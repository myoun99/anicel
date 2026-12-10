import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/export/export_settings_modules.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

/// 🗣️I-201 (유저 2026-12-08): 「XDTS Viewer B4 3초 … 길어지는거
/// 문제없음」 — an export row whose control is buttons that list values
/// ([ExportModuleRow.buttons]) stands them beside its caption where each
/// holding the widest of its choices fits there, under it where they do
/// not: the strip's law (F-486), kept for the widest choice, whichever is
/// picked.
void main() {
  const button = ValueKey<String>('a-list');
  const short = 'A3';
  const long = 'XDTS Viewer Ponoc 6 sec';

  PanelFlyoutButton list({IconData? icon}) => PanelFlyoutButton(
    key: button,
    icon: icon,
    label: short,
    entriesBuilder: () => [short, long].asFlyoutValueChoices(
      current: short,
      choiceOf: (label) => PanelFlyoutChoice(key: label, label: label),
      onPicked: (_) {},
    ),
  );

  Future<void> pumpRow(
    WidgetTester tester,
    double width, {
    IconData? icon,
    List<PanelFlyoutButton>? buttons,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: ExportModuleRow.buttons(
              caption: ExportCaption.paper,
              buttons: buttons ?? [list(icon: icon)],
            ),
          ),
        ),
      ),
    ),
  );

  for (final icon in [null, Icons.folder_outlined]) {
    testWidgets('a list\'s button stands as wide as it says it stands — '
        '${icon == null ? 'its words alone' : 'a glyph before them'}', (
      tester,
    ) async {
      await pumpRow(tester, 2000, icon: icon);
      final context = tester.element(find.byKey(button));
      expect(
        tester.getSize(find.byKey(button)).width,
        moreOrLessEquals(list(icon: icon).widthHolding(context, short)),
      );
    });
  }

  testWidgets('🚨beside its caption while its widest choice fits there, '
      'under it a pixel short — the short one picked either way', (
    tester,
  ) async {
    await pumpRow(tester, 2000);
    final context = tester.element(find.byKey(button));
    final caption = ExportModuleRow.captionWidthIn(context);
    final widest = list().widthHolding(context, long);
    expect(
      widest,
      greaterThan(list().widthHolding(context, short)),
      reason: '⛔전제: the picked one is the shorter',
    );
    final name = find.text(ExportCaption.paper.wordsIn(AppText.strings));

    await pumpRow(tester, caption + widest);
    expect(
      tester.getTopLeft(find.byKey(button)).dx,
      greaterThanOrEqualTo(caption),
      reason: 'beside its caption',
    );

    await pumpRow(tester, caption + widest - 1);
    expect(
      tester.getTopLeft(find.byKey(button)).dy,
      greaterThan(tester.getBottomLeft(name).dy),
      reason: 'under its caption',
    );
    expect(tester.getTopLeft(find.byKey(button)).dx, 0);
  });

  // The format's row stands two (its kind and its container): the room
  // kept is both buttons at their widest and the room between them.
  testWidgets('two buttons stand beside their caption while both at their '
      'widest fit there, and under it a pixel short', (tester) async {
    const second = ValueKey<String>('a-second-list');
    PanelFlyoutButton other() => PanelFlyoutButton(
      key: second,
      label: 'MP4',
      entriesBuilder: () => ['MP4', 'QuickTime MOV'].asFlyoutValueChoices(
        current: 'MP4',
        choiceOf: (label) => PanelFlyoutChoice(key: label, label: label),
        onPicked: (_) {},
      ),
    );
    await pumpRow(tester, 2000, buttons: [list(), other()]);
    final context = tester.element(find.byKey(button));
    final both =
        list().widthHolding(context, long) +
        4 +
        other().widthHolding(context, 'QuickTime MOV');
    final caption = ExportModuleRow.captionWidthIn(context);
    final name = find.text(ExportCaption.paper.wordsIn(AppText.strings));

    await pumpRow(tester, caption + both, buttons: [list(), other()]);
    expect(
      tester.getTopLeft(find.byKey(second)).dy,
      tester.getTopLeft(find.byKey(button)).dy,
      reason: 'one row',
    );
    expect(
      tester.getTopLeft(find.byKey(button)).dx,
      greaterThanOrEqualTo(caption),
      reason: 'beside its caption',
    );

    await pumpRow(tester, caption + both - 1, buttons: [list(), other()]);
    expect(
      tester.getTopLeft(find.byKey(second)).dy,
      greaterThan(tester.getBottomLeft(name).dy),
      reason: 'under its caption',
    );
  });
}
