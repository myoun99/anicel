/// WHAT A WIPE HIDES OF ITS PAPER — fx Linear Wipe, Radial Wipe, Venetian
/// Blinds and Iris Wipe —, as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/wipe.wgsl): what lies past a line, in a sector,
/// in stripes or in a star.
///
/// 📐A pixel an edge crosses is hidden by how far past it its middle lies
/// alone, over a pixel (Gupta and Sproull, "Filtering edges for gray-scale
/// displays", 1981). ↩️What each hides was held to what After Effects 2027
/// left of a picture till 2026-12-26 (card effects-made-our-own-way), and
/// came to the same but at a slanted edge.
/// It said here: 「🔬Read off After Effects 2027 (검증 2026-12-23, on
/// what-moves-the-pixels-joins-the-fx-list): how opaque it left a picture,
/// pixel by pixel — within 1 of 255 at the rms but at a slanted edge, where
/// After Effects counts a pixel's corners.」 ⚠️What is a line, a sector, a
/// stripe and a star is by the lanes' names; that an edge is softened by how
/// far a pixel's middle lies past it is the source's.
///
/// 🚨[WipeShape.leftAt] RUNS THE SAME STEPS over the one pixel the
/// eyedropper reads, from the same words.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'turn_trig.dart';

/// Which way a sector opens from where it starts, in the order the effect's
/// menu lists them.
enum SectorWay { clockwise, counterclockwise, both }

final class WipeShape {
  WipeShape._(
    this._paper, {
    required int hides,
    required Offset place,
    required (double, double) first,
    (double, double) other = (0, 0),
    bool either = false,
    List<double> table = const [],
  }) : _hides = hides,
       _place = place,
       _first = first,
       _other = other,
       _either = either,
       _table = table;

  /// The whole of [paper].
  WipeShape._whole(Rect paper)
    : this._(
        paper,
        hides: _stripes,
        place: paper.center,
        first: (_once, 0),
        other: (_parts, _parts),
      );

  /// fx Linear Wipe: [share] of the way across [paper] a line has come, at
  /// [degrees] clockwise from straight up — from where it leaves all of it
  /// to where it leaves none.
  factory WipeShape.line(
    Rect paper, {
    required double share,
    required double degrees,
  }) {
    final turn = PlaneTurn(degrees);
    final (across, down) = (turn.sin, -turn.cos);
    final whole = paper.width * across.abs() + paper.height * down.abs();
    // What the line has passed is hidden, and it goes the way it is turned.
    return share >= 1
        ? WipeShape._whole(paper)
        : WipeShape._(
            paper,
            hides: _line,
            place: paper.center + Offset(across, down) * (share - 0.5) * whole,
            first: (-across * _once, -down * _once),
          );
  }

  /// fx Radial Wipe: [share] of a turn about [centre] from [degrees]
  /// clockwise from straight up, opening [way].
  factory WipeShape.sector(
    Rect paper, {
    required (double, double) centre,
    required double share,
    required double degrees,
    required SectorWay way,
  }) {
    if (share >= 1) {
      return WipeShape._whole(paper);
    }
    final start = switch (way) {
      SectorWay.clockwise => degrees,
      SectorWay.counterclockwise => degrees - 360 * share,
      SectorWay.both => degrees - 180 * share,
    };
    final (from, to) = (PlaneTurn(start), PlaneTurn(start + 360 * share));
    return WipeShape._(
      paper,
      hides: _sector,
      place: Offset(_near(centre.$1), _near(centre.$2)),
      first: (from.cos * _once, from.sin * _once),
      other: (-to.cos * _once, -to.sin * _once),
      either: share > 0.5,
    );
  }

  /// fx Venetian Blinds: [share] of every [width] pixels, one after another
  /// along [degrees] clockwise from straight right, from [paper]'s middle.
  factory WipeShape.stripes(
    Rect paper, {
    required double share,
    required double degrees,
    required double width,
  }) {
    final turn = PlaneTurn(degrees);
    final each = (width * _parts).roundToDouble();
    return WipeShape._(
      paper,
      hides: _stripes,
      place: paper.center,
      first: (turn.cos * _once, turn.sin * _once),
      other: (each, (each * math.min(share, 1)).roundToDouble()),
    );
  }

  /// fx Iris Wipe: a star of half as many corners as [points] about
  /// [centre], [outer] pixels out — the first straight up, [degrees]
  /// clockwise of it —, and [inner] pixels out between two of them: none
  /// where they are joined straight.
  factory WipeShape.star(
    Rect paper, {
    required (double, double) centre,
    required int points,
    required double outer,
    required double? inner,
    required double degrees,
  }) {
    final corners = points ~/ 2;
    final between = inner ?? outer * turnCos(180 / corners);
    // Where each half of a corner begins: a corner, and between two.
    final turns = [
      for (var at = 0; at < 2 * corners; at += 1)
        PlaneTurn(degrees + 180 * at / corners),
    ];
    Offset end(int at) =>
        Offset(turns[at].sin, -turns[at].cos) * (at.isEven ? outer : between);
    return WipeShape._(
      paper,
      hides: _star,
      place: Offset(_near(centre.$1), _near(centre.$2)),
      first: (0, 0),
      other: (corners.toDouble(), 0),
      table: [
        for (var at = 0; at < turns.length; at += 1)
          ..._half(turns[at], end(at), end((at + 1) % turns.length)),
      ],
    );
  }

  /// A half of a star's corner, as its table has it: the way it begins,
  /// [ray], which way lies past its edge — from [corner] to [next],
  /// clockwise — and how far that lies from the middle.
  static List<double> _half(PlaneTurn ray, Offset corner, Offset next) {
    final edge = next - corner;
    final past = Offset(edge.dy, -edge.dx) / edge.distance;
    return [
      ray.sin * _once,
      -ray.cos * _once,
      past.dx * _once,
      past.dy * _once,
      (corner.dx * past.dx + corner.dy * past.dy) * _parts,
    ];
  }

  /// The kernel's four.
  static const int _line = 0;
  static const int _sector = 1;
  static const int _stripes = 2;
  static const int _star = 3;

  /// A pixel, and a way once, as the words have them.
  static const double _parts = 1024;
  static const double _once = 65536;

  /// The table's length: sixteen corners' halves, five numbers each.
  static const int _tableWords = 160;

  /// A point as near as the kernel's sums hold: nothing of a paper shows
  /// which farther one it was.
  static double _near(double at) => at.clamp(-32768, 32768).toDouble();

  final Rect _paper;
  final int _hides;
  final Offset _place;
  final (double, double) _first;
  final (double, double) _other;
  final bool _either;
  final List<double> _table;

  /// It as its kernel reads it (the kernel's head has the layout): the
  /// picture as much as it leaves of it, or how much that is [alone].
  List<int> words({required bool alone}) =>
      alone ? (Int32List.fromList(_words)..[1] = 1) : _words;

  late final Int32List _words = Int32List.fromList([
    _hides,
    0,
    _paper.left.round(),
    _paper.top.round(),
    _paper.right.round(),
    _paper.bottom.round(),
    (_place.dx * _parts).round(),
    (_place.dy * _parts).round(),
    _first.$1.round(),
    _first.$2.round(),
    _other.$1.round(),
    _other.$2.round(),
    if (_either) 1 else 0,
    for (final told in _table) told.round(),
    ...List.filled(_tableWords - _table.length, 0),
  ]);

  /// Where the table begins in [_words].
  static const int _tableAt = 13;

  /// How much it leaves of the pixel at ([x], [y]), of 65535 — or of the
  /// square [wide] pixels a side about it, which is what stands for all of
  /// those where only every so many are asked.
  int leftAt(int x, int y, {int wide = 1}) {
    final [_, _, left, top, right, bottom, atX, atY, ...] = _words;
    final middle = (
      x.clamp(left, right - 1) * 1024 - atX + 512,
      y.clamp(top, bottom - 1) * 1024 - atY + 512,
    );
    final half = 512 * wide;
    switch (_hides) {
      case _line:
        return _all - _past(_along(middle, 8), half);
      case _sector:
        final (first, last) = (
          _past(_along(middle, 8), half),
          _past(_along(middle, 10), half),
        );
        return _either
            ? _both(_all - first, _all - last)
            : _all - _both(first, last);
      case _stripes:
        final along = _along(middle, 8);
        final hidden = _hiddenTo(along + half) - _hiddenTo(along - half);
        return _all - (hidden * _all + half) ~/ (2 * half);
      default:
        return _all - _past(_pastTheStar(middle), half);
    }
  }

  static const int _all = 65535;

  /// How far [place] lies along the way the words from the [at]th tell.
  int _along((int, int) place, int at) =>
      (place.$1 * _words[at] + place.$2 * _words[at + 1] + 32768) >> 16;

  /// How much of what reaches [half] either way lies past an edge its
  /// middle is [far] past.
  static int _past(int far, int half) =>
      ((far + half).clamp(0, 2 * half) * _all + half) ~/ (2 * half);

  static int _both(int a, int b) => (a * b + 32767) ~/ _all;

  /// How much the stripes hide from where one begins up to [along].
  int _hiddenTo(int along) {
    final (each, hidden) = (_words[10], _words[11]);
    final whole = (along / each).floor();
    return whole * hidden + math.min(along - whole * each, hidden);
  }

  /// How far inside the star's edge [place] lies.
  int _pastTheStar((int, int) place) {
    bool clockwise(int half) {
      final at = _tableAt + 5 * half;
      return _words[at] * place.$2 - _words[at + 1] * place.$1 >= 0;
    }

    final corners = _words[10];
    final first = clockwise(0) ? 0 : corners;
    var on = 0;
    while (on + 1 < corners && clockwise(first + on + 1)) {
      on += 1;
    }
    final half = _tableAt + 5 * (first + on);
    return _words[half + 4] - _along(place, half + 2);
  }
}
