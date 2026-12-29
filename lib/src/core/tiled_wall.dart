/// THE PICTURE LAID OVER AND OVER, SMALLER — fx Motion Tile —, as the numbers
/// the engine's kernel takes (rust/src/kernels/effects/blur/tiled.wgsl): the
/// wall as it lies in the picture's own pixels, a pixel covering so many.
///
/// A tile is as wide as its share of the paper, to no whole pixel, and a
/// pixel is the mean of what it covers of the wall — a box filter, as
/// Heckbert's "Fundamentals of Texture Mapping" (1989) has a picture made
/// smaller.
///
/// A phase pushes every other column, or every other row, and leaves the ones
/// between where they lie — so half a tile lays them as bricks are laid, and
/// at any other phase a wall stands level as a whole. 🗣️How an effect behaves
/// may go by what After Effects and other such tools do: 「그런건 동작적인건
/// ae나 다른 프로툴 참고정도로 해서」 (유저 12-28, card effects-made-our-own-
/// way-Q2); 관제 has it so for this one, the same day.
///
/// ↩️Till 2026-12-26 it said here: 「🔬Read off After Effects 2027 (검증
/// 2026-12-24, on what-moves-the-pixels-joins-the-fx-list): each of ten walls
/// where that lays it, a tile as wide as its share of the paper, to no whole
/// pixel, and a pixel the mean of what it covers of the wall.」 And for some
/// hours of the 28th each column was pushed past the one before it, on the
/// word that every such spot be set up anew (-Q1 of that card); no version
/// went out with it.
library;

import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'place_law.dart';
import 'point_bounds.dart';

final class TiledWall implements PlaceLaw {
  /// The wall one of whose tiles stands with its middle at [centre], each
  /// [tile] of [paper] wide and high, 1 at as much: [laid] of the paper's
  /// own width and height of it, from the paper's middle — every other tile
  /// [mirrored], and every other column pushed down, or [rows] of them to
  /// the right, by [phase] degrees of a tile, 360 at a whole one.
  factory TiledWall(
    Rect paper,
    (double, double) centre, {
    required (double, double) tile,
    required (double, double) laid,
    required bool mirrored,
    required double phase,
    required bool rows,
  }) {
    final (wide, high) = (paper.width, paper.height);
    return TiledWall._(
      paper,
      across: _Side.of(wide, centre.$1, tile.$1),
      down: _Side.of(high, centre.$2, tile.$2),
      pushed: _within(phase / 360 * (rows ? wide : high), rows ? wide : high),
      lays: Rect.fromCenter(
        center: paper.center,
        width: wide * laid.$1,
        height: high * laid.$2,
      ).intersect(widestPasteboardOf(paper)),
      how: (mirrored ? _mirrors : 0) | (rows ? _rows : 0),
    );
  }

  TiledWall._(
    this.paper, {
    required _Side across,
    required _Side down,
    required double pushed,
    required this.lays,
    required int how,
  }) : words = [
         ...sidesOf(paper),
         how,
         ...wordPairOf(_held(across.covers)),
         ...wordPairOf(_held(down.covers)),
         ...wordPairOf(_held(across.begins)),
         ...wordPairOf(_held(down.begins)),
         ...wordPairOf(_held(pushed)),
         for (final side in [lays.left, lays.top, lays.right, lays.bottom])
           (side * _parts).round(),
       ];

  /// How the kernel goes, its bits, and what it counts a pixel as: one of
  /// the wall, and one of what is laid of it.
  static const int _mirrors = 1;
  static const int _rows = 2;
  static const int _pixel = 1 << 24;
  static const int _parts = 1024;

  static int _held(double pixels) => (pixels * _pixel).round();

  /// [way] along a wall of tiles of [size], every other one of its own kind:
  /// the same by two of them.
  static double _within(double way, double size) =>
      way - 2 * size * (way / (2 * size)).roundToDouble();

  /// The paper, on whole pixels.
  final Rect paper;

  /// What is laid of the wall.
  final Rect lays;

  @override
  PlaceLawKind get kind => PlaceLawKind.tiled;

  @override
  final List<int> words;

  /// A pixel of the paper shows in every tile.
  @override
  Rect past(Rect drawn) =>
      drawn.overlaps(paper) ? boxRound(drawn, lays) : drawn;

  /// And one of the wall is of any of the paper's.
  @override
  Rect takes(Rect shows) =>
      shows.overlaps(lays) ? boxRound(shows, paper) : shows;
}

/// One side of a wall: how many of the picture's pixels one [covers], and
/// where on the wall the canvas' first [begins], from the tile whose middle
/// was put.
final class _Side {
  const _Side._(this.covers, this.begins);

  /// Of a tile [share] of [size] pixels, its middle at [middle] — a pixel at
  /// the least, which is then the mean of all of it.
  factory _Side.of(double size, double middle, double share) {
    final tile = math.max(size * share, 1.0);
    final covers = size / tile;
    return _Side._(
      covers,
      TiledWall._within((tile / 2 - middle) * covers, size),
    );
  }

  final double covers;
  final double begins;
}
