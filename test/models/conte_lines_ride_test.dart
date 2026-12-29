import 'package:anicel/src/models/conte/conte_lines_ride.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_conte_with_words.dart';

/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper-Q5):
/// 「대사는 추천대로 같이가고」.
void main() {
  /// An S row of [lines]: the frame each starts at, and its length. Each is
  /// known by the frame it stood at.
  Layer sRow(Map<int, int> lines, {bool printed = true}) => Layer(
    id: const LayerId('se'),
    name: 'S1',
    kind: LayerKind.se,
    onTimesheet: printed,
    frames: [
      for (final start in lines.keys)
        Frame(id: FrameId('from $start'), duration: 1),
    ],
    timeline: {
      for (final MapEntry(key: start, value: length) in lines.entries)
        start: TimelineExposure.drawing(
          FrameId('from $start'),
          length: length,
        ),
    },
  );

  Project film(List<Cut> cuts, Layer row) {
    final base = aConteWithWords();
    return base.copyWith(
      tracks: [
        base.tracks.single.copyWith(cuts: cuts, seLayers: [row]),
      ],
    );
  }

  /// A cut of [panels], one after another: each its cel and its length.
  Cut cut(String id, List<(String, int)> panels, {int gap = 0}) {
    final laid = <int, (String, int, String)>{};
    var end = 0;
    for (final (cel, length) in panels) {
      laid[end] = (cel, length, '');
      end += length;
    }
    return cutWithWords(id, laid, length: end).copyWith(leadingGapFrames: gap);
  }

  /// Where the lines of [row] stand once the film's cuts, [before], lie as
  /// [after].
  List<(FrameId, int)> ridden(List<Cut> before, List<Cut> after, Layer row) {
    final shown = projectWithLinesRidden(film(before, row), film(after, row));
    return [
      for (final block in drawingBlocks(
        shown.tracks.single.seLayers.single.timeline,
      ))
        (block.frameId, block.startIndex),
    ];
  }

  (FrameId, int) line(int stood, int stands) =>
      (FrameId('from $stood'), stands);

  final a = cut('a', [('A', 4), ('B', 6)]);
  final aSwapped = cut('a', [('B', 6), ('A', 4)]);
  final c = cut('c', [('C', 8)]);

  test('🎯two panels that change places take their lines, each as far into '
      'its panel as it was', () {
    expect(ridden([a, c], [aSwapped, c], sRow({1: 2, 5: 2, 12: 3})), [
      line(5, 1),
      line(1, 7),
      line(12, 12),
    ]);
  });

  test('a panel that joins another cut takes its line there, and the cut it '
      'joins, which moved, its own', () {
    final shorter = cut('a', [('A', 4)]);
    final longer = cut('c', [('C', 8), ('B', 6)]);
    expect(ridden([a, c], [shorter, longer], sRow({5: 2, 12: 3})), [
      line(12, 6),
      line(5, 13),
    ]);
  });

  test('a cut put in pushes the lines after it, and one between two cuts '
      'stays', () {
    final late = cut('d', [('D', 4)], gap: 5);
    final put = cut('n', [('N', 24)]);
    expect(
      ridden(
        [a, c, late],
        [a, put, c, late],
        sRow({5: 2, 19: 1, 24: 2}),
      ),
      [line(5, 5), line(19, 19), line(24, 48)],
    );
  });

  test('a line in a cut with no conte goes with the cut', () {
    final bare = cutWithWords('b', const {});
    expect(ridden([a, bare], [bare, a], sRow({2: 1, 12: 2})), [
      line(12, 2),
      line(2, 10),
    ]);
  });

  test('a line ridden onto the end of the one before is pushed past it', () {
    expect(ridden([a, c], [aSwapped, c], sRow({0: 4, 5: 6})), [
      line(5, 1),
      line(0, 7),
    ]);
  });

  test('nothing rides where no cut moved, and a row that prints no line '
      'stays', () {
    final still = film([a, c], sRow({1: 2, 5: 2}));
    expect(conteLinesRidden(still, still), isEmpty);
    expect(projectWithLinesRidden(still, still), same(still));

    final silent = sRow({1: 2, 5: 2}, printed: false);
    expect(
      conteLinesRidden(film([a, c], silent), film([aSwapped, c], silent)),
      isEmpty,
    );
  });
}
