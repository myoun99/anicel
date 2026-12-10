import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/timeline/rail_column_swipe.dart';
import 'package:anicel/src/ui/timeline/timeline_row_freeze.dart';

/// 🗣️F-689: a pinned section's rows stand at an edge of the view while the
/// rest scroll under them — the timeline's top, the X-sheet's right end —
/// so a pointer over them is over THEM, not over the rows the scroll has
/// carried under the band.
void main() {
  const leading = RowFreeze(axis: Axis.vertical, lead: 50);
  const trailing = RowFreeze(axis: Axis.horizontal, trail: 50);

  /// A view 200 long over rows 1000 long, scrolled to [pixels].
  ScrollMetrics at(double pixels) => FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: 800,
    pixels: pixels,
    viewportDimension: 200,
    axisDirection: AxisDirection.down,
    devicePixelRatio: 1,
  );

  group('where along the rows a pointer stands', () {
    test('unscrolled, the leading band is the rows it covers', () {
      expect(leading.rowsAt(20, at(0)), 20);
      expect(leading.rowsAt(80, at(0)), 80);
    });

    test('scrolled, over the leading band a frozen row; past it, the '
        'carried rows', () {
      expect(leading.rowsAt(20, at(300)), 20);
      expect(leading.rowsAt(80, at(300)), 380);
    });

    test('a drag from the carried rows holds at the first row the leading '
        'band leaves in sight', () {
      expect(leading.rowsAt(20, at(300), fromUnder: true), 350);
      expect(leading.rowsAt(20, at(0), fromUnder: true), 20, reason: 'home');
    });

    test('pulled past its start, the leading band goes with the content', () {
      expect(leading.rowsAt(20, at(-10)), 10);
    });

    test('over the trailing band the last rows; before it, the carried '
        'ones; at the end, the rows as they stand', () {
      expect(trailing.rowsAt(170, at(300)), 970);
      expect(trailing.rowsAt(100, at(300)), 400);
      expect(trailing.rowsAt(170, at(800)), 970);
    });

    test('a drag from the carried rows holds at the last row the trailing '
        'band leaves in sight', () {
      expect(trailing.rowsAt(170, at(300), fromUnder: true), 449.5);
    });
  });

  group('the rows a rail sweep crosses', () {
    // Rows of 25: forty of them, two at each end frozen.
    List<RailSwipeRow<int>> rowsIn(
      double from,
      double to, {
      bool Function(int index)? frozen,
    }) {
      final first = (from / 25).floor().clamp(0, 39);
      final last = (to / 25).floor().clamp(0, 39);
      return [
        for (var index = first; index <= last; index += 1)
          if (frozen == null || frozen(index))
            (row: index, id: index, start: index * 25.0, end: index * 25 + 25),
      ];
    }

    List<RailSwipeRow<int>> shownAlong(
      RowFreeze freeze,
      double from,
      double to, {
      double pixels = 300,
    }) => railRowsShownAlong<int>(
      from: from,
      to: to,
      freeze: freeze,
      view: at(pixels),
      frozen: (from, to) =>
          rowsIn(from, to, frozen: (index) => index < 2 || index >= 38),
      carried: rowsIn,
    );

    test('across the leading band: the frozen rows where they show, then '
        'the rows the scroll carries past it — none it covers', () {
      final crossed = shownAlong(leading, 310, 410);
      expect([for (final row in crossed) row.row], [0, 1, 14, 15, 16]);
      expect(
        (crossed.first.start, crossed.first.end),
        (300.0, 325.0),
        reason: 'where the band holds it',
      );
    });

    test('inside the leading band, only frozen rows', () {
      expect([for (final row in shownAlong(leading, 305, 330)) row.row], [
        0,
        1,
      ]);
    });

    test('across the trailing band: the carried rows in sight, then the '
        'last rows where they show', () {
      final crossed = shownAlong(trailing, 400, 480);
      expect([for (final row in crossed) row.row], [16, 17, 38, 39]);
      expect(
        (crossed[2].start, crossed[2].end),
        (450.0, 475.0),
        reason: 'where the band holds it',
      );
    });

    test('unscrolled, the rows as they stand', () {
      expect(
        [for (final row in shownAlong(leading, 10, 80, pixels: 0)) row.row],
        [0, 1, 2, 3],
      );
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
                freeze: leading,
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
