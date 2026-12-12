import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

/// 🔬Card a-play-jump-start-frame-packs-every-row-region-since-the-section-
/// fix (12-13, the main PC): a play-jump's start frame went 3 ms heavier
/// in the still region's packing once a region told the boxes of the
/// regions in it (c37ee300d) — what it paints over each stays above it, a
/// part a row, and the timeline dock packed 27 parts where it had packed
/// 13. The packing read every skyline step again at every place it tried a
/// piece; it reads each once a piece now, and lays every piece where it
/// laid it.
///
/// Parts as a stratum's are: anywhere in the region, any size, some
/// strata painting nothing.
List<Rect?> _parts(Random random) {
  final count = 1 + random.nextInt(40);
  return [
    for (var i = 0; i < count; i += 1)
      if (random.nextInt(6) == 0)
        null
      else
        Rect.fromLTWH(
          random.nextInt(2000).toDouble(),
          random.nextInt(1200).toDouble(),
          (1 + random.nextInt(random.nextBool() ? 2560 : 120)).toDouble(),
          (1 + random.nextInt(random.nextBool() ? 400 : 30)).toDouble(),
        ),
  ];
}

/// A dock's parts as the timeline's lay them: the panel under its rows,
/// then what it paints over each of [rows] rows — the row's width, and its
/// section band's.
List<Rect?> _dock(int rows) => [
  const Rect.fromLTWH(0, 0, 1600, 420),
  for (var row = 0; row < rows; row += 1) ...[
    Rect.fromLTWH(0, 40.0 + row * 24, 1600, 24),
    Rect.fromLTWH(0, 40.0 + row * 24, 16, 24),
  ],
];

void main() {
  test('every piece is laid where the skyline laid it — lowest, then '
      'leftmost', () {
    // The images of 300 packings, each as it was laid before the steps were
    // read once (measured 12-13: every placement of the 300 the same).
    var area = 0.0;
    for (var seed = 0; seed < 300; seed += 1) {
      final size = debugStrataPacking(_parts(Random(seed))).size;
      area += size.width * size.height;
    }
    expect(area, 433893163);
  });

  test('🚨a dock\'s packing reads each skyline step once a piece', () {
    final packing = debugStrataPacking(_dock(16));
    expect(
      packing.pieces.expand((pieces) => pieces),
      hasLength(greaterThanOrEqualTo(33)),
      reason: 'LIVENESS: every part is laid',
    );
    // Read again at every place a piece was tried, the 300 packings above
    // read 32,235,787 steps; once a piece, 1,174,480 (12-13).
    expect(packing.stepsRead, lessThanOrEqualTo(15129));
  });
}
