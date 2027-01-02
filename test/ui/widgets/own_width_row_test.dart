import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/own_width_row.dart';

/// What a row of [OwnWidthRow]'s gives each of its own, and where they stand
/// — its pills are `pill_strip_test.dart`'s.
void main() {
  /// Each child's left and width, and the row's width: of [own] widths, 10
  /// apart, in a room of [least] to [most].
  Future<({List<(double, double)> each, double row})> laid(
    WidgetTester tester,
    List<double> own, {
    double least = 0,
    double most = double.infinity,
    RestOfTheRow rest = RestOfTheRow.empty,
  }) async {
    await tester.pumpWidget(
      Align(
        alignment: Alignment.topLeft,
        child: UnconstrainedBox(
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: least, maxWidth: most),
            child: OwnWidthRow(
              gap: 10,
              rest: rest,
              children: [
                for (final (i, width) in own.indexed)
                  SizedBox(
                    key: ValueKey(i),
                    width: width,
                    height: 10,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final row = tester.getRect(find.byType(OwnWidthRow));
    return (
      each: [
        for (var i = 0; i < own.length; i += 1)
          switch (tester.getRect(find.byKey(ValueKey(i)))) {
            final at => (at.left - row.left, at.width),
          },
      ],
      row: row.width,
    );
  }

  testWidgets('their own where they fit, the gaps between them in the room', (
    tester,
  ) async {
    final own = (each: [(0.0, 30.0), (40.0, 50.0), (100.0, 20.0)], row: 120.0);
    for (final most in [double.infinity, 120.0]) {
      final (:each, :row) = await laid(tester, [30, 50, 20], most: most);
      expect(each, own.each);
      expect(row, own.row);
    }
    // And it says as much to whoever asks before it is laid.
    final box = tester.renderObject<RenderBox>(find.byType(OwnWidthRow));
    expect(box.getMaxIntrinsicWidth(double.infinity), own.row);
  });

  testWidgets('cut from the widest down, the gaps whole', (tester) async {
    final (:each, :row) = await laid(tester, [30, 50, 20], most: 105);
    expect(each, [(0.0, 30.0), (40.0, 35.0), (85.0, 20.0)]);
    expect(row, 105);
  });

  testWidgets('no room but for the gaps: none of them has any', (tester) async {
    final (:each, row: _) = await laid(tester, [30, 50], most: 5);
    expect([for (final (_, width) in each) width], [0.0, 0.0]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rest is left empty, everyone\'s alike, or the narrowest\'s '
      'first', (tester) async {
    Future<List<double>> widths(RestOfTheRow rest, double least) async {
      final (:each, :row) = await laid(
        tester,
        [30, 50, 20],
        least: least,
        most: least,
        rest: rest,
      );
      expect(row, least);
      return [for (final (_, width) in each) width];
    }

    expect(await widths(RestOfTheRow.empty, 150), [30, 50, 20]);
    expect(await widths(RestOfTheRow.everyones, 150), [40, 60, 30]);
    // Both of them short of the widest's own.
    expect(await widths(RestOfTheRow.theNarrowests, 150), [40, 50, 40]);
    // The narrowest alone.
    expect(await widths(RestOfTheRow.theNarrowests, 126), [30, 50, 26]);
    // All of them past it: one width.
    expect(await widths(RestOfTheRow.theNarrowests, 200), [60, 60, 60]);
  });

  testWidgets('laid anew as its gap and its rest are others', (tester) async {
    Widget row(double gap, RestOfTheRow rest) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 100,
        child: OwnWidthRow(
          gap: gap,
          rest: rest,
          children: const [
            SizedBox(key: ValueKey(0), width: 20, height: 10),
            SizedBox(key: ValueKey(1), width: 40, height: 10),
          ],
        ),
      ),
    );
    Rect second() => tester.getRect(find.byKey(const ValueKey(1)));
    await tester.pumpWidget(row(0, RestOfTheRow.empty));
    expect((second().left, second().width), (20.0, 40.0));
    await tester.pumpWidget(row(10, RestOfTheRow.empty));
    expect((second().left, second().width), (30.0, 40.0));
    await tester.pumpWidget(row(10, RestOfTheRow.theNarrowests));
    expect((second().left, second().width), (55.0, 45.0));
  });
}
