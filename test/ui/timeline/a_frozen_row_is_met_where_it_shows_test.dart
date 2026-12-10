import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/timeline/rail_column_swipe.dart';
import 'package:anicel/src/ui/timeline/timeline_row_freeze.dart';

/// 🗣️F-689: a pinned section's rows stand at the top of the view while the
/// rest scroll under them — so a pointer over them is over THEM, not over
/// the rows the scroll has carried under the band.
void main() {
  const freeze = RowFreeze(axis: Axis.vertical, lead: 50);

  group('where along the rows a pointer stands', () {
    test('unscrolled, the band is the rows it covers', () {
      expect(freeze.rowsAt(20, 0), 20);
      expect(freeze.rowsAt(80, 0), 80);
    });

    test('scrolled, over the band a frozen row; past it, the carried rows', () {
      expect(freeze.rowsAt(20, 300), 20);
      expect(freeze.rowsAt(80, 300), 380);
    });

    test('a drag from the carried rows holds at the first row the band '
        'leaves in sight', () {
      expect(freeze.rowsAt(20, 300, fromUnder: true), 350);
      expect(freeze.rowsAt(20, 0, fromUnder: true), 20, reason: 'at the top');
    });

    test('pulled past its start, the band goes with the content', () {
      expect(freeze.rowsAt(20, -10), 10);
    });
  });

  group('the rows a rail sweep crosses', () {
    // Rows of 25: the band\'s two, then the carried ones from 50 on.
    List<RailSwipeRow<int>> rowsIn(double from, double to, {int? below}) {
      final first = (from / 25).floor().clamp(0, 99);
      final last = (to / 25).floor().clamp(0, 99);
      return [
        for (var index = first; index <= last; index += 1)
          if (below == null || index < below)
            (row: index, id: index, start: index * 25.0, end: index * 25 + 25),
      ];
    }

    List<RailSwipeRow<int>> shownAlong(double from, double to) =>
        railRowsShownAlong<int>(
          from: from,
          to: to,
          lead: 50,
          pixels: 300,
          frozen: (from, to) => rowsIn(from, to, below: 2),
          carried: rowsIn,
        );

    test('across the band: the frozen rows where they show, then the rows '
        'the scroll carries past it — none it covers', () {
      final crossed = shownAlong(310, 410);
      expect([for (final row in crossed) row.row], [0, 1, 14, 15, 16]);
      expect(
        (crossed.first.start, crossed.first.end),
        (300.0, 325.0),
        reason: 'where the band holds it',
      );
    });

    test('inside the band, only frozen rows', () {
      expect([for (final row in shownAlong(305, 330)) row.row], [0, 1]);
    });

    test('unscrolled, the rows as they stand', () {
      final crossed = railRowsShownAlong<int>(
        from: 10,
        to: 80,
        lead: 50,
        pixels: 0,
        frozen: (from, to) => rowsIn(from, to, below: 2),
        carried: rowsIn,
      );
      expect([for (final row in crossed) row.row], [0, 1, 2, 3]);
    });
  });

  testWidgets('a file let go over the band finds a frozen row\'s place', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    late BuildContext inside;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            height: 200,
            child: SingleChildScrollView(
              controller: controller,
              child: RowFreezeScope(
                freeze: freeze,
                child: Builder(
                  builder: (context) {
                    inside = context;
                    return const SizedBox(height: 1000);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    controller.jumpTo(300);
    await tester.pump();
    expect(frozenRowsShownAt(inside, 320), 20, reason: 'over the band');
    expect(frozenRowsShownAt(inside, 380), 380, reason: 'past it');
  });
}
