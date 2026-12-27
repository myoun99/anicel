/// EACH CHANNEL THROUGH A TABLE OF ITS OWN — a colour effect whose every
/// channel is answered by that channel alone: fx Levels, and those
/// `channel_curves.dart` bends a channel by.
///
/// ↩️Till 2026-12-26 it said here: 「🔬Read off After Effects 2027 (관제
/// 2026-12-22, 32,768 colours through six cases, on the-fx-list-grows-on-its-
/// laid-floor): 2.2 of 65535 apart at most, an input turned over and a
/// half-clear colour too.」 The sums are the same still.
///
/// 🚨INTEGERS ALONE FROM THE TABLES ON, STEP FOR STEP WITH THE ENGINE'S
/// `tables.wgsl`: the engine reads them over a picture and this over the
/// eyedropper's one pixel, from the same [ChannelTables.words], and the two
/// give the same number (the_engine_lays_levels_as_the_eyedropper_reads_them_test).
library;

import 'dart:typed_data';

import 'alike_maths.dart';
import 'channel_curves.dart' show ChannelCurve;
import 'pixel_law.dart';

/// One channel's levels, each a share of all there is, 0…1: what is in from
/// [inputBlack] to [inputWhite] spread over all of it, bent by [gamma], and
/// put from [outputBlack] to [outputWhite].
final class ChannelLevels {
  const ChannelLevels({
    this.inputBlack = 0,
    this.inputWhite = 1,
    this.gamma = 1,
    this.outputBlack = 0,
    this.outputWhite = 1,
  });

  final double inputBlack;
  final double inputWhite;
  final double gamma;
  final double outputBlack;
  final double outputWhite;

  /// What [value] comes out as, 0…1 both.
  double of(double value) {
    if (_plain) {
      return value;
    }
    final way = inputWhite - inputBlack;
    final share = way == 0
        ? (value < inputBlack ? 0.0 : 1.0)
        : ((value - inputBlack) / way).clamp(0.0, 1.0);
    return outputBlack + _bent(share) * (outputWhite - outputBlack);
  }

  /// Whether every value is what it is.
  bool get _plain =>
      inputBlack == 0 &&
      inputWhite == 1 &&
      gamma == 1 &&
      outputBlack == 0 &&
      outputWhite == 1;

  /// [share] to the power of one over [gamma] — of none, nothing but the
  /// whole.
  double _bent(double share) => switch (share) {
    0 || 1 => share,
    _ when gamma == 1 => share,
    _ when gamma <= 0 => 0,
    _ => alikePower(share, 1 / gamma),
  };
}

/// Red's, green's, blue's and the alpha's tables, as the engine reads them.
final class ChannelTables {
  /// Red, green and blue each bent by its curve of [_colours], the alpha as
  /// it is.
  ChannelTables.of(this._colours)
    : assert(_colours.length == 3),
      _alpha = _asItIs;

  /// The alpha bent by its curve, red, green and blue as they are.
  ChannelTables.ofAlpha(this._alpha)
    : _colours = const [_asItIs, _asItIs, _asItIs];

  /// fx Levels, each channel's own, and [all]'s over what red's, green's and
  /// blue's put: the whole picture's levels are laid on the picture the
  /// channels' make, so a cast taken out by them stays out however the whole
  /// is stretched after.
  ///
  /// ↩️Till 2026-12-26 it said here: 「🔬Its order, read off After Effects 2027
  /// (관제 2026-12-23, on levels-shadow-and-choker-join-the-fx-list): greys
  /// through red's own and the three's together lie 0.01 of 255 from this at
  /// most, and 27 the other way about.」 The order is the same still, and the
  /// reason above is what it is kept for since (유저: our own, on published
  /// formulas — card effects-made-our-own-way). ⚠️No source is told for it.
  ChannelTables.levels({
    required ChannelLevels all,
    required ChannelLevels red,
    required ChannelLevels green,
    required ChannelLevels blue,
    required ChannelLevels alpha,
  }) : _colours = [
         for (final own in [red, green, blue]) (value) => all.of(own.of(value)),
       ],
       _alpha = alpha.of;

  final List<ChannelCurve> _colours;
  final ChannelCurve _alpha;

  static double _asItIs(double value) => value;

  static const int _whole = 65535;
  static const int _tableWords = 128;

  /// The four as `tables.wgsl` reads them (its head has the layout).
  ///
  /// 🚨MADE WHERE THEY ARE FIRST READ, not with the effect's sample: a
  /// frame asks a chain how far it reaches and what it paints many times
  /// over, and lays it once. 🔬Four tables bent by a gamma take 0.1 ms
  /// (2026-12-23, compiled ahead).
  late final Uint32List words = _laid();

  Uint32List _laid() {
    final words = Uint32List(4 * _tableWords);
    void lay(int table, double Function(int at) out) {
      for (var at = 0; at < 256; at += 1) {
        words[table * _tableWords + (at >> 1)] |=
            _wide(out(at)) << ((at & 1) * 16);
      }
    }

    for (final (table, curve) in [..._colours, _alpha].indexed) {
      lay(table, (at) => curve(at / 255));
    }
    return words;
  }

  /// [share] of all there is on the engine's 16-bit scale.
  static int _wide(double share) =>
      (share * _whole).round().clamp(0, _whole);

  /// Whether what is clear comes out showing.
  bool get showsTheClear => _wide(_alpha(0)) > 0;

  /// One straight pixel through the four — a clear one as the black it is.
  WidePixel through(WidePixel pixel) {
    int colour(int table, int value) =>
        _through(table, pixel.alpha == 0 ? 0 : value);
    return (
      red: colour(0, pixel.red),
      green: colour(1, pixel.green),
      blue: colour(2, pixel.blue),
      alpha: _through(3, pixel.alpha),
    );
  }

  int _entry(int table, int at) =>
      (words[table * _tableWords + (at >> 1)] >> ((at & 1) * 16)) & 0xffff;

  int _through(int table, int value) {
    final at = value ~/ 257;
    final past = value - at * 257;
    if (past == 0) {
      return _entry(table, at);
    }
    final under = _entry(table, at) * (257 - past);
    return (under + _entry(table, at + 1) * past + 128) ~/ 257;
  }
}
