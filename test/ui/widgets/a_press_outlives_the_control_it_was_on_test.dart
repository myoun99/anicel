import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/command_pill.dart';

/// A control can leave the screen under the hand that presses it — a panel
/// closed from the keyboard, a row an undo took — and the pointer's up still
/// goes to where its down landed. What draws itself pressed has nothing left
/// to draw then. ↩️Each set the state of a widget that was gone.
void main() {
  Future<void> letGoOnceGone(WidgetTester tester, Widget control) async {
    Widget host(Widget child) => MaterialApp(
      home: Scaffold(
        body: Center(child: SizedBox(width: 200, height: 40, child: child)),
      ),
    );
    await tester.pumpWidget(host(control));
    final target = control is AppScrollbar
        ? find.byKey(const ValueKey<String>('thumb'))
        : find.byKey(const ValueKey<String>('caret'));
    final hand = await tester.startGesture(tester.getCenter(target));
    await tester.pump();
    await tester.pumpWidget(host(const SizedBox()));
    expect(target, findsNothing, reason: '⛔전제: gone under the hand');
    await hand.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  testWidgets('the caret beside a button', (tester) async {
    await letGoOnceGone(
      tester,
      StrapIconButton(
        buttonKey: 'button',
        menuKey: 'caret',
        icon: Icons.add,
        tooltip: 'Add',
        onPressed: () {},
        entriesBuilder: () => const [],
      ),
    );
  });

  testWidgets('a scrollbar', (tester) async {
    await letGoOnceGone(
      tester,
      AppScrollbar(
        axis: Axis.horizontal,
        viewportExtent: 100,
        contentExtent: 400,
        offset: 0,
        onOffsetChanged: (_) {},
        thumbKey: const ValueKey<String>('thumb'),
      ),
    );
  });
}
