/// A COLOUR MADE STRONGER WHERE IT IS WEAK — fx Vibrance, and the Saturation
/// beside it, which makes every one so: in OKLab (`oklab.dart`), so each
/// stays as light as it looks and of its own hue.
///
/// How weak one is goes by OKLab's chroma, none of it left to go at 0.4 —
/// 100 % of one in CSS Color 4's `oklch()`. A skin's hues are moved less: the
/// nearer a colour's is to the line the skins of every people lie by, the I
/// axis of NTSC's YIQ (47 CFR §73.682), which leaves a middle grey at 55° in
/// OKLab.
///
/// ↩️In light, by curves After Effects 2027 was read to have (2026-12-23),
/// till 2026-12-26 (유저: our own, on published formulas — card
/// effects-made-our-own-way): a blue all its colour was taken out of was
/// black.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `vibrance.wgsl`, from
/// the same [Vibrance.words] (`double_hexcone.dart` has why).
library;

import 'double_hexcone.dart' show partOf, shareOf, wholeShare;
import 'oklab.dart';
import 'pixel_law.dart';

final class Vibrance implements PixelLaw {
  /// Each −1…1: at one a colour with next to none of it has twice as much,
  /// at minus one none.
  factory Vibrance({required double vibrance, required double saturation}) =>
      Vibrance._([
        (vibrance * wholeShare).round(),
        (saturation * wholeShare).round(),
        ...oklabWords,
      ]);

  Vibrance._(this.words);

  /// Whether it is no change.
  bool get changesNothing => words[0] == 0 && words[1] == 0;

  @override
  final List<int> words;

  @override
  PixelLawKind get kind => PixelLawKind.vibrance;

  /// How red and how yellow a skin is, for how strong: 55° round.
  static const (int, int) _skin = (37590, 53684);

  @override
  WideColour through(int red, int green, int blue) {
    final at = oklabOf([red, green, blue]);
    final strong = oklabChroma(at);
    // 0.4 of 2^18 is 2^16 of eight fifths.
    final share = strong * 5 >> 3;
    final weak = share < wholeShare ? wholeShare - share : 0;
    final way = partOf(partOf(weak, _held(at, strong)), words[0].abs());
    final by = partOf(
      wholeShare + (words[0] < 0 ? -way : way),
      wholeShare + words[1],
    );
    final [r, g, b] = oklabColour((
      light: at.light,
      red: oklabPart(at.red, by),
      yellow: oklabPart(at.yellow, by),
    ));
    return (red: r, green: g, blue: b);
  }

  /// How much of its way a colour [strong] goes: half, of a skin's hue, and
  /// the more the farther it is from one, by the fourth power of the cosine.
  static int _held(Oklab at, int strong) {
    final along =
        oklabPart(at.red, _skin.$1) + oklabPart(at.yellow, _skin.$2);
    final near = along <= 0 || strong == 0
        ? 0
        : shareOf(along < strong ? along : strong, strong);
    final square = partOf(near, near);
    return wholeShare - (partOf(square, square) >> 1);
  }
}
