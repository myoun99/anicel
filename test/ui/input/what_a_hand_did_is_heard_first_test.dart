import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/screens_turn.dart'
    show debugInputWaits, debugKeyOrButtonWaits;
import 'package:anicel/src/ui/input/heard_hand.dart';

/// 🐛(card a-sweep-begun-in-a-stall-opens-the-rows-menu, 검증/메인PC
/// 2026-12-26, 갤탭의 펜): a frame on its way since before the app stood
/// still runs ahead of what the hand did meanwhile, so what a hand is doing
/// is asked on a frame asked for after it.
void main() {
  testWidgets('🎯what a hand is doing is not asked on the frame on its way, '
      'and is on the one after', (tester) async {
    var asked = 0;
    tester.binding.scheduleFrame();
    onceTheHandIsHeard(() => asked += 1);
    await tester.pump();
    expect(asked, 0);
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'it comes round');
    await tester.pump();
    expect(asked, 1);
    await tester.pump();
    expect(asked, 1);
  });

  testWidgets('it comes round with no frame on its way', (tester) async {
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');
    var asked = 0;
    onceTheHandIsHeard(() => asked += 1);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
    expect(asked, 1);
  });

  // Windows hands a thread what the app posts to itself before any input
  // (card a-key-let-go-under-load-repeats-for-ever, 유저 2026-12-30).
  testWidgets('🎯nor is it while something of the hand waits to be handed '
      'over, however many frames go by', (tester) async {
    addTearDown(() => debugInputWaits = null);
    var waits = true;
    debugInputWaits = () => waits;
    var asked = 0;
    onceTheHandIsHeard(() => asked += 1);
    for (var frame = 0; frame < 10; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(asked, 0);
    waits = false;
    await tester.pump(const Duration(milliseconds: 1));
    expect(asked, 1);
    await tester.pumpAndSettle();
    expect(asked, 1);
  });

  testWidgets('what only moves is given one turn, not waited out', (
    tester,
  ) async {
    addTearDown(() {
      debugInputWaits = null;
      debugKeyOrButtonWaits = null;
    });
    debugInputWaits = () => true;
    debugKeyOrButtonWaits = () => false;
    var asked = 0;
    onceTheHandIsHeard(() => asked += 1);
    await tester.pump();
    await tester.pump();
    expect(asked, 0, reason: 'its turn');
    await tester.pump(const Duration(milliseconds: 1));
    expect(asked, 1);
  });

  // A slow frame: a second asked for as it begins is on its way before what
  // waits has been read.
  testWidgets('🎯the second is asked for only as the first is over', (
    tester,
  ) async {
    final onItsWay = <bool>[];
    Widget slow(int turn) => Builder(
      key: ValueKey<int>(turn),
      builder: (context) {
        onItsWay.add(SchedulerBinding.instance.hasScheduledFrame);
        return const SizedBox();
      },
    );
    onceTheHandIsHeard(() {});
    await tester.pumpWidget(slow(1));
    expect(onItsWay, [false]);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
  });
}
