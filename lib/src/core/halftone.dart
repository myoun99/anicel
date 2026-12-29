/// A HALFTONE — fx Halftone as one pixel's law: a screen of cells laid any way
/// over the plane, in each a dot of ink as large a share of it as the picture
/// is dark there.
///
/// 📐It is each pixel's own darkness that says whether the dot covers it, so
/// what is finer than a cell shows in the shape of its dot, as where a raster
/// image processor holds a spot function's height against the picture
/// (Ulichney, "Digital Halftoning", 1987) — and a pixel its edge goes through
/// is covered as far as that. A grey of half of 255 is half covered, as a
/// screentone's percent is told.
///
/// A dot of [HalftoneShape.dots] is round while it is small, a square on its
/// corner where it is half of its cell, and past that what is left between
/// four is round: two parabolas a side, which a cosine has been the usual
/// spot function for and which whole numbers do as well. How high each stands
/// over what so much ink covers is found for the cells' own size
/// ([_dotHeights]), so that as much of a grey is covered as it is dark at two
/// pixels to a cell as at fifty. 🔬By the shape's own heights a grey of 84%
/// was covered 76% at two pixels: an edge there is as wide as the dot.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `screened.wgsl`: the
/// engine runs it over a picture and this over the eyedropper's one pixel,
/// from the same words, and the two give the same number.
library;

import 'dart:math' as math;
import 'dart:typed_data' show Float64List;

import 'color_matrix.dart' show lumaOf;
import 'gradient_noise.dart' show NoiseLattice;
import 'pixel_law.dart' show WidePixel;
import 'plane_map.dart';
import 'turn_trig.dart';
import 'whole_root.dart';
import 'wide_blend.dart' show blendMul;

/// What covers a cell: a round dot, a square on its corner, or a line.
enum HalftoneShape { dots, diamonds, lines }

/// What the ink is: one for the picture's light, the picture's own colours for
/// it, or one a channel — cyan, magenta and yellow, each by a screen of its
/// own.
enum HalftoneInks { one, picture, each }

final class Halftone {
  /// A screen of [shape], its cells [size] pixels wide, turned [degrees]
  /// clockwise, the middle of one at [place]; of [inks], one [ink] by its
  /// colour, on [share] of 65535 of [ground] — both as the engine packs them.
  factory Halftone(
    HalftoneShape shape,
    HalftoneInks inks, {
    required (double, double) place,
    required double size,
    required double degrees,
    required int ink,
    required int ground,
    required int share,
  }) {
    NoiseLattice turned(double by) {
      final (sine, cosine) = (
        turnSin(degrees + by) / size,
        turnCos(degrees + by) / size,
      );
      return NoiseLattice.of(
        PlaneMap([
          ...[cosine, sine, .5],
          ...[-sine, cosine, .5],
          ...[0, 0, 1],
        ]).after(PlaneMap.move(-place.$1, -place.$2)),
        seed: 0,
      );
    }

    return Halftone._(
      shape,
      inks,
      (ink: ink, ground: ground, share: share),
      (size * 16).round(),
      // As a press turns them from black's, the strongest at 45: cyan 15,
      // magenta 75 and yellow 0.
      inks == HalftoneInks.each
          ? [turned(-30), turned(30), turned(-45)]
          : List.filled(3, turned(0)),
    );
  }

  const Halftone._(
    this._shape,
    this._inks,
    this._drawn,
    this._size,
    this._lattices,
  );

  static const int _all = 65535;
  static const int _half = 32768;

  final HalftoneShape _shape;
  final HalftoneInks _inks;
  final ({int ink, int ground, int share}) _drawn;

  /// How many pixels a cell is wide, sixteen to one.
  final int _size;

  /// Red's, green's and blue's: the first the one ink's.
  final List<NoiseLattice> _lattices;

  /// It as its kernel reads it.
  List<int> get words => [
    _shape.index,
    _inks.index,
    _drawn.ink,
    _drawn.ground,
    _drawn.share,
    _size,
    ..._heights,
    for (final lattice in _lattices) ...lattice.words,
  ];

  /// How high what so many 256ths of a cell's ink stand over lies, 131072 at
  /// the middle of one: a dot's, and nothing of the other two shapes, which
  /// lines make.
  List<int> get _heights => _shape == HalftoneShape.dots
      ? (_found.size == _size
                ? _found
                : _found = (size: _size, heights: _dotHeights(_size)))
            .heights
      : _noHeights;

  static final List<int> _noHeights = List.filled(257, 0);

  /// The heights of the last size asked for: a picture's every pixel, and
  /// frame after frame, asks for one's.
  static ({int size, List<int> heights}) _found = (size: 0, heights: const []);

  /// The heights that each 256th of the pixels over cells [size] sixteenths
  /// of one wide is covered by, in the mean of all the places a pixel may lie
  /// at in one.
  ///
  /// How much of a pixel at a place is covered goes evenly from all to none
  /// as the height does, about the dot's own there ([_takenByDot]): so the
  /// mean's slope bends at each of a place's two ends, and summed twice it is
  /// there at every height at once.
  static List<int> _dotHeights(int size) {
    const across = 128;
    const steps = 1024;
    // What no pixel of a cell stands over, nor under.
    final most = 2 + 1024 / (size * size);
    final least = 2 - most;
    final step = (most - least) / steps;
    final bends = Float64List(steps + 3);
    void bend(double height, double by) {
      final at = (height - least) / step;
      final before = at.floor();
      bends[before + 1] += by * (before + 1 - at);
      bends[before + 2] += by * (at - before);
    }

    double off(int place) => (place + .5) / (2 * across);
    double high(double off) =>
        off <= .25 ? 1 - 8 * off * off : 8 * (.5 - off) * (.5 - off);
    // What is so far across is so far down of another.
    for (var x = 0; x < across; x += 1) {
      for (var y = 0; y <= x; y += 1) {
        final (aside, under) = (
          math.min(off(x), .5 - off(x)),
          math.min(off(y), .5 - off(y)),
        );
        final falls = math.max(
          16 * math.sqrt(aside * aside + under * under),
          128 / size,
        );
        final half = falls * 8 / size;
        final own = high(off(x)) + high(off(y));
        final weight = (x == y ? 1 : 2) / (2 * half);
        bend(own - half, weight);
        bend(own + half, -weight);
      }
    }
    // From the top down: how much is covered there, and where that is a next
    // 256th.
    const all = across * across;
    var (slope, bare) = (0.0, 0.0);
    final covered = [
      for (var at = 0; at <= steps; at += 1)
        1 - (bare += slope += bends[at] * step) / all,
    ];
    final lesser = [(most * 65536).ceil()];
    for (var at = steps - 1; lesser.length <= 128; at -= 1) {
      final (over, here) = (covered[at + 1], covered[at]);
      while (lesser.length <= 128 && here * 256 >= lesser.length) {
        final part = (here - lesser.length / 256) / (here - over);
        lesser.add(((least + (at + part) * step) * 65536).round());
      }
    }
    return List.unmodifiable([
      ...lesser,
      // What is left of one is the other's shape.
      for (var at = 127; at >= 0; at -= 1) 131072 - lesser[at],
    ]);
  }

  /// What it makes of [pixel], the one at ([x], [y]).
  WidePixel through(WidePixel pixel, int x, int y) {
    final (:red, :green, :blue, :alpha) = pixel;
    final each = _inks == HalftoneInks.each;
    final light = lumaOf(red, green, blue);
    final taken = each
        ? [
            for (final (which, channel) in [red, green, blue].indexed)
              _takenAt(which, x, y, _all - channel),
          ]
        : List.filled(3, _takenAt(0, x, y, _all - light));
    final any = taken.reduce(math.max);
    final own = _inks == HalftoneInks.one
        ? _channelsOf(_drawn.ink)
        : [red, green, blue];
    final ground = blendMul(_all - any, _drawn.share);
    final shown = any + ground;
    final under = _channelsOf(_drawn.ground);
    // What an ink takes of its channel is dark: the rest of what is covered is
    // not.
    int straight(int channel) {
      final inked = each ? any - taken[channel] : blendMul(own[channel], any);
      final made = math.min(inked + blendMul(under[channel], ground), shown);
      return shown == 0 ? 0 : (made * _all + shown ~/ 2) ~/ shown;
    }

    return (
      red: straight(0),
      green: straight(1),
      blue: straight(2),
      alpha: blendMul(shown, alpha),
    );
  }

  static List<int> _channelsOf(int colour) => [
    for (final by in const [0, 8, 16]) (colour >> by & 255) * 257,
  ];

  /// How much of the pixel at ([x], [y]), of 65535, [ink] of 65535 covers by
  /// the screen [which].
  int _takenAt(int which, int x, int y, int ink) {
    final (across, down) = _lattices[which].placeOf(x, y);
    int off(int place) => ((place >> 16 & 0xFFFF) - _half).abs();
    final (aside, under) = (off(across), off(down));
    return switch (_shape) {
      HalftoneShape.dots => _takenByDot(aside, under, ink),
      HalftoneShape.diamonds => _takenByDiamonds(aside, under, ink),
      // The next one along may reach into the pixel too.
      HalftoneShape.lines => math.min(
        _lineAt(ink + 1 >> 1, under) + _lineAt(ink + 1 >> 1, 65536 - under),
        _all,
      ),
    };
  }

  /// By how far the pixel's middle is from the dot's edge: how high it stands
  /// there over what is to be covered, and how steeply that falls — no less
  /// than half a pixel from its top.
  int _takenByDot(int aside, int under, int ink) {
    final falls = math.max(_steepAt(aside, under), 524288 ~/ _size);
    final past = (_highAt(aside) + _highAt(under) - _overOf(ink)) * _size;
    final taken =
        _half + past.clamp(-128 * falls, 128 * falls) * 256 ~/ falls;
    return taken.clamp(0, _all);
  }

  /// The cell's own, and the two whose corners it touches; past a half of a
  /// cell what is left are such squares, about where four cells meet.
  int _takenByDiamonds(int aside, int under, int ink) {
    final left = ink > 32767;
    final half = nearestRootOf((left ? _all - ink : ink) << 14);
    final (x, y) = left ? (_half - aside, _half - under) : (aside, under);
    final taken = math.min(
      _squareAt(half, x, y) +
          _squareAt(half, 65536 - x, y) +
          _squareAt(half, x, 65536 - y),
      _all,
    );
    return left ? _all - taken : taken;
  }

  /// How much of a pixel, of 65535, a square on its corner covers, half as
  /// wide as [half], its middle ([x], [y]) from the pixel's: what two lines
  /// across each other both do.
  int _squareAt(int half, int x, int y) {
    int line(int off) => math.min(_lineAt(half, off * 46341 >> 16), _all);
    return blendMul(line(math.min(x + y, 65536)), line((x - y).abs()));
  }

  /// How much of a pixel, of 65536, a line covers: half as wide as [half], its
  /// middle [off] from the pixel's, all 65536 to a cell.
  int _lineAt(int half, int off) {
    // 4096 to a pixel.
    final (wide, far) = (half * _size >> 8, off * _size >> 8);
    final to = math.min(wide, far + 2048);
    final from = math.max(-wide, far - 2048);
    return math.max(to - from, 0) * 16;
  }

  /// How high a dot stands so far from its middle one way, 65536 at the
  /// middle and none half a cell off: a parabola to a quarter and its like
  /// turned over from there.
  static int _highAt(int off) {
    final left = _half - off;
    return off <= 16384 ? 65536 - (off * off >> 13) : left * left >> 13;
  }

  /// How steeply it falls there, a sixteenth of it to a cell.
  static int _steepAt(int aside, int under) {
    int nearer(int off) => math.min(off, _half - off);
    final (x, y) = (nearer(aside), nearer(under));
    return nearestRootOf(x * x + y * y);
  }

  /// The height that [ink] of 65535 stands over.
  int _overOf(int ink) {
    final part = ink + (ink >> 15);
    final at = math.min(part >> 8, 255);
    final heights = _heights;
    final (here, next) = (heights[at], heights[at + 1]);
    return here + ((next - here) * (part - (at << 8)) + 128 >> 8);
  }
}
