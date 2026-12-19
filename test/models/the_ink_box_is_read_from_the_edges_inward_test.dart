import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_tile.dart';

/// [inkBoundsIn] reads from the edges inward, and no further than the sides
/// it has found (card the-ui-isolate-still-waits-for-the-gpu-in-places, the
/// ink box): what it answers is what reading every pixel answers.
void main() {
  /// The box by every pixel — the law it is held to.
  TileInkBounds? byEveryPixel(Uint8List pixels, int width, int height) {
    final inked = [
      for (var at = 0; at < width * height; at += 1)
        if (pixels[at * 4 + 3] != 0) (x: at % width, y: at ~/ width),
    ];
    if (inked.isEmpty) {
      return null;
    }
    final (xs, ys) = (inked.map((at) => at.x), inked.map((at) => at.y));
    return (
      left: xs.reduce(min),
      top: ys.reduce(min),
      rightExclusive: xs.reduce(max) + 1,
      bottomExclusive: ys.reduce(max) + 1,
    );
  }

  /// [width] × [height] pixels lying off a word's edge, as a tile in a
  /// file's payload does: the [inked] ones shown, every other's colour left
  /// behind with no alpha.
  Uint8List pixelsOf(int width, int height, Iterable<(int, int)> inked) {
    final bytes = Uint8List(width * height * 4 + 1);
    final pixels = Uint8List.sublistView(bytes, 1);
    for (var at = 0; at < pixels.length; at += 4) {
      pixels[at] = 77;
    }
    for (final (x, y) in inked) {
      pixels[(y * width + x) * 4 + 3] = 1;
    }
    return pixels;
  }

  test('none where no alpha is above 0, whatever the colours say', () {
    expect(inkBoundsIn(pixelsOf(7, 5, const []), width: 7, height: 5), isNull);
  });

  test('each corner, each edge and the whole of it', () {
    for (final inked in [
      [(0, 0)],
      [(6, 0)],
      [(0, 4)],
      [(6, 4)],
      [(0, 0), (6, 4)],
      [(6, 0), (0, 4)],
      [(3, 0), (3, 4), (0, 2), (6, 2)],
      [for (var x = 0; x < 7; x += 1) (x, 2)],
      [for (var y = 0; y < 5; y += 1) (3, y)],
      [
        for (var y = 0; y < 5; y += 1)
          for (var x = 0; x < 7; x += 1) (x, y),
      ],
    ]) {
      final pixels = pixelsOf(7, 5, inked);
      expect(
        inkBoundsIn(pixels, width: 7, height: 5),
        byEveryPixel(pixels, 7, 5),
        reason: '$inked',
      );
    }
  });

  test('any few pixels anywhere, on a picture wider than tall and taller '
      'than wide', () {
    final random = Random(1219);
    for (final (width, height) in [(13, 6), (6, 13), (1, 9), (9, 1)]) {
      for (var round = 0; round < 400; round += 1) {
        final pixels = pixelsOf(width, height, [
          for (var k = random.nextInt(5); k >= 0; k -= 1)
            (random.nextInt(width), random.nextInt(height)),
        ]);
        expect(
          inkBoundsIn(pixels, width: width, height: height),
          byEveryPixel(pixels, width, height),
          reason: '$width × $height, round $round',
        );
      }
    }
  });
}
