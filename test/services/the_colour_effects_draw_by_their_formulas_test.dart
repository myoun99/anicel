import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_effect.dart';

import '../helpers/a_colour_drawn.dart';

/// What each effect's formula gives of a colour, of 255, worked in doubles
/// apart from the app's code: light by sRGB's curve (IEC 61966-2-1),
/// brightness by Rec. 709's weights. The lanes not named are as they are
/// added.
///
/// Exposure's own channels are asked with the Master set and its Master with
/// a channel set: the other's lanes change nothing.
const _drawn = <ColourDrawn>[
  // (light · 2^exposure + offset)^(1 / gamma): 128 is 0.21586 of the light,
  // 0.48172 so exposed, 0.57018 bent, and 198.85 shown.
  (EffectKind.exposure, {
    'exposureChannels': 1,
    'masterExposure': 3,
    'redExposure': 1,
    'redOffset': 0.05,
    'redGammaCorrection': 1.3,
    'greenExposure': -0.5,
    'greenGammaCorrection': 0.8,
    'blueOffset': 0.1,
  }, [
    ((2, 2, 2), (89.76, 0.2, 89.3)),
    ((9, 9, 9), (92.45, 1.33, 90.21)),
    ((40, 40, 40), (111.39, 16.17, 97.65)),
    ((90, 90, 90), (159.47, 54.46, 124.2)),
    ((128, 128, 128), (198.85, 87.04, 152.41)),
    ((180, 180, 180), (251.75, 135.25, 196.7)),
    ((230, 230, 230), (255, 184.79, 242.41)),
    ((253, 253, 253), (255, 208.48, 255)),
  ]),
  (EffectKind.exposure, {
    'masterOffset': -0.1,
  }, [
    ((40, 40, 40), (0, 0, 0)),
    ((90, 90, 90), (7.39, 7.39, 7.39)),
    ((128, 128, 128), (95.56, 95.56, 95.56)),
    ((253, 253, 253), (241.32, 241.32, 241.32)),
  ]),
  (EffectKind.exposure, {
    'masterExposure': 1,
    'masterOffset': 0.05,
    'masterGammaCorrection': 1.3,
    'redExposure': 3,
  }, [
    ((2, 2, 2), (89.76, 89.76, 89.76)),
    ((90, 90, 90), (159.47, 159.47, 159.47)),
    ((180, 180, 180), (251.75, 251.75, 251.75)),
    ((230, 230, 230), (255, 255, 255)),
  ]),
  // Not in light: 90 is 0.35294, 0.75588 so exposed, 0.80631 bent.
  (EffectKind.exposure, {
    'masterExposure': 1,
    'masterOffset': 0.05,
    'masterGammaCorrection': 1.3,
    'bypassLinearLight': 1,
  }, [
    ((2, 2, 2), (31.4, 31.4, 31.4)),
    ((9, 9, 9), (50.1, 50.1, 50.1)),
    ((40, 40, 40), (117.13, 117.13, 117.13)),
    ((90, 90, 90), (205.61, 205.61, 205.61)),
    ((128, 128, 128), (255, 255, 255)),
  ]),
  // Of white's X, Y and Z under D50, by Lindbloom's matrices.
  (EffectKind.photoFilter, {}, [
    ((197, 74, 41), (196.8, 73.66, 43.34)),
    ((74, 197, 123), (92.66, 189.29, 113.49)),
    ((58, 99, 247), (84.04, 90.79, 220.04)),
    ((156, 189, 82), (164.26, 185.25, 79.6)),
    ((123, 132, 140), (131.28, 129.44, 131.15)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterDensity': 100,
  }, [
    ((197, 74, 41), (211.86, 62.44, 62.44)),
    ((58, 99, 247), (169.98, 79.7, 45.09)),
    ((156, 189, 82), (201.83, 169.43, 62)),
  ]),
  (EffectKind.photoFilter, {
    'preserveLuminosity': 0,
  }, [
    ((74, 197, 123), (84.39, 181.02, 105.22)),
    ((123, 132, 140), (121.88, 120.05, 121.75)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterGlass': 3,
    'photoFilterDensity': 100,
    'preserveLuminosity': 0,
  }, [
    ((74, 197, 123), (0, 80.6, 169.53)),
    ((58, 99, 247), (0, 57.95, 255)),
    ((123, 132, 140), (0, 53.64, 176.8)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterGlass': 11,
    'photoFilterDensity': 100,
    'preserveLuminosity': 0,
  }, [
    ((197, 74, 41), (84.01, 0, 48.5)),
    ((156, 189, 82), (69.68, 38.88, 93.52)),
    ((123, 132, 140), (0, 24.27, 126.95)),
  ]),
  // Its red past white, cut there before the brightness is kept.
  (EffectKind.photoFilter, {
    'photoFilterGlass': 15,
    'photoFilterDensity': 100,
  }, [
    ((197, 74, 41), (225.13, 55.4, 64.07)),
    ((58, 99, 247), (204.38, 59.16, 61.44)),
    ((156, 189, 82), (255, 129.76, 129.76)),
  ]),
  // A dark glass, of white's Y a sixtieth.
  (EffectKind.photoFilter, {
    'photoFilterGlass': 16,
    'photoFilterDensity': 100,
    'preserveLuminosity': 0,
  }, [
    ((200, 200, 200), (0, 24.32, 160.5)),
    ((255, 255, 255), (0, 34.18, 205.35)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterGlass': 19,
    'photoFilterDensity': 100,
    'preserveLuminosity': 0,
  }, [
    ((197, 74, 41), (93.42, 71.74, 21.58)),
    ((74, 197, 123), (0, 140.47, 83.42)),
    ((123, 132, 140), (0, 98.18, 95.18)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterGlass': 20,
    'photoFilterColor': 0xFF3366E6 + 0.0,
    'photoFilterDensity': 100,
    'preserveLuminosity': 0,
  }, [
    ((58, 99, 247), (0, 43.28, 212.83)),
    ((156, 189, 82), (67.98, 73.03, 89.9)),
    ((123, 132, 140), (0, 49.58, 124.8)),
  ]),
  // As bright as 110.9 and as 144.1.
  (EffectKind.threshold, {}, [
    ((206, 74, 197), (0, 0, 0)),
    ((49, 181, 58), (255, 255, 255)),
  ]),
  // As 194.5 and as 219.7.
  (EffectKind.threshold, {
    'thresholdLevel': 204,
  }, [
    ((255, 173, 230), (0, 0, 0)),
    ((173, 230, 255), (255, 255, 255)),
  ]),
  (EffectKind.threshold, {
    'thresholdLevel': 255,
  }, [
    ((255, 255, 255), (255, 255, 255)),
    ((255, 255, 247), (0, 0, 0)),
  ]),
  (EffectKind.threshold, {
    'thresholdLevel': 0,
  }, [
    ((0, 0, 0), (0, 0, 0)),
    ((0, 0, 8), (255, 255, 255)),
  ]),
  // As bright as 17.33, its hue 28.24 of 360 degrees, its lightness half way
  // between its least and its most.
  (EffectKind.shiftChannels, {
    'takeRedFrom': 4,
    'takeGreenFrom': 5,
    'takeBlueFrom': 6,
  }, [
    ((25, 16, 8), (17.33, 20, 16.5)),
  ]),
  // 181 apart of the 247 it could be.
  (EffectKind.shiftChannels, {
    'takeRedFrom': 7,
    'takeGreenFrom': 8,
    'takeBlueFrom': 9,
  }, [
    ((33, 33, 214), (186.86, 255, 0)),
  ]),
  // Black to blue and white to (128, 64, 32), all the way: green is 0.7152
  // of it.
  (EffectKind.tint, {
    'mapBlackTo': 0xFF0000FF + 0.0,
    'mapWhiteTo': 0xFF804020 + 0.0,
  }, [
    ((0, 255, 0), (91.55, 45.77, 95.51)),
    ((197, 74, 41), (49.08, 24.54, 169.5)),
  ]),
];

void main() {
  test('each comes out as its formula says', () {
    for (final drawn in _drawn) {
      expectDrawn(drawn, within: 0.35);
    }
  });
}
