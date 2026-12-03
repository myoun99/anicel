import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/press_menu_region.dart';

/// 🗣️I-188 ② (유저 2026-12-03): 「꾹누른채로 띄우면 호버할때 버튼들
/// 호버되고, 떼면 뗀 자리가 버튼이면 바로 버튼발동하는거 가능한가? 프로들
/// 그런식이잖아. 펜이든 뭐든 왼클릭꾹이든 마우스로 우클릭꾹이든」 — the press
/// that opened a menu goes on into it: carried onto a row and let go there,
/// it is a click on that row; let go anywhere else, the list stays up. And
/// I-188-Q6 (「뒤집는걸로 하자」): opened upward, the list turns over. And
/// the menu says when it is done (I-188 / Q7), its row's work over.
void main() {
  late List<String> picked;
  late int closed;

  Future<void> pumpRegion(
    WidgetTester tester, {
    Alignment alignment = Alignment.topCenter,
    int fillers = 0,
  }) async {
    picked = [];
    closed = 0;
    PanelFlyoutItem row(String key, {bool enabled = true}) => PanelFlyoutItem(
      keyValue: key,
      label: key,
      enabled: enabled,
      onSelected: () => picked.add(key),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: alignment,
            child: SizedBox(
              width: 300,
              height: 80,
              child: PressMenuRegion(
                onMenu: (context, held) {
                  unawaited(
                    showPressMenu(
                      context,
                      held: held,
                      onClosed: () => closed += 1,
                      entries: [
                        row('first'),
                        row('second'),
                        const PanelFlyoutDivider(),
                        row('dark', enabled: false),
                        PanelFlyoutItem(
                          keyValue: 'asks',
                          label: 'asks',
                          onSelected: () => unawaited(
                            showDialog<void>(
                              context: context,
                              builder: (context) => TextButton(
                                key: const ValueKey<String>('answer'),
                                onPressed: () => Navigator.of(context).pop(),
                                child: const Text('ok'),
                              ),
                            ),
                          ),
                        ),
                        for (var i = 0; i < fillers; i++) row('filler-$i'),
                        PanelFlyoutItem(
                          keyValue: 'more',
                          label: 'more',
                          submenuBuilder: () => [row('deeper')],
                        ),
                      ],
                    ),
                  );
                  return true;
                },
                child: const ColoredBox(
                  key: ValueKey<String>('pressed-on'),
                  color: Color(0xFF808080),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Offset pressPoint(WidgetTester tester) =>
      tester.getCenter(find.byKey(const ValueKey<String>('pressed-on')));

  Finder row(String key) => find.byKey(ValueKey<String>(key));

  Finder litUnderTheHand(WidgetTester tester, String key) {
    final hover = Theme.of(tester.element(row(key))).hoverColor;
    return find.descendant(
      of: row(key),
      matching: find.byWidgetPredicate(
        (widget) => widget is ColoredBox && widget.color == hover,
      ),
    );
  }

  Future<TestGesture> rightButtonDown(WidgetTester tester) async {
    final hand = await tester.startGesture(
      pressPoint(tester),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump();
    await tester.pump();
    expect(row('first'), findsOneWidget, reason: '⛔premise: it opened');
    return hand;
  }

  testWidgets('🎯a right button held onto a row and let go there is a click '
      'on that row', (tester) async {
    await pumpRegion(tester);
    final hand = await rightButtonDown(tester);

    await hand.moveTo(tester.getCenter(row('second')));
    await tester.pump();
    expect(
      litUnderTheHand(tester, 'second'),
      findsNothing,
      reason: 'a mouse hovers it — the hover lights it, once',
    );
    await hand.up();
    await tester.pumpAndSettle();

    expect(picked, ['second']);
    expect(row('first'), findsNothing, reason: 'the list went with it');
    expect(closed, 1);
  });

  testWidgets('🎯a finger held, carried onto a row, lights it as a hover does '
      '— and lifted there, it is a click on it', (tester) async {
    await pumpRegion(tester);
    final hand = await tester.startGesture(
      pressPoint(tester),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    expect(row('first'), findsOneWidget, reason: '⛔premise: it opened');

    await hand.moveTo(tester.getCenter(row('first')));
    await tester.pump();
    expect(
      litUnderTheHand(tester, 'first'),
      findsOneWidget,
      reason: 'lit under the finger',
    );

    await hand.up();
    await tester.pumpAndSettle();
    expect(picked, ['first']);
    expect(closed, 1);
  });

  testWidgets('no row is under the hand as it opens — by the window\'s left '
      'edge or its right', (tester) async {
    for (final alignment in [Alignment.topLeft, Alignment.topRight]) {
      await pumpRegion(tester, alignment: alignment);
      final hand = await rightButtonDown(tester);
      for (final key in ['first', 'second', 'dark', 'asks', 'more']) {
        expect(
          tester.getRect(row(key)).contains(pressPoint(tester)),
          isFalse,
          reason: '$alignment: $key',
        );
      }
      await hand.up();
      await hand.removePointer();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a list taller than the window, standing over the hand\'s '
      'height, still has no row under the hand — by either edge', (
    tester,
  ) async {
    for (final alignment in [Alignment.centerLeft, Alignment.centerRight]) {
      await pumpRegion(tester, alignment: alignment, fillers: 40);
      final hand = await rightButtonDown(tester);
      final rows = find.byType(PopupMenuItem<PanelFlyoutItem>).evaluate();
      final at = pressPoint(tester);
      Rect rectOf(Element row) {
        final box = row.renderObject! as RenderBox;
        return box.localToGlobal(Offset.zero) & box.size;
      }

      expect(
        rows.any(
          (row) => rectOf(row).top <= at.dy && at.dy < rectOf(row).bottom,
        ),
        isTrue,
        reason: '⛔premise: $alignment — a row stands at the hand\'s height',
      );
      for (final row in rows) {
        expect(
          rectOf(row).contains(at),
          isFalse,
          reason: '$alignment: ${row.widget.key}',
        );
      }
      await hand.up();
      await hand.removePointer();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('let go where it opened — over no row — the list stays up, '
      'chosen from as any list is', (tester) async {
    await pumpRegion(tester);
    final hand = await rightButtonDown(tester);

    await hand.up();
    await hand.removePointer();
    await tester.pumpAndSettle();
    expect(row('first'), findsOneWidget, reason: 'still up');
    expect(picked, isEmpty);
    expect(closed, 0);

    await tester.tap(row('first'));
    await tester.pumpAndSettle();
    expect(picked, ['first']);
    expect(closed, 1);
  });

  testWidgets('a finger held onto a level\'s head opens the level, as a hover '
      'does — and lifted on a row there, it is a click on it', (tester) async {
    await pumpRegion(tester);
    final hand = await tester.startGesture(
      pressPoint(tester),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump();
    expect(row('deeper'), findsNothing, reason: '⛔premise: not open yet');

    await hand.moveTo(tester.getCenter(row('more')));
    await tester.pump();
    expect(row('deeper'), findsOneWidget);

    await hand.moveTo(tester.getCenter(row('deeper')));
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();
    expect(picked, ['deeper']);
    expect(closed, 1);
  });

  testWidgets('a dark row let go on does nothing, and the list stays up', (
    tester,
  ) async {
    await pumpRegion(tester);
    final hand = await rightButtonDown(tester);

    await hand.moveTo(tester.getCenter(row('dark')));
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();

    expect(picked, isEmpty);
    expect(row('first'), findsOneWidget);
    expect(closed, 0);
  });

  testWidgets('🗣️I-188-Q6: opened upward it turns over — its first row by '
      'the hand; opened downward, as it is', (tester) async {
    await pumpRegion(tester);
    var hand = await rightButtonDown(tester);
    expect(
      tester.getTopLeft(row('first')).dy,
      lessThan(tester.getTopLeft(row('asks')).dy),
      reason: 'downward, first on top',
    );
    expect(
      tester.getTopLeft(row('first')).dy,
      greaterThanOrEqualTo(pressPoint(tester).dy),
    );
    await hand.up();
    await hand.removePointer();
    await tester.tapAt(const Offset(5, 590));
    await tester.pumpAndSettle();

    await pumpRegion(tester, alignment: Alignment.bottomCenter);
    hand = await rightButtonDown(tester);
    expect(
      tester.getBottomLeft(row('first')).dy,
      greaterThan(tester.getBottomLeft(row('asks')).dy),
      reason: 'upward, first at the bottom — by the hand',
    );
    expect(
      tester.getBottomLeft(row('first')).dy,
      lessThanOrEqualTo(pressPoint(tester).dy),
    );
    await hand.up();
    await tester.pumpAndSettle();
  });

  testWidgets('🗣️I-188: dismissed with nothing chosen, it says it is done', (
    tester,
  ) async {
    await pumpRegion(tester);
    final hand = await rightButtonDown(tester);
    await hand.up();
    await hand.removePointer();
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(5, 590));
    await tester.pumpAndSettle();
    expect(row('first'), findsNothing, reason: '⛔premise: dismissed');
    expect(picked, isEmpty);
    expect(closed, 1);
  });

  testWidgets('a press menu with nothing in it does not open, and is never '
      'done', (tester) async {
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PressMenuRegion(
            onMenu: (context, held) {
              unawaited(
                showPressMenu(
                  context,
                  held: held,
                  onClosed: () => done += 1,
                  entries: const [],
                ),
              );
              return true;
            },
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    final hand = await tester.startGesture(
      const Offset(100, 100),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await hand.up();
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<PanelFlyoutItem>), findsNothing);
    expect(done, 0);
  });

  testWidgets('🗣️I-188: a row that opens a window is done once the window '
      'is — not before', (tester) async {
    await pumpRegion(tester);
    final hand = await rightButtonDown(tester);

    await hand.moveTo(tester.getCenter(row('asks')));
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('answer')), findsOneWidget);
    expect(closed, 0, reason: 'its work is not over');

    await tester.tap(find.byKey(const ValueKey<String>('answer')));
    await tester.pumpAndSettle();
    expect(closed, 1);
  });
}
