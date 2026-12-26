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
  // Of each light what its glass lets through: a Wratten 85 all of the red,
  // 0.632 of the green and 0.286 of the blue, a quarter as dense the fourth
  // root of each; and moved to as bright as it was, by the compositing
  // standard's weights (0.3, 0.59, 0.11).
  (EffectKind.photoFilter, {}, [
    ((197, 74, 41), (199.1, 73.4, 38.51)),
    ((74, 197, 123), (79.08, 195.6, 116.65)),
    ((58, 99, 247), (62.44, 99.97, 229.68)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterDensity': 100,
  }, [
    ((58, 99, 247), (74.26, 102.01, 186.5)),
    ((156, 189, 82), (173.14, 182.35, 70.9)),
  ]),
  (EffectKind.photoFilter, {
    'preserveLuminosity': 0,
  }, [
    ((123, 132, 140), (123, 127.52, 127.16)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterGlass': 3,
    'photoFilterDensity': 100,
    'preserveLuminosity': 0,
  }, [
    ((74, 197, 123), (44.55, 148.43, 123)),
    ((123, 132, 140), (77.16, 98.39, 140)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterGlass': 13,
    'photoFilterDensity': 100,
  }, [
    ((156, 189, 82), (229.89, 137.65, 155.89)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterGlass': 14,
    'photoFilterDensity': 100,
    'preserveLuminosity': 0,
  }, [
    ((200, 200, 200), (180.42, 146.47, 95.32)),
  ]),
  // A deep red at half its density holds a tenth of green and of blue.
  (EffectKind.photoFilter, {
    'photoFilterGlass': 15,
    'photoFilterDensity': 50,
    'preserveLuminosity': 0,
  }, [
    ((197, 74, 41), (197, 19.7, 7.31)),
  ]),
  // One of its own colour, which white shows as; and half of it.
  (EffectKind.photoFilter, {
    'photoFilterGlass': 20,
    'photoFilterColor': 0xFF3366E6 + 0.0,
    'photoFilterDensity': 100,
    'preserveLuminosity': 0,
  }, [
    ((156, 189, 82), (27.07, 73.54, 73.08)),
  ]),
  (EffectKind.photoFilter, {
    'photoFilterGlass': 20,
    'photoFilterColor': 0xFF3366E6 + 0.0,
    'photoFilterDensity': 50,
    'preserveLuminosity': 0,
  }, [
    ((156, 189, 82), (69.57, 119.31, 77.43)),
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
  // Each of the six the grey it is asked to be, a red of half the light as
  // much darker as it is (`black_and_white_test.dart`).
  (EffectKind.blackAndWhite, {}, [
    ((255, 0, 0), (102, 102, 102)),
    ((255, 255, 0), (153, 153, 153)),
    ((0, 255, 0), (102, 102, 102)),
    ((0, 255, 255), (153, 153, 153)),
    ((0, 0, 255), (51, 51, 51)),
    ((255, 0, 255), (204, 204, 204)),
    ((128, 0, 0), (47.2, 47.2, 47.2)),
    ((197, 74, 41), (91.4, 91.4, 91.4)),
    ((58, 99, 247), (92.5, 92.5, 92.5)),
    ((90, 90, 90), (90, 90, 90)),
    ((230, 200, 180), (192.7, 192.7, 192.7)),
  ]),
  (EffectKind.blackAndWhite, {
    'greyCyans': -120,
    'greyMagentas': 260,
  }, [
    ((0, 80, 90), (0, 0, 0)),
    ((120, 40, 110), (253.1, 253.1, 253.1)),
    ((197, 74, 41), (91.4, 91.4, 91.4)),
  ]),
  // In the hue of (225, 211, 179), as added.
  (EffectKind.blackAndWhite, {
    'greyIsTinted': 1,
  }, [
    ((0, 0, 0), (0, 0, 0)),
    ((90, 90, 90), (96, 89.5, 74.8)),
    ((197, 74, 41), (97.5, 90.9, 76)),
    ((255, 255, 255), (255, 255, 255)),
  ]),
  (EffectKind.vibrance, {
    'vibranceAmount': 100,
  }, [
    ((123, 132, 140), (115.4, 133.2, 148.9)),
    ((230, 200, 180), (239.9, 196.7, 167.6)),
    ((90, 90, 90), (90, 90, 90)),
  ]),
  (EffectKind.vibrance, {
    'vibranceAmount': -70,
  }, [
    ((197, 74, 41), (180.2, 89.7, 66)),
    ((74, 197, 123), (125.6, 186.1, 144.2)),
    ((58, 99, 247), (75.4, 109.9, 208.4)),
    ((123, 132, 140), (128.1, 131.1, 133.7)),
    ((255, 0, 0), (238.3, 62, 47.8)),
  ]),
  (EffectKind.vibrance, {
    'vibranceSaturation': -100,
  }, [
    ((197, 74, 41), (119.6, 119.6, 119.6)),
    ((74, 197, 123), (169.5, 169.5, 169.5)),
    ((58, 99, 247), (117.2, 117.2, 117.2)),
  ]),
  (EffectKind.vibrance, {
    'vibranceAmount': 40,
    'vibranceSaturation': 25,
  }, [
    ((123, 132, 140), (117.2, 132.9, 146.8)),
    ((230, 200, 180), (240.5, 196.5, 166.9)),
  ]),
  // Turned, lightened and strengthened in OKLab.
  (EffectKind.colorBalanceHls, {
    'hlsHue': 40,
    'hlsLightness': 20,
    'hlsSaturation': 30,
  }, [
    ((197, 74, 41), (193, 131.2, 0)),
    ((58, 99, 247), (180.9, 89.8, 251.9)),
    ((123, 132, 140), (152.9, 153.1, 164.7)),
    ((90, 90, 90), (120.4, 120.4, 120.4)),
  ]),
  (EffectKind.colorBalanceHls, {
    'hlsSaturation': -50,
  }, [
    ((197, 74, 41), (162, 101.9, 85.8)),
    ((0, 255, 255), (161.5, 240.5, 239.4)),
  ]),
  (EffectKind.colorBalanceHls, {
    'hlsHue': 197,
    'hlsLightness': -30,
  }, [
    ((123, 132, 140), (81.8, 78.2, 71.8)),
    ((0, 255, 255), (194.9, 112.2, 96.3)),
  ]),
  // A quarter of 255 is 63.75: a black lifted by all of it, and 128 by what
  // is left of that there, 31.75.
  (EffectKind.colorBalance, {
    'shadowRedBalance': 100,
    'shadowGreenBalance': -100,
    'shadowBlueBalance': 40,
  }, [
    ((0, 0, 0), (63.75, 0, 25.5)),
    ((128, 128, 128), (159.75, 96.25, 140.7)),
    ((255, 255, 255), (255, 255, 255)),
    ((197, 74, 41), (211.5, 28.75, 62.4)),
  ]),
  (EffectKind.colorBalance, {
    'midtoneRedBalance': 100,
    'midtoneGreenBalance': -100,
    'midtoneBlueBalance': 40,
  }, [
    ((0, 0, 0), (0, 0, 0)),
    ((128, 128, 128), (180.7, 64.3, 151.2)),
    ((255, 255, 255), (255, 255, 255)),
  ]),
  (EffectKind.colorBalance, {
    'highlightRedBalance': 100,
    'highlightGreenBalance': -100,
    'highlightBlueBalance': 40,
  }, [
    ((0, 0, 0), (0, 0, 0)),
    ((128, 128, 128), (160, 96, 140.8)),
    ((230, 230, 230), (255, 172.5, 253)),
  ]),
  (EffectKind.colorBalance, {
    'shadowRedBalance': 30,
    'shadowGreenBalance': -20,
    'shadowBlueBalance': 10,
    'midtoneRedBalance': 50,
    'midtoneBlueBalance': -40,
    'highlightRedBalance': -60,
    'highlightGreenBalance': 20,
    'highlightBlueBalance': 80,
  }, [
    ((0, 0, 0), (40.8, 0, 2)),
    ((40, 40, 40), (80.7, 31.3, 32.4)),
    ((128, 128, 128), (148.2, 128.1, 134.2)),
    ((230, 230, 230), (212.8, 240.3, 255)),
    ((197, 74, 41), (192.9, 68.7, 33.3)),
  ]),
  // Less what each three of them make a grey lighter by: the shadows',
  // −0.0720; the midtones', 0.0774; the highlights', 0.0732.
  (EffectKind.colorBalance, {
    'shadowRedBalance': 30,
    'shadowGreenBalance': -20,
    'shadowBlueBalance': 10,
    'midtoneRedBalance': 50,
    'midtoneBlueBalance': -40,
    'highlightRedBalance': -60,
    'highlightGreenBalance': 20,
    'highlightBlueBalance': 80,
    'preserveLuminosity': 1,
  }, [
    ((0, 0, 0), (43.3, 0, 3.2)),
    ((40, 40, 40), (79.3, 30.8, 31.3)),
    ((128, 128, 128), (143.7, 123.2, 129.5)),
    ((230, 230, 230), (207.6, 235.5, 255)),
    ((197, 74, 41), (187.8, 65.7, 32.2)),
  ]),
  (EffectKind.gammaPedestalGain, {
    'redGamma': 1.5,
    'redPedestal': 0.1,
    'redGain': 1.2,
    'greenGamma': 0.7,
    'greenPedestal': 0.2,
    'greenGain': 0.6,
    'blueGamma': 2,
    'bluePedestal': -0.1,
    'blueGain': 1.4,
  }, [
    // Red's black put at a tenth and its white at one and a fifth, and that
    // bent: 0.1 to the power of one over 1.5 is 0.2154.
    ((0, 0, 0), (54.9, 25.6, 0)),
    ((2, 2, 2), (58.1, 26.2, 0)),
    ((40, 40, 40), (107.2, 37.8, 93.8)),
    ((128, 128, 128), (191.8, 69.1, 206.1)),
    ((200, 200, 200), (248.6, 98.5, 255)),
  ]),
  // So many times at black, by the square of what is left of the way less
  // and less, and none at white: a half by a quarter of three times more.
  (EffectKind.gammaPedestalGain, {
    'blackStretch': 4,
    'greenPedestal': 0.2,
    'blueGain': 0.5,
  }, [
    ((0, 0, 0), (0, 148.9, 0)),
    ((2, 2, 2), (7.9, 152, 4)),
    ((40, 40, 40), (125.3, 196.3, 71)),
    ((128, 128, 128), (223.2, 226.5, 171.7)),
    ((255, 255, 255), (255, 255, 223.1)),
  ]),
  // A row of the three and white.
  (EffectKind.channelMixer, {
    'mixRedRed': 50,
    'mixRedGreen': 30,
    'mixRedBlue': -20,
    'mixRedConstant': 10,
    'mixGreenRed': -40,
    'mixGreenGreen': 120,
    'mixGreenBlue': 30,
    'mixGreenConstant': -5,
    'mixBlueRed': 0,
    'mixBlueGreen': 60,
    'mixBlueBlue': 40,
    'mixBlueConstant': 0,
  }, [
    ((197, 74, 41), (138, 9.55, 60.8)),
    ((74, 197, 123), (97, 230.95, 167.4)),
    ((58, 99, 247), (34.8, 156.95, 158.2)),
    ((255, 16, 230), (111.8, 0, 101.6)),
  ]),
  (EffectKind.channelMixer, {
    'mixRedRed': 30,
    'mixRedGreen': 50,
    'mixRedBlue': 20,
    'mixRedConstant': 5,
    'monochrome': 1,
  }, [
    ((197, 74, 41), (117.05, 117.05, 117.05)),
    ((58, 99, 247), (129.05, 129.05, 129.05)),
  ]),
  // Each channel and a number of its own, by each Operator in order; at the
  // end the fourth and the fifth come round where they are not clipped.
  (EffectKind.arithmetic, {
    'arithmeticOperator': 0,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (4, 0, 8)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 1,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (253, 202, 233)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 2,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (249, 202, 225)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 3,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (255, 202, 241)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 4,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (137, 0, 0)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 5,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (137, 54, 159)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 6,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (60, 74, 41)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 7,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (197, 128, 200)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 8,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (0, 74, 41)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 9,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (197, 0, 0)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 10,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (255, 0, 0)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 11,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (46.35, 37.15, 32.16)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 12,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
  }, [
    ((197, 74, 41), (210.65, 164.85, 208.84)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 3,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
    'clipResultValues': 0,
  }, [
    ((197, 74, 41), (1, 202, 241)),
  ]),
  (EffectKind.arithmetic, {
    'arithmeticOperator': 4,
    'redValue': 60,
    'greenValue': 128,
    'blueValue': 200,
    'clipResultValues': 0,
  }, [
    ((197, 74, 41), (137, 202, 97)),
  ]),
  // The step of so many a value falls in, of as many as far apart.
  (EffectKind.posterize, {}, [
    ((36, 37, 219), (0, 42.5, 255)),
    ((145, 73, 219), (127.5, 85, 255)),
  ]),
  (EffectKind.posterize, {
    'posterizeLevel': 3,
  }, [
    ((84, 85, 170), (0, 127.5, 255)),
  ]),
  (EffectKind.posterize, {
    'posterizeLevel': 100,
  }, [
    ((2, 3, 50), (0, 2.58, 48.94)),
    ((51, 102, 253), (51.52, 103.03, 255)),
  ]),
  // Its Channel at each of its words, in order: red, green and blue; each of
  // them; HLS, and each of its; YIQ, and each of its, by the FCC's figures.
  (EffectKind.invert, {}, [
    ((197, 74, 41), (58, 181, 214)),
    ((90, 90, 90), (165, 165, 165)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 1,
  }, [
    ((197, 74, 41), (58, 74, 41)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 2,
  }, [
    ((197, 74, 41), (197, 181, 41)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 3,
  }, [
    ((197, 74, 41), (197, 74, 214)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 4,
  }, [
    ((197, 74, 41), (95, 159.65, 177)),
    ((58, 99, 247), (110.5, 107.03, 94.5)),
    ((90, 90, 90), (165, 165, 165)),
    ((0, 255, 255), (127.5, 127.5, 127.5)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 5,
  }, [
    ((197, 74, 41), (41, 164, 197)),
    ((74, 197, 123), (197, 74, 148)),
    ((90, 90, 90), (90, 90, 90)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 6,
  }, [
    ((197, 74, 41), (214, 91, 58)),
    ((90, 90, 90), (165, 165, 165)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 7,
  }, [
    ((197, 74, 41), (160, 95.35, 78)),
    ((123, 132, 140), (16.5, 138.26, 246.5)),
    ((90, 90, 90), (90, 90, 90)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 8,
  }, [
    ((197, 74, 41), (58, 181, 214)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 9,
  }, [
    ((197, 74, 41), (237.97, 114.97, 81.97)),
    ((58, 99, 247), (105.77, 146.77, 255)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 10,
  }, [
    ((197, 74, 41), (36.58, 119.64, 226.7)),
    ((74, 197, 123), (168.67, 170.06, 13.41)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 11,
  }, [
    ((197, 74, 41), (177.45, 94.38, 0)),
    ((58, 99, 247), (11.58, 147.4, 119.57)),
  ]),
  // A quarter of what it was over it.
  (EffectKind.invert, {
    'invertBlend': 25,
  }, [
    ((197, 74, 41), (92.75, 154.25, 170.75)),
  ]),
  // A red is all reds: of the whole of cyan half goes, and of magenta half
  // comes back. One of half the light is 0.59987 of it as strong, and a grey
  // for the rest; a grey has none.
  (EffectKind.selectiveColor, {
    'inkMethod': 1,
    'redsCyan': 50,
    'redsMagenta': -50,
  }, [
    ((255, 0, 0), (127.5, 127.5, 0)),
    ((128, 0, 0), (51.52, 76.48, 0)),
    ((90, 90, 90), (90, 90, 90)),
    ((0, 255, 0), (0, 255, 0)),
  ]),
  // By what there is of each a red has no cyan to have more of.
  (EffectKind.selectiveColor, {
    'redsCyan': 50,
    'redsMagenta': -50,
    'redsBlack': -10,
  }, [
    ((255, 0, 0), (255, 153, 25.5)),
  ]),
  // White, black, and a grey half as light to look at as white, 0.4997.
  (EffectKind.selectiveColor, {
    'inkMethod': 1,
    'whitesYellow': 100,
    'neutralsBlack': 20,
    'blacksCyan': -100,
  }, [
    ((255, 255, 255), (255, 255, 0)),
    ((0, 0, 0), (255, 0, 0)),
    ((99, 99, 99), (48.2, 48, 48)),
  ]),
  // Each group asked alike is every colour asked: a tenth of all of an ink,
  // or of what there is of each — of 58, 181 and 214.
  (EffectKind.selectiveColor, {
    'inkMethod': 1,
    'redsCyan': 10,
    'yellowsCyan': 10,
    'greensCyan': 10,
    'cyansCyan': 10,
    'bluesCyan': 10,
    'magentasCyan': 10,
    'whitesCyan': 10,
    'neutralsCyan': 10,
    'blacksCyan': 10,
  }, [
    ((197, 74, 41), (171.5, 74, 41)),
    ((58, 99, 247), (32.5, 99, 247)),
    ((230, 230, 230), (204.5, 230, 230)),
  ]),
  (EffectKind.selectiveColor, {
    'redsBlack': 10,
    'yellowsBlack': 10,
    'greensBlack': 10,
    'cyansBlack': 10,
    'bluesBlack': 10,
    'magentasBlack': 10,
    'whitesBlack': 10,
    'neutralsBlack': 10,
    'blacksBlack': 10,
  }, [
    ((197, 74, 41), (191.2, 55.9, 19.6)),
    ((255, 255, 255), (255, 255, 255)),
  ]),
];

void main() {
  test('each comes out as its formula says', () {
    for (final drawn in _drawn) {
      expectDrawn(drawn, within: 0.35);
    }
  });
}
