import 'package:anicel/src/core/four_colors.dart';
import 'package:anicel/src/core/laid_pattern.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the patterns' and the four colours' kernels are handed where an
/// effect asks for more than their sums hold.
void main() {
  List<int> geometryOf(LaidPattern pattern) => pattern
      .words(blend: 0, colour: 0, share: 0, paper: const [0, 0, 9, 9])
      .sublist(8, 17);

  test('a pattern is told no farther than its kernel holds, and no square '
      'under a pixel', () {
    const most = (1 << 26) - 1;
    expect(
      geometryOf(
        LaidPattern.disc((1e6, -1e6), radius: 1e7, turned: false),
      ),
      [most, -most, 1024, 1024, most, 0, 64 << 24, 64 << 24, 0],
    );
    expect(
      geometryOf(
        LaidPattern.squares((0, 0), size: (0, 0.3), feather: (0, 0)),
      ).sublist(0, 4),
      [512, 512, 2048, 2048],
    );
  });

  test('a pattern is told where its bars lie, how far their edges run and '
      'how many steps of a table a pixel is', () {
    // Lines 5 wide through 10, 40 apart across and 30 down: their edges a
    // pixel wide from 2 off their middle, or, softened by 4, 9 of them from
    // none off it — 7 steps to a pixel.
    expect(
      geometryOf(
        LaidPattern.lines(
          (10, 10),
          size: (40, 30),
          border: 5,
          feather: (0, 4),
          turned: true,
        ),
      ),
      [10240, 10240, 40960, 30720, 2048, 0, 64 << 24, 9 << 24, 1],
    );
    // Squares 40 by 30 from the corner on: each way by its own feather, hard
    // from 19.5 off their middle, or by 4 from 10.5 over nine pixels.
    expect(
      geometryOf(
        LaidPattern.squares((0, 0), size: (40, 30), feather: (0, 4)),
      ).sublist(0, 8),
      [20480, 15360, 81920, 61440, 19968, 10752, 64 << 24, 7 << 24],
    );
    // One wider than they lie apart is all there is, by however little.
    for (final border in [9.0, 90.0]) {
      final whole = LaidPattern.lines(
        (0, 0),
        size: (8, 8),
        border: border,
        feather: (0, 3),
        turned: false,
      );
      expect(
        [for (var at = 0; at < 8; at += 1) whole.takenAt(at, 3)],
        everyElement(65535),
      );
    }
  });

  // A disc so soft that half of it is gone from its middle, and a hard hole:
  // there is more of the hole there than of the disc.
  test('a hole takes no more of a disc than there is', () {
    final ring = LaidPattern.disc(
      (100.5, 100.5),
      radius: 20,
      hole: 15,
      feather: (outer: 80, inner: 0),
      turned: false,
    );
    expect(ring.takenAt(100, 100), 0);
    expect(ring.takenAt(100, 117), greaterThan(10000));
  });

  test('four colours are told no farther than theirs holds, blended by '
      'something, and thrown by a byte and their jitter', () {
    const most = (1 << 20) - 1;
    final words = FourColors(
      of: const [
        ((1e6, -1e6), 0xFF000000),
        ((0, 0), 0xFFFFFFFF),
        ((0, 0), 0xFF000000),
        ((0, 0), 0xFF000000),
      ],
      blend: 0,
      jitter: 100,
    ).words(blend: 7, share: 9);
    expect(words.take(2), [most, -most]);
    expect(words[8], 1);
    // A level of 255 either way.
    expect(words[9], 512);
    expect(words.sublist(10, 12), [9, 7]);
    // Black, and white as light as there is, no colour of either.
    expect(words.sublist(12 + 514, 12 + 514 + 3), [0, 0, 0]);
    final [light, red, yellow] = words.sublist(12 + 514 + 3, 12 + 514 + 6);
    expect(light, closeTo(1 << 18, 8));
    expect([red.abs(), yellow.abs()], everyElement(lessThan(8)));
  });
}
