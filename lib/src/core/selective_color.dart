/// A COLOUR'S INKS MOVED BY WHICH OF NINE GROUPS IT BELONGS TO, and by how
/// much it does to each — fx Selective Color.
///
/// How much of a colour is of the two of the six it lies between in OKLab
/// ([SixHues]) — a colour as strong as a screen has it all of it, a pale one
/// little — and how much is grey, and that how light: black up to none at
/// the middle, neutral there, and from there to white. It is of them all
/// together the whole, so what is asked of every group alike is done to
/// every colour alike, and from one to the next nothing jumps.
///
/// Its inks are what it lacks of white: cyan of red's, magenta of green's,
/// yellow of blue's; black is as much of all three. One is moved by as much
/// of the whole as is asked, or of what there is of it — ten hundredths more
/// of a half is five —, so white has none to move (Adobe Photoshop's help,
/// "Make selective color adjustments").
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `selective.wgsl`, from
/// the same [SelectiveColor.words] (`double_hexcone.dart` has why).
library;

import 'dart:math' as math;

import 'oklab.dart';
import 'pixel_law.dart';
import 'six_hues.dart';

/// The groups, in its menu's order: the six in [SixHues.all]'s, then the
/// greys.
enum ColourGroup {
  reds,
  yellows,
  greens,
  cyans,
  blues,
  magentas,
  whites,
  neutrals,
  blacks,
}

/// How much more of each ink a group has, −1…1.
typedef InkMove = ({double cyan, double magenta, double yellow, double black});

final class SelectiveColor implements PixelLaw {
  /// Each group's inks moved as [by] says, in [ColourGroup]'s order: by as
  /// much of what there is of one, or, [ofTheWhole], of all there can be.
  factory SelectiveColor(List<InkMove> by, {required bool ofTheWhole}) {
    assert(by.length == ColourGroup.values.length);
    final three = [
      for (final InkMove(:cyan, :magenta, :yellow, :black) in by)
        [cyan + black, magenta + black, yellow + black],
    ];
    return SelectiveColor._([
      if (ofTheWhole) 0 else 1,
      ...oklabWords,
      for (var at = 0; at < 6; at += 1) ...[
        for (var ink = 0; ink < 3; ink += 1)
          ...SixHues.between(at, three[at][ink], three[(at + 1) % 6][ink]),
        ...SixHues.between(at, 1, 1),
      ],
      for (final grey in three.skip(6))
        for (final more in grey) (more * _greyOne).round(),
    ], changesNothing: three.every((group) => group.every((more) => more == 0)));
  }

  SelectiveColor._(this.words, {required this.changesNothing});

  /// Whether it is no change.
  final bool changesNothing;

  static const int _one = 65536;
  static const int _greyOne = 1 << 13;

  /// Where the pairs of the way round begin, and the greys' moves.
  static final int _round = 1 + oklabWords.length;
  static final int _greys = _round + 48;

  @override
  final List<int> words;

  @override
  PixelLawKind get kind => PixelLawKind.selective;

  @override
  WideColour through(int red, int green, int blue) {
    final at = oklabOf([red, green, blue]);
    int pair(int first) =>
        oklabPart(at.red, words[first]) + oklabPart(at.yellow, words[first + 1]);
    final own = _round + 8 * SixHues.sixthOf(at);
    final strong = pair(own + 6);
    final share = (1 << 28) ~/ math.max(strong, _one);
    final grey = math.max(_one - strong, 0);
    final over = (at.light >> 1) - _one;
    final far = over.abs();
    final end = _greys + (over > 0 ? 0 : 6);
    int moved(int ink, int was) {
      final ofGrey =
          (words[end + ink] * far + words[_greys + 3 + ink] * (_one - far)) >>
          13;
      final more =
          ((pair(own + 2 * ink) * share) >> 12) + (((grey >> 3) * ofGrey) >> 13);
      final by = words[0] == 1 ? 65535 - was : 65535;
      return (was - oklabPart(more, by)).clamp(0, 65535);
    }

    return (red: moved(0, red), green: moved(1, green), blue: moved(2, blue));
  }
}
