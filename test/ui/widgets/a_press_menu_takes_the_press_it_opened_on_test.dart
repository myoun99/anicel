import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/press_menu_region.dart';

/// 🗣️I-188 (유저 2026-12-02): 「우클릭 말고도 길게누르기로도
/// 통일작동하게」 — and the drawing: 「그 뒤 손을 떼도 아무것도 안 함」.
/// [PressMenuRegion]'s own two promises, on a bare box with a tap and a drag
/// under it: a held press opens the menu only while it is still a tap, and
/// once the menu opened the press is the menu's — what lies under it hears
/// neither the release nor a drag.
void main() {
  Future<({List<Offset> menus, List<String> heard})> pumpRegion(
    WidgetTester tester,
  ) async {
    final menus = <Offset>[];
    final heard = <String>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 300,
            height: 200,
            child: PressMenuRegion(
              onMenu: (context, held) {
                menus.add(held.at);
                return true;
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => heard.add('tap'),
                onPanStart: (_) => heard.add('drag'),
              ),
            ),
          ),
        ),
      ),
    );
    return (menus: menus, heard: heard);
  }

  Future<TestGesture> holdPastALongPress(WidgetTester tester) async {
    final hand = await tester.startGesture(
      tester.getCenter(find.byType(GestureDetector)),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    return hand;
  }

  testWidgets('held still, it opens; let go after it, nothing under it '
      'hears a tap', (tester) async {
    final (:menus, :heard) = await pumpRegion(tester);

    final hand = await holdPastALongPress(tester);
    expect(menus, hasLength(1), reason: 'held, it opened');

    await hand.up();
    await tester.pump();
    expect(heard, isEmpty);
  });

  testWidgets('…and moved after it, nothing under it drags', (tester) async {
    final (:menus, :heard) = await pumpRegion(tester);

    final hand = await holdPastALongPress(tester);
    expect(menus, hasLength(1), reason: '⛔premise: it opened');

    await hand.moveBy(const Offset(60, 0));
    await tester.pump();
    await hand.up();
    await tester.pump();
    expect(heard, isEmpty);
  });

  testWidgets('a finger that travelled past a tap and then held opens no '
      'menu, though nothing under it took a step', (tester) async {
    final (:menus, heard: _) = await pumpRegion(tester);
    final hand = await tester.startGesture(
      tester.getCenter(find.byType(GestureDetector)),
      kind: PointerDeviceKind.touch,
    );
    await hand.moveBy(const Offset(30, 0));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));

    expect(menus, isEmpty);
    await hand.up();
    await tester.pump();
  });
}
