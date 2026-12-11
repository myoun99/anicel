import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/color/color_status_bar.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/number_pad_keyboard.dart';

/// 🗣️F-683 (유저 2026-12-10): 「컬러패널의 RGB 숫자로 입력하는것도 넘버패드
/// 띄우도록. 아무튼 숫자는 기본적으로 띄우는게 목표」 — a channel of the
/// colour's status bar is typed on the number pad, as every number the app
/// types; HEX, whose digits run A–F, stays a field in its place.
void main() {
  Finder key(String value) => find.byKey(ValueKey<String>(value));

  Future<List<int>> pumpBar(WidgetTester tester) async {
    final heard = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: StatefulBuilder(
                builder: (context, setState) => ColorStatusBar(
                  color: heard.lastOrNull ?? 0xFF336699,
                  onColorChanged: (color) => setState(() => heard.add(color)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return heard;
  }

  testWidgets('🎯a press on a channel opens the number pad under it — digits '
      'alone — and its keys type the channel, the others as they were', (
    tester,
  ) async {
    final heard = await pumpBar(tester);

    await tester.tap(key('color-status-r'));
    await tester.pumpAndSettle();
    expect(theNumberPadsNumber, findsOneWidget, reason: 'the pad');
    expect(thePadsLitKeys(tester), (minus: false, point: false));
    expect(
      tester.getTopLeft(theNumberPadsNumber).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(key('color-status-r')).dy),
      reason: 'under the readout',
    );
    for (final digit in ['2', '0', '0', 'enter']) {
      await tester.tap(key('color-status-r-pad-$digit'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(heard, [0xFFC86699]);
    expect(theNumberPadsNumber, findsNothing, reason: 'it closed');
  });

  testWidgets('its number pressed, the keyboard types it as on every pad', (
    tester,
  ) async {
    final heard = await pumpBar(tester);

    await tester.tap(key('color-status-b'));
    await tester.pumpAndSettle();
    await openThePadsKeyboard(tester);
    await tester.enterText(key('color-status-b-input'), '１x7');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      heard,
      [0xFF336611],
      reason: 'a letter does not land, a full-width digit reads half-width',
    );
  });

  testWidgets('HEX stays a field in its place: its digits run A–F', (
    tester,
  ) async {
    await pumpBar(tester);

    await tester.tap(key('color-status-hex'));
    await tester.pumpAndSettle();
    expect(key('color-status-hex-input'), findsOneWidget);
    expect(theNumberPadsNumber, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });
}
