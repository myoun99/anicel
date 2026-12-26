import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_effect.dart';

import '../helpers/a_colour_drawn.dart';

/// What After Effects 2027 drew (검증 2026-12-23, on
/// eleven-colour-effects-join-the-fx-list), 16 bits a channel, of 255: the
/// lanes not named are as they are added.
///
/// ⛔An effect leaves this list as it is made by a formula of its own (card
/// effects-made-our-own-way): the_colour_effects_draw_by_their_formulas_test
/// holds it then.
///
/// The Channel Mixer's: on what-reads-round-a-pixel-joins-the-fx-list.
const _drawn = <ColourDrawn>[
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
    ((197, 74, 41), (138, 9.5, 60.8)),
    ((74, 197, 123), (97, 231, 167.4)),
    ((58, 99, 247), (34.8, 157, 158.2)),
    ((156, 189, 82), (143.8, 176.3, 146.2)),
    ((123, 132, 140), (98.6, 138.4, 135.2)),
    ((255, 16, 230), (111.8, 0, 101.6)),
  ]),
  (EffectKind.channelMixer, {
    'mixRedRed': 30,
    'mixRedGreen': 50,
    'mixRedBlue': 20,
    'mixRedConstant': 5,
    'monochrome': 1,
  }, [
    ((197, 74, 41), (117, 117, 117)),
    ((58, 99, 247), (129, 129, 129)),
    ((255, 16, 230), (143.2, 143.2, 143.2)),
  ]),
  (EffectKind.blackAndWhite, {}, [
    ((197, 74, 41), (110, 110, 110)),
    ((74, 197, 123), (133, 133, 133)),
    ((58, 99, 247), (112.2, 112.2, 112.2)),
    ((156, 189, 82), (139.6, 139.6, 139.6)),
    ((123, 132, 140), (130, 130, 130)),
  ]),
  (EffectKind.blackAndWhite, {
    'greyReds': 300,
    'greyYellows': -200,
    'greyGreens': 150,
    'greyCyans': -50,
    'greyBlues': 300,
    'greyMagentas': -200,
  }, [
    ((197, 74, 41), (255, 255, 255)),
    ((74, 197, 123), (160.5, 160.5, 160.5)),
    ((123, 132, 140), (142.5, 142.5, 142.5)),
  ]),
  (EffectKind.blackAndWhite, {
    'greyIsTinted': 1,
  }, [
    ((197, 74, 41), (123.3, 109.3, 77.3)),
    ((58, 99, 247), (125.5, 111.5, 79.5)),
    ((156, 189, 82), (152.9, 138.9, 106.9)),
  ]),
  (EffectKind.vibrance, {
    'vibranceAmount': 100,
  }, [
    ((197, 74, 41), (197.7, 65.2, 15.5)),
    ((74, 197, 123), (35.6, 199, 112.6)),
    ((58, 99, 247), (23.6, 86.7, 247.2)),
    ((156, 189, 82), (152.6, 191.7, 42.5)),
    ((123, 132, 140), (104.9, 126.6, 143.9)),
    // The darker, the less.
    ((58, 33, 16), (59.3, 30.6, 6.6)),
    ((33, 16, 49), (31.5, 7.7, 50.2)),
  ]),
  (EffectKind.vibrance, {
    'vibranceAmount': -100,
  }, [
    ((197, 74, 41), (194.1, 125.1, 115.8)),
    ((74, 197, 123), (132.5, 188.9, 150.1)),
    ((123, 132, 140), (121.2, 122, 122.8)),
    ((58, 33, 16), (52.5, 41.4, 36.4)),
    ((16, 41, 25), (31.3, 36.5, 32.8)),
  ]),
  // A hue between a skin's and not one, past 30 degrees and past 300.
  (EffectKind.vibrance, {
    'vibranceAmount': 50,
  }, [
    ((181, 156, 123), (182.6, 155.4, 118.5)),
    ((222, 140, 148), (223, 133.2, 142.3)),
  ]),
  (EffectKind.vibrance, {
    'vibranceAmount': 60,
    'vibranceSaturation': 30,
  }, [
    ((197, 74, 41), (213.4, 34.5, 0)),
    ((58, 99, 247), (14.4, 94.9, 255)),
    ((123, 132, 140), (113.3, 131.6, 146.6)),
  ]),
  (EffectKind.vibrance, {
    'vibranceSaturation': -100,
  }, [
    ((197, 74, 41), (126.3, 126.3, 126.3)),
    ((58, 99, 247), (89.5, 89.5, 89.5)),
  ]),
  (EffectKind.posterize, {}, [
    ((36, 36, 36), (0, 0, 0)),
    ((37, 37, 37), (42.5, 42.5, 42.5)),
    ((145, 73, 219), (127.5, 85, 255)),
  ]),
  // Two thirds of the way is the middle's last there.
  (EffectKind.posterize, {
    'posterizeLevel': 3,
  }, [
    ((170, 171, 84), (127.5, 255, 0)),
  ]),
  (EffectKind.posterize, {
    'posterizeLevel': 100,
  }, [
    ((2, 3, 50), (0, 2.6, 48.9)),
    ((51, 102, 253), (51.5, 100.5, 255)),
  ]),
  (EffectKind.shiftChannels, {
    'takeRedFrom': 7,
    'takeGreenFrom': 8,
    'takeBlueFrom': 9,
  }, [
    ((33, 33, 214), (175.3, 255, 0)),
  ]),
  // Its Channel at each of its words, in order.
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
    ((197, 74, 41), (86.5, 185.5, 164.6)),
    ((58, 99, 247), (135.5, 69.5, 121.2)),
    ((90, 90, 90), (75, 255, 255)),
    ((0, 255, 255), (127.5, 127.5, 127.5)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 5,
  }, [
    ((197, 74, 41), (41, 197, 164)),
    ((74, 197, 123), (197, 148, 74)),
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
    ((197, 74, 41), (168.5, 90.4, 69.5)),
    ((123, 132, 140), (12.5, 138.5, 250.5)),
    ((90, 90, 90), (180, 0, 0)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 8,
  }, [
    ((197, 74, 41), (58, 181, 214)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 9,
  }, [
    ((197, 74, 41), (238, 115, 82)),
    ((58, 99, 247), (105.8, 146.8, 255)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 10,
  }, [
    ((197, 74, 41), (36.6, 119.6, 226.7)),
    ((74, 197, 123), (168.7, 170.1, 13.4)),
  ]),
  (EffectKind.invert, {
    'invertChannel': 11,
  }, [
    ((197, 74, 41), (177.4, 94.4, 0)),
    ((58, 99, 247), (11.6, 147.4, 119.6)),
  ]),
  (EffectKind.invert, {
    'invertBlend': 25,
  }, [
    ((197, 74, 41), (92.8, 154.3, 170.8)),
  ]),
  (EffectKind.colorBalanceHls, {
    'hlsHue': 40,
    'hlsLightness': 20,
    'hlsSaturation': 30,
  }, [
    ((197, 74, 41), (222.5, 203.9, 69.9)),
    ((58, 99, 247), (165.2, 95.5, 250.5)),
    ((123, 132, 140), (131.2, 121.8, 190.6)),
    ((90, 90, 90), (123, 123, 123)),
  ]),
  (EffectKind.colorBalanceHls, {
    'hlsSaturation': -50,
  }, [
    ((197, 74, 41), (158, 96.5, 80)),
    ((0, 255, 255), (63.7, 191.2, 191.2)),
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
    ((2, 2, 2), (37, 51, 8)),
    ((9, 9, 9), (56, 52, 46)),
    ((40, 40, 40), (107, 58, 126)),
    ((90, 90, 90), (166, 74, 202)),
    ((128, 128, 128), (203, 89, 245)),
    ((180, 180, 180), (248, 113, 255)),
    ((230, 230, 230), (255, 139, 255)),
    ((253, 253, 253), (255, 152, 255)),
  ]),
  (EffectKind.gammaPedestalGain, {
    'blackStretch': 3,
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
    ((2, 2, 2), (74, 88, 22)),
    ((9, 9, 9), (91, 88, 84)),
    ((40, 40, 40), (113, 92, 126)),
    ((90, 90, 90), (166, 100, 202)),
    ((128, 128, 128), (203, 105, 245)),
    ((180, 180, 180), (248, 116, 255)),
    ((230, 230, 230), (255, 139, 255)),
    ((253, 253, 253), (255, 152, 255)),
  ]),
  (EffectKind.gammaPedestalGain, {
    'redGain': 1.5,
    'greenGain': 0.5,
    'blueGain': -1,
  }, [
    ((2, 2, 2), (3, 1, 0)),
    ((9, 9, 9), (14, 5, 0)),
    ((40, 40, 40), (60, 20, 0)),
    ((90, 90, 90), (135, 45, 0)),
    ((128, 128, 128), (192, 64, 0)),
    ((180, 180, 180), (255, 90, 0)),
    ((230, 230, 230), (255, 115, 0)),
    ((253, 253, 253), (255, 127, 0)),
  ]),
  (EffectKind.colorBalance, {
    'shadowRedBalance': 60,
    'shadowGreenBalance': -30,
    'shadowBlueBalance': 20,
    'midtoneRedBalance': -40,
    'midtoneGreenBalance': 50,
    'midtoneBlueBalance': 10,
    'highlightRedBalance': 30,
    'highlightGreenBalance': -20,
    'highlightBlueBalance': -70,
  }, [
    ((2, 2, 2), (2.7, 0, 1.2)),
    ((9, 9, 9), (11.5, 0, 6.2)),
    ((40, 40, 40), (48.5, 18.6, 32.6)),
    ((90, 90, 90), (105.7, 84, 80.2)),
    ((128, 128, 128), (148.2, 126.8, 118.6)),
    ((180, 180, 180), (205.8, 181.4, 173.2)),
    ((230, 230, 230), (255, 231, 227.4)),
    ((253, 253, 253), (255, 253.1, 252.8)),
  ]),
  (EffectKind.colorBalance, {
    'shadowRedBalance': 100,
    'shadowGreenBalance': 50,
    'shadowBlueBalance': 100,
    'midtoneRedBalance': 100,
    'midtoneGreenBalance': 100,
    'midtoneBlueBalance': 100,
    'highlightRedBalance': 100,
  }, [
    ((2, 2, 2), (22.5, 2.3, 3.4)),
    ((9, 9, 9), (125.2, 22.8, 33.9)),
    ((40, 40, 40), (181.7, 117.1, 132.5)),
    ((90, 90, 90), (222.6, 164.6, 176.5)),
    ((128, 128, 128), (243.1, 190.9, 199.9)),
    ((180, 180, 180), (255, 220.3, 225.5)),
    ((230, 230, 230), (255, 244.2, 245.9)),
    ((253, 253, 253), (255, 254.2, 254.3)),
  ]),
  (EffectKind.colorBalance, {
    'shadowRedBalance': 60,
    'shadowGreenBalance': -30,
    'shadowBlueBalance': 20,
    'midtoneRedBalance': -40,
    'midtoneGreenBalance': 50,
    'midtoneBlueBalance': 10,
    'highlightRedBalance': 30,
    'highlightGreenBalance': -20,
    'highlightBlueBalance': -70,
    'preserveLuminosity': 1,
  }, [
    ((8, 66, 82), (4.4, 0, 53)),
    ((41, 74, 197), (41.2, 0, 188.5)),
    ((74, 197, 123), (92.6, 241.9, 102.1)),
    ((107, 255, 140), (153.5, 255, 122.1)),
    ((156, 189, 82), (255, 228.6, 53)),
    ((206, 165, 181), (255, 186.6, 170)),
    ((247, 99, 58), (255, 39.6, 23.5)),
  ]),
  // Red's black past its white.
  (EffectKind.colorBalance, {
    'shadowRedBalance': -100,
    'shadowGreenBalance': 100,
    'highlightRedBalance': 100,
    'highlightGreenBalance': -100,
    'preserveLuminosity': 1,
  }, [
    ((36, 36, 36), (0, 36, 0)),
    ((60, 60, 60), (255, 60, 0)),
    ((108, 108, 108), (255, 108, 37.1)),
    ((144, 144, 144), (255, 144, 203.9)),
  ]),
  (EffectKind.colorBalance, {
    'highlightRedBalance': 100,
    'highlightBlueBalance': -50,
    'preserveLuminosity': 1,
  }, [
    ((41, 74, 197), (99.6, 92, 197)),
    ((74, 197, 123), (179.7, 245, 123)),
    ((156, 189, 82), (255, 235.1, 82)),
    ((247, 99, 58), (255, 123.1, 58)),
  ]),
  (EffectKind.colorBalance, {
    'shadowRedBalance': 60,
    'shadowBlueBalance': -20,
    'midtoneRedBalance': 80,
    'midtoneGreenBalance': -30,
    'midtoneBlueBalance': 10,
    'preserveLuminosity': 1,
  }, [
    ((2, 2, 2), (1.5, 0, 0)),
    ((9, 9, 9), (16.1, 0, 0)),
    ((40, 40, 40), (71.7, 0, 0)),
    ((90, 90, 90), (124.9, 16.2, 10.6)),
    ((128, 128, 128), (159, 54.1, 60.5)),
    ((180, 180, 180), (200.9, 124.8, 136.9)),
    ((230, 230, 230), (237.6, 208.4, 214.9)),
    ((253, 253, 253), (253.6, 251.2, 251.7)),
  ]),
];

void main() {
  test('each comes out as After Effects draws it', () {
    for (final drawn in _drawn) {
      // After Effects works a Gamma/Pedestal/Gain out in bytes.
      expectDrawn(
        drawn,
        within: drawn.$1 == EffectKind.gammaPedestalGain ? 1.0 : 0.35,
      );
    }
  });
}
