import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_edges.dart';
import 'package:anicel/src/models/cut_id.dart';

/// Where a track's cuts begin and end, as each view of it reads them — what
/// an SE line crossing them is shared out at (F-729).
void main() {
  Cut cut(String id, int duration, {int gap = 0}) => Cut(
    id: CutId(id),
    name: id,
    duration: duration,
    leadingGapFrames: gap,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: const [],
  );

  // [0, 10) [10, 30) — five empty frames — [35, 45).
  final cuts = [cut('a', 10), cut('b', 20), cut('c', 10, gap: 5)];

  test('a block reads the edges inside it, from its own start — none at its '
      'ends', () {
    final edges = CutEdges.of(cuts);
    expect(edges.within(4, 40), [6, 26, 31]);
    expect(edges.within(10, 30), isEmpty, reason: 'both ends are its own');
    expect(edges.within(9, 31), [1, 21]);
    expect(edges.within(12, 20), isEmpty);
    expect(edges.within(40, 80), [5], reason: 'the last cut\'s end is one');
    expect(
      edges.within(-3, 12),
      [3, 13],
      reason: 'a block begun before the track reads its first edge too',
    );
    expect(CutEdges.none.within(0, 100), isEmpty);
  });

  test('a view of one cut reads the same edges on its own frames', () {
    final inB = CutEdges.of(cuts, origin: 10);
    expect(inB.within(-6, 30), [6, 26, 31]);
    expect(CutEdges.of(cuts).seenFrom(10), inB);
    expect(inB.origin, 10);
  });

  test('edges that stand on the same frames are the same edges, however the '
      'cuts were written — seen from another frame, or a cut trimmed, they '
      'are not', () {
    expect(CutEdges.of(cuts, origin: 10), CutEdges.of(cuts, origin: 10));
    expect(
      CutEdges.of(cuts, origin: 10).hashCode,
      CutEdges.of(cuts, origin: 10).hashCode,
    );
    final renamed = [cuts.first.copyWith(name: 'A'), ...cuts.skip(1)];
    expect(CutEdges.of(renamed), CutEdges.of(cuts));
    expect(CutEdges.of(renamed).hashCode, CutEdges.of(cuts).hashCode);
    expect(CutEdges.of(cuts, origin: 10) == CutEdges.of(cuts), isFalse);
    expect(
      CutEdges.of([cut('a', 12), ...cuts.skip(1)]) == CutEdges.of(cuts),
      isFalse,
    );
  });
}
