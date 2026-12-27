import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_chart_of_every_kind_of_pixel.dart';
import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

const _side = fourTilesSide;

/// Four numbers a pixel of a plane that goes on without end, of 255.
typedef _Plane = List<double> Function(int x, int y);

/// The effects that make a pixel of the ones round it, laid by the engine
/// over a chart and counted pixel by pixel in doubles from the formula each
/// one's kernel names: a whole picture, so that a pixel read from the wrong
/// side, or none past an edge, shows.
///
/// ↩️Each was held to some ten pixels of After Effects' own till 2026-12-26
/// (card effects-made-our-own-way).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  // What is clear holds no colour.
  final straight = _kept((x, y) {
    final isOnIt = x >= 0 && y >= 0 && x < _side && y < _side;
    final pixel = isOnIt ? everyKindOfPixel(x, y) : const [0, 0, 0, 0];
    return pixel[3] == 0
        ? const [0, 0, 0, 0]
        : [for (final at in pixel) at + 0.0];
  });
  final premultiplied = _kept((x, y) {
    final [r, g, b, a] = straight(x, y);
    return [r * a / 255, g * a / 255, b * a / 255, a];
  });

  /// Holds [effect] over the chart to [counted], what it is to make of each
  /// pixel: straight, of 255.
  Future<void> isAsCounted(ResolvedLayerEffect effect, _Plane counted) async {
    final laid = await aRowLaidOnTheEngine(
      composite,
      letters,
      aPictureOfFourTiles(everyKindOfPixel),
      [effect],
    );
    var changed = 0;
    for (var y = 0; y < _side; y += 1) {
      for (var x = 0; x < _side; x += 1) {
        final at = (y * _side + x) * 4;
        final want = counted(x, y);
        final was = straight(x, y);
        // As much as shows of a colour, which a faint pixel holds no finer
        // than its alpha.
        final within = laid[at + 3] == 255 ? 0.6 : 1.1;
        var off = (laid[at + 3] - want[3]).abs() / 0.6;
        for (var c = 0; c < 3; c += 1) {
          final shows = laid[at + c] * laid[at + 3] / 255;
          off = math.max(off, (shows - want[c] * want[3] / 255).abs() / within);
        }
        changed += [
          for (var c = 0; c < 4; c += 1) laid[at + c] == was[c],
        ].contains(false) ? 1 : 0;
        if (off > 1) {
          fail('at ($x, $y): ${laid.sublist(at, at + 4)}, not $want');
        }
      }
    }
    expect(changed, greaterThan(1000), reason: 'LIVENESS');
  }

  // The Laplacian off the picture, a colour's differences counted by how
  // much the one beside it covers.
  test('a sharpened pixel is carried on away from the four beside it',
      () async {
    for (final amount in [50.0, 230.0]) {
      await isAsCounted(fx(EffectKind.sharpen, {'sharpenAmount': amount}),
          (x, y) {
        final own = straight(x, y);
        final made = [...own];
        for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
          final beside = straight(x + dx, y + dy);
          for (var c = 0; c < 4; c += 1) {
            final covers = c == 3 ? 1 : beside[3] / 255;
            made[c] += amount / 100 * (own[c] - beside[c]) * covers;
          }
        }
        return [for (final channel in made) channel.clamp(0, 255)];
      });
    }
  });

  // The paper's edge stands in for what lies past it.
  final onThePaper = _heldAtItsEdge(premultiplied);

  test('an edge is as steep as Sobel\'s two say', () async {
    for (final (inverted, blend) in [(false, 0.0), (true, 0.0), (false, 25.0)]) {
      await isAsCounted(
          fx(EffectKind.findEdges, {
            'invertEdges': inverted ? 1 : 0,
            'edgesBlend': blend,
          }), (x, y) {
        final own = straight(x, y);
        final alpha = own[3];
        double steep(int c) {
          double at(int dx, int dy) => onThePaper(x + dx, y + dy)[c];
          final across = at(1, -1) + 2 * at(1, 0) + at(1, 1) -
              at(-1, -1) - 2 * at(-1, 0) - at(-1, 1);
          final down = at(-1, 1) + 2 * at(0, 1) + at(1, 1) -
              at(-1, -1) - 2 * at(0, -1) - at(1, -1);
          return math.min(alpha, math.sqrt(across * across + down * down));
        }

        if (alpha == 0) {
          return own;
        }
        return [
          for (var c = 0; c < 3; c += 1)
            own[c] * blend / 100 +
                (inverted ? steep(c) : alpha - steep(c)) *
                    255 / alpha * (1 - blend / 100),
          alpha,
        ];
      });
    }
  });

  test('an emboss is a grey, or the pixel, lit by how much the picture rises '
      'towards the light', () async {
    for (final (kind, direction, relief, contrast) in [
      (EffectKind.emboss, 45.0, 1.0, 100.0),
      (EffectKind.emboss, 0.0, 3.0, 200.0),
      (EffectKind.colorEmboss, 200.0, 2.5, 60.0),
    ]) {
      // A kernel is told how far by 1024ths of a pixel.
      final way = direction * math.pi / 180;
      final [across, down] = [
        for (final by in [math.sin(way), -math.cos(way)])
          (by * relief * 1024).round() / 1024,
      ];
      await isAsCounted(
          fx(kind, {
            'embossDirection': direction,
            'relief': relief,
            'embossContrast': contrast,
          }), (x, y) {
        final own = straight(x, y);
        final towards = _between(onThePaper, x + across, y + down);
        final away = _between(onThePaper, x - across, y - down);
        return [
          for (var c = 0; c < 3; c += 1)
            ((kind == EffectKind.emboss ? 127.5 : own[c]) +
                    (towards[c] - away[c]) * contrast / 100)
                .clamp(0, 255),
          own[3],
        ];
      });
    }
  });

  // A grey picture's erosion and dilation by a square, its opening and its
  // closing: each channel by itself, straight.
  test('Minimax is the least or the most of the square about a pixel, or one '
      'and then the other', () async {
    const channels = [
      [0, 1, 2], [0, 1, 2, 3], [0], [1], [2], [3], //
    ];
    for (final (operation, radius, channel, direction, holds) in [
      (0, 3.0, 0, 0, false),
      (1, 2.5, 0, 0, false),
      (2, 3.0, 0, 0, false),
      (3, 3.0, 0, 0, false),
      (1, 3.0, 1, 0, false),
      (3, 2.0, 1, 0, false),
      (1, 3.0, 3, 0, false),
      (1, 3.0, 5, 0, false),
      (1, 3.0, 0, 1, false),
      (1, 3.0, 0, 2, false),
      (0, 3.0, 1, 0, true),
    ]) {
      final reach = radius.round();
      final across = direction != 2 ? reach : 0;
      final down = direction != 1 ? reach : 0;
      _Plane square(_Plane of, {required bool most}) => _mostOf(
        _mostOf(of, (1, 0), across, most: most),
        (0, 1),
        down,
        most: most,
      );
      final first = square(
        holds ? _heldAtItsEdge(straight) : straight,
        most: operation.isOdd,
      );
      final made = operation < 2 ? first : square(first, most: operation == 2);
      await isAsCounted(
          fx(EffectKind.minimax, {
            'minimaxOperation': operation + 0.0,
            'minimaxRadius': radius,
            'minimaxChannel': channel + 0.0,
            'minimaxDirection': direction + 0.0,
            'dontShrinkEdges': holds ? 1 : 0,
          }), (x, y) {
        final (own, now) = (straight(x, y), made(x, y));
        return [
          for (var c = 0; c < 4; c += 1)
            if (channels[channel].contains(c)) now[c] else own[c],
        ];
      });
    }
  });

  // Each block the mean of its picture by area, or the pixel its middle
  // lies in, and each pixel of the blocks it lies in as much.
  test('a mosaic\'s block is one colour', () async {
    for (final (across, down, sharp) in [
      (10, 10, false),
      (10, 10, true),
      (7, 16, false),
      (7, 100, true),
    ]) {
      List<(int, double)> pixelsOf(int block, int many) => sharp
          ? [(((block + 0.5) * _side / many).floor(), 1)]
          : _under(block * _side / many, (block + 1) * _side / many);
      List<(int, double)> blocksOf(int pixel, int many) =>
          _under(pixel * many / _side, (pixel + 1) * many / _side);
      final blocks = _kept(
        (column, row) => _mean(
          premultiplied,
          pixelsOf(column, across),
          pixelsOf(row, down),
        ),
      );
      await isAsCounted(
          fx(EffectKind.mosaic, {
            'horizontalBlocks': across + 0.0,
            'verticalBlocks': down + 0.0,
            'sharpColors': sharp ? 1 : 0,
          }), (x, y) {
        final [r, g, b, a] = _mean(
          blocks,
          blocksOf(x, across),
          blocksOf(y, down),
        );
        return a == 0
            ? const [0, 0, 0, 0]
            : [r * 255 / a, g * 255 / a, b * 255 / a, a];
      });
    }
  });
}

/// [plane] with each pixel of it counted once.
_Plane _kept(_Plane plane) {
  final kept = <(int, int), List<double>>{};
  return (x, y) => kept.putIfAbsent((x, y), () => plane(x, y));
}

/// [plane] with the chart's edge for all that lies past it.
_Plane _heldAtItsEdge(_Plane plane) =>
    (x, y) => plane(x.clamp(0, _side - 1), y.clamp(0, _side - 1));

/// [plane] at (x, y), between the four pixels round it.
List<double> _between(_Plane plane, double x, double y) {
  final (column, row) = (x.floor(), y.floor());
  return _mean(
    plane,
    [(column, 1 - (x - column)), (column + 1, x - column)],
    [(row, 1 - (y - row)), (row + 1, y - row)],
  );
}

/// The [columns] and [rows] of [plane], each by its share.
List<double> _mean(
  _Plane plane,
  List<(int, double)> columns,
  List<(int, double)> rows,
) {
  final sum = [0.0, 0.0, 0.0, 0.0];
  for (final (row, high) in rows) {
    for (final (column, wide) in columns) {
      final pixel = plane(column, row);
      for (var c = 0; c < 4; c += 1) {
        sum[c] += pixel[c] * wide * high;
      }
    }
  }
  return sum;
}

/// The whole cells [from] … [end] lies over, each by its share of that.
List<(int, double)> _under(double from, double end) => [
  for (var at = from.floor(); at < end; at += 1)
    (at, (math.min(end, at + 1) - math.max(from, at)) / (end - from)),
];

/// The [most] of [plane], or the least, as far as [reach] either way along
/// ([dx], [dy]).
_Plane _mostOf(_Plane plane, (int, int) way, int reach, {required bool most}) =>
    _kept((x, y) {
      final made = [...plane(x, y)];
      for (var by = -reach; by <= reach; by += 1) {
        final beside = plane(x + by * way.$1, y + by * way.$2);
        for (var c = 0; c < 4; c += 1) {
          made[c] = most
              ? math.max(made[c], beside[c])
              : math.min(made[c], beside[c]);
        }
      }
      return made;
    });
