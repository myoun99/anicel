/// A COLOUR CUT TO STEPS — After Effects' Threshold, by how bright it is,
/// and its Posterize, each channel by itself.
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, on
/// eleven-colour-effects-join-the-fx-list): of 32,768 colours at three
/// thresholds none fell on the other side, and white was white at the whole
/// of it. A Posterize was after every grey, in the 32768 steps AE has 16
/// bits in, which put a grey two thirds of the way, of three levels, on the
/// middle one.
library;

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
      final light = (299 * red + 587 * green + 114 * blue + 500) ~/ 1000;
      final cut = light >= level ? _whole : 0;
      return (red: cut, green: cut, blue: cut);
    }
    int stepped(int value) {
      final share = (value * 32768 + 32767) ~/ _whole;
      final (at, last) = (share * level >> 15, level - 1);
      return ((at < last ? at : last) * _whole + (last >> 1)) ~/ last;
    }

    return (red: stepped(red), green: stepped(green), blue: stepped(blue));
  }
}
