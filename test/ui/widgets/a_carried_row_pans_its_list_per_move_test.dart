import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/stand_on_reorder_list.dart';

/// 🗣️F-702-Q8 (유저 2026-12-13): 「전부 「움직일 때만」 — 브러시 격자 · 탭
/// 줄도 레일처럼」 — a row carried to the edge of a list it is stood on in
/// (the brush groups' tabs, the palettes) pans the list per move, and a hand
/// held still there holds still. ↩️Flutter's own edge scroll went on under
/// a still hand.
void main() {
  const rowHeight = 30.0;

  Future<({ScrollController scroll, List<(int, int)> moves})> pumpList(
    WidgetTester tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final moves = <(int, int)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              height: 200,
              child: StandOnReorderList(
                listKey: const ValueKey<String>('rows'),
                scrollController: scroll,
                itemCount: 30,
                entryKeyOf: (index) => ValueKey<String>('row-$index'),
                canMove: (_) => true,
                onReorderItem: (from, to) => moves.add((from, to)),
                itemBuilder: (context, index, row) => row.grip(
                  SizedBox(
                    key: ValueKey<String>('grip-$index'),
                    height: rowHeight,
                    child: Text('$index'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (scroll: scroll, moves: moves);
  }

  /// Row 0 lifted and carried to [inFromTheFoot] above the list's foot.
  Future<TestGesture> carryToTheFoot(
    WidgetTester tester, {
    double inFromTheFoot = 4,
  }) async {
    final list = tester.getRect(find.byKey(const ValueKey<String>('rows')));
    final drag = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey<String>('grip-0'))),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await drag.moveBy(const Offset(0, rowHeight));
    await tester.pump();
    await drag.moveTo(Offset(list.center.dx, list.bottom - inFromTheFoot));
    await tester.pump();
    return drag;
  }

  Future<void> reach(WidgetTester tester, TestGesture drag, int times) async {
    for (var index = 0; index < times; index += 1) {
      await drag.moveBy(Offset(index.isEven ? 1 : -1, 0));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('each move at the foot pans the list; held still, it holds '
      'still; and the row lands where the list took it', (tester) async {
    final list = await pumpList(tester);
    final drag = await carryToTheFoot(tester);
    final reached = list.scroll.position.pixels;
    await reach(tester, drag, 12);
    expect(list.scroll.position.pixels, greaterThan(reached + rowHeight * 2));

    final held = list.scroll.position.pixels;
    for (var index = 0; index < 30; index += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      list.scroll.position.pixels,
      held,
      reason: 'a hand held still holds still — Flutter\'s own edge scroll '
          'stands down while a row is carried',
    );

    await drag.up();
    await tester.pumpAndSettle();
    expect(list.moves.single.$1, 0);
    expect(list.moves.single.$2, greaterThan(6));
  });

  testWidgets('once the row is let go, the wheel scrolls the list again', (
    tester,
  ) async {
    final list = await pumpList(tester);
    final drag = await carryToTheFoot(tester);
    await drag.up();
    await tester.pumpAndSettle();
    list.scroll.jumpTo(0);
    await tester.pump();

    // A row is a grip, so the wheel is the hand's own scroll here.
    final wheel = TestPointer(1, PointerDeviceKind.mouse);
    final center = tester.getCenter(find.byKey(const ValueKey<String>('rows')));
    await tester.sendEventToBinding(wheel.hover(center));
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    expect(list.scroll.position.pixels, greaterThan(0));
  });
}
