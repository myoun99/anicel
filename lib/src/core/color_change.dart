/// A COLOUR CHANGED WHERE IT IS CHOSEN — fx Change Color, Change to Color and
/// Leave Color as one pixel's law, and Color Balance (HLS), which chooses
/// them all: how much of a colour is chosen, what it is made, and the two
/// mixed by how much.
///
/// It chooses and moves in OKLab (`oklab.dart`), where what looks alike lies
/// near: a turn changes a colour's hue and leaves it as light and as strong
/// as it looked. Its own formulas, on published ones
/// (effects-made-our-own-way, 유저 2026-12-26: 「공개된식을 기반으로」).
/// ↩️It worked in HLS by distances, reaches and fades read off After Effects
/// 2027 (2026-12-22).
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `change.wgsl`: the
/// engine runs it over a picture and this over the eyedropper's one pixel,
/// from the same [ColorChange.words], and the two give the same number
/// (the_engine_changes_a_colour_as_the_eyedropper_reads_it_test). Every
/// product and quotient there fits 32 bits, so it is written here as there.
library;

import 'dart:math' as math;

import 'alike_maths.dart';
import 'argb_channels.dart';
import 'double_hexcone.dart' show movedToward, partOf, shareOf, wholeShare;
import 'oklab.dart';
import 'pixel_law.dart';

/// What chooses a colour ([ColorChange.by]): how far it is from the one
/// named.
enum ColorChoice {
  /// By red, green and blue together: the straight way between the two
  /// through the colours' cube, a share of its diagonal.
  rgb,

  /// By hue alone, a share of half the way round. A colour too weak to tell
  /// its hue lies in between, a grey as far from every one.
  hue,

  /// By hue and strength, whatever the lightness: how far apart the two lie
  /// in OKLab but for that, a share of 0.4 — all there is of either to CSS
  /// Color 4 (§9.3).
  chroma,
}

/// The first word's bits: which choice — the last by hue, strength and
/// lightness each on its own —, and what becomes of it.
const int _choice = 3;
const int _byThree = 3;
const int _inverted = 1 << 2;
const int _showsTheChoice = 1 << 3;

/// A hue's place on its circle about the greys, and a colour's strength where
/// that is told whole: 0.02, a difference just seen (CSS Color 4 §12.2's JND
/// of a deltaE OK).
const int _round = 1 << 14;
const int _justSeen = 1311;

/// OKLab's 0.4, a share of all of a choice by strength.
const double _strong = 0.4 * wholeShare;

/// The way across the colours' cube, a channel halved.
final double _across = 32767 * math.sqrt(3);

/// Nothing taken, nothing added: where a change leaves a colour that is
/// moved by none of it.
const List<int> _asItIs = [wholeShare, 0, 0, 0, 0, 0, wholeShare, 0];

/// A colour change as the engine runs it.
final class ColorChange implements PixelLaw {
  ColorChange._(this._told) : assert(_told.length == _toldWords);

  /// Change Color: the colours like [chosen] turned [hueDegrees], so much
  /// stronger — none left at −1, twice at 1 — and so far toward white, or
  /// below 0 toward black, by [saturation] and [lightness] (−1…1).
  ///
  /// [tolerance] and [softness] are 0…1 of what the choice spans.
  factory ColorChange.by({
    required int chosen,
    required ColorChoice choice,
    required double tolerance,
    required double softness,
    required double hueDegrees,
    required double lightness,
    required double saturation,
    bool inverted = false,
    bool showsTheChoice = false,
  }) {
    // Toward white and black alike a colour goes straight, its strength with
    // it: all of it there is white, or black.
    final left = 1 - lightness.abs();
    final by = (1 + saturation) * left * wholeShare;
    final turn = hueDegrees * math.pi / 180;
    return ColorChange._words(
      how:
          choice.index |
          (inverted ? _inverted : 0) |
          (showsTheChoice ? _showsTheChoice : 0),
      named: _namedFor(choice, chosen),
      reach: _reachOf(choice, tolerance, softness),
      made: [
        (by * alikeCos(turn)).round(),
        (by * alikeSin(turn)).round(),
        0, 0, 0, 0, //
        (left * wholeShare).round(),
        (math.max(lightness, 0) * oklabOne).round(),
      ],
    );
  }

  /// Color Balance (HLS): every colour turned, lightened and strengthened as
  /// [ColorChange.by] does the ones it chooses.
  factory ColorChange.ofAll({
    required double hueDegrees,
    required double lightness,
    required double saturation,
  }) => ColorChange.by(
    chosen: 0xFF000000,
    choice: ColorChoice.rgb,
    tolerance: 1,
    softness: 0,
    hueDegrees: hueDegrees,
    lightness: lightness,
    saturation: saturation,
  );

  /// Leave Color: the colours like [kept] as they are, every other [amount]
  /// of the way — all of it at 1 — to the grey that looks as light.
  ///
  /// [tolerance] and [softness] are 0…1 of what the choice spans, as
  /// Change Color's are ([ColorChange.by]).
  factory ColorChange.leave({
    required int kept,
    required ColorChoice choice,
    required double tolerance,
    required double softness,
    required double amount,
  }) => ColorChange.by(
    chosen: kept,
    choice: choice,
    tolerance: tolerance,
    softness: softness,
    hueDegrees: 0,
    lightness: 0,
    saturation: -amount,
    inverted: true,
  );

  /// Change to Color: the colours like [from] made [to]'s hue — and its
  /// lightness and strength, where [light] and [saturated] — or, where
  /// [transforms], moved as far as [from] is from [to].
  ///
  /// The three tolerances are 0…1 of what each may be off by: a hue half the
  /// way round, a strength of 0.4, a lightness from black to white. How far
  /// a colour lies is its three shares of them as the sides of a box are of
  /// the way across it, 1 at the edge of the choice; [softness] is how much
  /// of that way, from the edge in, the choice fades over.
  factory ColorChange.to({
    required int from,
    required int to,
    required double hueTolerance,
    required double lightnessTolerance,
    required double saturationTolerance,
    required double softness,
    bool light = false,
    bool saturated = false,
    bool transforms = false,
    bool showsTheChoice = false,
  }) {
    final source = oklabOf(_wide(argbAsRgbWord(from)));
    final target = oklabOf(_wide(argbAsRgbWord(to)));
    final fade = (softness * _edge).round();
    return ColorChange._words(
      how: _byThree | (showsTheChoice ? _showsTheChoice : 0),
      named: _byThreeOf(source),
      reach: [
        _edge - fade,
        fade,
        _acrossOf(hueTolerance),
        (saturationTolerance * _strong).round(),
        (lightnessTolerance * wholeShare).round(),
      ],
      made: [
        ...switch ((saturated, transforms)) {
          (true, true) => [
            wholeShare,
            0,
            target.red - source.red,
            target.yellow - source.yellow,
            0,
            0,
          ],
          (true, false) => [0, 0, target.red, target.yellow, 0, 0],
          (false, true) => [..._turnBetween(source, target), 0, 0, 0, 0],
          (false, false) => [0, 0, 0, 0, ..._wayOf(target)],
        },
        ...switch ((light, transforms)) {
          (true, true) => [wholeShare, target.light - source.light],
          (true, false) => [0, target.light],
          _ => [wholeShare, 0],
        },
      ],
    );
  }

  factory ColorChange._words({
    required int how,
    required List<int> named,
    required List<int> reach,
    required List<int> made,
  }) => ColorChange._([
    how,
    ...named,
    ...List.filled(4 - named.length, 0),
    ...reach,
    ...List.filled(5 - reach.length, 0),
    ...made,
  ]);

  /// How many of [words] are the change's own: the table's follow.
  static const int _toldWords = 18;

  /// Where the edge of a choice by three lies.
  static const int _edge = 1 << 15;

  /// The colour [chosen] as its [choice] has it.
  static List<int> _namedFor(ColorChoice choice, int chosen) {
    final colour = _wide(argbAsRgbWord(chosen));
    final near = _near(oklabOf(colour));
    return switch (choice) {
      ColorChoice.rgb => colour,
      ColorChoice.hue => _hueOf(near, oklabApart(near.red, near.yellow)),
      ColorChoice.chroma => [near.red, near.yellow],
    };
  }

  /// What lies [at] as a choice by three has it: its hue, its strength and
  /// its lightness.
  static List<int> _byThreeOf(Oklab at) {
    final near = _near(at);
    final strong = oklabApart(near.red, near.yellow);
    return [..._hueOf(near, strong), strong, near.light];
  }

  /// [at] as a choice reads it, 2^16 at one.
  static Oklab _near(Oklab at) => (
    light: (at.light + 2) >> 2,
    red: (at.red + 2) >> 2,
    yellow: (at.yellow + 2) >> 2,
  );

  /// How far off by [choice] a colour may be: whole within a [tolerance] of
  /// what that spans, and fading over a [softness] of it past that.
  static List<int> _reachOf(
    ColorChoice choice,
    double tolerance,
    double softness,
  ) {
    int far(double share) => switch (choice) {
      ColorChoice.rgb => (share * _across).round(),
      ColorChoice.hue => _acrossOf(math.min(share, 1)),
      ColorChoice.chroma => (share * _strong).round(),
    };
    return [far(tolerance), far(tolerance + softness) - far(tolerance)];
  }

  /// The straight way between two hues a [share] of half a turn apart.
  static int _acrossOf(double share) =>
      (2 * _round * alikeSin(share * math.pi / 2)).round();


  /// Where round the greys what lies [at], [strong] far from them, does.
  static List<int> _hueOf(Oklab at, int strong) {
    final whole = math.max(strong, _justSeen);
    return [_over(at.red, whole), _over(at.yellow, whole)];
  }

  /// [x] over [whole], [_round] at one, a half away from none.
  static int _over(int x, int whole) {
    final over = ((x.abs() << 14) + (whole >> 1)) ~/ whole;
    return x < 0 ? -over : over;
  }

  /// [at]'s hue as the way of it, 2^16 long — none, of a colour too weak to
  /// have one.
  static List<int> _wayOf(Oklab at) {
    final strong = oklabChroma(at);
    return strong < 4 * _justSeen
        ? const [0, 0]
        : [
            (at.red / strong * wholeShare).round(),
            (at.yellow / strong * wholeShare).round(),
          ];
  }

  /// The turn from [from]'s hue to [to]'s, as its cosine and its sine: none
  /// where either has no hue.
  static List<int> _turnBetween(Oklab from, Oklab to) {
    final [x, y] = _wayOf(from);
    final [toX, toY] = _wayOf(to);
    final (cos, sin) = (x * toX + y * toY, x * toY - y * toX);
    return cos == 0 && sin == 0
        ? const [wholeShare, 0]
        : [(cos / wholeShare).round(), (sin / wholeShare).round()];
  }

  @override
  PixelLawKind get kind => PixelLawKind.change;

  /// The change as `change.wgsl` reads it (its head has the layout), and
  /// then its table.
  @override
  late final List<int> words = [..._told, ...oklabWords];

  final List<int> _told;

  /// Whether no colour comes out another, whatever is chosen: it is moved
  /// by nothing, and the picture is what shows.
  bool get changesNothing =>
      _told[0] & _showsTheChoice == 0 &&
      _asItIs.indexed.every((each) => _told[10 + each.$1] == each.$2);

  /// The channels of [rgb], a word as the engine reads a colour
  /// ([argbAsRgbWord]), on the 16-bit scale.
  static List<int> _wide(int rgb) => [
    (rgb & 0xff) * 257,
    ((rgb >> 8) & 0xff) * 257,
    ((rgb >> 16) & 0xff) * 257,
  ];

  @override
  WideColour through(int red, int green, int blue) {
    final colour = [red, green, blue];
    final at = oklabOf(colour);
    var chosen = _chosen(_far(colour, at));
    if (_told[0] & _inverted != 0) {
      chosen = wholeShare - chosen;
    }
    if (_told[0] & _showsTheChoice != 0) {
      final seen = chosen - (chosen >> 16);
      return (red: seen, green: seen, blue: seen);
    }
    if (chosen == 0) {
      return (red: red, green: green, blue: blue);
    }
    final [r, g, b] = movedToward(colour, oklabColour(_made(at)), chosen);
    return (red: r, green: g, blue: b);
  }

  /// How far [colour], which lies [at], is from the one named.
  int _far(List<int> colour, Oklab at) {
    final choice = _told[0] & _choice;
    if (choice == ColorChoice.chroma.index) {
      final near = _near(at);
      return oklabApart(near.red - _told[1], near.yellow - _told[2]);
    }
    if (choice == ColorChoice.rgb.index) {
      return _rootOfSquares([
        for (final (channel, is_) in colour.indexed)
          (is_ - _told[1 + channel]).abs() >> 1,
      ]);
    }
    final [x, y, strong, light] = _byThreeOf(at);
    final across = oklabApart(x - _told[1], y - _told[2]);
    return choice == ColorChoice.hue.index
        ? across
        : _farByThree([
            across,
            (strong - _told[3]).abs(),
            (light - _told[4]).abs(),
          ]);
  }

  /// Each of the three a share of its own tolerance — [_edge] at the edge,
  /// one past it as far off as nothing reaches.
  int _farByThree(List<int> off) {
    final shares = <int>[];
    for (final (axis, by) in off.indexed) {
      final reach = _told[7 + axis];
      if (by > reach) {
        return 0xffff;
      }
      shares.add(shareOf(by, math.max(reach, 1)) >> 1);
    }
    return _rootOfSquares(shares);
  }

  static int _rootOfSquares(List<int> of) =>
      math.sqrt(of.fold<int>(0, (sum, each) => sum + each * each)).round();

  /// How much of a colour so [far] off is chosen: all of it within the
  /// reach, and past it less the farther, by a curve as level where it
  /// begins as where it ends (Hermite's 3t² − 2t³).
  int _chosen(int far) {
    final past = math.max(far - _told[5], 0);
    if (past >= _told[6]) {
      return past == 0 ? wholeShare : 0;
    }
    final way = shareOf(past, _told[6]);
    return wholeShare - partOf(partOf(way, way), 3 * wholeShare - 2 * way);
  }

  /// Where a colour that lies [at] is taken.
  Oklab _made(Oklab at) {
    final [cos, sin, red, yellow, toRed, toYellow, light, lighter] = _told
        .sublist(10);
    final strong = oklabChroma(at);
    return (
      light: (oklabPart(at.light, light) + lighter).clamp(0, oklabOne),
      red:
          oklabPart(at.red, cos) -
          oklabPart(at.yellow, sin) +
          red +
          oklabPart(strong, toRed),
      yellow:
          oklabPart(at.red, sin) +
          oklabPart(at.yellow, cos) +
          yellow +
          oklabPart(strong, toYellow),
    );
  }
}
