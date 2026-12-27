/// A COLOUR MADE A GREY BY WHAT COLOUR IT IS — fx Black & White: how light a
/// grey each of the six a screen is told by is made, and every colour
/// between a grey as light as it looks and those, by where it lies.
///
/// It is worked out in OKLab (`oklab.dart`). The six stand round the greys
/// there, and a colour lies in the sixth between two of them: some of the
/// one and some of the other. Its grey is as light as it is, and lighter or
/// darker by so much of what each of the two is made. So a grey stays
/// itself, each of the six comes out as it is asked, a shade of one as much
/// darker as it is, and from a sixth to the next nothing jumps.
///
/// ↩️By its lowest channel and the two over it, which After Effects 2027 was
/// read to do (2026-12-23), till 2026-12-26 (유저: our own, on published
/// formulas — card effects-made-our-own-way): a pale colour's grey went by
/// its channels and not by how light it looks.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `greys.wgsl`, from the
/// same [BlackAndWhite.words] (`double_hexcone.dart` has why).
library;

import 'alike_maths.dart';
import 'argb_channels.dart';
import 'light_table.dart' show srgbLight;
import 'oklab.dart';
import 'pixel_law.dart';

final class BlackAndWhite implements PixelLaw {
  /// [greys] of a red, a yellow, a green, a cyan, a blue and a magenta, each
  /// as strong as a screen has it: the grey it is made, one of them white.
  /// Laid in the hue of [tint], an ARGB, where one is given.
  factory BlackAndWhite(List<double> greys, {int? tint}) {
    assert(greys.length == 6);
    final lighter = [
      for (final (at, grey) in greys.indexed)
        _lightnessOf(grey) - oklabOf(_six[at]).light / oklabOne,
    ];
    return BlackAndWhite._([
      for (var at = 0; at < 6; at += 1)
        ..._between(at, lighter[at], lighter[(at + 1) % 6]),
      ..._tintOf(tint),
      ...oklabWords,
    ]);
  }

  BlackAndWhite._(this.words);

  static const List<List<int>> _six = [
    [65535, 0, 0],
    [65535, 65535, 0],
    [0, 65535, 0],
    [0, 65535, 65535],
    [0, 0, 65535],
    [65535, 0, 65535],
  ];

  /// Where the six lie, how red and how yellow, 2^14 at one ([oklabOf]).
  static const List<(int, int)> corners = [
    (3684, 2062),
    (-1169, 3253),
    (-3832, 2941),
    (-2448, -645),
    (-532, -5104),
    (4498, -2771),
  ];

  /// How light a [grey] looks, OKLab's one at white: of one past white, or
  /// under black, by the same curve.
  static double _lightnessOf(double grey) {
    final light = grey.abs();
    return light == 0 ? 0 : grey.sign * alikePower(srgbLight(light), 1 / 3);
  }

  /// How much lighter a colour of the sixth from the [at]th is made, for how
  /// red and for how yellow it is, 2^14 at one: what makes [corners]' one
  /// [first] lighter and the next one [next].
  static List<int> _between(int at, double first, double next) {
    final (x, y) = corners[at];
    final (toX, toY) = corners[(at + 1) % 6];
    final turned = (x * toY - y * toX) / _one / _one;
    return [
      ((first * toY - next * y) / turned).round(),
      ((next * x - first * toX) / turned).round(),
    ];
  }

  static const int _one = 1 << 14;

  /// How red and how yellow [tint] is for how light, 2^16 at one.
  static List<int> _tintOf(int? tint) {
    if (tint == null || argbAsRgbWord(tint) == 0) {
      return const [0, 0];
    }
    final at = oklabOf([
      for (final by in const [0, 8, 16])
        ((argbAsRgbWord(tint) >> by) & 0xff) * 257,
    ]);
    return [
      for (final way in [at.red, at.yellow]) (way / at.light * 65536).round(),
    ];
  }

  @override
  final List<int> words;

  @override
  PixelLawKind get kind => PixelLawKind.greys;

  @override
  WideColour through(int red, int green, int blue) {
    final at = oklabOf([red, green, blue]);
    final own = 2 * _sixthOf(at);
    final lighter =
        4 * (oklabPart(at.red, words[own]) + oklabPart(at.yellow, words[own + 1]));
    final light = (at.light + lighter).clamp(0, oklabOne);
    final [r, g, b] = oklabColour((
      light: light,
      red: oklabPart(light, words[12]),
      yellow: oklabPart(light, words[13]),
    ));
    return (red: r, green: g, blue: b);
  }

  /// Which of the six it lies past, the next not.
  static int _sixthOf(Oklab at) {
    final past = [
      for (final (x, y) in corners) x * at.yellow - y * at.red >= 0,
    ];
    for (var sixth = 0; sixth < 5; sixth += 1) {
      if (past[sixth] && !past[sixth + 1]) {
        return sixth;
      }
    }
    return 5;
  }
}
