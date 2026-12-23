import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/composite_effect_paint.dart';

import '../helpers/an_effect_sampled.dart';

/// (An effect and its lanes, what a pixel of each colour came out as.)
typedef _Drawn = (
  EffectKind,
  Map<String, double>,
  List<((int, int, int), (double, double, double))>,
);

/// What After Effects 2027 drew (검증 2026-12-23, on
/// eleven-colour-effects-join-the-fx-list), 16 bits a channel, of 255: the
/// lanes not named are as they are added.
///
/// Exposure's own channels are asked with the Master set and its Master with
/// a channel set: the other's lanes change nothing.
const _drawn = <_Drawn>[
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
  (EffectKind.threshold, {}, [
    ((206, 74, 197), (0, 0, 0)),
    ((49, 181, 58), (255, 255, 255)),
  ]),
  (EffectKind.threshold, {
    'thresholdLevel': 204,
  }, [
    ((214, 189, 255), (0, 0, 0)),
    ((255, 173, 230), (255, 255, 255)),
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
  (EffectKind.shiftChannels, {
    'takeRedFrom': 4,
    'takeGreenFrom': 5,
    'takeBlueFrom': 6,
  }, [
    ((25, 16, 8), (17.8, 20, 16.5)),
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
    ((2, 2, 2), (97.6, 0.5, 97.7)),
    ((9, 9, 9), (98, 3.3, 97.8)),
    ((40, 40, 40), (110.4, 21, 102.3)),
    ((90, 90, 90), (155.6, 57.9, 125.4)),
    ((128, 128, 128), (194.9, 89.9, 152.5)),
    ((180, 180, 180), (248, 137.7, 196.3)),
    ((230, 230, 230), (255, 187.1, 241.8)),
    ((253, 253, 253), (255, 210.8, 255)),
  ]),
  (EffectKind.exposure, {
    'masterOffset': -0.1,
  }, [
    ((2, 2, 2), (0, 0, 0)),
    ((9, 9, 9), (0, 0, 0)),
    ((40, 40, 40), (0, 0, 0)),
    ((90, 90, 90), (0, 0, 0)),
    ((128, 128, 128), (94, 94, 94)),
    ((180, 180, 180), (161.4, 161.4, 161.4)),
    ((230, 230, 230), (217.2, 217.2, 217.2)),
    ((253, 253, 253), (241.9, 241.9, 241.9)),
  ]),
  (EffectKind.exposure, {
    'masterExposure': 1,
    'masterOffset': 0.05,
    'masterGammaCorrection': 1.3,
    'redExposure': 3,
  }, [
    ((2, 2, 2), (97.6, 97.6, 97.6)),
    ((9, 9, 9), (98, 98, 98)),
    ((40, 40, 40), (110.4, 110.4, 110.4)),
    ((90, 90, 90), (155.6, 155.6, 155.6)),
    ((128, 128, 128), (194.9, 194.9, 194.9)),
    ((180, 180, 180), (248, 248, 248)),
    ((230, 230, 230), (255, 255, 255)),
    ((253, 253, 253), (255, 255, 255)),
  ]),
  (EffectKind.exposure, {
    'masterExposure': 1,
    'masterOffset': 0.05,
    'masterGammaCorrection': 1.3,
    'bypassLinearLight': 1,
  }, [
    ((2, 2, 2), (31.4, 31.4, 31.4)),
    ((9, 9, 9), (50.1, 50.1, 50.1)),
    ((40, 40, 40), (117.1, 117.1, 117.1)),
    ((90, 90, 90), (205.6, 205.6, 205.6)),
    ((128, 128, 128), (255, 255, 255)),
    ((180, 180, 180), (255, 255, 255)),
    ((230, 230, 230), (255, 255, 255)),
    ((253, 253, 253), (255, 255, 255)),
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
    for (final (kind, lanes, drawn) in _drawn) {
      final effect = fx(kind, lanes);
      // After Effects works a Gamma/Pedestal/Gain out in bytes.
      final within = kind == EffectKind.gammaPedestalGain ? 1.0 : 0.35;
      for (final ((red, green, blue), (r, g, b)) in drawn) {
        final out = pixelThroughChain(
          [effect],
          red: red,
          green: green,
          blue: blue,
          alpha: 90,
          on: const (paper: CanvasSize(width: 8, height: 8), x: 0, y: 0),
        );
        final reason = '${kind.label} $lanes of ($red, $green, $blue)';
        expect(out.red, closeTo(r, within), reason: reason);
        expect(out.green, closeTo(g, within), reason: reason);
        expect(out.blue, closeTo(b, within), reason: reason);
        expect(out.alpha, 90, reason: reason);
      }
    }
  });
}
