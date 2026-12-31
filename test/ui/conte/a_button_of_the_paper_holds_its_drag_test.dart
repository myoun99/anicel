import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_conte_paper.dart';

/// 🚨★★★A DRAG FROM A BUTTON OF THE CONTE'S PAPER MOVES NOTHING — not the
/// paper, and not the dock the panel stands in (CLAUDE.md, 유저 three times:
/// 「컨트롤 위에서 시작한 제스처는 그 컨트롤의 것」).
///
/// 🔬검증/서피스 2026-12-31 (F-756), in the app's window: a number held and
/// dragged scrolled the whole dock by 40 px, by mouse, pen and finger alike,
/// and a finger from a ＋ slid the paper.
void main() {
  // A finger moves the paper, as in the window it was found in.
  setUp(
    () => AppInput.settings.value = const AppInputSettings(
      touchDragOneFinger: CanvasTouchDragAction.navigate,
    ),
  );
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    debugClearValueControlPointers();
  });

  const outside = ValueKey<String>('outside-the-panel');

  /// The panel in a dock too short for it, as the docks are.
  Future<ScrollController> pumpInADock(
    WidgetTester tester, {
    bool brush = false,
  }) async {
    final dock = ScrollController();
    addTearDown(dock.dispose);
    await pumpContePaper(
      tester,
      brush: brush,
      within: (panel) => ScrollConfiguration(
        behavior: const AppScrollBehavior(),
        child: SingleChildScrollView(
          controller: dock,
          child: Column(
            children: [
              SizedBox(height: 900, child: panel),
              const ColoredBox(
                key: outside,
                color: Color(0xFF203040),
                child: SizedBox(height: 600, width: 900),
              ),
            ],
          ),
        ),
      ),
    );
    return dock;
  }

  Future<void> dragFrom(
    WidgetTester tester,
    Offset from,
    PointerDeviceKind kind,
    double step,
  ) async {
    final hand = await tester.startGesture(from, kind: kind);
    for (var at = 0; at < 10; at += 1) {
      await hand.moveBy(Offset(0, step));
      await tester.pump();
    }
    await hand.up();
    await tester.pumpAndSettle();
  }

  for (final kind in [
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.touch,
  ]) {
    for (final brush in [false, true]) {
      testWidgets('🎯${kind.name}, the brush ${brush ? 'on' : 'off'}: a drag '
          'from a button leaves the dock and the paper where they are', (
        tester,
      ) async {
        final dock = await pumpInADock(tester, brush: brush);
        await dragFrom(
          tester,
          tester.getTopLeft(keyed('outside-the-panel')) + const Offset(400, 30),
          kind,
          -15,
        );
        expect(
          dock.offset,
          isPositive,
          reason: '⛔premise: the dock scrolls by a drag off the panel',
        );
        // Room to go either way.
        dock.jumpTo(40);
        await tester.pumpAndSettle();
        if (kind == PointerDeviceKind.touch) {
          final button = keyed('conte-add-panel-c');
          final stood = tester.getRect(button);
          // Down: the page is the book's last, and stands at its end.
          await dragFrom(tester, stood.center + const Offset(0, 60), kind, 15);
          expect(
            tester.getRect(button).top,
            greaterThan(stood.top),
            reason: '⛔premise: a finger beside a button moves the paper',
          );
        }

        for (final button in [
          // The numbers are the pen's while the brush is on.
          if (!brush) ...[
            'conte-name-of-c-0',
            'conte-panel-length-of-a-1',
            'conte-cut-length-of-c-0',
          ],
          'conte-add-cut-after-c',
          'conte-add-panel-c',
        ]) {
          final stood = tester.getRect(keyed(button));
          for (final step in [-15.0, 15.0]) {
            await dragFrom(tester, stood.center, kind, step);
            expect(dock.offset, 40, reason: '$button by $step: the dock');
            expect(
              tester.getRect(keyed(button)),
              stood,
              reason: '$button by $step: the paper',
            );
            expect(find.byType(Dialog), findsNothing, reason: button);
          }
        }
        // What the moved view asked for later comes.
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
