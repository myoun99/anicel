import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/color_swatch_button.dart';

import '../../helpers/text_finders.dart';

/// 🗣️I-193 (유저 2026-12-04): 「캔버스알약에서 캔버스용지색/페이스트보드색/
/// 배경색 바꾸는 컬러휠창에 현재색반영 오른쪽에 리셋버튼 추가. 색
/// 기본상태로 초기화하는것」 — the one colour window holds 「초기화」 right of
/// 「현재 색 반영」 wherever its host hands it a default, and a press puts the
/// default back: the colour, its opacity and the plane there. It is lit and
/// pressable exactly while that would change something (I-176).
void main() {
  const theDefault = 0xFF141517;
  Finder key(String value) => find.byKey(ValueKey<String>(value));

  tearDown(() => AppText.settings.value = const AppLanguageSettings());

  /// A swatch of [color] opened, its window handing what it emits to the
  /// list returned.
  Future<List<int>> open(
    WidgetTester tester, {
    int color = 0xFF102030,
    int? defaultColor = theDefault,
    bool none = false,
    bool keepsAlpha = false,
    VoidCallback? onNone,
    ThemeData? theme,
  }) async {
    final picked = <int>[];
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: ColorSwatchButton(
              keyValue: 'probe-color-button',
              color: color,
              currentColorOf: () => 0xFFAABBCC,
              defaultColor: defaultColor,
              none: none,
              keepsAlpha: keepsAlpha,
              onNone: onNone,
              onChanged: picked.add,
            ),
          ),
        ),
      ),
    );
    await tester.tap(key('probe-color-button'));
    await tester.pumpAndSettle();
    return picked;
  }

  /// The colour [button]'s words are drawn in.
  Color? wordsOf(WidgetTester tester, String button) => tester
      .renderObject<RenderParagraph>(
        find.descendant(of: key(button), matching: find.anyRichText()),
      )
      .text
      .style
      ?.color;

  bool pressable(WidgetTester tester) =>
      tester.widget<TextButton>(key('color-picker-reset')).onPressed != null;

  Future<void> reset(WidgetTester tester) async {
    await tester.tap(key('color-picker-reset'));
    await tester.pumpAndSettle();
  }

  testWidgets('「초기화」 stands right of 「현재 색 반영」, on its row', (
    tester,
  ) async {
    await open(tester);

    final useCurrent = tester.getRect(key('color-picker-use-current'));
    final reset = tester.getRect(key('color-picker-reset'));
    expect(reset.left, greaterThanOrEqualTo(useCurrent.right - 0.5));
    expect(reset.center.dy, moreOrLessEquals(useCurrent.center.dy));
    expect(
      reset.right,
      moreOrLessEquals(tester.getRect(key('color-picker-wheel')).right),
      reason: 'the row\'s right end, where 「현재 색 반영」 stood alone',
    );
  });

  testWidgets('opened on another colour it is lit; a press puts the default '
      'back exactly, and then it is out — until the colour moves again', (
    tester,
  ) async {
    final picked = await open(tester);
    expect(pressable(tester), isTrue);
    expect(wordsOf(tester, 'color-picker-reset'), AppColors.accent);
    expect(
      wordsOf(tester, 'color-picker-use-current'),
      isNot(AppColors.accent),
      reason: 'a button that is no reset is not lit by the law',
    );

    await reset(tester);

    expect(picked.last, theDefault, reason: 'the default, to the bit');
    expect(pressable(tester), isFalse, reason: 'nothing left to put back');
    expect(wordsOf(tester, 'color-picker-reset'), isNot(AppColors.accent));

    await tester.tap(key('color-picker-use-current'));
    await tester.pumpAndSettle();
    expect(pressable(tester), isTrue, reason: 'another colour again');
    expect(wordsOf(tester, 'color-picker-reset'), AppColors.accent);
  });

  testWidgets('opened on the default it is out', (tester) async {
    await open(tester, color: theDefault);
    expect(pressable(tester), isFalse);
    expect(wordsOf(tester, 'color-picker-reset'), isNot(AppColors.accent));
  });

  testWidgets('a plane absent on its default colour is lit — the default '
      'state is the plane there — and a press brings it back', (
    tester,
  ) async {
    final picked = await open(
      tester,
      color: theDefault,
      none: true,
      keepsAlpha: true,
      onNone: () {},
    );
    expect(pressable(tester), isTrue);

    await reset(tester);

    expect(picked, [theDefault], reason: 'emitted: the plane is there');
    expect(pressable(tester), isFalse);
  });

  testWidgets('where the host keeps alpha, the default\'s opacity comes back '
      'with its colour', (tester) async {
    final picked = await open(
      tester,
      color: (theDefault & 0x00FFFFFF) | 0x40000000,
      keepsAlpha: true,
    );
    expect(pressable(tester), isTrue, reason: 'the opacity differs');

    await reset(tester);

    expect(picked.last, theDefault);
    expect(pressable(tester), isFalse);
  });

  testWidgets('a host with no default has no 「초기화」, and the row keeps '
      'its seat', (tester) async {
    await open(tester);
    final wheel = tester.getRect(key('color-picker-wheel')).top;
    await open(tester, defaultColor: null);

    expect(key('color-picker-reset'), findsNothing);
    expect(key('color-picker-use-current'), findsOneWidget);
    expect(tester.getRect(key('color-picker-wheel')).top, wheel);
  });

  /// The window's two words, each said on one line and running over
  /// nothing.
  void bothOnOneLine(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    for (final button in ['color-picker-use-current', 'color-picker-reset']) {
      final words = tester.renderObject<RenderParagraph>(
        find.descendant(of: key(button), matching: find.anyRichText()),
      );
      final line = words.getMinIntrinsicHeight(double.infinity);
      expect(words.size.height / line, moreOrLessEquals(1), reason: button);
      expect(words.didExceedMaxLines, isFalse, reason: button);
    }
  }

  for (final language in AppLanguage.values) {
    testWidgets('🚨the widest window says both words on one line and runs '
        'over nothing — ${language.name}', (tester) async {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await open(tester, keepsAlpha: true, onNone: () {});

      bothOnOneLine(tester);
    });

    // The app's own word face is smaller than Material's labelLarge, so a
    // window measured in the wrong one of the two was only too wide; a
    // theme naming a wider one — spaced out, as tall as the app's, the row
    // being of a fixed height — tells whose face the window measures.
    testWidgets('a theme\'s word face is the one the window measures — '
        '${language.name}', (tester) async {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final app = buildAppTheme();
      await open(
        tester,
        keepsAlpha: true,
        onNone: () {},
        theme: app.copyWith(
          textButtonTheme: TextButtonThemeData(
            style: app.textButtonTheme.style!.copyWith(
              textStyle: WidgetStatePropertyAll(
                app.textButtonTheme.style!.textStyle!
                    .resolve(const {})!
                    .copyWith(letterSpacing: 4),
              ),
            ),
          ),
        ),
      );

      bothOnOneLine(tester);
    });
  }
}
