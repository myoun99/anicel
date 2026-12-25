// 🗣️I-135 (유저 2026-10-27): 「브러시 사이즈 위젯 알약모드일때, 역시 사이즈
// 글자가 세로면 알기힘듬. 그러니 그냥 텍스트 독립시키자. 슬라이더 막대엔
// 텍스트 없애고, 연필버튼도 여기선 대체되니 없애고. … 이 위젯은 버튼이라
// 클릭가능. 클릭하면 연필버튼이랑 똑같은 동작으로 텍스트 직접 편집 … 그냥
// 고정크기로하자(…2000.0 의 길이…텍스트 중앙정렬). 그러고 불투명도도 그
// 고정크기로 통일」 — then, the bubbles beside the bars taking 「생각보다 너무
// 캔버스 좌우공간을」: 「이 시스템 없애고 그냥 해당하는 막대 슬라이더 위에 이
// 텍스트 두자. 물론 다 안들어가니 최대한 텍스트쪽 위젯 컴팩트하게 하고」, and
// of the sheet's three sizes (I-135-Q1): 「a로가자」 — 8, the pill 37 across.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/brush/brush_bar.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/brush_value_group.dart';
import 'package:anicel/src/ui/canvas/canvas_capsule.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/readout_text.dart';
import 'package:anicel/src/ui/text/text_measure.dart';
import 'package:anicel/src/ui/text/vertical_writing_text.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/theme/disabled_ink.dart';
import 'package:anicel/src/ui/theme/text_on_ground.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:anicel/src/ui/widgets/value_hands.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

const sides = ['size', 'opacity'];

Finder bar(String side) =>
    find.byKey(ValueKey<String>('brush-pill-$side-bar'));

Finder readout(String side) =>
    find.byKey(ValueKey<String>('brush-pill-$side-readout'));

Finder trackOf(String side) =>
    find.descendant(of: bar(side), matching: find.byType(FieldSliderTrack));

Finder wordsOf(String side) =>
    find.descendant(of: readout(side), matching: find.anyText());

final typing = find.byKey(const ValueKey<String>('field-slider-type-input'));

/// The number a readout writes, as the number pad its press opens shows it
/// (I-134): the number alone ([readoutParts]).
String numberOf(WidgetTester tester, String side) =>
    readoutParts(tester.widget<Text>(wordsOf(side)).data!).single.number;

/// What the open number pad shows at its top.
String? padShows(WidgetTester tester) =>
    tester.widget<Text>(theNumberPadsNumber).data;

final capsule = find.byKey(const ValueKey<String>('canvas-brush-pill'));

/// The pill alone, over a floor that hears what the pill passes on.
Future<ValueNotifier<BrushToolState>> pumpPill(
  WidgetTester tester, {
  List<Offset>? floor,
}) async {
  final brushTool = ValueNotifier(BrushToolState.defaults);
  addTearDown(brushTool.dispose);
  final bar = BrushBar();
  addTearDown(bar.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) => floor?.add(event.position),
              ),
            ),
            Center(
              child: BrushValuesPill(brushTool: brushTool, bar: bar),
            ),
          ],
        ),
      ),
    ),
  );
  return brushTool;
}

void main() {
  // In the face the app wears: the pill is as wide as its numbers, and the
  // test font's squares run wider than any number in it.
  setUpAll(loadTheAppFaces);

  testWidgets('in the app\'s face the pill stands 37 across where it stood '
      '28 — 「2000.0」 at 8 whole in readouts 35 across — as I-135-Q1 took '
      'it (「a로가자」)', (tester) async {
    await pumpPill(tester);
    expect(tester.getSize(capsule).width, 37);
    for (final side in sides) {
      expect(tester.getSize(readout(side)).width, 35, reason: side);
    }
  });

  // 🗣️the-size-steps-say-what-they-follow (유저 2026-12-20): 「한걸음
  // 올리기/내리기 버튼은 호버시 툴팁에 추가로 툴 사이즈 패널의 기준을
  // 따릅니다 이런식으로」.
  for (final (language, follows) in const [
    (AppLanguage.en, 'Follows the sizes in the Tool size panel.'),
    (AppLanguage.ja, 'ツールサイズパネルにあるサイズの順に変わります。'),
    (AppLanguage.ko, '툴 사이즈 패널에 있는 크기 순서를 따릅니다.'),
    (AppLanguage.fr, 'Suit les tailles du panneau Taille de l\'outil.'),
    (AppLanguage.zhHans, '按“工具大小”面板中的大小依次变化。'),
  ]) {
    testWidgets('the size\'s ± say the rack they follow under their own '
        'words, and the opacity\'s say their own alone — in '
        '${language.name}', (tester) async {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      await pumpPill(tester);
      final words = AppText.strings;
      for (final (way, own) in [
        ('up', words.stepUp),
        ('down', words.stepDown),
      ]) {
        String said(String side) => tester
            .appIconButton(
              find.descendant(
                of: bar(side),
                matching: find.byKey(
                  ValueKey<String>('field-slider-step-$way'),
                ),
              ),
            )
            .tooltip;
        expect(said('size'), '$own\n$follows');
        expect(said('opacity'), own);
      }
    });
  }

  testWidgets('the pill\'s bars write nothing and wear no pencil — their ± '
      'stay — and their numbers stand in readouts, the size without its px '
      'and the opacity without its %; the strip\'s bars still write their '
      'own, units and pencils and all', (tester) async {
    final brushTool = await pumpPill(tester);

    for (final side in sides) {
      for (final writing in [
        find.anyText(),
        find.byType(VerticalWritingText),
      ]) {
        expect(
          find.descendant(of: bar(side), matching: writing),
          findsNothing,
          reason: '$side: nothing written in the bar',
        );
      }
      expect(
        find.descendant(
          of: bar(side),
          matching: find.byKey(const ValueKey<String>('field-slider-type')),
        ),
        findsNothing,
        reason: '$side: 「연필버튼도 여기선 대체되니 없애고」',
      );
      expect(
        find.descendant(
          of: bar(side),
          matching: find.byKey(const ValueKey<String>('field-slider-step-up')),
        ),
        findsOneWidget,
        reason: '$side: its ± stay',
      );
    }
    String said(String side) => tester.widget<Text>(wordsOf(side)).data!;
    expect(said('size'), matches(RegExp(r'^\d+\.\d$')), reason: 'no px');
    expect(said('opacity'), matches(RegExp(r'^\d+$')), reason: 'no %');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: BrushValueBars(
              brushTool: brushTool,
              widths: BrushValueBars.full,
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining(' px'), findsOneWidget);
    expect(find.textContaining('%'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('field-slider-type')),
      findsNWidgets(2),
    );
    for (final side in sides) {
      expect(readout(side), findsNothing, reason: '$side: the strip\'s own');
    }
  });

  testWidgets('each number stands right above its bar — two pixels over it, '
      'across the pill a pixel in from its ring either side — and stays '
      'there whatever the bar says', (tester) async {
    final brushTool = await pumpPill(tester);
    final pill = tester.getRect(capsule);
    final laid = {
      for (final side in sides) side: tester.getRect(readout(side)),
    };
    for (final side in sides) {
      final number = laid[side]!;
      expect(
        tester.getRect(bar(side)).top - number.bottom,
        closeTo(2, 0.01),
        reason: '$side: right above its bar',
      );
      expect(number.left, closeTo(pill.left + 1, 0.01), reason: side);
      expect(number.right, closeTo(pill.right - 1, 0.01), reason: side);
    }
    expect(
      laid['opacity']!.top - tester.getRect(bar('size')).bottom,
      closeTo(BrushValueBars.gap, 0.01),
      reason: 'the opacity\'s number a step under the size\'s bar',
    );

    for (final (size, opacity) in [
      (BrushToolState.minSize, 0.0),
      (BrushToolState.maxSize, 1.0),
    ]) {
      brushTool.value = brushTool.value
          .withActiveSize(size)
          .withActiveOpacity(opacity);
      await tester.pump();
      for (final side in sides) {
        expect(
          tester.getRect(readout(side)),
          laid[side],
          reason: '$side at $size, $opacity',
        );
      }
    }
  });

  // 🗣️F-493 (유저 2026-10-28): 「4자리(99.9 등 숫자2개+점+숫자하나)를 지금의
  // 길이에서 최대치로 키우도록. 즉 0.1이나 99.9나 텍스트크기 똑같고(지금보다는
  // 큼.), 100넘어가면 작아지고, 1000넘어가면 또 작아지는 방식으로 가변으로
  // 크기조절. 불투명도도 규칙은 통일」.
  group('the two readouts are one fixed box — 「2000.0」 whole at 8 and a '
      'pixel either side, as I-135-Q1 took it — and their letters', () {
    /// The letters' size where [side]'s readout says what it says now.
    double? lettersOf(WidgetTester tester, String side) =>
        tester.widget<Text>(wordsOf(side)).style?.fontSize;

    Future<void> hold(
      WidgetTester tester,
      ValueNotifier<BrushToolState> brushTool,
      double size,
      double opacity,
    ) async {
      brushTool.value = brushTool.value
          .withActiveSize(size)
          .withActiveOpacity(opacity);
      await tester.pump();
    }

    testWidgets('as large as the box lets four letters be — 「0.7」 and '
        '「99.9」 alike, and the opacity\'s 「0」, 「50」 and 「100」 with them '
        '— smaller at five (「100.0」) and smaller again at six (「2000.0」)', (
      tester,
    ) async {
      final brushTool = await pumpPill(tester);
      await hold(tester, brushTool, BrushToolState.minSize, 0);
      final four = lettersOf(tester, 'size')!;
      expect(four, greaterThan(8), reason: '「지금보다는 큼」');
      expect(lettersOf(tester, 'opacity'), four, reason: '「0」');

      for (final (size, opacity, saysSize, saysOpacity) in [
        (99.9, 0.5, '99.9', '50'),
        (12.3, 1.0, '12.3', '100'),
      ]) {
        await hold(tester, brushTool, size, opacity);
        expect(numberOf(tester, 'size'), saysSize, reason: '⛔premise');
        expect(numberOf(tester, 'opacity'), saysOpacity, reason: '⛔premise');
        expect(lettersOf(tester, 'size'), four, reason: saysSize);
        expect(lettersOf(tester, 'opacity'), four, reason: saysOpacity);
      }

      await hold(tester, brushTool, 100, 1);
      expect(numberOf(tester, 'size'), '100.0', reason: '⛔premise');
      final five = lettersOf(tester, 'size')!;
      expect(five, lessThan(four), reason: '「100넘어가면 작아지고」');

      await hold(tester, brushTool, BrushToolState.maxSize, 1);
      expect(numberOf(tester, 'size'), '2000.0', reason: '⛔premise');
      expect(
        lettersOf(tester, 'size'),
        lessThan(five),
        reason: '「1000넘어가면 또 작아지는」',
      );
    });

    testWidgets('each size the largest whole one at which every number of '
        'its length stands whole in the box — a pixel more, the widest '
        'would not', (
      tester,
    ) async {
      final brushTool = await pumpPill(tester);
      final context = tester.element(readout('size'));
      final box = tester.getSize(readout('size')).width - 2;
      final style = FieldSlider.valueStyleIn(context)!.copyWith(height: 1);
      double widestAt(double letters, String shape) =>
          TextMeasure(context, style.copyWith(fontSize: letters)).widest(
            everyDigitIn((digit) => shape.replaceAll('0', digit)),
          );

      for (final (size, shape) in [
        (12.3, '00.0'),
        (100.0, '000.0'),
        (1000.0, '0000.0'),
      ]) {
        await hold(tester, brushTool, size, 1);
        final letters = lettersOf(tester, 'size')!;
        expect(widestAt(letters, shape), lessThanOrEqualTo(box), reason: shape);
        expect(letters, letters.roundToDouble(), reason: '$shape: whole');
        expect(widestAt(letters + 1, shape), greaterThan(box), reason: shape);
      }
    });

    testWidgets('the box stands as it stood whatever the number, as tall as '
        'the largest letters and the two pixels above and below them, and '
        'the number on a line as tall as its letters in its middle', (
      tester,
    ) async {
      final brushTool = await pumpPill(tester);
      final context = tester.element(readout('size'));
      final atEight = FieldSlider.valueStyleIn(
        context,
      )!.copyWith(fontSize: 8, height: 1);
      await hold(tester, brushTool, 12.3, 0.5);
      final fixed = Size(
        TextMeasure(context, atEight).size('2000.0').width.ceilToDouble() + 2,
        lettersOf(tester, 'size')! + 4,
      );

      for (final (size, opacity) in [
        (BrushToolState.minSize, 0.0),
        (12.3, 0.5),
        (100.0, 0.5),
        (BrushToolState.maxSize, 1.0),
      ]) {
        await hold(tester, brushTool, size, opacity);
        for (final side in sides) {
          expect(tester.getSize(readout(side)), fixed, reason: '$side, $size');
          // The line as tall as its letters — not the theme's 1.45, which
          // sinks the digits a pixel and more under the box's middle.
          expect(
            tester.getSize(wordsOf(side)).height,
            lettersOf(tester, side),
            reason: side,
          );
          final words = tester.getCenter(wordsOf(side));
          final box = tester.getCenter(readout(side));
          expect(words.dx, closeTo(box.dx, 0.5), reason: '$side: centred');
          expect(words.dy, closeTo(box.dy, 0.5), reason: '$side: centred');
        }
      }
    });
  });

  testWidgets('a press on a readout opens its bar\'s number pad, as its '
      'pencil did, with the readout standing where it stood; the typed '
      'number lands, and the readout says it', (tester) async {
    final brushTool = await pumpPill(tester);
    final before = tester.getRect(readout('size'));
    for (final side in sides) {
      expect(
        find.descendant(
          of: readout(side),
          matching: find.tooltipSaying(AppText.strings.valueTypeIn),
        ),
        findsOneWidget,
        reason: '$side: it says what its pencil said',
      );
    }

    await tester.tap(readout('size'));
    await tester.pumpAndSettle();
    expect(padShows(tester), numberOf(tester, 'size'));
    expect(tester.getRect(readout('size')), before, reason: 'it stays');
    await openThePadsKeyboard(tester);
    await tester.enterText(typing, '25');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(brushTool.value.activeSize, closeTo(25, 1e-9));
    expect(tester.widget<Text>(wordsOf('size')).data, '25.0');

    await tester.tap(readout('opacity'));
    await tester.pumpAndSettle();
    expect(padShows(tester), numberOf(tester, 'opacity'));
  });

  testWidgets('a tool that reads no size dims the size\'s readout, and a '
      'press there types nothing — the keyboard passes it over — the '
      'opacity\'s still answers', (tester) async {
    final brushTool = await pumpPill(tester);
    brushTool.value = brushTool.value.copyWith(tool: CanvasTool.fill);
    await tester.pump();
    expect(brushTool.value.supports(ToolParameter.size), isFalse);

    // The pill's own ground, which the numbers stand on.
    final ground = Theme.of(tester.element(capsule)).colorScheme.surface;
    Color? inkOf(String side) =>
        tester.widget<Text>(wordsOf(side)).style?.color;
    expect(
      inkOf('size'),
      dimmedIfDisabled(textOnColor(ground), enabled: false),
    );
    expect(inkOf('opacity'), textOnColor(ground));

    await tester.tap(readout('size'));
    await tester.pumpAndSettle();
    expect(theNumberPadsNumber, findsNothing);
    final plate = find.descendant(
      of: readout('size'),
      matching: find.byType(RailPlateButton),
    );
    Focus.of(tester.element(plate)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(theNumberPadsNumber, findsNothing, reason: 'nor the keyboard\'s');
    await tester.tap(readout('opacity'));
    await tester.pumpAndSettle();
    expect(padShows(tester), numberOf(tester, 'opacity'));
  });

  testWidgets('the pill is its capsule and nothing beside it — as wide as '
      'the band it asks of the canvas — and a press just past its edge '
      'reaches the drawing', (tester) async {
    final floor = <Offset>[];
    await pumpPill(tester, floor: floor);
    final pill = tester.getRect(capsule);
    expect(tester.getRect(find.byType(BrushValuesPill)), pill);
    expect(BrushValuesPill.widthIn(tester.element(capsule)), pill.width);

    final past = Offset(pill.right + 2, tester.getCenter(readout('size')).dy);
    await tester.tapAt(past);
    expect(floor, [past]);
  });

  // 🗣️F-528 (유저 2026-11-01): 「브러시 사이즈쪽 알약의 한걸음 올리기,내리기
  // 버튼들. 너무 작으니 좌우 길이 알약 다 차지하도록 크기 키우기」.
  group('🚨F-528', () {
    Rect cell(WidgetTester tester, String side, String which) =>
        tester.getRect(
          find.descendant(
            of: bar(side),
            matching: find.byKey(ValueKey<String>('field-slider-step-$which')),
          ),
        );

    void expectTheStepsRunThePill(WidgetTester tester) {
      final pill = tester.getRect(capsule);
      for (final side in sides) {
        final down = cell(tester, side, 'down');
        final up = cell(tester, side, 'up');
        expect(down.left, pill.left + 1, reason: side);
        expect(up.right, pill.right - 1, reason: side);
        expect(down.right, up.left, reason: side);
        expect(down.width, up.width, reason: side);
      }
    }

    testWidgets('each bar\'s ± run the whole pill inside its ring, a half '
        'each, and its track keeps its thickness, centred over them', (
      tester,
    ) async {
      await pumpPill(tester);
      expectTheStepsRunThePill(tester);
      final pill = tester.getRect(capsule);
      final thickness = BrushValueBars.stoodThicknessIn(
        tester.element(capsule),
      );
      for (final side in sides) {
        final track = tester.getRect(trackOf(side));
        expect(track.width, thickness, reason: side);
        expect(track.center.dx, pill.center.dx, reason: side);
      }
    });

    // ↩️Right at the pill's edge, till every icon button was pressed on the
    // circle one sees of it (F-750-Q3, 유저 2026-12-25: 「눌리는자리도 원으로
    // 하라고」).
    testWidgets('a press at the side of a step\'s circle is the step\'s, and '
        'one past it steps nothing and reaches no drawing', (tester) async {
      final floor = <Offset>[];
      final brushTool = await pumpPill(tester, floor: floor);
      double size() => brushTool.value.activeSize;
      Offset beside(Rect cell, double by) =>
          cell.center + Offset(cell.shortestSide / 2 + by, 0);
      final up = cell(tester, 'size', 'up');
      final before = size();

      await tester.tapAt(beside(up, -1));
      await tester.pump();
      final stepped = size();
      expect(stepped, greaterThan(before));

      expect(beside(up, 1).dx, lessThan(up.right), reason: '⛔premise');
      await tester.tapAt(beside(up, 1));
      await tester.pump();
      expect(size(), stepped);
      expect(floor, isEmpty);

      await tester.tapAt(beside(cell(tester, 'size', 'down'), -1));
      await tester.pump();
      expect(size(), lessThan(stepped));
    });

    testWidgets('they follow the pill where the OS text widens it', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpPill(tester);
      final width = tester.getSize(capsule).width;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pump();
      expect(tester.getSize(capsule).width, greaterThan(width));
      expectTheStepsRunThePill(tester);
    });

    testWidgets('the bars the strip lays keep the ± of their own height', (
      tester,
    ) async {
      final brushTool = ValueNotifier(BrushToolState.defaults);
      addTearDown(brushTool.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Center(
              child: BrushValueBars(
                brushTool: brushTool,
                widths: BrushValueBars.full,
              ),
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(ValueSteps).first).height,
        BrushValueBars.barHeight,
      );
    });
  });

  testWidgets('its size is known before it is laid out — stood and lying, at '
      'twice the OS text too: where it stands is', (
    tester,
  ) async {
    final brushTool = ValueNotifier(BrushToolState.defaults);
    addTearDown(brushTool.dispose);
    final bar = BrushBar();
    addTearDown(bar.dispose);
    await tester.binding.setSurfaceSize(const Size(1600, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final scale in [1.0, 2.0]) {
      for (final stood in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(1600, 1600),
                textScaler: TextScaler.linear(scale),
              ),
              child: Material(
                child: Center(
                  child: BrushValuesPill(
                    brushTool: brushTool,
                    bar: bar,
                    stood: stood,
                  ),
                ),
              ),
            ),
          ),
        );
        final sizes = BrushValuesPill.sizesIn(
          tester.element(find.byType(BrushValuesPill)),
        );
        final own = stood ? sizes.stood : sizes.lying;
        final laid = tester.getSize(capsule);
        expect(laid.width, closeTo(own.width, 0.01), reason: '$stood $scale');
        expect(laid.height, closeTo(own.height, 0.01), reason: '$stood $scale');
        expect(
          tester.getCenter(find.byKey(const ValueKey('brush-bar-grip'))) -
              tester.getTopLeft(capsule),
          stood
              ? offsetMoreOrLessEquals(
                  Offset(laid.width / 2, BrushValuesPill.heldAt),
                )
              : offsetMoreOrLessEquals(
                  Offset(BrushValuesPill.heldAt, laid.height / 2),
                ),
        );
      }
    }
  });

  testWidgets('the pill keeps the view pill\'s room inside both its ends', (
    tester,
  ) async {
    await pumpPill(tester);
    final pill = tester.getRect(capsule);
    expect(
      tester.getRect(find.byType(BrushBarGrip)).top - pill.top,
      CanvasCapsule.barPillEnd,
    );
    expect(
      pill.bottom - tester.getRect(find.byType(BrushValueBars)).bottom,
      CanvasCapsule.barPillEnd,
    );
  });

  testWidgets('the pill\'s tracks keep the length the numbers gave them '
      'while they stood in them, a glyph to a cell — the ± alone under '
      'them, and the blend as long as they are', (tester) async {
    await pumpPill(tester);
    final context = tester.element(capsule);
    final thickness = BrushValueBars.stoodThicknessIn(context);
    // The bars as they stood their numbers until I-135 (F-460).
    final stood = [
      FieldSlider(
        label: AppText.strings.brSize,
        nameInside: false,
        value: 1,
        min: BrushToolState.minSize,
        max: BrushToolState.maxSize,
        scale: FieldSliderScale.exponential,
        height: thickness,
        axis: Axis.vertical,
        upright: true,
        onChanged: null,
      ),
      FieldSlider.opacity(
        label: AppText.strings.brOpacity,
        nameInside: false,
        value: 1,
        height: thickness,
        axis: Axis.vertical,
        upright: true,
        onChanged: null,
      ),
    ];
    final track = stood
        .map((bar) => bar.narrowestIn(context) - FieldSlider.handsReach)
        .reduce(math.max)
        .ceilToDouble();

    for (final side in sides) {
      expect(tester.getSize(trackOf(side)).height, track, reason: side);
      expect(
        tester.getSize(bar(side)).height,
        track + FieldSlider.readoutHandsReach,
        reason: side,
      );
    }
    expect(
      tester
          .getSize(
            find.byKey(const ValueKey<String>('brush-tool-blend-menu-button')),
          )
          .height,
      track,
    );
  });
}
