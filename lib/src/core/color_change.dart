/// A COLOUR CHANGED WHERE IT IS CHOSEN — After Effects' Change Color, Change
/// to Color and Leave Color as one pixel's law: how much of a colour is
/// chosen, what it is made, and the two mixed by how much.
///
/// 🔬Read off After Effects 2027 (관제 2026-12-22, 32,768 colours through 88
/// cases, on the-fx-list-grows-on-its-laid-floor): the two that change one
/// work in HLS (the double hexcone), a grey's hue red's. The figures below
/// are what its answers came to.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `change.wgsl`: the
/// engine runs it over a picture and this over the eyedropper's one pixel,
/// from the same [ColorChange.words], and the two give the same number
/// (the_engine_changes_a_colour_as_the_eyedropper_reads_it_test). Every
/// product and quotient there fits 32 bits, so it is written here as there.
library;

import 'argb_channels.dart';

/// What chooses a colour ([ColorChange.by]): how far it is from the one
/// named.
enum ColorChoice {
  /// By red, green and blue together.
  rgb,

  /// By hue alone.
  hue,

  /// By hue and strength, whatever the lightness.
  chroma,
}

/// Six sextants of a hue, 2^16 each.
const int _turn = 6 << 16;

/// White's lightness: a colour's highest and lowest channel together.
const int _white = 2 * 65535;

/// The whole of a share, and of a saturation.
const int _one = 1 << 16;

/// The first word's bits: which choice — the last by hue, lightness and
/// saturation each on its own —, and what becomes of it.
const int _choice = 3;
const int _byThree = 3;
const int _inverted = 1 << 2;
const int _showsTheChoice = 1 << 3;
const int _setsHue = 1 << 4;
const int _setsLight = 1 << 5;
const int _setsSaturation = 1 << 6;
const int _movesAsChosen = 1 << 7;
const int _toItsGrey = 1 << 8;

typedef _Hls = ({int hue, int light, int saturation});

/// A colour change as the engine runs it.
final class ColorChange {
  ColorChange._(this.words) : assert(words.length == 12);

  /// Change Color: the colours like [chosen] turned [hueDegrees], and their
  /// lightness and saturation moved by a share of all there is (−1…1).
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
    return ColorChange._words(
      how:
          choice.index |
          (inverted ? _inverted : 0) |
          (showsTheChoice ? _showsTheChoice : 0),
      named: chosen,
      reach: _reachOf(choice, tolerance, softness),
      made: [
        _shortWay((hueDegrees / 360 * _turn).round()),
        (lightness * _white).round(),
        (saturation * _one).round(),
      ],
    );
  }

  /// Leave Color: the colours like [kept] as they are, every other [amount]
  /// of the way — all of it at 1 — to the grey as bright as it is.
  ///
  /// [tolerance] and [softness] are 0…1 of what the choice spans, as
  /// Change Color's are ([ColorChange.by]).
  ///
  /// ⚠️After Effects works this one of the three in bytes: a colour at the
  /// very edge of the choice may be let go there and kept here, or a step
  /// of its fade off (🔬 of 32,768 colours 22 to 115 at the edge, 2.8 of
  /// 255 off in a fade by channels and 5.2 by hue). ⛔Not followed: a
  /// second way to choose, for its rounding alone.
  factory ColorChange.leave({
    required int kept,
    required ColorChoice choice,
    required double tolerance,
    required double softness,
    required double amount,
  }) => ColorChange._words(
    how: choice.index | _inverted | _toItsGrey,
    named: kept,
    reach: _reachOf(choice, tolerance, softness),
    made: [(amount * _one).round(), 0, 0],
  );

  /// Change to Color: the colours like [from] made [to]'s hue — and its
  /// lightness and saturation, where [light] and [saturated] — or, where
  /// [transforms], moved as far as [from] is from [to].
  ///
  /// The three tolerances are 0…2 as After Effects keeps them; a colour's
  /// three distances, each over its own, add up to 1 at the edge of the
  /// choice. [softness] is the share of that way it fades over.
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
    final source = _hlsOf(_wide(argbAsRgbWord(from)));
    final target = _hlsOf(_wide(argbAsRgbWord(to)));
    final sets =
        _setsHue |
        (light ? _setsLight : 0) |
        (saturated ? _setsSaturation : 0);
    final made = transforms
        ? (
            hue: _shortWay(target.hue - source.hue),
            light: target.light - source.light,
            saturation: target.saturation - source.saturation,
          )
        : target;
    return ColorChange._words(
      how:
          _byThree |
          (showsTheChoice ? _showsTheChoice : 0) |
          (transforms ? _movesAsChosen : sets),
      named: from,
      reach: [
        (hueTolerance * (_turn >> 1)).round(),
        (lightnessTolerance * 8 * _white).round(),
        (saturationTolerance * 8 * _one).round(),
        (softness * _one).round(),
      ],
      made: [
        made.hue,
        if (light) made.light else 0,
        if (saturated) made.saturation else 0,
      ],
    );
  }

  factory ColorChange._words({
    required int how,
    required int named,
    required List<int> reach,
    required List<int> made,
  }) {
    final at = _hlsOf(_wide(argbAsRgbWord(named)));
    return ColorChange._([
      how,
      argbAsRgbWord(named),
      at.hue,
      at.light,
      at.saturation,
      ...reach,
      ...made,
    ]);
  }

  /// How far off by [choice] a colour may be: AE's own scales, what a
  /// [tolerance] of all comes to squared, and what a [softness] of all
  /// fades over past it, whatever the tolerance or the colour.
  static List<int> _reachOf(
    ColorChoice choice,
    double tolerance,
    double softness,
  ) {
    final (:reach, :fade) = switch (choice) {
      ColorChoice.rgb => (reach: 3 * _square(tolerance * 4096), fade: 1 << 25),
      ColorChoice.hue => (
        reach: _square(tolerance * 256 / 255 * (_turn >> 3)),
        fade: 2814880000,
      ),
      // Its distances are whole numbers, and one just at the tolerance is
      // within it.
      ColorChoice.chroma => (reach: _square(tolerance * 360) + 1, fade: 53083),
    };
    return [reach.round(), (fade * softness).round(), 0, 0];
  }

  /// The change as `change.wgsl` reads it (its head has the layout).
  final List<int> words;

  /// Whether no colour comes out another, whatever is chosen: it is moved
  /// by nothing, and the picture is what shows.
  bool get changesNothing =>
      words[0] & (_showsTheChoice | _setsHue | _setsLight | _setsSaturation) ==
          0 &&
      words.skip(9).every((by) => by == 0);

  static double _square(double value) => value * value;

  /// A turn as the shorter way round to the same hue.
  static int _shortWay(int turn) {
    final on = turn % _turn;
    return on < _turn >> 1 ? on : on - _turn;
  }

  /// The channels of [rgb], a word as the engine reads a colour
  /// ([argbAsRgbWord]), on the 16-bit scale.
  static List<int> _wide(int rgb) => [
    (rgb & 0xff) * 257,
    ((rgb >> 8) & 0xff) * 257,
    ((rgb >> 16) & 0xff) * 257,
  ];

  /// One straight colour through the change, each channel 0…65535.
  ({int red, int green, int blue}) through(int red, int green, int blue) {
    final colour = [red, green, blue];
    final how = words[0];
    final at = _hlsOf(colour);
    var chosen = _chosen(colour, at);
    if (how & _inverted != 0) {
      chosen = _one - chosen;
    }
    if (how & _showsTheChoice != 0) {
      final seen = chosen - (chosen >> 16);
      return (red: seen, green: seen, blue: seen);
    }
    if (chosen == 0) {
      return (red: red, green: green, blue: blue);
    }
    final [r, g, b] = _toward(
      colour,
      how & _toItsGrey != 0
          ? _toward(colour, List.filled(3, _brightness(colour)), words[9])
          : _rgbOf(_made(at, chosen)),
      chosen,
    );
    return (red: r, green: g, blue: b);
  }

  /// How bright [colour] is to After Effects, as the engine has it
  /// (`luma_601`).
  static int _brightness(List<int> colour) =>
      (299 * colour[0] + 587 * colour[1] + 114 * colour[2] + 500) ~/ 1000;

  /// [x] of [whole], [x] at most it, in 2^16ths.
  static int _share(int x, int whole) {
    final down = whole.bitLength > 16 ? whole.bitLength - 16 : 0;
    final all = whole >> down;
    return (((x >> down) << 16) + (all >> 1)) ~/ all;
  }

  /// As much of [x] as [share] of 2^16 is.
  static int _part(int x, int share) => (x * share + 0x8000) >> 16;

  /// [value] moved [share] of the way [by] says, to either side alike.
  static int _moved(int value, int by, int share) =>
      by < 0 ? value - _part(-by, share) : value + _part(by, share);

  /// [colour] moved [share] of the way to [made], a channel at a time.
  static List<int> _toward(List<int> colour, List<int> made, int share) => [
    for (final (channel, was) in colour.indexed)
      _moved(was, made[channel] - was, share),
  ];

  static _Hls _hlsOf(List<int> colour) {
    final [red, green, blue] = colour;
    final high = _larger(red, _larger(green, blue));
    final low = _smaller(red, _smaller(green, blue));
    final light = high + low;
    final chroma = high - low;
    if (chroma == 0) {
      return (hue: 0, light: light, saturation: 0);
    }
    int past(int sextant, int next, int before) => next >= before
        ? (sextant << 16) + _share(next - before, chroma)
        : ((sextant << 16) + _turn - _share(before - next, chroma)) % _turn;
    return (
      hue: high == red
          ? past(0, green, blue)
          : high == green
          ? past(2, blue, red)
          : past(4, red, green),
      light: light,
      saturation: _share(chroma, _smaller(light, _white - light)),
    );
  }

  static List<int> _rgbOf(_Hls at) {
    final chroma = _part(
      _smaller(at.light, _white - at.light),
      at.saturation,
    );
    int channel(int sextants) {
      final hue = (at.hue + (sextants << 16)) % _turn;
      final ramp = ((hue - (3 << 16)).abs() - _one).clamp(0, _one);
      return (at.light - chroma + 1 + 2 * _part(chroma, ramp)) >> 1;
    }

    return [channel(0), channel(4), channel(2)];
  }

  static int _larger(int a, int b) => a > b ? a : b;

  static int _smaller(int a, int b) => a < b ? a : b;

  int _chosen(List<int> colour, _Hls at) {
    final turned = (at.hue - words[2]).abs();
    final way = _smaller(turned, _turn - turned);
    switch (words[0] & _choice) {
      case 1:
        return _falloff((way >> 2) * (way >> 2));
      case _byThree:
        return _chosenByThree([
          way,
          (at.light - words[3]).abs(),
          (at.saturation - words[4]).abs(),
        ]);
      case final choice:
        final here = [for (final channel in colour) _sixteenths(channel)];
        final named = [
          for (final channel in _wide(words[1])) _sixteenths(channel),
        ];
        if (choice == 0) {
          return _falloffPast(here, named);
        }
        return _falloffPast(_strength(here), _strength(named));
    }
  }

  int _falloffPast(List<int> here, List<int> named) => _falloff(
    here.indexed.fold(0, (squares, each) {
      final off = each.$2 - named[each.$1];
      return squares + off * off;
    }),
  );

  /// AE's I and Q, each a whole number of 255ths of its own span — 🔬the
  /// steps its answers fall on, over 200,000 of them.
  static List<int> _strength(List<int> sixteenths) {
    final [r, g, b] = sixteenths;
    return [
      (32693 * r - 15038 * g - 17655 * b + (13840 << 4)) >> 20,
      (13231 * r - 32727 * g + 19491 * b + (22672 << 4)) >> 20,
    ];
  }

  /// [channel] in sixteenths of a byte.
  static int _sixteenths(int channel) => (channel * 16 + 128) ~/ 257;

  /// All of a colour whose distance squared is under the tolerance's, and
  /// less of one past it, by the squares.
  int _falloff(int squares) {
    final past = squares - words[5];
    if (past < 0) {
      return _one;
    }
    return past >= words[6] ? 0 : _one - _share(past, words[6]);
  }

  /// Each distance a share of its own tolerance, all of them together 1 at
  /// the edge. A tolerance of nothing chooses nothing.
  int _chosenByThree(List<int> off) {
    var way = 0;
    for (var axis = 0; axis < 3; axis += 1) {
      final reach = words[5 + axis];
      if (reach == 0 || off[axis] > reach) {
        return 0;
      }
      way += _share(off[axis], reach);
    }
    if (way > _one) {
      return 0;
    }
    final left = _one - way;
    return left >= words[8] ? _one : _share(left, words[8]);
  }

  _Hls _made(_Hls at, int chosen) {
    final how = words[0];
    final share = how & _movesAsChosen != 0 ? chosen : _one;
    return (
      hue: how & _setsHue != 0
          ? words[9]
          : _moved(at.hue, words[9], share) % _turn,
      light: how & _setsLight != 0
          ? words[10]
          : _moved(at.light, words[10], share).clamp(0, _white),
      saturation: how & _setsSaturation != 0
          ? words[11]
          : _moved(at.saturation, words[11], share).clamp(0, _one),
    );
  }
}
