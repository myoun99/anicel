import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import '../core/floor_math.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/canvas_size.dart';
import 'tile_reads.dart';

/// A box of canvas pixels: [left, right) across, [top, bottom) down.
typedef PaintGap = ({int left, int top, int right, int bottom});

/// The rows [paintGapsOf] walks between two of its asks to give way:
/// 🔢256 — two rows of 128² tiles — my pick, to measure.
const int gapRowsSlice = 256;

/// The holes left unpainted in [surfaces] laid together over [canvas]
/// (🗣️I-213 ③, 「빈 틈 표시」): each place no pixel of them paints — no
/// alpha covers it — that the canvas's edge reaches through no other
/// empty pixel, and that is no thicker than [most] pixels — holds no
/// square of (most + 1)² — (-Q5 2, 「두께 — 닫힌 빈 곳 중 가는 것」), as
/// the box it spans. Joined as a fill spreads, a pixel to the four beside
/// it (`flood.wgsl`): a hole a fill leaves is one hole.
///
/// ⚖️What -Q5 2 leaves out, as its card says: an empty place the edge
/// reaches — a line whose end stands open — is the paper's, however thin;
/// and a thick empty place is one left to paint, not a hole.
///
/// The tiles not read yet are read back between asks to [giveWay]
/// ([readEachOnce]), and so are the rows walked, [gapRowsSlice] at a time:
/// what marks them is the panel's, and the hand goes on as it looks.
Future<List<PaintGap>> paintGapsOf(
  Iterable<BitmapSurface> surfaces, {
  required CanvasSize canvas,
  required int most,
  required Future<void> Function() giveWay,
}) async {
  final cels = [for (final surface in surfaces) _CelRows(surface, canvas)];
  await readEachOnce(
    [for (final cel in cels) ...cel.tiles],
    _tilesPainted,
    of: _PaintedRows.ofTile,
    giveWay: giveWay,
  );
  final holes = _Holes(canvas, square: most + 1);
  for (var y = 0; y < canvas.height; y += 1) {
    if (y % gapRowsSlice == 0) {
      await giveWay();
    }
    holes.addRow(_emptyIn(_paintedIn(cels, y), canvas.width));
  }
  return holes.thin();
}

/// Each tile's painted runs, made once for all its life ([readEachOnce]).
final Expando<_PaintedRows> _tilesPainted = Expando('painted rows');

/// A tile's painted pixels — those any alpha covers — as runs a row: row
/// r's are [runs] from [starts] r to [starts] r + 1, a start and an end
/// past it in turn, counted from the tile's left.
final class _PaintedRows {
  _PaintedRows._(this.starts, this.runs);

  factory _PaintedRows.ofTile(BitmapTile tile, Uint8List rgba) {
    assert(Endian.host == Endian.little, 'a word reads alpha in its top');
    final side = tile.size;
    final words = Uint32List.sublistView(rgba);
    final starts = Uint32List(side + 1);
    final runs = <int>[];
    for (var y = 0; y < side; y += 1) {
      final row = y * side;
      var x = 0;
      while (x < side) {
        while (x < side && words[row + x] >>> 24 == 0) {
          x += 1;
        }
        if (x == side) {
          break;
        }
        final start = x;
        while (x < side && words[row + x] >>> 24 != 0) {
          x += 1;
        }
        runs
          ..add(start)
          ..add(x);
      }
      starts[y + 1] = runs.length;
    }
    return _PaintedRows._(starts, Uint32List.fromList(runs));
  }

  final Uint32List starts;
  final Uint32List runs;
}

/// A cel's tiles over the canvas, a row of them at a time, each row left
/// to right — those past the canvas left out.
final class _CelRows {
  factory _CelRows(BitmapSurface surface, CanvasSize canvas) {
    final side = surface.tileSize;
    final rows = <int, List<(int, BitmapTile)>>{};
    for (final MapEntry(key: coord, value: tile) in surface.tiles.entries) {
      final (left, top) = (coord.x * side, coord.y * side);
      if (left + side <= 0 || left >= canvas.width) {
        continue;
      }
      if (top + side <= 0 || top >= canvas.height) {
        continue;
      }
      rows.putIfAbsent(coord.y, () => []).add((coord.x, tile));
    }
    for (final row in rows.values) {
      row.sort((a, b) => a.$1.compareTo(b.$1));
    }
    return _CelRows._(side, rows);
  }

  _CelRows._(this.side, this._rows);

  final int side;
  final Map<int, List<(int, BitmapTile)>> _rows;

  Iterable<BitmapTile> get tiles => [
    for (final row in _rows.values)
      for (final (_, tile) in row) tile,
  ];

  /// The painted runs of canvas row [y], in canvas pixels, left to right.
  Iterable<(int, int)> paintedIn(int y) sync* {
    final down = floorDiv(y, side);
    final r = y - down * side;
    for (final (across, tile) in _rows[down] ?? const <(int, BitmapTile)>[]) {
      final painted = _tilesPainted[tile]!;
      final left = across * side;
      for (var at = painted.starts[r]; at < painted.starts[r + 1]; at += 2) {
        yield (left + painted.runs[at], left + painted.runs[at + 1]);
      }
    }
  }
}

/// Row [y]'s painted runs of [cels] together, joined where they touch.
List<(int, int)> _paintedIn(List<_CelRows> cels, int y) {
  final runs = [for (final cel in cels) ...cel.paintedIn(y)];
  if (cels.length > 1) {
    runs.sort((a, b) => a.$1.compareTo(b.$1));
  }
  final joined = <(int, int)>[];
  for (final (start, end) in runs) {
    if (joined.isNotEmpty && start <= joined.last.$2) {
      final (last, lastEnd) = joined.removeLast();
      joined.add((last, end > lastEnd ? end : lastEnd));
    } else {
      joined.add((start, end));
    }
  }
  return joined;
}

/// The empty runs of a row [width] pixels long between [painted]'s, as a
/// start and an end past it in turn.
List<int> _emptyIn(List<(int, int)> painted, int width) {
  final empty = <int>[];
  var from = 0;
  for (final (start, end) in painted) {
    if (start >= width) {
      break;
    }
    if (start > from) {
      empty
        ..add(from)
        ..add(start);
    }
    if (end > from) {
      from = end;
    }
  }
  if (from < width) {
    empty
      ..add(from)
      ..add(width);
  }
  return empty;
}

/// The empty places of a canvas, a row at a time ([addRow]): each run
/// joined to those it touches in the row above — sets of runs, each its
/// box, whether the edge reaches it and whether it holds a [square]² of
/// empty pixels, which the window of the last [square] rows tells.
final class _Holes {
  _Holes(this._canvas, {required this.square});

  final CanvasSize _canvas;

  /// The side of the square a place too thick to mark holds.
  final int square;

  final _parent = <int>[];
  final _left = <int>[];
  final _top = <int>[];
  final _right = <int>[];
  final _bottom = <int>[];
  final _edged = <bool>[];
  final _thick = <bool>[];

  /// The last row's runs and the set each began.
  List<int> _above = const [];
  List<int> _aboveSets = const [];

  /// Each of the last [square] rows' runs as far as a square's left may
  /// stand — start, end past it and set —, the window's top first.
  final _window = Queue<List<int>>();

  int _y = 0;

  void addRow(List<int> empty) {
    final y = _y;
    final edgeRow = y == 0 || y == _canvas.height - 1;
    final sets = <int>[];
    for (var at = 0; at < empty.length; at += 2) {
      final (start, end) = (empty[at], empty[at + 1]);
      final edged = edgeRow || start == 0 || end == _canvas.width;
      sets.add(_begin(start, end, y, edged: edged));
    }
    _joinAbove(empty, sets);
    _watchSquares(empty, sets);
    _above = empty;
    _aboveSets = sets;
    _y = y + 1;
  }

  int _begin(int start, int end, int y, {required bool edged}) {
    _parent.add(_parent.length);
    _left.add(start);
    _top.add(y);
    _right.add(end);
    _bottom.add(y + 1);
    _edged.add(edged);
    _thick.add(false);
    return _parent.length - 1;
  }

  /// [empty]'s runs joined to those of the row above each overlaps.
  void _joinAbove(List<int> empty, List<int> sets) {
    var above = 0;
    for (var at = 0; at < empty.length; at += 2) {
      final (start, end) = (empty[at], empty[at + 1]);
      while (above < _above.length && _above[above + 1] <= start) {
        above += 2;
      }
      var over = above;
      while (over < _above.length && _above[over] < end) {
        _join(sets[at ~/ 2], _aboveSets[over ~/ 2]);
        over += 2;
      }
    }
  }

  /// The window moved down to [empty]'s row: a square that fits in it
  /// makes the set it lies in thick.
  void _watchSquares(List<int> empty, List<int> sets) {
    final lefts = <int>[];
    for (var at = 0; at < empty.length; at += 2) {
      final (start, end) = (empty[at], empty[at + 1]);
      if (end - start >= square) {
        lefts
          ..add(start)
          ..add(end - square + 1)
          ..add(sets[at ~/ 2]);
      }
    }
    _window.addLast(lefts);
    if (_window.length > square) {
      _window.removeFirst();
    }
    if (_window.length < square) {
      return;
    }
    var fits = _window.first;
    for (final row in _window.skip(1)) {
      if (fits.isEmpty) {
        return;
      }
      fits = _within(fits, row);
    }
    for (var at = 0; at < fits.length; at += 3) {
      _thick[_find(fits[at + 2])] = true;
    }
  }

  /// Where [fits]' runs and [row]'s overlap, each with [fits]' set.
  static List<int> _within(List<int> fits, List<int> row) {
    final out = <int>[];
    var other = 0;
    for (var at = 0; at < fits.length; at += 3) {
      final (start, end) = (fits[at], fits[at + 1]);
      while (other < row.length && row[other + 1] <= start) {
        other += 3;
      }
      var over = other;
      while (over < row.length && row[over] < end) {
        final from = row[over] > start ? row[over] : start;
        final to = row[over + 1] < end ? row[over + 1] : end;
        out
          ..add(from)
          ..add(to)
          ..add(fits[at + 2]);
        over += 3;
      }
    }
    return out;
  }

  int _find(int set) {
    var at = set;
    while (_parent[at] != at) {
      _parent[at] = _parent[_parent[at]];
      at = _parent[at];
    }
    return at;
  }

  void _join(int one, int other) {
    final (a, b) = (_find(one), _find(other));
    if (a == b) {
      return;
    }
    _parent[b] = a;
    _left[a] = math.min(_left[a], _left[b]);
    _top[a] = math.min(_top[a], _top[b]);
    _right[a] = math.max(_right[a], _right[b]);
    _bottom[a] = math.max(_bottom[a], _bottom[b]);
    _edged[a] = _edged[a] || _edged[b];
    _thick[a] = _thick[a] || _thick[b];
  }

  /// The places no edge reaches and no square fits in, top first and
  /// then left.
  List<PaintGap> thin() => [
    for (var set = 0; set < _parent.length; set += 1)
      if (_parent[set] == set && !_edged[set] && !_thick[set])
        (
          left: _left[set],
          top: _top[set],
          right: _right[set],
          bottom: _bottom[set],
        ),
  ]..sort((a, b) => a.top != b.top ? a.top - b.top : a.left - b.left);
}
