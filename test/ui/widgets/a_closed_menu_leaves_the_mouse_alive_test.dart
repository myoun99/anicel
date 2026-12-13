import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

/// 🚨A LIST'S ROWS HEAR WHAT IT POINTS AT FOR AS LONG AS THEY STAND
/// (a-closed-panel-menu-kills-the-debug-apps-mouse, 저장 12-13 on the
/// Surface's debug app): a pick closes the list, and its rows stand till the
/// frame after — a mouse leaving one meanwhile tells it, and that write went
/// to a notifier the pick had let go. In a debug app it threw inside the
/// mouse tracker's update, which never finished: every pointer after it
/// failed `!_debugDuringDeviceUpdate`, and the app took no click or hover
/// again.
void main() {
  const button = ValueKey<String>('flyout-under-test');
  const picked = ValueKey<String>('flyout-item-a');
  const elsewhere = ValueKey<String>('somewhere-else');

  testWidgets('a mouse leaving a row of a list its pick is closing hears '
      'the list still, and the mouse goes on', (tester) async {
    var picks = 0;
    var entered = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Column(
            children: [
              PanelFlyoutButton(
                key: button,
                label: 'Test',
                entriesBuilder: () => [
                  PanelFlyoutItem(
                    keyValue: picked.value,
                    label: 'Pick me',
                    onSelected: () => picks += 1,
                  ),
                  const PanelFlyoutItem(keyValue: 'flyout-item-b', label: 'Or me'),
                ],
              ),
              const Spacer(),
              MouseRegion(
                key: elsewhere,
                onEnter: (_) => entered += 1,
                child: const SizedBox(width: 120, height: 60),
              ),
            ],
          ),
        ),
      ),
    );
    final heldBefore = debugFlyoutsHeld;
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(debugFlyoutsHeld, heldBefore + 1, reason: 'the list is up');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final row = tester.getCenter(find.byKey(picked));
    await mouse.moveTo(row);
    await tester.pump();

    // The pick, where the hover is — then the hand moves off the row before
    // a frame has taken the closing list away.
    await mouse.down(row);
    await mouse.up();
    await mouse.moveTo(tester.getCenter(find.byKey(elsewhere)));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.byKey(picked), findsNothing, reason: 'the list closed');
    expect(picks, 1);
    expect(
      debugFlyoutsHeld,
      heldBefore,
      reason: 'what its rows heard is let go once they are gone',
    );

    // The mouse goes on: it leaves the region and comes back, and is heard.
    entered = 0;
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    await mouse.moveTo(tester.getCenter(find.byKey(elsewhere)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(entered, 1);
  });
}
