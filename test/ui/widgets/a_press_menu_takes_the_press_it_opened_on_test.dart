import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/press_menu_region.dart';

import '../../helpers/a_hand_held.dart';

/// 🗣️I-188 (유저 2026-12-02): 「우클릭 말고도 길게누르기로도
/// 통일작동하게」 — and the drawing: 「그 뒤 손을 떼도 아무것도 안 함」.
/// [PressMenuRegion]'s own two promises, on a bare box with a tap and a drag
/// under it: a held press opens the menu only while it stays on the button
/// it came down on (F-709), and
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
    await holdPastTheLongPress(tester);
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

  // 🔬검증 2027-01-02 (Surface, card a-finger-scrolling-the-layer-panel-
  // opens-the-press-menu): a list's rows go with the finger that scrolls it,
  // so the finger was still on the row it began on.
  group('a list under the finger', () {
    Future<({List<int> menus, ScrollController scroll, TestGesture hand})>
    pressARow(WidgetTester tester) async {
      final menus = <int>[];
      final scroll = ScrollController(initialScrollOffset: 400);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(),
            child: ListView.builder(
              controller: scroll,
              itemExtent: 60,
              itemCount: 60,
              itemBuilder: (context, at) => PressMenuRegion(
                onMenu: (_, _) {
                  menus.add(at);
                  return true;
                },
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      final hand = await tester.startGesture(
        const Offset(200, 300),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump();
      return (menus: menus, scroll: scroll, hand: hand);
    }

    for (final (named, step) in const [('up', -10.0), ('down', 10.0)]) {
      testWidgets('🎯scrolled slowly $named, no menu comes and it goes on', (
        tester,
      ) async {
        final (:menus, :scroll, :hand) = await pressARow(tester);
        for (var i = 0; i < 24; i += 1) {
          await hand.moveBy(Offset(0, step));
          await tester.pump(const Duration(milliseconds: 45));
        }
        expect(menus, isEmpty);
        expect((scroll.offset - 400).abs(), greaterThan(200));
        await hand.up();
        await tester.pumpAndSettle();
        expect(menus, isEmpty);
      });
    }

    testWidgets('CONTROL: a finger that trembles on its row opens the '
        'row\'s', (tester) async {
      final (:menus, :scroll, :hand) = await pressARow(tester);
      await hand.moveBy(const Offset(2, 3));
      await holdPastTheLongPress(tester);
      expect(scroll.offset, isNot(400), reason: 'the list trembles with it');
      expect(menus, hasLength(1));
      await hand.up();
      await tester.pump();
    });
  });

  // 🗣️F-709 (유저 2026-12-15): 「버튼안의 제스처만 인식하도록 … 같은 룰러
  // 버튼 안에만 길게 있어야 우클릭창떠야하는데」.
  group('a held press is its button\'s while it stays on it', () {
    Future<List<Offset>> holdAfter(
      WidgetTester tester,
      List<Offset> moves,
    ) async {
      final menus = <Offset>[];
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
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      final hand = await tester.startGesture(
        tester.getCenter(find.byType(PressMenuRegion)),
        kind: PointerDeviceKind.touch,
      );
      for (final move in moves) {
        await hand.moveBy(move);
      }
      await holdPastTheLongPress(tester);
      await hand.up();
      await tester.pump();
      return menus;
    }

    testWidgets('🎯wandered inside its box, however far, it opens', (
      tester,
    ) async {
      expect(await holdAfter(tester, [const Offset(120, 80)]), hasLength(1));
    });

    testWidgets('🎯off its box and back, it opens none', (tester) async {
      expect(
        await holdAfter(tester, [
          const Offset(160, 0),
          const Offset(-160, 0),
        ]),
        isEmpty,
      );
    });
  });

  // 🐛(card a-sweep-begun-in-a-stall-opens-the-rows-menu, 검증/메인PC
  // 2026-12-25, 갤탭): the app stood still from the press on, and the hold's
  // clock rang before what the hand had done meanwhile was heard.
  group('a hold whose clock rang before the hand was heard', () {
    Future<List<Offset>> heardAfterTheClock(
      WidgetTester tester,
      Future<void> Function(TestGesture hand) then,
    ) async {
      final (:menus, heard: _) = await pumpRegion(tester);
      final hand = await tester.startGesture(
        tester.getCenter(find.byType(GestureDetector)),
        kind: PointerDeviceKind.touch,
      );
      // The clock rings, and the frame that was on its way runs.
      await tester.binding.delayed(
        kLongPressTimeout + const Duration(milliseconds: 50),
      );
      await tester.pump();
      expect(menus, isEmpty);
      await then(hand);
      await tester.pump();
      return menus;
    }

    testWidgets('🎯opens no menu where the hand had gone off its button', (
      tester,
    ) async {
      final menus = await heardAfterTheClock(tester, (hand) async {
        await hand.moveBy(const Offset(200, 0));
      });
      expect(menus, isEmpty);
    });

    testWidgets('🎯nor where it had let go, or pressed again since', (
      tester,
    ) async {
      final menus = await heardAfterTheClock(tester, (hand) async {
        await hand.up();
        await tester.startGesture(
          tester.getCenter(find.byType(GestureDetector)),
          kind: PointerDeviceKind.touch,
        );
      });
      expect(menus, isEmpty);
      // The second press has its own hold.
      await holdPastTheLongPress(tester);
      expect(menus, hasLength(1));
    });

    testWidgets('…and opens it where it had stayed', (tester) async {
      final menus = await heardAfterTheClock(tester, (hand) async {
        await hand.moveBy(const Offset(3, 0));
      });
      expect(menus, hasLength(1));
    });
  });

  testWidgets('a region that opens on no hold opens on the press it is told '
      'of, and on no other', (tester) async {
    final menus = <Offset>[];
    var told = false;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: PressMenuRegion(
          onMenu: (context, held) {
            menus.add(held.at);
            return true;
          },
          opensOnHold: false,
          opensOnPress: (_) => told,
          child: const SizedBox.expand(),
        ),
      ),
    );
    final held = await tester.startGesture(const Offset(50, 50));
    await holdPastTheLongPress(tester);
    expect(menus, isEmpty, reason: 'no hold opens it');
    await held.up();

    told = true;
    final pressed = await tester.startGesture(const Offset(50, 50));
    expect(menus, hasLength(1), reason: 'on the press, as it comes down');
    await pressed.up();
    await tester.pump();
  });
}
