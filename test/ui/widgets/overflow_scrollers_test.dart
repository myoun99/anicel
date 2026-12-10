import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/panels/panel_scrollbar.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/overflow_scrollers.dart';

/// What [OverflowScrollers] hands its body: the FLOOR, exactly, on an axis
/// the room is short of it, and the room as it was given on an axis that
/// holds it.
///
/// 🧪The three escapes it replaced laid a short body out in a box of the
/// floor's size — the dock as "the larger of the floor and the dock", the
/// media pool and the import table as a `SizedBox` of the floor — and each
/// of their bodies fills whatever it is given, so none of their tests could
/// tell a floor from a ceiling. A body that does not fill can.
void main() {
  const probe = ValueKey('probe');

  Widget roomOf(Size room, {required Widget child}) => MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(size: room, child: child),
    ),
  );

  testWidgets('a room short of the floor lays the body out AT the floor, on '
      'both axes', (tester) async {
    await tester.pumpWidget(
      roomOf(
        const Size(100, 80),
        child: const OverflowScrollers(
          minWidth: 200,
          minHeight: 150,
          child: SizedBox(key: probe, width: 10, height: 10),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(probe)), const Size(200, 150));
  });

  testWidgets('a room that holds the floor reaches the body as it was given, '
      'with no lane — tight stays tight, loose stays loose', (tester) async {
    await tester.pumpWidget(
      roomOf(
        const Size(300, 200),
        child: const OverflowScrollers(
          minWidth: 200,
          minHeight: 150,
          child: SizedBox(key: probe, width: 10, height: 10),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(probe)), const Size(300, 200));

    await tester.pumpWidget(
      roomOf(
        const Size(300, 200),
        child: const Align(
          alignment: Alignment.topLeft,
          child: OverflowScrollers(
            minWidth: 200,
            minHeight: 150,
            child: SizedBox(key: probe, width: 10, height: 10),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(probe)), const Size(10, 10));
  });

  /// The bars [OverflowScrollers] stands in its lanes, by axis.
  Finder barsOn(Axis axis) => find.byWidgetPredicate(
    (widget) => widget is AppControllerScrollbar && widget.axis == axis,
  );

  group('🗣️a lane while the room is short of its floor (floor-lanes-show-'
      'only-when-the-panel-overflows, 유저 2026-12-08 「필요없는 상황에선 '
      '안보이게 … 없다가 생기는거 허용할테니」)', () {
    testWidgets('a floor across keeps a lane along the bottom while the room '
        'is narrower than it, at the lane its scope gives — and none down the '
        'right', (tester) async {
      await tester.pumpWidget(
        roomOf(
          const Size(150, 200),
          child: const AppScrollbarLaneScope(
            lane: AppScrollbarLane.thick,
            child: OverflowScrollers(
              minWidth: 200,
              child: SizedBox(key: probe, width: 10, height: 10),
            ),
          ),
        ),
      );
      expect(barsOn(Axis.vertical), findsNothing);
      expect(
        tester.getRect(barsOn(Axis.horizontal)),
        const Rect.fromLTWH(
          0,
          200 - AppScrollbarLane.thick,
          150,
          AppScrollbarLane.thick,
        ),
      );
      expect(
        tester.getSize(find.byKey(probe)),
        const Size(200, 200 - AppScrollbarLane.thick),
        reason: 'the floor across, and nothing drawn under the lane',
      );
    });

    testWidgets('🎯a room that holds the floor keeps no lane, on either axis', (
      tester,
    ) async {
      await tester.pumpWidget(
        roomOf(
          const Size(300, 200),
          child: const OverflowScrollers(
            minWidth: 200,
            minHeight: 150,
            child: SizedBox(key: probe, width: 10, height: 10),
          ),
        ),
      );
      expect(find.byType(AppControllerScrollbar), findsNothing);
    });

    testWidgets('a floor down keeps a lane down the right while the room is '
        'shorter than it; short of both, both, the bottom one short of the '
        'right one', (tester) async {
      await tester.pumpWidget(
        roomOf(
          const Size(300, 100),
          child: const OverflowScrollers(
            minHeight: 150,
            child: SizedBox(key: probe, width: 10, height: 10),
          ),
        ),
      );
      expect(barsOn(Axis.horizontal), findsNothing);
      expect(
        tester.getRect(barsOn(Axis.vertical)),
        const Rect.fromLTWH(
          300 - AppScrollbarLane.thin,
          0,
          AppScrollbarLane.thin,
          100,
        ),
      );

      await tester.pumpWidget(
        roomOf(
          const Size(150, 100),
          child: const OverflowScrollers(
            minWidth: 200,
            minHeight: 150,
            child: SizedBox(key: probe, width: 10, height: 10),
          ),
        ),
      );
      expect(
        tester.getRect(barsOn(Axis.vertical)),
        const Rect.fromLTWH(
          150 - AppScrollbarLane.thin,
          0,
          AppScrollbarLane.thin,
          100 - AppScrollbarLane.thin,
        ),
      );
      expect(
        tester.getRect(barsOn(Axis.horizontal)),
        const Rect.fromLTWH(
          0,
          100 - AppScrollbarLane.thin,
          150 - AppScrollbarLane.thin,
          AppScrollbarLane.thin,
        ),
      );
    });

    testWidgets('a lane that takes the room the other axis had leaves that '
        'one short too — its lane comes with it', (tester) async {
      // Holds the width's floor by less than the right lane takes.
      await tester.pumpWidget(
        roomOf(
          const Size(200 + AppScrollbarLane.thin / 2, 100),
          child: const OverflowScrollers(
            minWidth: 200,
            minHeight: 150,
            child: SizedBox(key: probe, width: 10, height: 10),
          ),
        ),
      );
      expect(barsOn(Axis.vertical), findsOneWidget);
      expect(barsOn(Axis.horizontal), findsOneWidget);

      // Holds the height's floor by less than the bottom lane takes.
      await tester.pumpWidget(
        roomOf(
          const Size(100, 150 + AppScrollbarLane.thin / 2),
          child: const OverflowScrollers(
            minWidth: 200,
            minHeight: 150,
            child: SizedBox(key: probe, width: 10, height: 10),
          ),
        ),
      );
      expect(barsOn(Axis.horizontal), findsOneWidget);
      expect(barsOn(Axis.vertical), findsOneWidget);
    });

    testWidgets('🎯the room crossing the floor and back keeps the body\'s '
        'state — a lane coming is a padding, not a new parent (F-103)', (
      tester,
    ) async {
      Widget at(Size room) => roomOf(
        room,
        child: const OverflowScrollers(
          minWidth: 200,
          child: _Remembers(key: probe),
        ),
      );
      await tester.pumpWidget(at(const Size(300, 200)));
      final state = tester.state(find.byKey(probe));
      expect(barsOn(Axis.horizontal), findsNothing, reason: 'premise');

      await tester.pumpWidget(at(const Size(150, 200)));
      expect(barsOn(Axis.horizontal), findsOneWidget, reason: 'premise');
      expect(identical(tester.state(find.byKey(probe)), state), isTrue);

      await tester.pumpWidget(at(const Size(300, 200)));
      expect(identical(tester.state(find.byKey(probe)), state), isTrue);
    });

    testWidgets('no floor, no lane: the body has the whole room', (
      tester,
    ) async {
      await tester.pumpWidget(
        roomOf(
          const Size(300, 200),
          child: const OverflowScrollers(
            child: SizedBox(key: probe, width: 10, height: 10),
          ),
        ),
      );
      expect(find.byType(AppControllerScrollbar), findsNothing);
      expect(tester.getSize(find.byKey(probe)), const Size(300, 200));
    });

    testWidgets('a body that names the lane moving it up and down stands its '
        'right lane at that width, the bottom one at its scope\'s (F-440: '
        'the timeline\'s and the conte\'s)', (tester) async {
      await tester.pumpWidget(
        roomOf(
          const Size(150, 100),
          child: const OverflowScrollers(
            minWidth: 200,
            minHeight: 150,
            verticalLane: AppScrollbarLane.thick,
            child: SizedBox(key: probe, width: 10, height: 10),
          ),
        ),
      );
      expect(
        tester.getRect(barsOn(Axis.vertical)),
        const Rect.fromLTWH(
          150 - AppScrollbarLane.thick,
          0,
          AppScrollbarLane.thick,
          100 - AppScrollbarLane.thin,
        ),
      );
      expect(
        tester.getRect(barsOn(Axis.horizontal)),
        const Rect.fromLTWH(
          0,
          100 - AppScrollbarLane.thin,
          150 - AppScrollbarLane.thick,
          AppScrollbarLane.thin,
        ),
      );
    });

    testWidgets('a lane\'s bar scrolls the body under it — and is the only '
        'bar on it, while a list inside the body keeps the bar the app '
        'lays over it', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 100,
              height: 80,
              child: OverflowScrollers(
                minWidth: 200,
                child: Column(
                  children: [
                    const SizedBox(key: probe, height: 10),
                    Expanded(
                      child: ListView(
                        children: [
                          for (var row = 0; row < 20; row++)
                            const SizedBox(height: 20),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        barsOn(Axis.horizontal),
        findsOneWidget,
        reason: 'the lane\'s, and no overlay bar doubling it',
      );
      expect(
        find.byType(PanelScrollbar),
        findsOneWidget,
        reason: 'the list\'s own, laid over it by the app\'s behaviour',
      );
      expect(
        find.ancestor(
          of: find.byType(ListView),
          matching: find.byType(PanelScrollbar),
        ),
        findsNothing,
        reason: 'not one around the list — one inside it',
      );

      final before = tester.getTopLeft(find.byKey(probe)).dx;
      final bar = tester.getRect(barsOn(Axis.horizontal));
      await tester.dragFrom(
        bar.centerLeft + const Offset(4, 0),
        const Offset(40, 0),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(probe)).dx,
        lessThan(before),
        reason: 'the body went left under a thumb drawn right',
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}

/// A body that is a State of its own, for its identity to be asked.
class _Remembers extends StatefulWidget {
  const _Remembers({super.key});

  @override
  State<_Remembers> createState() => _RemembersState();
}

class _RemembersState extends State<_Remembers> {
  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
