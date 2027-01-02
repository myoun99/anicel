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
List<List<Rect>> _parts(Random random) {
  final count = 1 + random.nextInt(40);
  return [
    for (var i = 0; i < count; i += 1)
      if (random.nextInt(6) == 0)
        []
      else
        [
          Rect.fromLTWH(
            random.nextInt(2000).toDouble(),
            random.nextInt(1200).toDouble(),
            (1 + random.nextInt(random.nextBool() ? 2560 : 120)).toDouble(),
            (1 + random.nextInt(random.nextBool() ? 400 : 30)).toDouble(),
          ),
        ],
  ];
}

/// A dock's parts as the timeline's lay them: the panel under its rows,
/// then what it paints over each of [rows] rows — the row's width, and its
/// section band's.
List<List<Rect>> _dock(int rows) => [
  [const Rect.fromLTWH(0, 0, 1600, 420)],
  for (var row = 0; row < rows; row += 1) ...[
    [Rect.fromLTWH(0, 40.0 + row * 24, 1600, 24)],
    [Rect.fromLTWH(0, 40.0 + row * 24, 16, 24)],
  ],
];

void main() {
  test('every piece is laid where the skyline laid it — lowest, then '
      'leftmost', () {
    // The images of 300 packings, each as it was laid before the steps were
    // read once (measured 12-13: every placement of the 300 the same) —
    // 433,893,163 then; a width more is tried since 2027-01-02, the columns
    // alone beside the widest, and some are smaller for it.
    var area = 0.0;
    for (var seed = 0; seed < 300; seed += 1) {
      final size = debugStrataPacking(_parts(Random(seed))).size;
      area += size.width * size.height;
    }
    expect(area, 433522368);
  });

  test('🚨a packing reads each skyline step once a piece', () {
    var steps = 0;
    for (var seed = 0; seed < 300; seed += 1) {
      steps += debugStrataPacking(_parts(Random(seed))).stepsRead;
    }
    expect(steps, greaterThan(0), reason: 'LIVENESS: the steps are counted');
    // Read again at every place a piece was tried, the 300 packings above
    // read 32,235,787 steps; once a piece, 1,174,480 (12-13); a width that
    // cannot win given up too, 319,212 (12-19); with the columns' width
    // tried, 331,460 (2027-01-02).
    expect(steps, lessThanOrEqualTo(331460));
  });

  /// 🔬Card a-still-layer-gap-capture-takes-a-timer-turn-after-every-cut-
  /// stand (관제 12-18): S5_BA cut 352's 68 rows held the Surface's UI
  /// thread 6–12 ms a cut stand, nearly all of it packing. A dock packs at
  /// its widest part's width; every wider one is given up once its image
  /// can no longer be the smaller.
  test('🚨a dock\'s packing gives up a width once it cannot win', () {
    final packing = debugStrataPacking(_dock(68));
    expect(
      packing.pieces.expand((pieces) => pieces),
      hasLength(137),
      reason: 'LIVENESS: every part is laid',
    );
    expect(packing.size, const Size(1600, 2076), reason: 'laid as before');
    // Every width packed to its last piece read 1,073,823 steps (12-19).
    expect(packing.stepsRead, lessThanOrEqualTo(5023));
  });
}
