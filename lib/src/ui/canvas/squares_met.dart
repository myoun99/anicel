import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

/// THE SQUARES OF A TARGET'S TEXELS A LINE LIES ON: where a show draws again
/// for a line over it that moved, and no more — the box round a lasso is most
/// of a canvas, and the line a thread through it.
final class SquaresMet {
  /// None yet, of a target of [size] texels.
  SquaresMet(this.size);

  /// A square's side in texels.
  ///
  /// My choice (2027-01-01): a line 8,000 texels round meets some 170 of
  /// them, 0.7M texels where the box round it held 5M; half as wide they
  /// would be half the texels and twice the boxes to draw.
  static const int side = 64;

  final (int, int) size;

  /// Each by its row and its column ([_of]).
  final Set<int> _met = {};

  static const int _aRow = 1 << 20;
  static int _of(int row, int column) => row * _aRow + column;

  bool get isEmpty => _met.isEmpty;

  /// Meets the squares a line [from] one place [to] another lies on, [reach]
  /// texels either side of it: those of the target alone.
  void meet(Offset from, Offset to, double reach) {
    final (columns, rows) = size;
    final seen = _within(
      Rect.fromLTRB(-reach, -reach, columns + reach, rows + reach),
      from,
      to,
    );
    if (seen == null) {
      return;
    }
    final (start, end) = seen;
    final way = end - start;
    // By as many steps as it is squares long: a slanted line's own box would
    // hold every square between its ends.
    final steps = math.max(
      1,
      (math.max(way.dx.abs(), way.dy.abs()) / side).ceil(),
    );
    var at = start;
    for (var step = 1; step <= steps; step += 1) {
      final next = start + way * (step / steps);
      meetTheBox(Rect.fromPoints(at, next), reach);
      at = next;
    }
  }

  /// Meets the squares [box] lies on, [reach] texels round it: those of the
  /// target alone.
  void meetTheBox(Rect box, double reach) {
    final (columns, rows) = size;
    if (box.right + reach < 0 ||
        box.bottom + reach < 0 ||
        box.left - reach > columns ||
        box.top - reach > rows) {
      return;
    }
    int square(double texel, int most) =>
        texel.floor().clamp(0, most - 1) ~/ side;
    final left = square(box.left - reach, columns);
    final right = square(box.right + reach, columns);
    final top = square(box.top - reach, rows);
    final bottom = square(box.bottom + reach, rows);
    for (var row = top; row <= bottom; row += 1) {
      for (var column = left; column <= right; column += 1) {
        _met.add(_of(row, column));
      }
    }
  }

  /// The part of the way [from] one place [to] another inside [box] — null
  /// where none of it is (Liang and Barsky's clip).
  static (Offset, Offset)? _within(Rect box, Offset from, Offset to) {
    final way = to - from;
    var (enters, leaves) = (0.0, 1.0);
    for (final (by, room) in [
      (-way.dx, from.dx - box.left),
      (way.dx, box.right - from.dx),
      (-way.dy, from.dy - box.top),
      (way.dy, box.bottom - from.dy),
    ]) {
      if (by == 0) {
        if (room < 0) {
          return null;
        }
      } else if (by < 0) {
        enters = math.max(enters, room / by);
      } else {
        leaves = math.min(leaves, room / by);
      }
    }
    return enters > leaves
        ? null
        : (from + way * enters, from + way * leaves);
  }

  /// Every square of [all], as boxes of texels — [left, top, right, bottom)
  /// each, moved [by], those of the target, NONE OVER ANOTHER: squares side
  /// by side are one, and rows of them that begin and end alike.
  static List<(int, int, int, int)> boxesOf(
    Iterable<SquaresMet> all, {
    (int, int) by = (0, 0),
  }) {
    final met = {for (final each in all) ...each._met};
    if (met.isEmpty) {
      return const [];
    }
    final (columns, rows) = all.first.size;
    final inOrder = met.toList()..sort();
    // Each run of squares side by side: its row, and its columns from and to.
    final runs = <(int, int, int)>[];
    for (final square in inOrder) {
      final (row, column) = (square ~/ _aRow, square % _aRow);
      if (runs.lastOrNull case (final last, final from, final to)
          when last == row && to == column) {
        runs.last = (row, from, column + 1);
      } else {
        runs.add((row, column, column + 1));
      }
    }
    // Each box growing, by its columns: the row it began in, and the one it
    // has come to.
    final growing = <(int, int), (int, int)>{};
    final boxes = <(int, int, int, int)>[];
    final (dx, dy) = by;
    void done((int, int) across, (int, int) down) {
      final left = math.max(across.$1 * side + dx, 0);
      final top = math.max(down.$1 * side + dy, 0);
      final right = math.min(across.$2 * side + dx, columns);
      final bottom = math.min(down.$2 * side + dy, rows);
      if (left < right && top < bottom) {
        boxes.add((left, top, right, bottom));
      }
    }

    for (final (row, from, to) in runs) {
      final grown = growing[(from, to)];
      if (grown != null && grown.$2 == row) {
        growing[(from, to)] = (grown.$1, row + 1);
      } else {
        if (grown != null) {
          done((from, to), grown);
        }
        growing[(from, to)] = (row, row + 1);
      }
    }
    growing.forEach(done);
    return boxes;
  }
}
