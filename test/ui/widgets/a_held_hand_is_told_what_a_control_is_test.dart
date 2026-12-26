import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/input/control_press_claim.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

import '../../helpers/text_finders.dart';

/// A finger or a pen HELD on a control is told what it is — its tooltip,
/// summoned by the long press — though the control's claim took the press.
///
/// 🚨Measured on a Galaxy Tab (2026-12-15): a locked cell of the import
/// window, held four to five seconds by a finger and by a pen, never said
/// why it was locked. A hand held on glass is never still: it reports moves
/// a fraction of a pixel long, and pressure, while it rests. The claim
/// takes the arena on the FIRST move, whatever its length
/// ([ControlPressClaim] — 「클릭이 버튼이면 스크롤 절대 발생안하게」), and
/// the tooltip's long press, an arena member, was rejected with everyone
/// else. ⛔`tester.longPress` holds a pointer stiller than any hand and
/// never saw it: every hold here trembles.
void main() {
  const kinds = [PointerDeviceKind.touch, PointerDeviceKind.stylus];

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(body: Center(child: child)),
    ),
  );

  /// A claimed control as a cell of the import window is one: the claim
  /// around an ink well that only looks pressed ([silentPress]).
  Widget control(VoidCallback? onPressed) => ControlPressClaim(
    onPressed: onPressed,
    child: InkWell(
      key: const ValueKey<String>('control'),
      onTap: silentPress(onPressed),
      child: const SizedBox(width: 48, height: 32),
    ),
  );

  /// Presses [at] with [kind] and holds it past the long-press time,
  /// trembling well inside the long press's own slop the whole while, as a
  /// hand on glass does.
  Future<TestGesture> holdTrembling(
    WidgetTester tester,
    Offset at,
    PointerDeviceKind kind,
  ) async {
    final hand = await tester.startGesture(at, kind: kind);
    for (var i = 0; i < 8; i += 1) {
      await hand.moveBy(Offset(i.isEven ? 0.5 : -0.5, 0.25));
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The window fades in over 150ms.
    await tester.pump(const Duration(milliseconds: 200));
    return hand;
  }

  /// Whether [words] are said on screen.
  bool says(WidgetTester tester, String words) => tester
      .widgetList<Text>(find.anyText())
      .any((text) => (text.data ?? text.textSpan?.toPlainText()) == words);

  Future<void> letGo(WidgetTester tester, TestGesture hand) async {
    await hand.up();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  for (final kind in kinds) {
    group('${kind.name} held, trembling,', () {
      testWidgets('on a DEAD control says why — the claim stands, and so '
          'does the long press', (tester) async {
        await pump(
          tester,
          AppTooltip(message: 'Why it is locked', child: control(null)),
        );

        final hand = await holdTrembling(
          tester,
          tester.getCenter(find.byKey(const ValueKey<String>('control'))),
          kind,
        );
        expect(SummonedTooltip.debugShownMessage, 'Why it is locked');
        expect(says(tester, 'Why it is locked'), isTrue);
        await letGo(tester, hand);
        expect(says(tester, 'Why it is locked'), isFalse);
      });

      testWidgets('on a LIVE control says what it is, and the press still '
          'fires as it lifts inside', (tester) async {
        var fired = 0;
        await pump(
          tester,
          AppTooltip(message: 'What it does', child: control(() => fired++)),
        );

        final hand = await holdTrembling(
          tester,
          tester.getCenter(find.byKey(const ValueKey<String>('control'))),
          kind,
        );
        expect(SummonedTooltip.debugShownMessage, 'What it does');
        await letGo(tester, hand);
        expect(fired, 1, reason: '⛔CONTROL: the claim is untouched');
      });

      testWidgets('on a light face — the icon button — says its name', (
        tester,
      ) async {
        await pump(
          tester,
          AppIconButton(
            keyValue: 'face',
            tooltip: 'Pen',
            icon: const Icon(Icons.draw),
            onPressed: () {},
          ),
        );

        final hand = await holdTrembling(
          tester,
          tester.getCenter(find.byKey(const ValueKey<String>('face'))),
          kind,
        );
        expect(SummonedTooltip.debugShownMessage, 'Pen');
        await letGo(tester, hand);
      });

      testWidgets('on a face inside a tooltip says the INNER one alone — '
          'only the innermost tooltip shows, as Flutter nests them', (
        tester,
      ) async {
        await pump(
          tester,
          AppTooltip(
            message: 'Outer',
            child: AppIconButton(
              keyValue: 'inner',
              tooltip: 'Inner',
              icon: const Icon(Icons.close),
              onPressed: () {},
            ),
          ),
        );

        final hand = await holdTrembling(
          tester,
          tester.getCenter(find.byKey(const ValueKey<String>('inner'))),
          kind,
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(SummonedTooltip.debugShownMessage, 'Inner');
        expect(says(tester, 'Outer'), isFalse);
        await letGo(tester, hand);
      });

      testWidgets('on a face with NOTHING to say inside a tooltip says the '
          'one around it — an empty tooltip stands aside, as it does for '
          'the hover', (tester) async {
        await pump(
          tester,
          AppTooltip(
            message: 'Outer',
            child: AppIconButton(
              keyValue: 'silent',
              tooltip: '',
              icon: const Icon(Icons.close),
              onPressed: () {},
            ),
          ),
        );

        final hand = await holdTrembling(
          tester,
          tester.getCenter(find.byKey(const ValueKey<String>('silent'))),
          kind,
        );
        expect(SummonedTooltip.debugShownMessage, 'Outer');
        await letGo(tester, hand);
      });
    });
  }

  // 🚨Card a-control-that-takes-the-drag-cancels-its-tooltips-hold
  // (2026-12-15): a slider drawn slowly, inside the long press's slop for
  // longer than its time, opened its tooltip under the hand moving it. The
  // press is the drag's once the drag uses it, however short its travel.
  for (final kind in kinds) {
    testWidgets('⛔a ${kind.name} drawing a slider SLOWLY, inside the long '
        'press\'s slop past its time, moves the value and summons nothing — '
        'the drag took the press', (tester) async {
      final value = ValueNotifier<double>(50);
      addTearDown(value.dispose);
      const slider = ValueKey<String>('slider');
      await pump(
        tester,
        SizedBox(
          width: 240,
          child: AppTooltip(
            message: 'Brush size',
            child: ValueListenableBuilder<double>(
              valueListenable: value,
              builder: (context, at, _) => FieldSlider(
                key: slider,
                value: at,
                min: 0,
                max: 100,
                onChanged: (next) => value.value = next,
              ),
            ),
          ),
        ),
      );

      final hand = await tester.startGesture(
        tester.getCenter(
          find.descendant(
            of: find.byKey(slider),
            matching: find.byType(FieldSliderTrack),
          ),
        ),
        kind: kind,
      );
      await tester.pump();
      final pressed = value.value;
      for (var i = 0; i < 12; i += 1) {
        await hand.moveBy(const Offset(1, 0));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 200));
      expect(value.value, greaterThan(pressed), reason: 'the drag moved it');
      expect(SummonedTooltip.debugTarget, isNull);
      expect(says(tester, 'Brush size'), isFalse);
      await letGo(tester, hand);
    });
  }

  // 🔬검증/메인PC 12-15 (card
  // a-control-that-takes-the-drag-cancels-its-tooltips-hold): a grip that
  // offers no drag — a number box switched off has no recogniser — takes no
  // step from a hand trembling on it, so the hand is still told why it is
  // off. Only a drag that USED the press takes the tooltip's hold.
  for (final kind in kinds) {
    testWidgets('a ${kind.name} held trembling on a number box switched off '
        'is told why — a grip with no drag takes no step', (tester) async {
      await pump(
        tester,
        DragValueLabel(
          keyValue: 'number',
          text: '12',
          onDragDelta: (_) {},
          enabled: false,
          tooltip: 'Why it is off',
        ),
      );

      final hand = await holdTrembling(
        tester,
        tester.getCenter(find.byKey(const ValueKey<String>('number'))),
        kind,
      );
      expect(SummonedTooltip.debugShownMessage, 'Why it is off');
      await letGo(tester, hand);
    });
  }

  testWidgets('⛔a hand that travels off the control before the long-press '
      'time summons nothing — the long press is still Flutter\'s', (
    tester,
  ) async {
    await pump(
      tester,
      AppTooltip(message: 'Why it is locked', child: control(null)),
    );

    final hand = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey<String>('control'))),
      kind: PointerDeviceKind.touch,
    );
    await hand.moveBy(const Offset(0, 0.5));
    await tester.pump(const Duration(milliseconds: 100));
    await hand.moveBy(const Offset(40, 0));
    await tester.pump(kLongPressTimeout);
    await tester.pump(const Duration(milliseconds: 200));
    expect(SummonedTooltip.debugTarget, isNull);
    await letGo(tester, hand);
  });

  // 🐛(card a-sweep-begun-in-a-stall-opens-the-rows-menu, 검증/메인PC
  // 2026-12-25): the app stood still from the press on, and the long press's
  // clock rang before what the hand had done meanwhile was heard.
  group('a long press whose clock rang before the hand was heard summons '
      'nothing', () {
    Future<void> after(
      WidgetTester tester,
      Future<void> Function(TestGesture hand) then,
    ) async {
      await pump(
        tester,
        AppTooltip(message: 'Why it is locked', child: control(null)),
      );
      final hand = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey<String>('control'))),
        kind: PointerDeviceKind.touch,
      );
      await tester.binding.delayed(
        kLongPressTimeout + const Duration(milliseconds: 50),
      );
      // The frame that was on its way.
      await tester.pump();
      await then(hand);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(SummonedTooltip.debugTarget, isNull);
    }

    testWidgets('🎯where the hand had let go', (tester) async {
      await after(tester, (hand) => hand.up());
    });

    testWidgets('🎯where it had gone off', (tester) async {
      await after(tester, (hand) => hand.moveBy(const Offset(40, 0)));
    });

    testWidgets('and where the control has gone', (tester) async {
      await after(
        tester,
        (hand) => tester.pumpWidget(const SizedBox.shrink()),
      );
    });
  });
}
