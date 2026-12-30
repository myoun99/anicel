import 'dart:ui' show Rect;

import 'package:anicel/src/core/let_go.dart';
import 'package:flutter_test/flutter_test.dart';

/// Over how much of the paper what holds a picture lets go of it
/// (`let_go.dart`); what that shows is the effects' own tests'.
void main() {
  test('it is let go of over no more than half the paper either way, and the '
      'same all round its middle', () {
    const paper = Rect.fromLTWH(3, 5, 40, 16);
    // How many pixels it is whole again after, across and down.
    List<double> over(Pinning pins, (double, double) over) => [
      for (final each in LetGo.towards(paper, pins, over: over).words.skip(4))
        (1 << 24) / each,
    ];
    List<Matcher> near(double across, double down) => [
      closeTo(across, 1e-3),
      closeTo(down, 1e-3),
    ];
    expect(over(Pinning.allEdges, (6, 5)), near(6, 5));
    expect(over(Pinning.allEdges, (30, 30)), near(20, 8));
    expect(over(Pinning.center, (30, 5)), near(5, 5));
    expect(over(Pinning.center, (30, 30)), near(8, 8));
  });
}
