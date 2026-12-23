/// A COLOUR MADE A GREY BY WHAT COLOUR IT IS — After Effects' Black & White:
/// as light as its lowest channel, and of what lies over that as much as
/// the two colours it is between are asked for.
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, 32,768 colours a case, on
/// eleven-colour-effects-join-the-fx-list).
library;

import 'argb_channels.dart';
import 'double_hexcone.dart';
import 'pixel_law.dart';
import 'wide_blend.dart';

final class BlackAndWhite implements PixelLaw {
  /// [shares] of reds, yellows, greens, cyans, blues and magentas, one of
  /// each its whole; the grey laid in the hue of [tint], an ARGB, where one
  /// is given.
  factory BlackAndWhite(List<double> shares, {int? tint}) {
    assert(shares.length == 6);
    return BlackAndWhite._([
      for (final share in shares) (share * wholeShare).round(),
      if (tint == null) 0 else _tinted | argbAsRgbWord(tint),
    ]);
  }

  BlackAndWhite._(this.words);

  static const int _tinted = 1 << 24;

  @override
  final List<int> words;

  @override
  PixelLawKind get kind => PixelLawKind.greys;

  @override
  WideColour through(int red, int green, int blue) {
    final colour = [red, green, blue];
    var (high, low) = (0, 0);
    for (var at = 1; at < 3; at += 1) {
      high = colour[at] > colour[high] ? at : high;
      low = colour[at] <= colour[low] ? at : low;
    }
    final (most, least) = (colour[high], colour[low]);
    final middle = red + green + blue - most - least;
    // Red, green and blue stand at the even places of the six, and the
    // colour with none of one of them opposite it.
    final over =
        _of(middle - least, words[(low * 2 + 3) % 6]) +
        _of(most - middle, words[high * 2]);
    final grey = (least + over).clamp(0, 65535);
    final tint = words[6];
    if (tint == 0) {
      return (red: grey, green: grey, blue: grey);
    }
    final [r, g, b] = withBlendLuminosity([
      for (final at in [0, 8, 16]) ((tint >> at) & 0xff) * 257,
    ], grey);
    return (red: r, green: g, blue: b);
  }

  static int _of(int part, int share) =>
      share < 0 ? -partOf(part, -share) : partOf(part, share);
}
