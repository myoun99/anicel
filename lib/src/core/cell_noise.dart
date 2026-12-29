/// CELLS — fx Cell Pattern as one pixel's law: a lattice each of whose cells
/// holds a point of its own, drawn anywhere in it, and what a pixel is told
/// by how far off the nearest of those are (Worley, "A Cellular Texture Basis
/// Function", SIGGRAPH 1996: his F1 and F2).
///
/// 📐What each kind tells, a cell's width the whole of it:
/// - [CellKind.bubbles] how near the point is, squared: a dome about each;
/// - [CellKind.crystals] the same by the farther of its two sides, unsquared
///   — a pyramid about each, whose cells have straight sides;
/// - [CellKind.plates] a grey the point's cell has of its own, to its border;
/// - [CellKind.pillow] how much farther the next one is, F2 − F1;
/// - [CellKind.tubular] how near the border is — half of what the squares of
///   the two are apart, over what the points are —, a tube a quarter of a
///   cell to either side, as wide all along.
///
/// In time each point goes from one place to the next, eased from it to that
/// as Perlin's noise is, four of them a turn ([GradientNoise]): a cell each at
/// a time of its own, for all at rest at once would show.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `cells.wgsl`: the engine
/// runs it over a picture and this over the eyedropper's one pixel, from the
/// same words, and the two give the same number.
library;

import 'dart:math' as math;

import 'double_hexcone.dart' show partOf;
import 'drawn_numbers.dart';
import 'gradient_noise.dart';
import 'grey_tone.dart';
import 'plane_map.dart';
import 'whole_root.dart';

/// What the cells show.
enum CellKind { bubbles, crystals, plates, pillow, tubular }

final class CellNoise {
  /// Cells of [kind], [size] pixels wide, the corner of one at [offset],
  /// whose points lie as far apart as [disperse] of a cell — none, each in
  /// the middle of its own —, drawn by [seed], as far on in time as [time]
  /// is.
  factory CellNoise(
    CellKind kind,
    GradientNoise time, {
    required (double, double) offset,
    required double size,
    required double disperse,
    required int seed,
    required GreyTone tone,
  }) {
    final each = 1 / size;
    return CellNoise._(
      kind,
      time,
      tone,
      NoiseLattice.of(
        PlaneMap([
          ...[each, 0, -offset.$1 * each],
          ...[0, each, -offset.$2 * each],
          ...[0, 0, 1],
        ]),
        seed: seed,
      ),
      spread: (disperse * _whole).round(),
      reach: disperse <= .2
          ? 1
          : disperse <= 1
          ? 2
          : 3,
      pixels: (size * 16).round(),
    );
  }

  const CellNoise._(
    this._kind,
    this._time,
    this._tone,
    this._lattice, {
    required int spread,
    required int reach,
    required int pixels,
  }) : _spread = spread,
       _reach = reach,
       _pixels = pixels;

  static const int _word = 0xFFFFFFFF;
  static const int _whole = 1 << 16;

  /// How far things lie is told in these of a cell, and how many of them a
  /// tube goes to either side.
  static const int _part = 8192;
  static const int _tube = 2048;

  final CellKind _kind;
  final GradientNoise _time;
  final GreyTone _tone;
  final NoiseLattice _lattice;

  /// How far apart a point's places lie, how many cells off one is looked for
  /// — no nearest one lies farther, nor one there is a border to —, and how
  /// many pixels a cell is wide, sixteen to one.
  final int _spread;
  final int _reach;
  final int _pixels;

  /// It as its kernel reads it: laid by the engine's [blend], as much of it
  /// as [share] of 65535.
  List<int> words({required int blend, required int share}) => [
    ..._time.words,
    _kind.index,
    _spread,
    _reach,
    ..._tone.words,
    _pixels,
    blend,
    share,
    ..._lattice.words,
  ];

  /// The grey of the pixel ([x], [y]), of 65535.
  int greyAt(int x, int y) => _tone.greyOf(_brightAt(x, y) - 32768);

  /// How bright they are there, 65536 to all there is.
  int _brightAt(int x, int y) {
    final (across, down) = _lattice.placeOf(x, y);
    final place = (
      node: (across >> 32 & _word, down >> 32 & _word),
      part: (across >> 16 & 0xFFFF, down >> 16 & 0xFFFF),
    );
    var near = (far: _word, way: (0, 0), node: (0, 0));
    var next = near;
    for (final off in _cellsRound) {
      final way = _wayTo(place, off);
      final one = (far: _farOf(way), way: way, node: _nodeOf(place, off));
      if (one.far < near.far) {
        (near, next) = (one, near);
      } else if (one.far < next.far) {
        next = one;
      }
    }
    return switch (_kind) {
      CellKind.bubbles => _whole - math.min(near.far >> 10, _whole),
      CellKind.crystals =>
        _whole - math.min(nearestRootOf(near.far), _part) * 8,
      CellKind.plates => _plateOf(near, next),
      CellKind.pillow =>
        math.min(nearestRootOf(next.far) - nearestRootOf(near.far), _part) * 8,
      CellKind.tubular => switch (_nearestBorder(place, near)) {
        final border => _whole - (border * border >> 6),
      },
    };
  }

  /// The cells a point is looked for in, by how far off they lie.
  Iterable<(int, int)> get _cellsRound sync* {
    for (var down = -_reach; down <= _reach; down += 1) {
      for (var across = -_reach; across <= _reach; across += 1) {
        yield (across, down);
      }
    }
  }

  static (int, int) _nodeOf(_Place place, (int, int) off) => (
    place.node.$1 + off.$1 & _word,
    place.node.$2 + off.$2 & _word,
  );

  /// How far from [place] the point of the cell [off] it lies.
  (int, int) _wayTo(_Place place, (int, int) off) {
    final (x, y) = _pointOf(_nodeOf(place, off));
    int way(int off, int part, int point) =>
        off * _whole + 32768 - part + point + 4 >> 3;
    return (way(off.$1, place.part.$1, x), way(off.$2, place.part.$2, y));
  }

  /// Where the point of the cell [node] lies from its middle, 65536 to a
  /// cell: in a time of that cell's own, by the plane's golden ratio (Roberts,
  /// "The Unreasonable Effectiveness of Quasirandom Sequences", 2018).
  (int, int) _pointOf((int, int) node) {
    final (x, y) = node;
    final moment = _time.words.first + (x * 49471 + y * 37345 & 0xFFFF) & _word;
    final now = _time.comeRound(moment >> 16);
    final here = drawnNumbers(x, y, now);
    final next = drawnNumbers(x, y, _time.comeRound(now + 1));
    final way = GradientNoise.faded(moment & 0xFFFF);
    int between(int here, int next) {
      final (from, to) = ((here >> 16) - 32768, (next >> 16) - 32768);
      return partOf(from + partOf(to - from, way), _spread);
    }

    return (between(here.$1, next.$1), between(here.$2, next.$2));
  }

  static int _squareOf((int, int) way) => way.$1 * way.$1 + way.$2 * way.$2;

  /// How far off, squared, as its kind has it.
  int _farOf((int, int) way) {
    if (_kind != CellKind.crystals) {
      return _squareOf(way);
    }
    final side = math.max(way.$1.abs(), way.$2.abs());
    return side * side;
  }

  /// How far the border between the nearest point and another lies.
  static int _borderOf(_Near near, (int, int) way, int far) {
    final apart = nearestRootOf(
      _squareOf((way.$1 - near.way.$1, way.$2 - near.way.$2)),
    );
    return (far - near.far) ~/ math.max(2 * apart, 1);
  }

  /// How far the nearest border lies, a tube's width at the most.
  int _nearestBorder(_Place place, _Near near) {
    // None farther has its border so near: that lies as far as half of what
    // the one is farther, at the least.
    final past = nearestRootOf(near.far) + 2 * _tube + 1;
    var least = _tube;
    for (final off in _cellsRound) {
      final way = _wayTo(place, off);
      final far = _squareOf(way);
      if (way != near.way && far < past * past) {
        least = math.min(least, _borderOf(near, way, far));
      }
    }
    return least;
  }

  /// The nearest one's grey, and where its border goes through the pixel as
  /// much of the next one's as lies past it there.
  int _plateOf(_Near near, _Near next) {
    int own((int, int) node) => drawnNumbers(node.$1, node.$2, _word).$3 >> 16;
    final border = math.min(_borderOf(near, next.way, next.far), _part);
    final share = math.min(32768 + (border * _pixels >> 1), _whole);
    final beyond = own(next.node);
    return beyond + partOf(own(near.node) - beyond, share);
  }
}

/// Where a pixel lies: its cell, and how far past that one's corner, 65536 to
/// a cell.
typedef _Place = ({(int, int) node, (int, int) part});

/// A point found: how far off, squared, which way, and its cell.
typedef _Near = ({int far, (int, int) way, (int, int) node});
