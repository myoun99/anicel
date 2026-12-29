import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/effect_operation.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// (An effect, its lanes, its points — the paper's middle where none is
/// named —, where some pixels are read from: a pixel by its middle, from the
/// middle of the picture's first.)
typedef _Drawn = (
  EffectKind,
  Map<String, double>,
  Map<String, (double, double)>,
  List<((int, int), (double, double))>,
);

/// Where the published formulas have each pixel read from, worked out in
/// doubles apart from the app's code (card effects-made-our-own-way,
/// 2026-12-26): the swirl of glfx.js, Snell's refraction through a drop, a
/// damped wave, an equidistant fisheye, polar coordinates, a mirror, a
/// projective map, a scale turned and skewed, mean value coordinates, a wall
/// of tiles and the net of a bicubic patch. The lanes not named are as they
/// are added.
///
/// ↩️Where After Effects 2027 was read to take them from, till that day.
const _square = <_Drawn>[
  (EffectKind.twirl, {'twirlAngle': 90}, {}, [
    ((140, 121), (128.12, 113.42)),
    ((150, 140), (152.79, 122.71)),
    ((110, 98), (98.34, 109.44)),
    ((180, 90), (178.45, 87.92)),
    ((100, 160), (111.30, 166.87)),
    ((64, 107), (63.47, 108.72)),
  ]),
  (EffectKind.twirl, {'twirlAngle': -360, 'twirlRadius': 60}, {}, [
    ((140, 121), (127.38, 113.41)),
    ((150, 140), (131.31, 102.04)),
    ((90, 60), (194.35, 88.86)),
    ((30, 128), (61.91, 55.35)),
    ((200, 220), (164.27, 239.13)),
    ((110, 98), (123.62, 161.58)),
  ]),
  (
    EffectKind.twirl,
    {'twirlAngle': 45, 'twirlRadius': 100},
    {'twirlCenter': (60, 100)},
    [
      ((140, 121), (142.44, 91.48)),
      ((150, 140), (157.86, 111.95)),
      ((90, 60), (66.88, 50.14)),
      ((30, 128), (49.40, 139.26)),
      ((200, 220), (207.00, 211.32)),
      ((110, 98), (102.95, 73.71)),
    ],
  ),
  (
    EffectKind.transform,
    {'scaleHeight': 60, 'transformRotation': 30},
    {'transformPosition': (140, 110)},
    [
      ((140, 121), (137.81, 143.68)),
      ((150, 140), (168.07, 162.77)),
      ((110, 98), (75.34, 135.48)),
      ((180, 90), (169.71, 65.60)),
      ((100, 160), (112.57, 233.31)),
      ((64, 107), (16.44, 186.81)),
    ],
  ),
  (
    EffectKind.transform,
    {
      'uniformScale': 0,
      'scaleHeight': 150,
      'scaleWidth': 80,
      'skew': 30,
      'skewAxis': 20,
      'transformRotation': 40,
    },
    {},
    [
      ((140, 121), (125.52, 116.14)),
      ((150, 140), (148.55, 121.00)),
      ((110, 98), (91.01, 121.16)),
      ((180, 90), (108.79, 73.89)),
      ((100, 160), (150.38, 162.99)),
      ((64, 107), (83.14, 154.38)),
    ],
  ),
  (EffectKind.transform, {'skew': -45}, {'transformAnchor': (100, 150)}, [
    ((140, 121), (112.00, 155.50)),
    ((150, 140), (122.00, 184.50)),
    ((110, 98), (82.00, 102.50)),
    ((180, 90), (152.00, 164.50)),
    ((100, 160), (72.00, 154.50)),
    ((64, 107), (36.00, 65.50)),
  ]),
  (EffectKind.spherize, {'sphereRadius': 80}, {}, [
    ((140, 121), (134.42, 123.90)),
    ((150, 140), (142.30, 135.72)),
    ((110, 98), (114.43, 105.46)),
    ((180, 90), (178.93, 90.76)),
    ((100, 160), (104.66, 154.50)),
  ]),
  (EffectKind.spherize, {'sphereRadius': 200}, {'sphereCenter': (60, 90)}, [
    ((140, 121), (119.87, 113.12)),
    ((150, 140), (133.70, 130.90)),
    ((90, 60), (77.06, 72.51)),
    ((30, 128), (41.90, 112.47)),
    ((110, 98), (90.12, 94.65)),
    ((60, 100), (59.75, 94.80)),
  ]),
  (EffectKind.bulge, {'bulgeWidth': 90}, {}, [
    ((140, 121), (134.52, 123.85)),
    ((150, 140), (142.89, 136.05)),
    ((110, 98), (111.86, 101.14)),
    ((100, 160), (101.45, 158.28)),
  ]),
  (EffectKind.bulge, {..._wide80, 'bulgeHeight': -1}, {}, [
    ((140, 121), (145.58, 118.10)),
    ((150, 140), (157.70, 144.28)),
    ((110, 98), (105.57, 90.54)),
    ((180, 90), (181.07, 89.24)),
    ((100, 160), (95.34, 165.50)),
  ]),
  (EffectKind.bulge, {..._wide80, 'bulgeHeight': 3}, {}, [
    ((140, 121), (123.26, 129.71)),
    ((150, 140), (126.89, 127.16)),
    ((110, 98), (123.28, 120.39)),
    ((180, 90), (176.79, 92.29)),
    ((100, 160), (113.97, 143.49)),
    ((64, 107), (66.58, 107.83)),
  ]),
  (EffectKind.bulge, {..._wide80, 'taperRadius': 60}, {}, [
    ((140, 121), (134.42, 123.90)),
    ((150, 140), (142.49, 135.83)),
    ((110, 98), (113.79, 104.39)),
    ((100, 160), (103.18, 156.25)),
  ]),
  (
    EffectKind.ripple,
    {'rippleRadius': 50, 'rippleWidth': 30, 'ripplePhase': 90},
    {},
    [
      ((140, 121), (139.06, 120.06)),
      ((150, 140), (152.88, 142.88)),
      ((110, 98), (107.68, 95.68)),
      ((180, 90), (178.97, 88.97)),
      ((100, 160), (98.85, 158.85)),
      ((64, 107), (62.83, 105.83)),
    ],
  ),
  (
    EffectKind.ripple,
    {'rippleRadius': 80, 'rippleWidth': 40, 'rippleConversion': 1},
    {'rippleCenter': (90, 150)},
    [
      ((140, 121), (136.71, 122.86)),
      ((150, 140), (146.35, 140.57)),
      ((30, 128), (32.98, 129.08)),
      ((110, 98), (108.84, 100.90)),
      ((60, 100), (61.91, 103.20)),
      ((100, 160), (96.12, 156.12)),
    ],
  ),
  (EffectKind.waveWarp, {..._waves}, {}, [
    ((140, 121), (140.00, 112.61)),
    ((200, 220), (200.00, 211.61)),
    ((110, 98), (110.00, 106.39)),
    ((100, 160), (100.00, 168.91)),
    ((222, 128), (222.00, 137.66)),
    ((20, 30), (20.00, 21.61)),
  ]),
  (EffectKind.waveWarp, {..._waves, 'waveDirection': 30}, {}, [
    ((140, 121), (135.69, 118.51)),
    ((150, 140), (141.44, 135.06)),
    ((90, 60), (95.89, 63.40)),
    ((30, 128), (24.88, 125.05)),
    ((240, 10), (246.92, 14.00)),
    ((60, 100), (57.14, 98.35)),
  ]),
  (
    EffectKind.waveWarp,
    {..._waves, 'waveDirection': 330, 'wavePhase': 70},
    {},
    [
      ((140, 121), (131.41, 125.96)),
      ((150, 140), (154.53, 137.38)),
      ((90, 60), (93.54, 57.96)),
      ((30, 128), (25.57, 130.56)),
      ((200, 220), (192.72, 224.21)),
      ((110, 98), (116.95, 93.99)),
    ],
  ),
  (
    EffectKind.waveWarp,
    {..._waves, 'waveDirection': 45, 'wavePinning': 1},
    {},
    [
      ((140, 121), (133.02, 114.02)),
      ((150, 140), (145.23, 135.23)),
      ((90, 60), (84.37, 54.37)),
      ((30, 128), (33.00, 131.00)),
      ((200, 220), (204.48, 224.48)),
      ((110, 98), (104.51, 92.51)),
    ],
  ),
  (EffectKind.waveWarp, {..._waves, 'wavePinning': 2}, {}, [
    ((200, 220), (200.00, 211.61)),
    ((110, 98), (110.00, 103.09)),
    ((100, 160), (100.00, 167.09)),
    ((222, 128), (222.00, 137.66)),
    ((20, 30), (20.00, 21.61)),
    ((128, 200), (128.00, 192.23)),
  ]),
  (EffectKind.waveWarp, {..._waves, 'wavePinning': 7}, {}, [
    ((140, 121), (140.00, 112.61)),
    ((200, 220), (200.00, 214.67)),
    ((110, 98), (110.00, 106.39)),
    ((100, 160), (100.00, 168.91)),
    ((222, 128), (222.00, 137.66)),
    ((20, 30), (20.00, 25.70)),
  ]),
  (EffectKind.opticsCompensation, {'fieldOfView': 60}, {}, [
    ((90, 60), (88.70, 57.66)),
    ((30, 128), (24.48, 128.03)),
    ((200, 220), (206.16, 227.85)),
    ((60, 100), (57.93, 99.16)),
    ((180, 90), (181.25, 89.10)),
    ((222, 128), (227.01, 128.03)),
  ]),
  (
    EffectKind.opticsCompensation,
    {'fieldOfView': 90, 'reverseLensDistortion': 1},
    {'viewCenter': (150, 100)},
    [
      ((150, 140), (149.99, 139.20)),
      ((90, 60), (93.42, 62.27)),
      ((30, 128), (47.10, 123.92)),
      ((200, 220), (192.07, 201.07)),
      ((110, 98), (110.75, 98.03)),
      ((240, 10), (226.33, 23.52)),
    ],
  ),
  (
    EffectKind.polarCoordinates,
    {'polarInterpolation': 100, 'polarConversion': 0},
    {},
    [
      ((140, 121), (211.04, 27.68)),
      ((150, 140), (170.84, 50.98)),
      ((90, 60), (20.16, 153.93)),
      ((30, 128), (63.71, 194.50)),
      ((200, 220), (154.59, 234.55)),
      ((110, 98), (21.31, 68.10)),
    ],
  ),
  (
    EffectKind.polarCoordinates,
    {'polarInterpolation': 50, 'polarConversion': 0},
    {},
    [
      ((140, 121), (175.52, 74.34)),
      ((150, 140), (160.42, 95.49)),
      ((90, 60), (55.08, 106.97)),
      ((30, 128), (46.85, 161.25)),
      ((200, 220), (177.29, 227.28)),
      ((110, 98), (65.66, 83.05)),
    ],
  ),
  (
    EffectKind.polarCoordinates,
    {'polarInterpolation': 100, 'polarConversion': 1},
    {},
    [
      ((140, 121), (145.85, 185.41)),
      ((150, 140), (164.35, 187.31)),
      ((90, 60), (103.43, 145.82)),
      ((30, 128), (83.77, 80.43)),
      ((200, 220), (235.36, 104.67)),
      ((110, 98), (106.99, 172.28)),
    ],
  ),
  (EffectKind.offset, {}, {'shiftCenterTo': (40.3, 199.6)}, [
    ((140, 121), (227.70, 49.40)),
    ((150, 140), (237.70, 68.40)),
    ((90, 60), (177.70, 244.40)),
    ((30, 128), (117.70, 56.40)),
    ((200, 220), (31.70, 148.40)),
    ((110, 98), (197.70, 26.40)),
  ]),
  (EffectKind.mirror, {'mirrorAngle': 30}, {'mirrorCenter': (128, 128)}, [
    ((140, 121), (126.88, 113.42)),
    ((150, 140), (105.42, 114.26)),
    ((200, 220), (11.14, 110.96)),
    ((180, 90), (133.73, 63.28)),
    ((222, 128), (79.82, 45.91)),
    ((128, 200), (64.46, 163.32)),
  ]),
  (EffectKind.mirror, {'mirrorAngle': 225}, {'mirrorCenter': (120.5, 140)}, [
    ((90, 60), (199.50, 169.50)),
    ((30, 128), (131.50, 229.50)),
    ((110, 98), (161.50, 149.50)),
    ((240, 10), (249.50, 19.50)),
    ((60, 100), (159.50, 199.50)),
    ((20, 30), (229.50, 239.50)),
  ]),
  (
    EffectKind.cornerPin,
    {},
    {
      'pinUpperLeft': (60, 50),
      'pinUpperRight': (180, 70),
      'pinLowerRight': (200, 170),
      'pinLowerLeft': (70, 190),
    },
    [
      ((140, 121), (132.34, 138.64)),
      ((150, 140), (147.63, 180.24)),
      ((90, 60), (49.37, 11.85)),
      ((110, 98), (78.41, 90.93)),
      ((180, 90), (244.95, 57.43)),
      ((100, 160), (48.72, 212.42)),
    ],
  ),
  (
    EffectKind.cornerPin,
    {},
    {
      'pinUpperLeft': (-100, -60),
      'pinUpperRight': (400, -20),
      'pinLowerRight': (330, 300),
      'pinLowerLeft': (-40, 330),
    },
    [
      ((140, 121), (110.27, 96.78)),
      ((150, 140), (116.38, 109.98)),
      ((90, 60), (82.89, 58.23)),
      ((30, 128), (50.20, 101.84)),
      ((200, 220), (150.44, 172.56)),
      ((110, 98), (93.38, 81.71)),
    ],
  ),
  (
    EffectKind.cornerPin,
    {},
    {
      'pinUpperLeft': (20, 30),
      'pinUpperRight': (230, 10),
      'pinLowerRight': (10, 240),
      'pinLowerLeft': (250, 200),
    },
    [
      ((140, 121), (34.23, 135.34)),
      ((150, 140), (64.69, 160.07)),
      ((90, 60), (56.76, 48.12)),
      ((100, 160), (213.42, 171.15)),
      ((128, 200), (133.05, 230.15)),
      ((170, 182), (75.03, 216.64)),
    ],
  ),
  (
    EffectKind.cornerPin,
    {},
    {
      'pinUpperLeft': (10, 10),
      'pinUpperRight': (246, 20),
      'pinLowerRight': (90, 80),
      'pinLowerLeft': (20, 246),
    },
    [
      ((90, 60), (176.76, 148.84)),
      ((30, 128), (43.54, 156.34)),
      ((60, 100), (136.88, 187.88)),
      ((20, 30), (16.04, 27.77)),
      ((64, 107), (155.25, 210.60)),
      ((45, 136), (91.97, 198.98)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 0, 'warpBend': 30},
    {},
    [
      ((120, 83), (122.95, 121.32)),
      ((164, 28), (146.71, 64.83)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 1, 'warpBend': 70},
    {},
    [
      ((128, 237), (127.93, 175.43)),
      ((137, 66), (136.57, 48.82)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 2, 'warpBend': 60},
    {},
    [
      ((165, 60), (161.59, 102.61)),
      ((22, 220), (22.79, 223.20)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 3, 'warpBend': 50},
    {},
    [
      ((227, 134), (221.59, 163.42)),
      ((178, 98), (173.03, 153.90)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 4, 'warpBend': 80},
    {},
    [
      ((161, 19), (153.13, 66.13)),
      ((20, 230), (33.94, 202.17)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 5, 'warpBend': 60},
    {},
    [
      ((50, 75), (63.58, 52.43)),
      ((171, 108), (159.38, 70.67)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 6, 'warpBend': 40},
    {},
    [
      ((30, 116), (63.90, 135.25)),
      ((152, 219), (150.93, 229.56)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 7, 'warpBend': 50},
    {},
    [
      ((236, 154), (236.00, 193.67)),
      ((92, 68), (92.00, 25.43)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 8, 'warpBend': 80},
    {},
    [
      ((177, 136), (177.00, 173.98)),
      ((40, 80), (40.00, 49.53)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 9, 'warpBend': 60},
    {},
    [
      ((242, 116), (242.00, 111.56)),
      ((29, 197), (29.00, 174.17)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 10, 'warpBend': 70},
    {},
    [
      ((199, 139), (199.00, 206.27)),
      ((69, 158), (69.00, 100.85)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 11, 'warpBend': 90},
    {},
    [
      ((25, 73), (43.99, 83.09)),
      ((133, 127), (131.29, 127.16)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 12, 'warpBend': 100},
    {},
    [
      ((179, 146), (162.07, 140.09)),
      ((168, 214), (156.28, 186.72)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 13, 'warpBend': 60},
    {},
    [
      ((180, 203), (214.97, 181.88)),
      ((229, 103), (227.42, 70.35)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 14, 'warpBend': 90},
    {},
    [
      ((53, 134), (11.09, 133.23)),
      ((121, 117), (118.18, 120.21)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 0, 'warpBend': -60},
    {},
    [
      ((210, 207), (163.19, 142.04)),
      ((94, 230), (113.78, 155.03)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 1, 'warpBend': -60},
    {},
    [
      ((161, 149), (156.91, 208.35)),
      ((87, 103), (90.41, 142.22)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 5, 'warpBend': -60},
    {},
    [
      ((127, 104), (127.01, 111.19)),
      ((149, 216), (154.38, 237.27)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 6, 'warpBend': -60},
    {},
    [
      ((135, 198), (134.91, 193.38)),
      ((210, 219), (209.54, 217.44)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 11, 'warpBend': -60},
    {},
    [
      ((32, 207), (25.70, 212.25)),
      ((148, 162), (154.81, 173.46)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 0, 'warpAxis': 1, 'warpBend': 25},
    {},
    [
      ((181, 71), (207.97, 80.67)),
      ((208, 111), (239.53, 112.38)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 10, 'warpAxis': 1, 'warpBend': 50},
    {},
    [
      ((227, 21), (165.56, 21.00)),
      ((197, 39), (141.20, 39.00)),
    ],
  ),
  (
    EffectKind.warp,
    {
      'warpStyle': 7,
      'warpBend': 0,
      'horizontalDistortion': 60,
      'verticalDistortion': -40,
    },
    {},
    [
      ((118, 53), (119.87, 49.13)),
      ((103, 211), (92.98, 220.36)),
    ],
  ),
  (
    EffectKind.warp,
    {
      'warpStyle': 3,
      'warpBend': 40,
      'horizontalDistortion': -50,
      'verticalDistortion': 30,
    },
    {},
    [
      ((70, 208), (85.14, 241.44)),
      ((240, 119), (230.25, 155.06)),
    ],
  ),
];

/// On a paper twice as wide as high, whose left half the picture is: what
/// goes by a paper's size, and by its longer side.
const _wide = <_Drawn>[
  (EffectKind.twirl, {'twirlAngle': 90}, {}, [
    ((140, 121), (139.91, 132.07)),
    ((150, 140), (153.03, 155.56)),
    ((200, 220), (213.37, 226.81)),
    ((240, 10), (230.43, 11.66)),
    ((180, 90), (172.04, 115.63)),
    ((222, 128), (236.70, 155.23)),
  ]),
  (EffectKind.ripple, {'rippleRadius': 40, 'rippleWidth': 40}, {}, [
    ((240, 10), (240.92, 10.92)),
    ((180, 90), (181.40, 91.40)),
    ((222, 128), (224.19, 130.19)),
    ((170, 182), (168.72, 180.72)),
    ((200, 40), (198.94, 38.94)),
    ((220, 80), (217.27, 77.27)),
  ]),
  (
    EffectKind.bulge,
    {..._wide100, 'pinAllEdges': 1},
    {'bulgeCenter': (40, 128)},
    [
      ((110, 98), (107.61, 99.00)),
      ((60, 100), (55.64, 105.85)),
      ((100, 160), (95.89, 157.79)),
      ((64, 107), (58.00, 112.02)),
      ((45, 136), (43.85, 134.23)),
    ],
  ),
  (
    EffectKind.bulge,
    {..._wide100, 'pinAllEdges': 1},
    {'bulgeCenter': (256, 40)},
    [
      ((200, 40), (203.03, 39.97)),
      ((220, 80), (225.26, 74.00)),
      ((236, 60), (240.77, 54.99)),
    ],
  ),
  (
    EffectKind.opticsCompensation,
    {'fieldOfView': 60, 'fovOrientation': 1},
    {},
    [
      ((140, 121), (130.53, 120.47)),
      ((150, 140), (142.82, 140.85)),
      ((200, 220), (196.09, 226.51)),
      ((110, 98), (89.01, 93.74)),
      ((180, 90), (176.86, 88.44)),
      ((100, 160), (73.65, 165.51)),
    ],
  ),
  (
    EffectKind.opticsCompensation,
    {'fieldOfView': 60, 'fovOrientation': 2},
    {},
    [
      ((140, 121), (138.24, 120.90)),
      ((150, 140), (148.65, 140.16)),
      ((90, 60), (83.84, 57.49)),
      ((30, 128), (16.27, 128.03)),
      ((200, 220), (199.27, 221.22)),
      ((110, 98), (106.31, 97.25)),
    ],
  ),
  (
    EffectKind.polarCoordinates,
    {'polarInterpolation': 100, 'polarConversion': 0},
    {},
    [
      ((140, 121), (122.92, 230.87)),
      ((150, 140), (137.11, 211.98)),
      ((200, 220), (211.46, 215.25)),
      ((240, 10), (10.19, 236.54)),
      ((180, 90), (89.93, 168.10)),
      ((222, 128), (128.72, 66.51)),
    ],
  ),
  (
    EffectKind.polarCoordinates,
    {'polarInterpolation': 100, 'polarConversion': 1},
    {},
    [
      ((140, 121), (195.46, 136.78)),
      ((150, 140), (187.91, 146.65)),
      ((90, 60), (228.40, 114.07)),
      ((30, 128), (232.01, 67.70)),
      ((200, 220), (186.08, 213.15)),
      ((110, 98), (207.38, 117.00)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 3, 'warpBend': 50},
    {},
    [
      ((79, 70), (91.07, 145.20)),
      ((72, 62), (83.81, 132.43)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 4, 'warpBend': -80},
    {},
    [
      ((69, 126), (76.31, 124.97)),
      ((55, 84), (61.61, 61.48)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 5, 'warpBend': -90},
    {},
    [
      ((243, 122), (241.02, 146.08)),
      ((224, 73), (222.47, 87.77)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 13, 'warpBend': 50},
    {},
    [
      ((68, 127), (62.88, 158.52)),
      ((206, 119), (207.22, 138.40)),
    ],
  ),
  (
    EffectKind.warp,
    {'warpStyle': 4, 'warpAxis': 1, 'warpBend': 50},
    {},
    [
      ((57, 42), (83.46, 48.11)),
      ((62, 210), (88.84, 203.85)),
    ],
  ),
];

/// (Turns a second times frames at 24 of those, what runs on by itself that
/// far.)
const _run = <(double, _Drawn)>[
  (6, (EffectKind.ripple, _rings, {}, [
    ((140, 121), (145.00, 118.40)),
    ((150, 140), (146.41, 138.01)),
    ((110, 98), (111.67, 100.81)),
  ])),
  (15, (EffectKind.ripple, _rings, {}, [
    ((150, 140), (154.54, 142.52)),
    ((180, 90), (181.46, 88.96)),
    ((100, 160), (102.01, 157.62)),
  ])),
  (9, (EffectKind.waveWarp, _waves, {}, [
    ((140, 121), (140.00, 123.08)),
    ((150, 140), (150.00, 132.57)),
    ((90, 60), (90.00, 52.57)),
  ])),
  (-6, (EffectKind.waveWarp, _waves, {}, [
    ((140, 121), (140.00, 126.45)),
    ((150, 140), (150.00, 149.99)),
    ((90, 60), (90.00, 69.99)),
  ])),
];

/// Walls of tiles, a share of the paper's size each: a pixel is the mean of
/// what of the picture it covers, whose middle is where it is read from.
const _walls = <_Drawn>[
  (EffectKind.motionTile, _wall, {'tileCenter': (100, 90)}, [
    ((179, 56), (70.25, 15.83)),
    ((117, 138), (171.25, 33.17)),
    ((176, 164), (62.75, 119.83)),
    ((84, 227), (88.75, 73.83)),
  ]),
  (
    EffectKind.motionTile,
    {..._wall, 'tileMirrors': 1},
    {'tileCenter': (100, 90)},
    [
      ((7, 9), (102.75, 139.83)),
      ((53, 46), (11.25, 16.50)),
      ((69, 125), (51.25, 245.83)),
      ((242, 171), (27.25, 111.83)),
      ((12, 225), (90.25, 67.17)),
    ],
  ),
  // Every other column 50 of 360 of a tile down.
  (
    EffectKind.motionTile,
    {..._small, 'tilePhase': 50},
    {'tileCenter': (100.3, 90.7)},
    [
      ((7, 9), (74.17, 77.28)),
      ((250, 40), (116.17, 216.17)),
      ((174, 38), (118.83, 173.94)),
      ((208, 111), (232.17, 161.28)),
      ((135, 145), (244.83, 54.17)),
      ((169, 218), (102.17, 5.94)),
    ],
  ),
  // Every other row as much to the left.
  (
    EffectKind.motionTile,
    {..._small, 'tileMirrors': 1, 'tilePhase': -50, 'tilePhaseAcross': 1},
    {'tileCenter': (100.3, 90.7)},
    [
      ((7, 9), (145.28, 142.17)),
      ((89, 47), (127.06, 15.50)),
      ((51, 118), (34.17, 220.17)),
      ((207, 147), (8.39, 194.17)),
      ((116, 174), (217.06, 104.17)),
    ],
  ),
  // And the tile put is one that lies still wherever it is put: more than two
  // tiles from the paper's first pixel here.
  (
    EffectKind.motionTile,
    {..._small, 'tilePhase': 50},
    {'tileCenter': (230.3, 90.7)},
    [
      ((7, 9), (152.83, 77.28)),
      ((250, 40), (194.83, 216.17)),
      ((174, 38), (197.50, 173.94)),
      ((208, 111), (54.83, 196.83)),
      ((135, 145), (67.50, 18.61)),
      ((60, 218), (73.50, 41.50)),
    ],
  ),
  (
    EffectKind.motionTile,
    {..._small, 'tileMirrors': 1, 'tilePhase': -50, 'tilePhaseAcross': 1},
    {'tileCenter': (100.3, 250.7)},
    [
      ((7, 9), (145.28, 163.50)),
      ((89, 47), (127.06, 36.83)),
      ((51, 118), (34.17, 198.83)),
      ((207, 147), (8.39, 215.50)),
      ((116, 174), (217.06, 125.50)),
    ],
  ),
  (EffectKind.motionTile, _part, {'tileCenter': (100, 90)}, [
    ((107, 54), (142.50, 56.50)),
    ((155, 67), (238.50, 82.50)),
    ((87, 119), (102.50, 186.50)),
    ((152, 175), (232.50, 42.50)),
  ]),
];

const _wall = {'tileWidth': 40.0, 'tileHeight': 30.0};
const _small = {'tileWidth': 30.0, 'tileHeight': 30.0};

/// 47 and 61 hundredths of the paper about its middle, all there is of it.
const _part = {
  'tileWidth': 50.0,
  'tileHeight': 50.0,
  'tileOutputWidth': 47.0,
  'tileOutputHeight': 61.0,
};

const _wide80 = {'bulgeWidth': 80.0, 'bulgeDown': 80.0};
const _wide100 = {'bulgeWidth': 100.0, 'bulgeDown': 100.0};

/// Rings 40 wide, each pixel pushed out of them.
const _rings = {
  'rippleRadius': 50.0,
  'rippleWidth': 40.0,
  'rippleConversion': 1.0,
};

/// Waves 20 high and 60 wide.
const _waves = {'waveHeight': 20.0, 'waveWidth': 60.0};

/// The effects that read a pixel from another place, laid by the engine over
/// a picture whose red is how far across a pixel lies and whose green how far
/// down.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = fourTilesSide;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  final where = aPictureOfFourTiles((x, y) => [x, y, 128, 255]);

  Future<List<int>> laid(
    EffectKind kind,
    Map<String, double> lanes, {
    Map<String, (double, double)> points = const {},
    BitmapSurface? over,
    Rect? paper,
    double? ran,
  }) => aRowLaidOnTheEngine(
    composite,
    letters,
    over ?? where,
    [
      fx(
        kind,
        lanes,
        ran: ran,
        points: {
          for (final MapEntry(:key, value: (x, y)) in points.entries)
            key: CanvasPoint(x: x, y: y),
        },
      ).onTheClock(ProjectFrameRate.fps24),
    ],
    paper: paper,
  );

  List<int> pixel(List<int> laid, int x, int y) {
    final at = (y * side + x) * 4;
    return laid.sublist(at, at + 4);
  }

  // Half a byte is the picture's own, a pixel a byte.
  void readsFrom(
    List<int> laid,
    (int, int) at,
    (double, double) from, {
    double off = 0.6,
  }) {
    final out = pixel(laid, at.$1, at.$2);
    expect(out[0], closeTo(from.$1, off), reason: 'across at $at: $out');
    expect(out[1], closeTo(from.$2, off), reason: 'down at $at: $out');
    expect(out.sublist(2), [128, 255], reason: 'at $at: $out');
  }

  void movesAs(_Drawn each, {Rect? paper, double? ran}) {
    final (kind, lanes, points, drawn) = each;
    test('${kind.label} $lanes at $points${paper == null ? '' : ', wide,'}'
        '${ran == null ? '' : ' run $ran on'} reads each pixel from '
        'where its formula has it', () async {
      final out = await laid(
        kind,
        lanes,
        points: points,
        paper: paper,
        ran: ran,
      );
      for (final (at, from) in drawn) {
        readsFrom(out, at, from);
      }
    });
  }

  _square.forEach(movesAs);
  _walls.forEach(movesAs);
  for (final each in _wide) {
    movesAs(each, paper: const Rect.fromLTWH(0, 0, 512, 256));
  }
  for (final (ran, each) in _run) {
    movesAs(each, ran: ran);
  }

  // A centre in the middle of the pixel (128, 128), so what lies 64 pixels
  // from it is a pixel's own middle.
  const centre = (128.5, 128.5);

  test('halfway out a twirl turns by a quarter of its angle, and at the '
      'middle by all of it', () async {
    final out = await laid(
      EffectKind.twirl,
      {'twirlAngle': 90, 'twirlRadius': 50},
      points: {'twirlCenter': centre},
    );
    // 22.5 degrees: 59.13 across and 24.49 up of 64.
    readsFrom(out, (192, 128), (187.13, 103.51));
    readsFrom(out, (128, 192), (152.49, 187.13));
    readsFrom(out, (128, 128), (128, 128));
    // One pixel out it is all but a quarter turn round.
    readsFrom(out, (129, 128), (128.02, 127));
  });

  test('a drop of glass shows its middle twice as large, and its rim as it '
      'lies', () async {
    final ball = await laid(
      EffectKind.spherize,
      {'sphereRadius': 1000},
      points: {'sphereCenter': centre},
    );
    readsFrom(ball, (148, 128), (138, 128));
    readsFrom(ball, (128, 88), (128, 108));
    final small = await laid(
      EffectKind.spherize,
      {'sphereRadius': 64},
      points: {'sphereCenter': centre},
    );
    readsFrom(small, (192, 128), (192, 128));
    readsFrom(small, (191, 128), (191, 128));
    // Twice as high it shows one place over all its middle, and drawn in it
    // shows that as much smaller.
    for (final (height, from) in const [(2.0, 128.0), (-1.0, 143.0)]) {
      final bulge = await laid(
        EffectKind.bulge,
        {'bulgeWidth': 1000, 'bulgeDown': 1000, 'bulgeHeight': height},
        points: {'bulgeCenter': centre},
      );
      readsFrom(bulge, (138, 128), (from, 128));
    }
  });

  test('a wave is as high from trough to crest as its Height, and as wide '
      'from crest to crest as its Width', () async {
    final out = await laid(EffectKind.waveWarp, {
      'waveHeight': 20,
      'waveWidth': 38,
    });
    // The pixel 9's middle is 9.5 along, a quarter of a wave: at its crest;
    // 28 at its trough, and 47 at the next crest.
    readsFrom(out, (9, 128), (9, 118));
    readsFrom(out, (28, 128), (28, 138));
    readsFrom(out, (47, 128), (47, 118));
    // Held at its left edge: a quarter of a wave from it 5 of 32 are left.
    final held = await laid(EffectKind.waveWarp, {
      'waveHeight': 20,
      'waveWidth': 38,
      'wavePinning': 3,
    });
    readsFrom(held, (9, 128), (9, 126.44));
    readsFrom(held, (28, 128), (28, 136.44));
    readsFrom(held, (47, 128), (47, 118));
    // One wider than the paper is let go of whole at its middle.
    final wide = await laid(EffectKind.waveWarp, {
      'waveHeight': 20,
      'waveWidth': 600,
      'wavePinning': 3,
    });
    readsFrom(wide, (150, 128), (150, 118));
    // Rings: at their middle a crest, half a height down to the right.
    final rings = await laid(
      EffectKind.ripple,
      {'rippleRadius': 50, 'rippleHeight': 20},
      points: {'rippleCenter': centre},
    );
    readsFrom(rings, (128, 128), (135.07, 135.07));
  });

  test('a lens that sees a quarter turn across the paper has 22.5 degrees '
      'halfway to its edge, and one that sees half a turn nothing past it',
      () async {
    final out = await laid(
      EffectKind.opticsCompensation,
      {'fieldOfView': 90},
      points: {'viewCenter': centre},
    );
    // 162.97 pixels a radian: the tangent of an eighth of a half turn of
    // them.
    readsFrom(out, (192, 128), (195.51, 128));
    // And 97 out is read 111 out, on the paper still.
    expect(pixel(out, 30, 128), isNot([0, 0, 0, 0]));
    final back = await laid(
      EffectKind.opticsCompensation,
      {'fieldOfView': 90, 'reverseLensDistortion': 1},
      points: {'viewCenter': centre},
    );
    // The angle whose tangent 64 of them is: 0.3743.
    readsFrom(back, (192, 128), (188.98, 128));
    final all = await laid(
      EffectKind.opticsCompensation,
      {'fieldOfView': 179.99},
      points: {'viewCenter': centre},
    );
    expect(pixel(all, 20, 20), [0, 0, 0, 0], reason: '153 pixels out');
    expect(pixel(all, 180, 128), isNot([0, 0, 0, 0]), reason: 'and 52');
  });

  test('a picture bent round its middle closes with no seam, and rolled out '
      'again is what it was', () async {
    // Once round it across, and as light as it lies down.
    List<int> round(int x, int y) {
      final on = (x + 0.5) / side * 2 * math.pi;
      int level(double of) => (128 + 100 * of).round();
      return [level(math.cos(on)), level(math.sin(on)), y, 255];
    }

    const lanes = {'polarInterpolation': 100.0, 'polarConversion': 0.0};
    final over = aPictureOfFourTiles(round);
    final bent = await laid(EffectKind.polarCoordinates, lanes, over: over);
    // Straight up from the middle the first column meets the last.
    for (var y = 4; y < 100; y += 1) {
      final [left, right] = [pixel(bent, 127, y), pixel(bent, 128, y)];
      expect(left[0], closeTo(228, 1), reason: '$y');
      expect(left[3], 255, reason: '$y');
      expect(left[0], right[0], reason: '$y');
      expect(left[1] + right[1], closeTo(256, 2), reason: '$y');
    }
    // The top is nearest the middle, and past the circle there is nothing.
    expect(pixel(bent, 128, 100)[2], lessThan(pixel(bent, 128, 20)[2]));
    expect(pixel(bent, 5, 5), [0, 0, 0, 0]);

    final again = await aRowLaidOnTheEngine(composite, letters, over, [
      fx(EffectKind.polarCoordinates, lanes),
      fx(EffectKind.polarCoordinates, {...lanes, 'polarConversion': 1}),
    ]);
    for (var y = 30; y < 250; y += 11) {
      for (var x = 0; x < side; x += 7) {
        final (was, now) = (round(x, y), pixel(again, x, y));
        for (var channel = 0; channel < 4; channel += 1) {
          expect(
            now[channel],
            closeTo(was[channel], 4),
            reason: 'at ($x, $y): $now for $was',
          );
        }
      }
    }
  });

  test('a picture is turned over about its middle, offset between pixels and '
      'pinned by their middles', () async {
    final over = await laid(
      EffectKind.mirror,
      {'mirrorAngle': 0},
      points: {'mirrorCenter': (128, 128)},
    );
    for (final x in [0, 60, 127]) {
      readsFrom(over, (x, 40), (x.toDouble(), 40), off: 0);
      readsFrom(over, (255 - x, 40), (x.toDouble(), 40), off: 0);
    }
    // Half a pixel to the right: its first column between its last and its
    // own.
    final offset = await laid(
      EffectKind.offset,
      const {},
      points: {'shiftCenterTo': (128.5, 128)},
    );
    readsFrom(offset, (100, 40), (99.5, 40), off: 0.5);
    readsFrom(offset, (0, 40), (127.5, 40), off: 0.5);
    // Half as large about its middle, a pixel lies between two of its own;
    // twice as large it is a quarter of one off them.
    for (final (near, far, from) in const [
      (64.0, 192.0, 72.5),
      (-128.0, 384.0, 113.75),
    ]) {
      final pinned = await laid(
        EffectKind.cornerPin,
        const {},
        points: {
          'pinUpperLeft': (near, near),
          'pinUpperRight': (far, near),
          'pinLowerLeft': (near, far),
          'pinLowerRight': (far, far),
        },
      );
      readsFrom(pinned, (100, 100), (from, from));
    }
  });

  test('a wall of tiles is laid as far as it is told, a pixel its side runs '
      'through as much of it', () async {
    final out = await laid(
      EffectKind.motionTile,
      _part,
      points: {'tileCenter': (100, 90)},
    );
    // From 67.84 to 188.16 across, and 49.92 to 206.08 down.
    for (final (x, y, there) in const [
      (66, 128, 0.0),
      (67, 128, 40.8),
      (68, 128, 255.0),
      (188, 128, 40.8),
      (128, 49, 20.4),
      (128, 206, 20.4),
      (128, 210, 0.0),
    ]) {
      expect(pixel(out, x, y)[3], closeTo(there, 1), reason: '($x, $y)');
    }
  });

  test('a magnifier shows what lies round its middle as many times as large, '
      'within its size of it', () async {
    final out = await laid(
      EffectKind.magnify,
      {'magnification': 200, 'magnifySize': 40},
      points: {'magnifyCenter': centre},
    );
    readsFrom(out, (128, 128), (128, 128));
    readsFrom(out, (148, 128), (138, 128));
    readsFrom(out, (128, 90), (128, 109));
    // Half in it, half out.
    readsFrom(out, (168, 128), (158, 128));
    readsFrom(out, (169, 128), (169, 128));
    readsFrom(out, (157, 157), (157, 157));
    // A square is as far across and down, corners and all.
    final square = await laid(
      EffectKind.magnify,
      {'magnification': 200, 'magnifySize': 40, 'magnifyShape': 1},
      points: {'magnifyCenter': centre},
    );
    readsFrom(square, (166, 166), (147, 147));
    readsFrom(square, (168, 128), (158, 128));
    readsFrom(square, (169, 169), (169, 169));
    // Linked, its size is as many times as large as it is told: 80.
    final linked = await laid(
      EffectKind.magnify,
      {'magnification': 200, 'magnifySize': 40, 'magnifyLink': 1},
      points: {'magnifyCenter': centre},
    );
    readsFrom(linked, (206, 128), (167, 128));
    readsFrom(linked, (209, 128), (209, 128));
  });

  test('a lens is laid by its Blending Mode, as much as its opacity — by '
      'None, all past it goes', () async {
    final flat = aPictureOfFourTiles((_, _) => const [200, 100, 50, 255]);
    const own = [200.0, 100.0, 50.0, 255.0];
    const multiplied = [156.9, 39.2, 9.8, 255.0];
    const nothing = [0.0, 0.0, 0.0, 0.0];
    for (final (blend, opacity, inside, past) in const [
      (EffectOperation.normal, 100.0, own, own),
      (EffectOperation.multiply, 100.0, multiplied, own),
      (EffectOperation.multiply, 40.0, [182.7, 75.7, 33.9, 255.0], own),
      // Six tenths of the way to 255, 200 and 100, as a row at 60 is laid.
      (EffectOperation.add, 60.0, [233.0, 160.0, 80.0, 255.0], own),
      (EffectOperation.none, 100.0, own, nothing),
      (EffectOperation.none, 0.0, nothing, nothing),
    ]) {
      final out = await laid(
        EffectKind.magnify,
        {
          'magnifySize': 40,
          'magnifyOpacity': opacity,
          'magnifyBlend': blend.index.toDouble(),
        },
        points: {'magnifyCenter': (100, 100)},
        over: flat,
      );
      for (final ((x, y), told) in [((110, 95), inside), ((180, 100), past)]) {
        for (final (channel, value) in pixel(out, x, y).indexed) {
          expect(value, closeTo(told[channel], 1), reason: '$blend $opacity');
        }
      }
    }
  });
}
