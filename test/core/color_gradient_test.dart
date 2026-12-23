import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/color_gradient.dart';

/// A gradient as After Effects' Gradient Ramp lays it, one pixel at a time
/// — what the engine's `gradient.wgsl` runs, step for step, and the
/// eyedropper reads.
void main() {
  /// How far along the way a pixel lies, of 255: from black to white, over
  /// ink of another colour.
  int greyAt(
    (int, int) at, {
    required (double, double) from,
    required (double, double) to,
    bool round = false,
  }) {
    final made = ColorGradient.between(
      from,
      to,
      startColor: 0xFF000000,
      endColor: 0xFFFFFFFF,
      round: round,
      share: 1,
    ).through(2313, 51400, 19789, (x: at.$1, y: at.$2));
    expect((made.green, made.blue), (made.red, made.red), reason: '$at a grey');
    return (made.red / 257).round();
  }

  test('goes straight along its way, each pixel where its top left corner '
      'is, and past either end is that end\'s', () {
    int across(int x, int y) => greyAt((x, y), from: (0, 9), to: (100, 9));
    expect(
      [for (final x in [-7, 0, 1, 2, 50, 99, 100, 300]) across(x, 0)],
      [0, 0, 3, 5, 128, 252, 255, 255],
    );
    expect(across(50, 200), 128, reason: 'whatever lies across it');
    // 30 across and 40 down: 50 long.
    int slanted(int x, int y) => greyAt((x, y), from: (10, 20), to: (40, 60));
    expect([slanted(16, 28), slanted(24, 22)], [51, 51]);
  });

  test('goes round its start by how far a pixel is from it', () {
    int out(int x, int y) =>
        greyAt((x, y), from: (100, 100), to: (100, 150), round: true);
    expect(
      [out(100, 100), out(103, 96), out(94, 108), out(130, 140), out(0, 0)],
      [0, 26, 51, 255, 255],
    );
  });

  test('starts between two pixels as well as on one', () {
    int across(int x) => greyAt((x, 0), from: (10.25, 0), to: (11.25, 0));
    expect([across(10), across(11), across(12)], [0, 191, 255]);
  });

  test('of no length is the colour it starts at, whatever the shape', () {
    for (final round in [false, true]) {
      expect(greyAt((300, 7), from: (7, 7), to: (7, 7), round: round), 0);
    }
  });

  test('takes each channel its own way, and lies over the pixel\'s own '
      'colour as much as its share says', () {
    ({int red, int green, int blue}) at(double share) => ColorGradient.between(
      (0, 0),
      (100, 0),
      startColor: 0xFFC8003C,
      endColor: 0xFF00643C,
      round: false,
      share: share,
    ).through(100 * 257, 100 * 257, 100 * 257, (x: 50, y: 0));
    List<int> bytes(({int red, int green, int blue}) of) => [
      for (final channel in [of.red, of.green, of.blue]) (channel / 257).round(),
    ];
    expect(bytes(at(1)), [100, 50, 60]);
    expect(bytes(at(0.2)), [100, 90, 92]);
    expect(at(0), (red: 25700, green: 25700, blue: 25700));
  });

  test('is told the engine in 256ths of a pixel, no farther than its sums '
      'hold', () {
    final told = ColorGradient.between(
      (-1.5, 1e9),
      (3, -1e9),
      startColor: 0xFF112233,
      endColor: 0xFFAABBCC,
      round: true,
      share: 0.5,
    ).words;
    expect(told, [
      0xFFFFFE80,
      (1 << 28) - 1,
      768,
      (1 << 32) - (1 << 28) + 1,
      0x332211,
      0xCCBBAA,
      1,
      32768,
    ]);
    expect(
      greyAt((0, 0), from: (-1e9, -1e9), to: (1e9, 1e9)),
      128,
      reason: 'half way between two ends out of reach',
    );
    expect(
      greyAt((0, 0), from: (-1e9, -1e9), to: (1e9, 1e9), round: true),
      128,
    );
  });
}
