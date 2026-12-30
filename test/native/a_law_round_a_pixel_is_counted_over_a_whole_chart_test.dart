import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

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
const _whole = Rect.fromLTRB(0, 0, _side + 0.0, _side + 0.0);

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

  /// Holds [effect] over the chart, on [paper], to [counted], what it is to
  /// make of each pixel: straight, of 255.
  Future<void> isAsCounted(
    ResolvedLayerEffect effect,
    _Plane counted, {
    Rect paper = _whole,
  }) async {
    final laid = await aRowLaidOnTheEngine(
      composite,
      letters,
      aPictureOfFourTiles(everyKindOfPixel),
      [effect],
      paper: paper,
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

  // Of OKLab's three and the alpha at once, the way they change most (Di
  // Zenzo), by Scharr's weights; four times as dark as the two sides are
  // unlike.
  test('a line is as dark as what lies on its two sides is unlike', () async {
    final asSeen = _kept((x, y) {
      final [r, g, b, a] = _heldAtItsEdge(straight)(x, y);
      return [for (final part in _oklabOf(r, g, b)) part * a / 255, a / 255];
    });
    for (final (inverted, blend) in [(false, 0.0), (true, 0.0), (false, 25.0)]) {
      await isAsCounted(
          fx(EffectKind.findEdges, {
            'invertEdges': inverted ? 1 : 0,
            'edgesBlend': blend,
          }), (x, y) {
        final own = straight(x, y);
        if (own[3] == 0) {
          return own;
        }
        var (across, down, both) = (0.0, 0.0, 0.0);
        for (var c = 0; c < 4; c += 1) {
          double at(int dx, int dy) => asSeen(x + dx, y + dy)[c];
          double weighed(double one, double two, double three) =>
              (3 * one + 10 * two + 3 * three) / 16;
          final right = weighed(
            at(1, -1) - at(-1, -1),
            at(1, 0) - at(-1, 0),
            at(1, 1) - at(-1, 1),
          );
          final under = weighed(
            at(-1, 1) - at(-1, -1),
            at(0, 1) - at(0, -1),
            at(1, 1) - at(1, -1),
          );
          across += right * right;
          down += under * under;
          both += right * under;
        }
        final apart = across - down;
        final most =
            (across + down + math.sqrt(apart * apart + 4 * both * both)) / 2;
        final line = math.min(4 * math.sqrt(most), 1) * 255;
        final shown = inverted ? line : 255 - line;
        return [
          for (var c = 0; c < 3; c += 1)
            own[c] * blend / 100 + shown * (1 - blend / 100),
          own[3],
        ];
      });
    }
  });

  // Lambert's cosine law over a surface that stands as high as the picture
  // is opaque, and as high again as it is bright, softened by a Gaussian as
  // far as Relief: a hard edge is forty-five degrees at a Contrast of 100,
  // and the light thirty degrees high. What lies past the paper is lit as it
  // lies, and what is on it as if the paper's edge went on.
  test('an emboss is a grey, or the pixel, lit as a surface that stands as '
      'high as the picture is opaque and bright', () async {
    for (final (kind, direction, relief, contrast, paper) in const [
      (EffectKind.emboss, 45.0, 1.0, 100.0, _whole),
      (EffectKind.emboss, 0.0, 3.0, 200.0, _whole),
      (EffectKind.colorEmboss, 200.0, 2.5, 60.0, _whole),
      // No slope is shorter than a pixel, but as much less steep.
      (EffectKind.emboss, 300.0, 0.4, 100.0, _whole),
      (EffectKind.emboss, 300.0, 5.0, 0.0, _whole),
      (EffectKind.emboss, 60.0, 4.0, 100.0, Rect.fromLTRB(40, 60, 180, 201)),
    ]) {
      final far = math.max(relief, 1.0);
      final reach = far.ceil();
      final shares = [
        for (var by = -reach; by <= reach; by += 1)
          (by, math.exp(-by * by * 9 / (2 * far * far))),
      ];
      final all = shares.fold(0.0, (sum, share) => sum + share.$2);
      List<(int, double)> round(int at) => [
        for (final (by, share) in shares) (at + by, share / all),
      ];
      _Plane softened(_Plane picture) {
        final height = _kept((x, y) {
          final [r, g, b, a] = picture(x, y);
          return [(a + 0.2126 * r + 0.7152 * g + 0.0722 * b) / 510, 0, 0, 0];
        });
        final along = _kept((x, y) => _mean(height, round(x), [(y, 1)]));
        return _kept((x, y) => _mean(along, [(x, 1)], round(y)));
      }

      final onIt = softened(_heldAtItsEdge(premultiplied, paper));
      final offIt = softened(premultiplied);
      final edge = (shares[reach].$2 + shares[reach + 1].$2) / all / 2;
      final steep = contrast / 100 * math.min(relief, 1) / edge;
      final way = direction * math.pi / 180;
      await isAsCounted(
          fx(kind, {
            'embossDirection': direction,
            'relief': relief,
            'embossContrast': contrast,
          }), (x, y) {
        final own = straight(x, y);
        final soft = paper.contains(Offset(x + 0.0, y + 0.0)) ? onIt : offIt;
        final right = (soft(x + 1, y)[0] - soft(x - 1, y)[0]) * steep;
        final under = (soft(x, y + 1)[0] - soft(x, y - 1)[0]) * steep;
        final along = under * math.cos(way) - right * math.sin(way);
        final faces =
            (0.5 + along * math.sqrt(3) / 2) /
            math.sqrt(1 + right * right + under * under);
        return [
          for (var c = 0; c < 3; c += 1)
            ((kind == EffectKind.emboss ? 127.5 : own[c]) *
                    2 * math.max(faces, 0))
                .clamp(0, 255),
          own[3],
        ];
      }, paper: paper);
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

/// [plane] with [paper]'s edge, the chart's, for all that lies past it.
_Plane _heldAtItsEdge(_Plane plane, [Rect paper = _whole]) => (x, y) => plane(
  x.clamp(paper.left.toInt(), paper.right.toInt() - 1),
  y.clamp(paper.top.toInt(), paper.bottom.toInt() - 1),
);

/// Where a colour of 255 lies in OKLab: how light, how red, how yellow
/// (Ottosson, 2020).
List<double> _oklabOf(double red, double green, double blue) {
  double light(double of) => of / 255 <= 0.04045
      ? of / 255 / 12.92
      : math.pow((of / 255 + 0.055) / 1.055, 2.4).toDouble();
  final (r, g, b) = (light(red), light(green), light(blue));
  double cone(double ofRed, double ofGreen, double ofBlue) =>
      math.pow(ofRed * r + ofGreen * g + ofBlue * b, 1 / 3).toDouble();
  final long = cone(0.4122214708, 0.5363325363, 0.0514459929);
  final middle = cone(0.2119034982, 0.6806995451, 0.1073969566);
  final short = cone(0.0883024619, 0.2817188376, 0.6299787005);
  return [
    0.2104542553 * long + 0.7936177850 * middle - 0.0040720468 * short,
    1.9779984951 * long - 2.4285922050 * middle + 0.4505937099 * short,
    0.0259040371 * long + 0.7827717662 * middle - 0.8086757660 * short,
  ];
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
