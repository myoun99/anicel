import 'dart:io';

import 'package:anicel/src/native/qa_pen_points.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

/// H59 법 A (card pen-points-are-taken-off-the-ui-thread): what messages'
/// points lost before the book reaches the app by the book's own name —
/// none in a process no reader wrote in.
///
/// 🚨And no nought where nobody counts them (관제 2026-12-25, card a-lost-
/// point-reads-as-none-on-mac-and-linux): no reader writes the book there.
void main() {
  final counted = Platform.isWindows;

  test('the point book says what it lost, by why — none yet', () {
    expect(QaPenPoints.lost, counted ? (full: 0, unread: 0) : null);
    expect(QaPenPoints.passed, counted ? 0 : null);
  });

  // F-749.
  test('and who told the places of the points it handed — none yet', () {
    expect(
      QaPenPoints.placed,
      counted ? (byTheOs: 0, finer: 0, refused: 0, byReports: 0) : null,
    );
  });

  test('what nobody counts is said so, and never as a nought', () {
    expect(lostSaid(null), 'uncounted');
    expect(placedSaid(null), 'uncounted');
    expect(lostSaid((full: 1, unread: 2)), 'full 1 unread 2');
    expect(
      placedSaid((byTheOs: 1, finer: 2, refused: 3, byReports: 4)),
      'os 1 finer 2 refused 3 reports 4',
    );
  });

  // Card a-real-pens-line-trails-more-than-a-mouses.
  test("what became of a tablet's own reports is told while a pen's line goes "
      'by them, and not before', () {
    addTearDown(() => QaPenPoints.byReports = false);
    expect(QaPenPoints.reports, isNull);
    expect(QaPenPoints.reportsSaid(), isNull);
    QaPenPoints.byReports = true;
    expect(
      QaPenPoints.reports,
      counted
          ? (
              strokes: 0,
              byThem: 0,
              wentOver: 0,
              cameBack: 0,
              heard: 0,
              words: 0,
              looks: 0,
              missing: 0,
              beside: 0,
              found: 0,
              lost: 0,
            )
          : null,
    );
    expect(
      QaPenPoints.reportsSaid(),
      counted
          ? '0 of 0 strokes, over 0 back 0; heard 0 and 0 words, looks 0 '
                'missing nothing, beside 0, found 0 lost 0'
          : null,
    );
  });

  test('and how late a pen was heard, by each of its counts', () {
    expect(
      QaPenPoints.late,
      counted ? List.filled(QaPenPoints.lateWithin.length + 1, 0) : isEmpty,
    );
  });
}
