import 'package:anicel/src/core/four_colors.dart';
import 'package:anicel/src/core/laid_pattern.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the patterns' and the four colours' kernels are handed where an
/// effect asks for more than their sums hold.
void main() {
  List<int> geometryOf(LaidPattern pattern) => pattern
      .words(blend: 0, colour: 0, share: 0, paper: const [0, 0, 9, 9])
      .sublist(8);

  test('a pattern is told no farther than its kernel holds, and no square '
      'under a pixel', () {
    const most = (1 << 26) - 1;
    expect(
      geometryOf(
        LaidPattern.disc((1e6, -1e6), radius: 1e7, turned: false),
      ).take(3),
      [most, -most, most],
    );
    expect(
      geometryOf(
        LaidPattern.squares((0, 0), size: (0, 0.3), feather: (0, 0)),
      ).sublist(2, 4),
      [1024, 1024],
    );
  });

  test('four colours are told no farther than theirs holds, blended by '
      'something, and thrown by twice their jitter', () {
    const most = (1 << 20) - 1;
    final words = FourColors(
      of: const [
        ((1e6, -1e6), 0xFF000000),
        ((0, 0), 0xFF000000),
        ((0, 0), 0xFF000000),
        ((0, 0), 0xFF000000),
      ],
      blend: 0,
      jitter: 100,
    ).words(blend: 0, share: 0);
    expect(words.take(2), [most, -most]);
    expect(words[12], 1);
    // Two levels of 255 either way.
    expect(words[13], 514);
  });
}
