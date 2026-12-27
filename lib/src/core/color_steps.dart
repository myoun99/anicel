/// A COLOUR CUT TO STEPS — fx Threshold, by how bright it is (Rec. 709's
/// luma), and Posterize, each channel by itself: SVG's `discrete` transfer
/// (Filter Effects Level 1, feFuncR), which a value on the edge of two steps
/// is past.
///
/// ↩️Told apart in 32768 parts first, as After Effects 2027 was read to do
/// (2026-12-23), till 2026-12-26 (card effects-made-our-own-way): a grey two
/// thirds of the way, of three levels, was on the middle one.
library;

import 'color_matrix.dart' show lumaOf;
import 'pixel_law.dart';

final class ColorSteps implements PixelLaw {
  ColorSteps._(this.words) : assert(words.length == 2);

  /// Threshold: white what is brighter than [level], 0…1, black the rest —
  /// at the whole of it, all but white.
  factory ColorSteps.threshold(double level) {
    final past = (level * _whole).floor() + 1;
    return ColorSteps._([_cuts, past.clamp(1, _whole)]);
  }

  /// Posterize: each channel to the one of [levels] of them, as far apart as
  /// each other from none to all, that its share of the way falls in.
  factory ColorSteps.posterize(int levels) =>
      ColorSteps._([_levels, levels.clamp(2, 255)]);

  static const int _whole = 65535;
  static const int _cuts = 0;
  static const int _levels = 1;

  @override
  final List<int> words;

  @override
  PixelLawKind get kind => PixelLawKind.steps;

  @override
  WideColour through(int red, int green, int blue) {
    final [does, level] = words;
    if (does == _cuts) {
      final cut = lumaOf(red, green, blue) >= level ? _whole : 0;
      return (red: cut, green: cut, blue: cut);
    }
    int stepped(int value) {
      final (at, last) = (value * level ~/ _whole, level - 1);
      return ((at < last ? at : last) * _whole + (last >> 1)) ~/ last;
    }

    return (red: stepped(red), green: stepped(green), blue: stepped(blue));
  }
}
