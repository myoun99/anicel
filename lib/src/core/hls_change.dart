/// A COLOUR TURNED OVER IN HLS, whatever it is — fx Invert's hue, lightness
/// and saturation as one pixel's law (`double_hexcone.dart`): its hue to the
/// one across from it, its lightness to what was left of the way to white,
/// its saturation to what was left of the whole. The first two are what
/// becomes of a colour whose red, green and blue are turned over; and each,
/// turned over again, is what it was. A grey has no hue to be strong in, and
/// stays one.
///
/// ↩️As After Effects 2027 was read to do (2026-12-23) till 2026-12-26 (유저:
/// our own, on published formulas — card effects-made-our-own-way): a hue
/// went to one as far the other way round from red, a grey came out a red,
/// and a saturation turned over twice was not what it had been. fx Color
/// Balance (HLS) moved a colour by this too: it turns in OKLab now
/// (`ColorChange.ofAll`).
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

/// A turn in HLS as the engine runs it.
final class HlsChange implements PixelLaw {
  /// Of the [hue], the [lightness] and the [saturation] as many as are asked,
  /// [laid] of it over what was.
  HlsChange.turnedOver({
    required bool hue,
    required bool lightness,
    required bool saturation,
    required double laid,
  }) : words = [
         (hue ? _turnsHueOver : 0) |
             (lightness ? _turnsLightOver : 0) |
             (saturation ? _turnsChromaOver : 0),
         (laid * wholeShare).round(),
       ];

  @override
  PixelLawKind get kind => PixelLawKind.hls;

  /// The turn as `hls.wgsl` reads it (its head has the layout).
  @override
  final List<int> words;

  @override
  WideColour through(int red, int green, int blue) {
    final [does, laid] = words;
    final colour = [red, green, blue];
    final at = hlsOf(colour);
    // There is as much room at a lightness as at the one turned over.
    final [r, g, b] = movedToward(
      colour,
      hlsColour((
        hue: does & _turnsHueOver != 0
            ? (at.hue + (hueTurn >> 1)) % hueTurn
            : at.hue,
        light: does & _turnsLightOver != 0 ? hlsWhite - at.light : at.light,
        chroma: does & _turnsChromaOver != 0 && at.chroma > 0
            ? mostChroma(at.light) - at.chroma
            : at.chroma,
      )),
      laid,
    );
    return (red: r, green: g, blue: b);
  }
}
