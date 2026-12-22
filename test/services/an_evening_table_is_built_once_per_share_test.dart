import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/brush_dab_share.dart';

/// A stroke lays a share a move, and each share's table is a thousand
/// powers ([eveningTableFor]): the last table answers the run of dabs one
/// move lays, and the tables already built answer the shares a stroke goes
/// back to — every share there is to lay ([shareSteps]) at once.
///
/// ⚠️A file of its own: the tables are the process's, and a file that
/// asked for shares no dab lays would have them start over under the asks
/// below.
void main() {
  /// The share of a dab that stands `share` of a stamp's stretch off the one
  /// before.
  double laid(double share) => stampShareOf(
    BrushDab(
      center: CanvasPoint(x: 0, y: 0),
      color: 0xFF000000,
      size: 10,
      opacity: 1,
      flow: 1,
      hardness: 1,
      pressure: 1,
      sequence: 0,
      tipShape: BrushTipShape.round,
      pathStep: share,
    ),
  );

  /// Every share there is to lay, the widest first.
  final shares = {
    for (var at = 0; at < 4 * shareSteps; at += 1)
      laid(math.pow(2.0, -at * 8 / (4 * shareSteps)).toDouble()),
  };

  test('a share asked again after another answers the table it built', () {
    final first = eveningTableFor(laid(0.1));
    eveningTableFor(laid(0.2));
    expect(identical(eveningTableFor(laid(0.1)), first), isTrue);
  });

  test('a share stands within 0.3% of what was asked, however small', () {
    for (var share = 0.9; share > 1 / 250; share *= 0.97) {
      expect(laid(share) / share, closeTo(1, 0.003), reason: '$share');
    }
  });

  // 🔬A 300 px line of a vector layer lays 50–130 shares, a point a pixel
  // from the last: held 64 at a time, a stroke of 117 built 134 tables and
  // every stroke after built its own again.
  test('🚨every share a dab can lay is held at once: a stroke of many '
      'paces builds a share\'s table once', () {
    expect(shares, hasLength(shareSteps));
    final first = eveningTableFor(shares.first);
    shares.skip(1).forEach(eveningTableFor);
    expect(identical(eveningTableFor(shares.first), first), isTrue);
  });
}
