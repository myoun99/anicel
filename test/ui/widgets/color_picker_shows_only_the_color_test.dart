import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/color/color_slot_pair.dart';
import 'package:anicel/src/ui/color/color_status_bar.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/color_swatch_button.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart' show Pill;
import 'package:anicel/src/ui/widgets/swatch_dot.dart';

/// **F-23 — the picker stopped saying what your finger is already on.**
///
/// 유저 2026-08-24: 「지금 캔버스패널 색 선택시 왼쪽위에 **캔버스라고 써있거나
/// 하는데, 그거 그냥 제거. 안뜨도록.** 오른쪽에 있는 **선택된 색 보여주는것도
/// 어차피 버튼자체가 색 보여주는거니까 겹치니까 삭제.** 대신 해당 위치에
/// **현재 색 반영** 이라는 버튼 추가 … 그리고 아래에 컬러 패널처럼 **hex나
/// RGB있는거 그대로 로직 재사용** … 그리고 **색 보여주는건 싹 다 일반
/// 동그라미로 변경**」
void main() {
  Future<List<int>> pumpAndOpen(
    WidgetTester tester, {
    int color = 0xFF102030,
    int current = 0xFFAABBCC,
    VoidCallback? onNone,
  }) async {
    final picked = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: ColorSwatchButton(
              keyValue: 'probe-color-button',
              color: color,
              currentColorOf: () => current,
              onChanged: picked.add,
              onNone: onNone,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('probe-color-button')));
    await tester.pumpAndSettle();
    return picked;
  }

  testWidgets('it opens with no title and no second swatch', (tester) async {
    await pumpAndOpen(tester);

    expect(
      find.byKey(const ValueKey<String>('color-picker-wheel')),
      findsOneWidget,
      reason: 'fixture premise: the picker is open',
    );
    expect(
      find.byKey(const ValueKey<String>('color-picker-preview')),
      findsNothing,
      reason: 'the trigger IS the preview — 「겹치니까 삭제」',
    );
    expect(
      find.text('Canvas'),
      findsNothing,
      reason: 'the window no longer names the colour it was opened for',
    );
  });

  testWidgets('「현재 색 반영」 takes the tool colour', (tester) async {
    final picked = await pumpAndOpen(tester, current: 0xFFAABBCC);

    await tester.tap(
      find.byKey(const ValueKey<String>('color-picker-use-current')),
    );
    await tester.pumpAndSettle();

    expect(picked, isNotEmpty);
    expect(
      picked.last,
      0xFFAABBCC,
      reason: 'the button copies the colour the tool is on right now',
    );
  });

  testWidgets('and the readout below it is the colour window\'s own', (
    tester,
  ) async {
    final picked = await pumpAndOpen(tester);

    expect(
      find.byKey(const ValueKey<String>('color-picker-status')),
      findsOneWidget,
      reason: '「hex나 RGB있는거 그대로 로직 재사용」',
    );

    // Typing a hex there moves the picker, because both write one colour.
    await tester.tap(find.byKey(const ValueKey<String>('color-status-hex')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('color-status-hex-input')),
      '336699',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(picked.last, 0xFF336699);
  });

  // 🗣️유저 2026-12-26: 「컬러 아이콘이 전체적으로 테두리있는거 발견했거든?
  // … 그거도 테두리없이 심플하게」. White, so that a line round it is seen.
  const white = Color(0xFFFFFFFF);
  for (final (shows, colour) in <(String, Widget)>[
    (
      'the pair of the colours\' button',
      ColorSlotPair(
        foreground: white,
        background: white,
        onBackgroundTap: () {},
      ),
    ),
    (
      'a swatch that opens the wheel',
      ColorSwatchButton(
        keyValue: 'probe',
        color: 0xFFFFFFFF,
        onChanged: (_) {},
      ),
    ),
    (
      'the readout',
      ColorStatusBar(color: 0xFFFFFFFF, onColorChanged: (_) {}),
    ),
  ]) {
    testWidgets('$shows shows a colour as the app\'s one dot, with nothing '
        'drawn round it', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(body: Center(child: colour)),
        ),
      );
      await tester.pumpAndSettle();
      final dots = find.byType(SwatchDot);
      expect(dots, findsWidgets);
      for (final dot in dots.evaluate()) {
        expect((dot.widget as SwatchDot).color, white);
        expect(
          dot.renderObject,
          paintsExactlyCountTimes(#drawCircle, 1),
          reason: 'its fill, and no line',
        );
        // Nothing else of its size stands round it.
        final at = tester.getRect(find.byWidget(dot.widget));
        for (final box in find.byType(DecoratedBox).evaluate()) {
          final face = (box.widget as DecoratedBox).decoration;
          if (tester.getRect(find.byWidget(box.widget)) == at) {
            expect((face as BoxDecoration).border, isNull);
          }
        }
      }
    });
  }

  test('the button label is a translated string, not typed Korean', () {
    expect(AppText.strings.colorUseCurrent, isNotEmpty);
    expect(AppText.strings.colorNone, isNotEmpty);
  });

  testWidgets('🚨every control the window can hold FITS in the window', (
    tester,
  ) async {
    // ⛔THIS IS WHY THE 「없음」 ROW IS A ROW (`Q-f22-none` 답 1번: 「그 창
    // **아래**에 「없음」 버튼이 **한 줄 더**」). Putting it beside 「현재 색
    // 반영」 read as the tidier layout and overflowed the window by 100px —
    // 「Use current color」 very nearly fills 248 on its own — so the striped
    // overflow bar went up in twelve unrelated tests before anything here
    // said a word about it.
    //
    // ⚠️`onNone` non-null is the WIDEST the window ever gets. A fixture that
    // opened the picker without it would measure the narrow case forever.
    await pumpAndOpen(tester, onNone: () {});
    expect(
      find.byKey(const ValueKey<String>('color-picker-none')),
      findsOneWidget,
      reason: 'fixture premise: the widest case is the one on screen',
    );
    expect(
      tester.takeException(),
      isNull,
      reason: 'a RenderFlex overflow here is a striped bar the user sees',
    );
  });

  group('🗣️F-640 — the window shows what its host uses and nothing else', () {
    // 유저 2026-12-03: 「불투명도랑 있음버튼 이 창에선 쓸모없으니 그냥
    // 안보이게. 이 컬러휠창 쓰는 다른곳도 마찬가지임. 도구설정에서 필요한거만
    // 보이고 사라지듯이」. ↩️Until then every seat stayed, dead (유저
    // 2026-08-26: 「none버튼 신설해서 캔버스알약쪽이랑 멤버쪽에 존재하도록」).
    Finder key(String value) => find.byKey(ValueKey<String>(value));

    Future<void> openWith(
      WidgetTester tester, {
      int Function()? currentColorOf,
      VoidCallback? onNone,
    }) async {
      // A fresh app, so a window opened before is gone with its navigator.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Center(
              child: ColorSwatchButton(
                keyValue: 'probe-color-button',
                color: 0xFF102030,
                currentColorOf: currentColorOf,
                onChanged: (_) {},
                onNone: onNone,
              ),
            ),
          ),
        ),
      );
      await tester.tap(key('probe-color-button'));
      await tester.pumpAndSettle();
    }

    testWidgets('「없음」 is not there where absence is not a value — and '
        'with no opacity either, its row is not there and the window is '
        'that much shorter', (tester) async {
      double underTheWheel() =>
          tester.getRect(key('color-picker-status')).top -
          tester.getRect(key('color-picker-wheel')).bottom;
      await openWith(tester, currentColorOf: () => 0xFFAABBCC, onNone: () {});
      expect(underTheWheel(), greaterThan(0), reason: 'fixture: the row');
      await openWith(tester, currentColorOf: () => 0xFFAABBCC);

      expect(key('color-picker-none'), findsNothing);
      expect(key('color-picker-opacity'), findsNothing);
      expect(underTheWheel(), moreOrLessEquals(0));
    });

    testWidgets('「현재 색 반영」 is not there where there is no tool colour — '
        'and its row keeps its seat, so the wheel stands where it stood', (
      tester,
    ) async {
      await openWith(tester, currentColorOf: () => 0xFFAABBCC);
      final wheelWith = tester.getRect(key('color-picker-wheel')).top;
      await openWith(tester);

      expect(key('color-picker-use-current'), findsNothing);
      expect(
        tester.getRect(key('color-picker-wheel')).top,
        moreOrLessEquals(wheelWith),
      );
    });

    testWidgets('「없음」 alone stands on the right, where it stands beside the '
        'bar', (tester) async {
      await openWith(tester, onNone: () {});
      final none = tester.getRect(key('color-picker-none'));
      final wheel = tester.getRect(key('color-picker-wheel'));
      expect(key('color-picker-opacity'), findsNothing);
      expect(none.right, moreOrLessEquals(wheel.right, epsilon: 2));
      expect(tester.widget<Pill>(key('color-picker-none')).onTap, isNotNull);
    });
  });
}
