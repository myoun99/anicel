import 'dart:ui' show Rect;

import 'package:anicel/src/core/wipe_shape.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a wipe hides by where a pixel lies (`wipe_shape.dart`), at the ends
/// of what each is told: the shapes between are counted beside the engine's
/// in `a_wipe_is_counted_over_a_whole_paper_test.dart`.
void main() {
  const paper = Rect.fromLTWH(10, 20, 90, 60);
  const all = 65535;

  /// Every pixel of the paper and a little way past it, [shape] of it left.
  Iterable<(int, int, int)> left(WipeShape shape) sync* {
    for (var y = 17; y < 83; y += 1) {
      for (var x = 7; x < 103; x += 1) {
        yield (x, y, shape.leftAt(x, y));
      }
    }
  }

  test('a wipe that is done leaves nothing of any pixel, whichever way it '
      'went', () {
    for (final degrees in const [0.0, 0.02, 30.0, 89.99, 135.0, -200.0]) {
      final done = [
        WipeShape.line(paper, share: 1, degrees: degrees),
        for (final way in SectorWay.values)
          // About a pixel's middle: a turn begins and ends across it.
          WipeShape.sector(
            paper,
            centre: (40.5, 50.5),
            share: 1,
            degrees: degrees,
            way: way,
          ),
        WipeShape.stripes(paper, share: 1, degrees: degrees, width: 7.3),
      ];
      for (final (which, shape) in done.indexed) {
        expect(
          left(shape).where((at) => at.$3 != 0),
          isEmpty,
          reason: '$which at $degrees',
        );
      }
    }
  });

  test('nor does a line a hair aslant, whose numbers round short of the '
      'corner it ends at', () {
    final done = WipeShape.line(
      const Rect.fromLTWH(0, 0, 1920, 1080),
      share: 1,
      degrees: 0.004,
    );
    expect(done.leftAt(1919, 0), 0);
  });

  test('a turn of more than a half hides more than a half', () {
    final shape = WipeShape.sector(
      paper,
      centre: (40, 50),
      share: 0.75,
      degrees: 0,
      way: SectorWay.clockwise,
    );
    for (final (x, y, share) in left(shape)) {
      // The last quarter of it: to the left of the centre and over it.
      expect(share, x < 40 && y < 50 ? all : 0, reason: '($x, $y)');
    }
  });

  test('a centre keyed farther off than it counts hides as one as far as it '
      'does', () {
    WipeShape about(double x, double y) => WipeShape.sector(
      paper,
      centre: (x, y),
      share: 0.3,
      degrees: 100,
      way: SectorWay.clockwise,
    );
    expect(
      about(-4e6, 5e6).words(alone: false),
      about(-32768, 32768).words(alone: false),
    );
    WipeShape star(double x) => WipeShape.star(
      paper,
      centre: (x, 50),
      points: 6,
      outer: 20,
      inner: null,
      degrees: 0,
    );
    expect(star(9e6).words(alone: false), star(32768).words(alone: false));
  });

  test('how much it leaves alone is told beside how it is put, which stays '
      'as it was', () {
    final shape = WipeShape.line(paper, share: 0.4, degrees: 90);
    final [alone, put] = [
      for (final alone in [true, false]) shape.words(alone: alone),
    ];
    expect((alone[1], put[1]), (1, 0));
    expect(alone.sublist(2), put.sublist(2));
  });
}
