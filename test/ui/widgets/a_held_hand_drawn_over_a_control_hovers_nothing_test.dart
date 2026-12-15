import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/input/control_press_claim.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/app_tooltip.dart';

import '../../helpers/text_finders.dart';

/// A MOUSE OR A PEN HELD DOWN HOVERS NOTHING: drawn from the control it
/// pressed over others, it raises none of their tooltips — and let go over
/// one, its first move after is a hover like any other.
///
/// 🗣️Card a-held-pen-sweeping-over-cells-raises-their-hover-tooltips
/// (2026-12-15): a pen pressed on one cell and drawn across the next raised
/// the tooltip of every cell it crossed. 「컨트롤 위에서 시작한 제스처는 그
/// 컨트롤의 것」 — what a press passes over does not answer it. Flutter's
/// mouse tracker tells a box a held mouse or pen is drawn onto that it
/// entered, as it tells one a hovering pointer reaches, so every hand here
/// is real pointer input of its kind, and hovers before it presses.
void main() {
  const kinds = [PointerDeviceKind.mouse, PointerDeviceKind.stylus];

  /// A claimed control, as a cell is one: the claim around an ink well that
  /// only looks pressed ([silentPress]).
  Widget control(String key) => ControlPressClaim(
    onPressed: () {},
    child: InkWell(
      key: ValueKey<String>(key),
      onTap: silentPress(() {}),
      child: const SizedBox(width: 48, height: 32),
    ),
  );

  /// 'first' and 'second', each in a tooltip, with a light face between
  /// them — the rail's kind of button, which summons the same window.
  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppTooltip(message: 'First', child: control('first')),
              const SizedBox(width: 40),
              AppIconButton(
                keyValue: 'face',
                tooltip: 'Face',
                icon: const Icon(Icons.draw),
                onPressed: () {},
              ),
              const SizedBox(width: 40),
              AppTooltip(message: 'Second', child: control('second')),
            ],
          ),
        ),
      ),
    ),
  );

  Offset centerOf(WidgetTester tester, String key) =>
      tester.getCenter(find.byKey(ValueKey<String>(key)));

  /// A [kind] of hand come into the window at its corner and hovered onto
  /// [at].
  Future<TestGesture> hoverOnto(
    WidgetTester tester,
    PointerDeviceKind kind,
    Offset at,
  ) async {
    final hand = await tester.createGesture(kind: kind);
    await hand.addPointer(location: const Offset(1, 1));
    addTearDown(hand.removePointer);
    await hand.moveTo(at);
    return hand;
  }

  // Past the fade either way (in 150ms, out 75ms) and the exit delay
  // (100ms), in frames — the fade runs on frames.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 10; i += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Whether [words] are said on screen.
  bool says(WidgetTester tester, String words) => tester
      .widgetList<Text>(find.anyText())
      .any((text) => (text.data ?? text.textSpan?.toPlainText()) == words);

  for (final kind in kinds) {
    group('a ${kind.name}', () {
      testWidgets('pressed on one control and drawn over others, held, '
          'raises none of their tooltips — and let go over one, its first '
          'move after hovers it', (tester) async {
        await pump(tester);
        final first = centerOf(tester, 'first');
        final second = centerOf(tester, 'second');
        final face = tester.getRect(find.byKey(const ValueKey('face')));

        final hand = await hoverOnto(tester, kind, first);
        expect(
          SummonedTooltip.debugShownMessage,
          'First',
          reason: '⛔CONTROL: a hover opens it, with no wait (유저 F-53)',
        );
        // Past the fade out, and well short of the long-press time: a pen
        // held still that long is told what the control is.
        await hand.down(first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          SummonedTooltip.debugShownMessage,
          isNull,
          reason: "the press dismissed it, as Flutter's does",
        );

        var crossedTheFace = false;
        for (var step = 1; step <= 12; step += 1) {
          final at = Offset.lerp(first, second, step / 12)!;
          crossedTheFace |= face.contains(at);
          await hand.moveTo(at);
          await tester.pump();
          expect(
            SummonedTooltip.debugShownMessage,
            isNull,
            reason: 'held, at step $step',
          );
        }
        expect(crossedTheFace, isTrue, reason: 'premise: over the face');
        await settle(tester);
        expect(SummonedTooltip.debugTarget, isNull);
        expect(says(tester, 'Face'), isFalse);
        expect(says(tester, 'Second'), isFalse);

        await hand.up();
        await settle(tester);
        expect(
          SummonedTooltip.debugShownMessage,
          isNull,
          reason: 'a lift is no hover',
        );

        await hand.moveBy(const Offset(1, 0));
        expect(
          SummonedTooltip.debugShownMessage,
          'Second',
          reason: 'the first move with nothing pressed hovers it, no wait',
        );
        await settle(tester);
        expect(says(tester, 'Second'), isTrue);
      });

      testWidgets('let go over a control and pressed there again is told '
          'nothing as it moves on inside it — a press dismisses a hover, as '
          'one that hovered, clicked and moved on is', (tester) async {
        await pump(tester);
        final first = centerOf(tester, 'first');
        final second = centerOf(tester, 'second');

        final hand = await hoverOnto(tester, kind, first);
        await hand.down(first);
        await hand.moveTo(second);
        await hand.up();
        await hand.down(second);
        await hand.up();
        await settle(tester);
        await hand.moveBy(const Offset(1, 0));
        await settle(tester);
        expect(SummonedTooltip.debugShownMessage, isNull);
        expect(says(tester, 'Second'), isFalse);

        await hand.moveTo(const Offset(1, 1));
        await settle(tester);
        await hand.moveTo(second);
        expect(
          SummonedTooltip.debugShownMessage,
          'Second',
          reason: '⛔CONTROL: off and on again, it is a hover again',
        );
        await settle(tester);
      });

      // Every other walk here lets go over a control, so nothing went red
      // with the leaving's forgiveness taken out (검증/메인PC's adversarial
      // check, 2026-12-15): a hand held onto a control and drawn off it
      // owed that control nothing more, wherever it was let go.
      testWidgets('drawn held onto a control and off it to where nothing '
          'is, let go there and moved on, raises that control\'s tooltip '
          'nowhere — the hover owed went with the leaving', (tester) async {
        await pump(tester);
        final first = centerOf(tester, 'first');
        final second = centerOf(tester, 'second');
        const nowhere = Offset(1, 1);

        final hand = await hoverOnto(tester, kind, first);
        await hand.down(first);
        await tester.pump();
        await hand.moveTo(second);
        await tester.pump();
        await hand.moveTo(nowhere);
        await tester.pump();
        await hand.up();
        await settle(tester);

        await hand.moveBy(const Offset(1, 0));
        expect(
          SummonedTooltip.debugShownMessage,
          isNull,
          reason: 'the first move after, where nothing is',
        );
        await settle(tester);
        expect(SummonedTooltip.debugTarget, isNull);
        expect(says(tester, 'Second'), isFalse);
      });
    });
  }

  testWidgets('the hover owed is the held hand\'s own — a pen hovering '
      'elsewhere pays nothing for a mouse let go over a control', (
    tester,
  ) async {
    await pump(tester);
    final first = centerOf(tester, 'first');
    final second = centerOf(tester, 'second');

    final mouse = await hoverOnto(tester, PointerDeviceKind.mouse, first);
    await mouse.down(first);
    await mouse.moveTo(second);
    await mouse.up();
    await settle(tester);

    await hoverOnto(tester, PointerDeviceKind.stylus, const Offset(2, 2));
    await settle(tester);
    expect(SummonedTooltip.debugShownMessage, isNull);

    await mouse.moveBy(const Offset(1, 0));
    expect(SummonedTooltip.debugShownMessage, 'Second');
    await settle(tester);
  });
}
