import '../models/canvas_point.dart';

/// The indices of [line] from [from] to [to] that bends of [within] or less
/// leave standing — a Douglas–Peucker pass: what is left of the line once
/// every bend smaller than that is straightened. [from] and [to] always
/// stand.
///
/// What takes a stroke's wobble out (`postCorrected`), and what makes of a
/// mask traced by hand the corners one can take hold of
/// (`maskDrawnOnCanvas`).
List<int> pointsLeftStanding(
  List<CanvasPoint> line, {
  required double within,
  int from = 0,
  int? to,
}) {
  final end = to ?? line.length - 1;
  final stands = List<bool>.filled(line.length, false);
  stands[from] = true;
  stands[end] = true;
  final spans = [(from, end)];
  while (spans.isNotEmpty) {
    final (from, to) = spans.removeLast();
    var farthest = -1;
    var farthestBy = within;
    for (var i = from + 1; i < to; i += 1) {
      final by = line[i].distanceToSegment(line[from], line[to]);
      if (by > farthestBy) {
        farthest = i;
        farthestBy = by;
      }
    }
    if (farthest >= 0) {
      stands[farthest] = true;
      spans
        ..add((from, farthest))
        ..add((farthest, to));
    }
  }
  return [
    for (var i = from; i <= end; i += 1)
      if (stands[i]) i,
  ];
}
