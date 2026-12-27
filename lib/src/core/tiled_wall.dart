/// THE PICTURE LAID OVER AND OVER, SMALLER — fx Motion Tile —, as the numbers
/// the engine's kernel takes (rust/src/kernels/effects/blur/tiled.wgsl): the
/// wall as it lies in the picture's own pixels, a pixel covering so many.
///
/// A tile is as wide as its share of the paper, to no whole pixel, and a
/// pixel is the mean of what it covers of the wall — a box filter, as
/// Heckbert's "Fundamentals of Texture Mapping" (1989) has a picture made
/// smaller.
///
/// A phase is what lies between one and the next, as it is between two waves:
/// each column of tiles is pushed that much past the one before it, or each
/// row. So a wall runs in even steps; and half a tile, which twice over is a
/// whole one, lays it as bricks are laid.
///
/// ↩️Till 2026-12-28 a phase pushed every other column and left the ones
/// between where they lay. Of the wall this said: 「🔬Read off After Effects
/// 2027 (검증 2026-12-24, on what-moves-the-pixels-joins-the-fx-list): each of
/// ten walls where that lays it, a tile as wide as its share of the paper, to
/// no whole pixel, and a pixel the mean of what it covers of the wall.」 — and
/// since 2026-12-26: 「⚠️The source has the mean alone; how a phase pushes a
/// row or a column is by the lanes' names」. 🗣️유저 12-28 (card
/// effects-made-our-own-way-Q1): 「공개 전까지 새로 세우고」. A wall of no phase
/// is as it was: tiles side by side, each pixel the mean of what it covers,
/// are what one is.
library;

import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'place_law.dart';
import 'point_bounds.dart';

final class TiledWall implements PlaceLaw {
  /// The wall one of whose tiles stands with its middle at [centre], each
  /// [tile] of [paper] wide and high, 1 at as much: [laid] of the paper's
  /// own width and height of it, from the paper's middle — every other tile
  /// [mirrored], and each column pushed down past the one before it, or
  /// [rows] of them to the right, by [phase] degrees of a tile, 360 at a
  /// whole one.
  factory TiledWall(
    Rect paper,
    (double, double) centre, {
    required (double, double) tile,
    required (double, double) laid,
    required bool mirrored,
    required double phase,
    required bool rows,
  }) {
    final across = _Side.of(paper.width, centre.$1, tile.$1);
    final down = _Side.of(paper.height, centre.$2, tile.$2);
    final (counted, along) = rows ? (down, across) : (across, down);
    final pushed = _within(phase / 360 * along.size, along.size);
    // Told within two tiles of its first, a side has left out as many pushes
    // as tiles: the other begins that much further on.
    final near = counted.within;
    final gone = (counted.begins - near.begins) / counted.size;
    final other = along.back(pushed * gone).within;
    return TiledWall._(
      paper,
      across: rows ? other : near,
      down: rows ? near : other,
      pushed: pushed,
      lays: Rect.fromCenter(
        center: paper.center,
        width: paper.width * laid.$1,
        height: paper.height * laid.$2,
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
  /// the same by two of them, however many times over it is gone.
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

/// One side of a wall: how many pixels of the picture's a tile's [size] is
/// and one [covers], and where on the wall the canvas' first [begins], from
/// the tile whose middle was put.
final class _Side {
  const _Side._(this.size, this.covers, this.begins);

  /// Of a tile [share] of [size] pixels, its middle at [middle] — a pixel at
  /// the least, which is then the mean of all of it.
  factory _Side.of(double size, double middle, double share) {
    final tile = math.max(size * share, 1.0);
    final covers = size / tile;
    return _Side._(size, covers, (tile / 2 - middle) * covers);
  }

  final double size;
  final double covers;
  final double begins;

  _Side back(double way) => _Side._(size, covers, begins - way);

  _Side get within => _Side._(size, covers, TiledWall._within(begins, size));
}
