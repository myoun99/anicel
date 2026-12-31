/// EACH CHANNEL THROUGH A TABLE OF ITS OWN — a colour effect whose every
/// channel is answered by that channel alone: fx Levels, and those
/// `channel_curves.dart` bends a channel by.
///
/// ↩️Till 2026-12-26 it said here: 「🔬Read off After Effects 2027 (관제
/// 2026-12-22, 32,768 colours through six cases, on the-fx-list-grows-on-its-
/// laid-floor): 2.2 of 65535 apart at most, an input turned over and a
/// half-clear colour too.」 A channel's own sums are the same still — a range
/// spread and bent by a power is what levels are (Gonzalez and Woods,
/// "Digital Image Processing" §3.2) —, and the order of a channel's and the
/// whole's is not ([ChannelTables.wholeAndEach]).
///
/// 🚨INTEGERS ALONE FROM THE TABLES ON, STEP FOR STEP WITH THE ENGINE'S
/// `tables.wgsl`: the engine reads them over a picture and this over the
/// eyedropper's one pixel, from the same [ChannelTables.words], and the two
/// give the same number (the_engine_lays_levels_as_the_eyedropper_reads_them_test).
library;

import 'dart:math' as math;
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
  ChannelTables.of(this._colours, {this.inWholeBytes = false})
    : assert(_colours.length == 3),
      _alpha = _asItIs;

  /// The alpha bent by its curve, red, green and blue as they are.
  ChannelTables.ofAlpha(this._alpha)
    : _colours = const [_asItIs, _asItIs, _asItIs],
      inWholeBytes = false;

  /// fx Levels and Curves: [all]'s first, and red's, green's and blue's own
  /// over what that puts. The whole sets where the picture's black and white
  /// lie, and a channel is trimmed from there: what one is told to come out
  /// between is what it comes out between, wherever the whole stands, and
  /// moving the whole's never undoes it.
  ///
  /// ↩️Till 2026-12-28 it was the other way about. Till the 26th it said here:
  /// 「🔬Its order, read off After Effects 2027 (관제 2026-12-23, on levels-
  /// shadow-and-choker-join-the-fx-list): greys through red's own and the
  /// three's together lie 0.01 of 255 from this at most, and 27 the other way
  /// about.」 No source had it so, nor has one this: it is the app's own, for
  /// the reason above (🗣️유저 12-28, card effects-made-our-own-way-Q1).
  ChannelTables.wholeAndEach({
    required ChannelCurve all,
    required ChannelCurve red,
    required ChannelCurve green,
    required ChannelCurve blue,
    required ChannelCurve alpha,
  }) : _colours = [
         for (final own in [red, green, blue]) (value) => own(all(value)),
       ],
       _alpha = alpha,
       inWholeBytes = false;

  final List<ChannelCurve> _colours;
  final ChannelCurve _alpha;

  /// Whether a red, green or blue is counted as the byte it is nearest — a
  /// sum of bytes, its bits' among them, has nothing between two of them —
  /// or, a curve, lies as far between two entries as between their bytes.
  final bool inWholeBytes;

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
    for (final (table, curve) in [..._colours, _alpha].indexed) {
      for (var at = 0; at < 256; at += 1) {
        words[table * _tableWords + (at >> 1)] |=
            _entry(curve, at) << ((at & 1) * 16);
      }
    }
    return words;
  }

  /// The number [curve]'s table has [at] a byte.
  static int _entry(ChannelCurve curve, int at) => _wide(curve(at / 255));

  /// [share] of all there is on the engine's 16-bit scale.
  static int _wide(double share) =>
      (share * _whole).round().clamp(0, _whole);

  /// Whether what is clear comes out showing.
  bool get showsTheClear => _entry(_alpha, 0) > 0;

  /// How opaque a pixel may be and come out clear, of 1: as far as the
  /// entries say so one after another.
  late final double clearUpTo = () {
    final shows = Iterable<int>.generate(
      256,
    ).firstWhere((at) => _entry(_alpha, at) > 0, orElse: () => 256);
    return math.max(0, shows - 1) / 255;
  }();

  /// One straight pixel through the four — a clear one as the black it is.
  ///
  /// ⚡THE TWO ENTRIES A CHANNEL IT LIES BETWEEN ARE WORKED OUT, AND NO TABLE
  /// IS LAID: the dropper asks one pixel of a chain sampled anew each time.
  /// ↩️It read them off [words], a thousand entries laid for eight. 🔬A pick
  /// through an Exposure took 0.23 ms and one through Levels 0.026, a row
  /// (2026-12-28, Surface, `flutter test`).
  WidePixel through(WidePixel pixel) {
    int colour(int channel, int value) {
      final own = pixel.alpha == 0 ? 0 : value;
      return _through(
        _colours[channel],
        inWholeBytes ? (own + 128) ~/ 257 * 257 : own,
      );
    }

    return (
      red: colour(0, pixel.red),
      green: colour(1, pixel.green),
      blue: colour(2, pixel.blue),
      alpha: _through(_alpha, pixel.alpha),
    );
  }

  static int _through(ChannelCurve curve, int value) {
    final at = value ~/ 257;
    final past = value - at * 257;
    if (past == 0) {
      return _entry(curve, at);
    }
    final under = _entry(curve, at) * (257 - past);
    return (under + _entry(curve, at + 1) * past + 128) ~/ 257;
  }
}
