import 'package:anicel/src/ui/timeline/axis_turn.dart' show partAcross;
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The grid sheet a rows grid draws (`TimelineRowsGridSheet`), read the way
/// the eye reads it: ONE sheet ruling every row on its resting ground, and
/// over it each row a stand lights — a sheet of its own, one row tall, on
/// that row's lit ground.

/// The painter of the sheet under [within] that rules every row — the
/// grids' and the conte's alike, which lights no row of its own.
Finder theRowsSheetIn(Finder within) => find.descendant(
  of: within,
  matching: find.byElementPredicate((element) {
    final widget = element.widget;
    if (widget is! CustomPaint ||
        widget.painter is! TimelineGridSheetPainter) {
      return false;
    }
    var lit = false;
    element.visitAncestorElements((above) {
      final sheet = above.widget;
      if (sheet is! TimelineGridSheet) {
        return true;
      }
      lit = sheet.standsStill;
      return false;
    });
    return !lit;
  }),
);

/// The sheets of the rows a stand lights under [within].
Finder theLitRowsIn(Finder within) => find.descendant(
  of: within,
  matching: find.byWidgetPredicate(
    (widget) => widget is TimelineGridSheet && widget.standsStill,
  ),
);

/// Every row's ground as it is drawn under [within]: the sheet's, and where
/// a lit row lies over it, the lit row's.
List<Color?> theGroundsDrawnIn(WidgetTester tester, Finder within) {
  final resting = theRowsSheetIn(within);
  final sheet =
      tester.widget<CustomPaint>(resting).painter! as TimelineGridSheetPainter;
  final origin = tester.getTopLeft(resting);
  final grounds = [for (final row in sheet.rows.rows) row.ground];
  for (final element in theLitRowsIn(within).evaluate()) {
    final lit = element.widget as TimelineGridSheet;
    final box = element.renderObject! as RenderBox;
    final at = box.localToGlobal(Offset.zero) - origin;
    final across = partAcross(sheet.axis, at);
    var start = 0.0;
    var index = -1;
    for (final (row, (:extent, ground: _)) in sheet.rows.rows.indexed) {
      if ((start - across).abs() < 0.5) {
        index = row;
        break;
      }
      start += extent;
    }
    expect(index, isNot(-1), reason: 'a lit row lies on a row of the sheet');
    grounds[index] = lit.rows.rows.single.ground;
  }
  return grounds;
}
