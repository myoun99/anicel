/// A COLOUR MOVED IN HLS, whatever it is — After Effects' Color Balance
/// (HLS), and its Invert of the hue, the lightness and the saturation, as
/// one pixel's law: its lightness, its hue and how far its channels lie
/// apart, each moved or turned over.
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, 32,768 colours a case, on
/// eleven-colour-effects-join-the-fx-list): within 0.03 of 255.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `hls.wgsl`, from the
/// same [HlsChange.words] (`double_hexcone.dart` has why).
library;

import 'double_hexcone.dart';
import 'pixel_law.dart';

/// The first word's bits: what of a colour is turned over.
const int _turnsHueOver = 1;
const int _turnsLightOver = 1 << 1;
const int _turnsChromaOver = 1 << 2;

/// A change in HLS as the engine runs it.
final class HlsChange implements PixelLaw {
  HlsChange._(this.words) : assert(words.length == 5);

  /// Color Balance (HLS): every colour's hue turned [hueDegrees], what is
  /// left of its way to white — or, below nothing, to black — [lightness]
  /// of it gone, and its [saturation] of the way to as strong as its
  /// lightness lets it be, or to a grey — −1…1 each. A grey stays one.
  factory HlsChange.moved({
    required double hueDegrees,
    required double lightness,
    required double saturation,
  }) => HlsChange._([
    0,
    hueTurnOf(hueDegrees),
    (lightness * wholeShare).round(),
    (saturation * wholeShare).round(),
    wholeShare,
  ]);

  /// Invert, of the [hue], the [lightness] and the [saturation] as many as
  /// are asked: the hue as far the other way round from red, what is light
  /// dark, and channels that lay together as far apart as the lightness
  /// lets them — [laid] of it over what was.
  factory HlsChange.turnedOver({
    required bool hue,
    required bool lightness,
    required bool saturation,
    required double laid,
  }) => HlsChange._([
    (hue ? _turnsHueOver : 0) |
        (lightness ? _turnsLightOver : 0) |
        (saturation ? _turnsChromaOver : 0),
    0,
    0,
    0,
    (laid * wholeShare).round(),
  ]);

  @override
  PixelLawKind get kind => PixelLawKind.hls;

  /// The change as `hls.wgsl` reads it (its head has the layout).
  @override
  final List<int> words;

  static const List<int> _black = [0, 0, 0];
  static const List<int> _white = [65535, 65535, 65535];

  @override
  WideColour through(int red, int green, int blue) {
    final [does, turn, light, chroma, laid] = words;
    final colour = [red, green, blue];
    final at = hlsOf(
      movedToward(colour, light < 0 ? _black : _white, light.abs()),
    );
    final hue = does & _turnsHueOver != 0 ? (hueTurn >> 1) - at.hue : at.hue;
    final lies = does & _turnsLightOver != 0 ? hlsWhite - at.light : at.light;
    final most = mostChroma(lies);
    final int apart;
    if (does & _turnsChromaOver != 0) {
      final over = 65535 - at.chroma;
      apart = over < most ? over : most;
    } else if (at.chroma == 0) {
      apart = 0;
    } else {
      apart = movedBy(
        at.chroma,
        chroma < 0 ? -at.chroma : most - at.chroma,
        chroma.abs(),
      );
    }
    final [r, g, b] = movedToward(
      colour,
      hlsColour((hue: (hue + turn) % hueTurn, light: lies, chroma: apart)),
      laid,
    );
    return (red: r, green: g, blue: b);
  }
}
