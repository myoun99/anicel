import 'package:flutter_test/flutter_test.dart';
import '../helpers/json_round_trip.dart';
import 'package:anicel/src/models/tile_coord.dart';

void main() {
  group('TileCoord', () {


    test('negative coords are allowed (pasteboard tiles)', () {
      final coord = TileCoord(x: -3, y: -1);
      expect(coord.x, -3);
      expect(coord.y, -1);
      expectJsonRoundTrip(coord, TileCoord.fromJson);
    });

    test('copyWith updates x', () {
      final coord = TileCoord(x: 1, y: 2);
      expect(coord.copyWith(x: 3).x, 3);
      expect(coord.x, 1);
    });

    test('copyWith updates y', () {
      final coord = TileCoord(x: 1, y: 2);
      expect(coord.copyWith(y: 4).y, 4);
      expect(coord.y, 2);
    });

    test('equality includes x and y', () {
      final coord = TileCoord(x: 1, y: 2);
      expect(coord, TileCoord(x: 1, y: 2));
      expect(coord.copyWith(x: 9), isNot(coord));
      expect(coord.copyWith(y: 9), isNot(coord));
    });

    test('toJson/fromJson round-trips', () {
      final coord = TileCoord(x: 3, y: 4);
      expect(TileCoord.fromJson(coord.toJson()), coord);
    });

    test('compareRowMajor orders by row, then by column — the order the '
        'commit tail puts tiles in', () {
      final shuffled = [
        TileCoord(x: 1, y: 1),
        TileCoord(x: 2, y: 0),
        TileCoord(x: -1, y: 1),
        TileCoord(x: 0, y: -1),
        TileCoord(x: 0, y: 0),
      ]..sort(TileCoord.compareRowMajor);
      expect(shuffled, [
        TileCoord(x: 0, y: -1),
        TileCoord(x: 0, y: 0),
        TileCoord(x: 2, y: 0),
        TileCoord(x: -1, y: 1),
        TileCoord(x: 1, y: 1),
      ]);
    });

    test('fromPixel maps pixel coordinate to tile coordinate', () {
      expect(
        TileCoord.fromPixel(pixelX: 0, pixelY: 0, tileSize: 256),
        TileCoord(x: 0, y: 0),
      );
      expect(
        TileCoord.fromPixel(pixelX: 255, pixelY: 255, tileSize: 256),
        TileCoord(x: 0, y: 0),
      );
      expect(
        TileCoord.fromPixel(pixelX: 511, pixelY: 10, tileSize: 256),
        TileCoord(x: 1, y: 0),
      );
    });

    test('fromPixel handles boundary exactly at tile size', () {
      expect(
        TileCoord.fromPixel(pixelX: 256, pixelY: 256, tileSize: 256),
        TileCoord(x: 1, y: 1),
      );
    });

    test('fromPixel floor-divides negative pixels (pasteboard space)', () {
      expect(
        TileCoord.fromPixel(pixelX: -1, pixelY: -1, tileSize: 256),
        TileCoord(x: -1, y: -1),
      );
      expect(
        TileCoord.fromPixel(pixelX: -256, pixelY: -257, tileSize: 256),
        TileCoord(x: -1, y: -2),
      );
    });
    test(
      'fromPixel rejects zero tileSize',
      () => expect(
        () => TileCoord.fromPixel(pixelX: 0, pixelY: 0, tileSize: 0),
        throwsArgumentError,
      ),
    );
    test(
      'fromPixel rejects negative tileSize',
      () => expect(
        () => TileCoord.fromPixel(pixelX: 0, pixelY: 0, tileSize: -1),
        throwsArgumentError,
      ),
    );
  });

  // The ONE tile-range law (round 8 of the audit): every walk over "the
  // tiles a rect touches" reads its box from here, so the floorDiv that
  // keeps pasteboard tiles right cannot be lost by one of them.
  group('tileAxisSpan', () {
    test('floor-divides a NEGATIVE (pasteboard) start, never truncates', () {
      // A span straddling the canvas origin: pixel -1 is tile -1, not 0.
      expect(
        tileAxisSpan(start: -1, endExclusive: 1, tileSize: 256),
        (first: -1, last: 0),
      );
    });

    test('the exclusive end on a tile boundary does NOT reach the next '
        'tile', () {
      expect(
        tileAxisSpan(start: 0, endExclusive: 256, tileSize: 256),
        (first: 0, last: 0),
      );
      expect(
        tileAxisSpan(start: 0, endExclusive: 257, tileSize: 256),
        (first: 0, last: 1),
      );
    });

    test('a one-pixel span deep in a tile is that tile alone', () {
      expect(
        tileAxisSpan(start: 700, endExclusive: 701, tileSize: 256),
        (first: 2, last: 2),
      );
    });
  });

  group('tileRangeCovering', () {
    test('is tileAxisSpan over the floor/ceil lattice of the double rect', () {
      // A right/bottom edge of 256.2 covers pixel 256 and spills into the
      // next tile (ceil); a floored edge would stop at tile 0. -0.5 floors
      // to pixel -1, the tile at -1.
      expect(
        tileRangeCovering(
          left: 0.5,
          top: -0.5,
          right: 256.2,
          bottom: 256.2,
          tileSize: 256,
        ),
        (firstX: 0, lastX: 1, firstY: -1, lastY: 1),
      );
      // An edge exactly ON the boundary reaches no further: 256.0 is
      // pixels 0..255, one tile.
      expect(
        tileRangeCovering(
          left: 0,
          top: 0,
          right: 256.0,
          bottom: 256.0,
          tileSize: 256,
        ),
        (firstX: 0, lastX: 0, firstY: 0, lastY: 0),
      );
    });
  });

  group('tileCoordsIn', () {
    test('walks the box ROW-MAJOR: tile row outer, column inner', () {
      expect(
        tileCoordsIn((firstX: -1, lastX: 0, firstY: 2, lastY: 3)),
        [
          TileCoord(x: -1, y: 2),
          TileCoord(x: 0, y: 2),
          TileCoord(x: -1, y: 3),
          TileCoord(x: 0, y: 3),
        ],
      );
    });

    test('a single-tile box is one coordinate', () {
      expect(
        tileCoordsIn((firstX: 4, lastX: 4, firstY: 4, lastY: 4)),
        [TileCoord(x: 4, y: 4)],
      );
    });
  });

  group('tileRangeOf', () {
    test("is the box of the tiles, the pasteboard's too, whichever comes "
        'first', () {
      final tiles = [
        TileCoord(x: 2, y: -3),
        TileCoord(x: -1, y: 0),
        TileCoord(x: 0, y: 5),
      ];
      for (var first = 0; first < tiles.length; first += 1) {
        expect(
          tileRangeOf([...tiles.skip(first), ...tiles.take(first)]),
          (firstX: -1, lastX: 2, firstY: -3, lastY: 5),
        );
      }
    });

    test('of no tile is none', () {
      expect(tileRangeOf(const []), isNull);
    });
  });

  group('tileRangeApart', () {
    final (a, b, c) = (Object(), Object(), Object());

    test('of the very same tiles is none', () {
      expect(
        tileRangeApart(
          {TileCoord(x: 0, y: 0): a},
          {TileCoord(x: 0, y: 0): a},
        ),
        isNull,
      );
    });

    test('spans each tile held as another object, or by one alone', () {
      expect(
        tileRangeApart(
          {TileCoord(x: 0, y: 0): a, TileCoord(x: 1, y: 0): b},
          {
            TileCoord(x: 0, y: 0): a,
            TileCoord(x: 1, y: 0): c,
            TileCoord(x: -2, y: 3): a,
          },
        ),
        (firstX: -2, lastX: 1, firstY: 0, lastY: 3),
      );
      expect(
        tileRangeApart(
          {TileCoord(x: 0, y: 0): a, TileCoord(x: 4, y: -1): b},
          {TileCoord(x: 0, y: 0): a},
        ),
        (firstX: 4, lastX: 4, firstY: -1, lastY: -1),
        reason: 'one the second lets go of',
      );
    });
  });
}
