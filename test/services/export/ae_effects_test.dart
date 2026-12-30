import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/color_strip.dart';
import 'package:anicel/src/models/drawn_value.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_basis.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show GaussianBlur;
import 'package:anicel/src/services/effect_operation.dart';
import 'package:anicel/src/services/export/ae_effects.dart';
import 'package:anicel/src/services/export/ae_script.dart';

/// The app's effects as After Effects' nearest, by the table measured in
/// After Effects 2025 (ae-script-export-Q5, 유저 2026-10-16 「앱 계산은 앱
/// 것 — AE 탭은 가장 가까운 AE 이펙트로」). How each is said to After
/// Effects is `ae_script_test.dart`'s; that After Effects draws them so,
/// checked there (2026-10-30).
void main() {
  const paper = CanvasSize(width: 40, height: 20);

  LayerEffect effectOf(EffectKind kind, Map<String, double> values) =>
      LayerEffect(
        id: const EffectId('e'),
        kind: kind,
        parameters: {
          for (final MapEntry(:key, :value) in values.entries)
            key: EffectParameter(value: value),
        },
      );

  AeEffect aeOf(
    LayerEffect effect, {
    int frames = 1,
    SplayTreeMap<int, TimelineExposure>? blocks,
  }) => aeEffectOf(
    effect,
    comp: (frames: frames, rate: ProjectFrameRate.fps24),
    paper: paper,
    blocks: blocks,
  )!;

  List<double> still(AeEffect effect, String number) =>
      effect.values['${effect.matchName}-$number']!.value!;

  test('Brightness & Contrast is AE\'s legacy one: brightness in 0…255, '
      'positive contrast as steep as the app\'s', () {
    final ae = aeOf(
      effectOf(EffectKind.brightnessContrast, {
        'brightness': 20,
        'contrast': 50,
      }),
    );
    expect(ae.matchName, 'ADBE Brightness & Contrast 2');
    expect(still(ae, '0001'), [51]);
    // The app steepens by 1.5; AE's 100 / (100 − c) is 1.5 at 33.3.
    expect(still(ae, '0002').single, closeTo(100 / 3, 1e-9));
    expect(still(ae, '0003'), [1]);
    expect(
      still(
        aeOf(effectOf(EffectKind.brightnessContrast, {'contrast': -40})),
        '0002',
      ),
      [-40],
      reason: 'below 0 the two steepen alike',
    );
  });

  test('a Gaussian is AE\'s Fast Box Blur, four boxes that spread as far, '
      'its menu AE\'s count from 1', () {
    final ae = aeOf(
      effectOf(EffectKind.blur, {
        'blurriness': 30,
        'blurDimensions': 2,
        'repeatEdgePixels': 1,
      }),
    );
    expect(ae.matchName, 'ADBE Box Blur2');
    expect(still(ae, '0001').single, aeBoxRadiusOf(30));
    expect(still(ae, '0002'), [4]);
    expect(still(ae, '0003'), [3], reason: 'the app\'s third word, Vertical');
    expect(still(ae, '0004'), [1]);
  });

  // After Effects' box: 2·radius + 1 pixels, what the radius runs on past a
  // pixel taken of the next one out.
  test('four boxes of the radius a Blurriness goes as lay an edge as the '
      'app\'s Gaussian does', () {
    /// How much of white a pixel [past] an edge is, through [weights], as
    /// many either side of their middle.
    double edge(List<double> weights, int past) {
      final middle = weights.length ~/ 2;
      return [
        for (final (at, weight) in weights.indexed)
          if (at - middle > past) weight,
      ].fold(0, (sum, weight) => sum + weight);
    }

    List<double> through(List<double> weights, List<double> box) => [
      for (var at = 0; at < weights.length + box.length - 1; at += 1)
        [
          for (final (by, share) in box.indexed)
            if (at - by >= 0 && at - by < weights.length)
              weights[at - by] * share,
        ].fold(0, (sum, weight) => sum + weight),
    ];

    for (final (blurriness, off) in const [
      (4.0, 0.7),
      (5.0, 2.2),
      (8.0, 1.4),
      (12.0, 1.5),
      (12.5, 1.6),
      (40.0, 1.4),
      (100.0, 1.4),
    ]) {
      final radius = aeBoxRadiusOf(blurriness);
      final ofTheNext = radius - radius.floor();
      final box = [
        ofTheNext,
        for (var at = 0; at < 2 * radius.floor() + 1; at += 1) 1.0,
        ofTheNext,
      ].map((share) => share / (2 * radius + 1)).toList();
      var boxes = [1.0];
      for (var time = 0; time < aeBoxesPerGaussian; time += 1) {
        boxes = through(boxes, box);
      }
      final blur = GaussianBlur(
        across: blurriness,
        down: 0,
        edge: BlurEdge.black,
      );
      final reach = blur.wholeReach.$1;
      final weights = [
        for (var far = -reach; far <= reach; far += 1) blur.weighs(far),
      ];
      final whole = weights.fold(0.0, (sum, weight) => sum + weight);
      final bell = [for (final weight in weights) weight / whole];
      for (var past = -reach; past <= reach; past += 1) {
        expect(
          255 * edge(boxes, past),
          closeTo(255 * edge(bell, past), off),
          reason: 'a Blurriness of $blurriness, $past past the edge',
        );
      }
    }
    expect(aeBoxRadiusOf(0), 0);
    expect(aeBoxRadiusOf(12), closeTo(2.95, 0.005));
    expect(aeBoxRadiusOf(40), closeTo(10.91, 0.005));
  });

  test('a Fast Box Blur and a Channel Mixer are AE\'s own', () {
    final box = aeOf(
      effectOf(EffectKind.fastBoxBlur, {
        'blurRadius': 12.5,
        'iterations': 2,
        'blurDimensions': 1,
      }),
    );
    expect(box.matchName, 'ADBE Box Blur2');
    expect(
      [for (var at = 1; at < 5; at += 1) still(box, '000$at').single],
      [12.5, 2, 2, 0],
    );
    final mixed = aeOf(
      effectOf(EffectKind.channelMixer, {
        'mixRedGreen': -30,
        'mixBlueConstant': 7,
        'monochrome': 1,
      }),
    );
    expect(mixed.matchName, 'ADBE CHANNEL MIXER');
    expect(
      [
        for (var at = 1; at < 14; at += 1)
          still(mixed, '$at'.padLeft(4, '0')).single,
      ],
      [100, -30, 0, 0, 0, 100, 0, 0, 0, 0, 100, 7, 1],
    );
  });

  /// The values [kind]'s own of AE's, [name]d so, takes of [lanes], all of
  /// them in its order.
  List<double> all(EffectKind kind, Map<String, double> lanes, String name) {
    final ae = aeOf(effectOf(kind, lanes));
    expect(ae.matchName, name);
    return [for (final id in ae.values.keys) ...ae.values[id]!.value!];
  }

  test('Sharpen, Find Edges and the two embosses are AE\'s own', () {
    expect(all(EffectKind.sharpen, {'sharpenAmount': 50}, 'ADBE Sharpen'), [
      50,
    ]);
    expect(
      all(EffectKind.findEdges, {
        'invertEdges': 1,
        'edgesBlend': 25,
      }, 'ADBE Find Edges'),
      [1, 0.25],
    );
    for (final (kind, name) in [
      (EffectKind.emboss, 'ADBE Emboss'),
      (EffectKind.colorEmboss, 'ADBE Color Emboss'),
    ]) {
      expect(all(kind, {'relief': 3, 'embossBlend': 25}, name), [
        45,
        3,
        100,
        25,
      ]);
    }
  });

  test('🚨every kind is an effect in AE but the ones it has none of', () {
    expect(
      [
        for (final kind in EffectKind.values)
          // These two are made of more than a kind: a plug-in, a file's own.
          if (kind != EffectKind.plugin &&
              kind != EffectKind.unread &&
              aeEffectOf(
                    effectOf(kind, const {}),
                    comp: (frames: 1, rate: ProjectFrameRate.fps24),
                    paper: paper,
                    blocks: null,
                  ) ==
                  null)
            kind,
      ],
      unorderedEquals([
        // AE's Curves is one value no script can write, and so is the mesh of
        // its Mesh Warp.
        EffectKind.curves,
        EffectKind.meshWarp,
        // Its numbers in AE are not known here.
        EffectKind.cellPattern,
        // It has none of the three.
        EffectKind.focusLines,
        EffectKind.speedLines,
        EffectKind.halftone,
        // Its layer's own there (`aeMaskOf`).
        EffectKind.mask,
        EffectKind.celNumber,
        EffectKind.layerColor,
        // What it holds is written, and it is not (`effectsAsTheyAct`).
        EffectKind.folder,
        EffectKind.equalizer,
        EffectKind.compressor,
        EffectKind.noiseRemoval,
      ]),
    );
  });

  test('A Luma Key is AE\'s own', () {
    expect(
      all(EffectKind.lumaKey, {
        'lumaKeyType': 3,
        'lumaThreshold': 100,
        'lumaTolerance': 30,
        'lumaThin': -2,
        'lumaFeather': 5,
      }, 'ADBE Luma Key'),
      [4, 100, 30, -2, 5],
    );
  });

  test('A wipe is AE\'s own', () {
    expect(
      all(EffectKind.linearWipe, {
        'wipeCompletion': 40,
        'wipeAngle': -30,
        'wipeFeather': 12,
      }, 'ADBE Linear Wipe'),
      [40, -30, 12],
    );
    expect(
      all(EffectKind.radialWipe, {
        'wipeCompletion': 40,
        'wipeStart': 45,
        'wipeWay': 2,
        'wipeFeather': 12,
      }, 'ADBE Radial Wipe'),
      [40, 45, paper.width / 2, paper.height / 2, 3, 12],
    );
    expect(
      all(EffectKind.venetianBlinds, {
        'wipeCompletion': 40,
        'blindsDirection': 15,
        'wipeFeather': 3,
      }, 'ADBE Venetian Blinds'),
      [40, 15, 20, 3],
    );
    expect(
      all(EffectKind.irisWipe, {
        'irisPoints': 12,
        'irisOuter': 80,
        'irisUsesInner': 1,
        'irisInner': 40,
        'irisTurn': 20,
        'irisFeather': 5,
      }, 'ADBE IRIS_WIPE'),
      [paper.width / 2, paper.height / 2, 12, 80, 1, 40, 20, 5],
    );
  });

  test('An Unmult is AE\'s own, its one level the picked background\'s, '
      '0…1 to a script', () {
    const levels = {'unmultBlack': 51.0, 'unmultWhite': 204.0};
    expect(
      all(EffectKind.unmult, {...levels, 'unmultLifts': 0}, 'ADBE Unmult'),
      [1, 0.2, 1, 0],
    );
    expect(
      all(EffectKind.unmult, {
        ...levels,
        'unmultGround': 1,
        'unmultSoftness': 510,
      }, 'ADBE Unmult'),
      [2, 0.8, 2, 1],
    );
  });

  test('A pattern is AE\'s own, its blend by the number of its word in that '
      'menu', () {
    const white = [1, 1, 1, 1];
    expect(
      all(EffectKind.checkerboard, {
        'patternSizeFrom': 2,
        'patternWidth': 40,
        'patternHeight': 24,
        'patternFeatherWidth': 10,
        'patternFeatherHeight': 6,
        'patternOpacity': 50,
        'patternBlend': 2,
      }, 'ADBE Checkerboard'),
      [
        paper.width / 2, paper.height / 2, 3, //
        paper.width * 0.58, paper.height * 0.58, //
        40, 24, 10, 6, ...white, 50, 5,
      ],
    );
    expect(
      all(EffectKind.grid, {
        'gridBorder': 8,
        'gridInverted': 1,
        'patternFeatherWidth': 10,
        'patternFeatherHeight': 6,
      }, 'ADBE Grid'),
      [
        paper.width / 2, paper.height / 2, 1, //
        paper.width * 0.6, paper.height * 0.6, //
        32, 24, 8, 10, 6, 1, ...white, 100, 1,
      ],
    );
    // An ellipse 20 across and 10 down of its middle, 10 soft where it is
    // the narrower: the circle between the two.
    expect(all(EffectKind.vignette, {}, 'ADBE Circle'), [
      paper.width / 2, paper.height / 2, 15, 15, 1, //
      0, 0, 0, 1, 50, 6,
    ]);
    for (final (across, nearer) in [
      (50.0, <AeNearer>{}),
      (100.0, {AeNearer.ellipseAsCircle}),
    ]) {
      expect(
        aeOf(effectOf(EffectKind.vignette, {'vignetteWidth': across})).nearer,
        nearer,
      );
    }
    List<double> circle(Map<String, double> lanes) =>
        all(EffectKind.circle, {
          'circleEdgeRadius': 40,
          'circleThickness': 20,
          ...lanes,
        }, 'ADBE Circle');
    expect(
      circle({
        'circleEdge': 1,
        'circleFeatherOuter': 3,
        'circleFeatherInner': 4,
        'circleInverted': 1,
        'patternBlend': 17,
      }),
      [
        paper.width / 2, paper.height / 2, 75, 2, 40, 3, 4, 1, //
        ...white, 100, 18,
      ],
      reason: 'its one slider is an edge\'s radius under Edge Radius',
    );
    expect(circle({'circleEdge': 3})[4], 20, reason: 'and else a thickness');
    expect(
      all(EffectKind.fourColorGradient, {
        'fourBlend': 40,
        'fourJitter': 25,
        'patternOpacity': 60,
        'patternBlend': 2,
      }, 'ADBE 4ColorGradient'),
      [
        4, 2, 1, 1, 0, 1, //
        36, 2, 0, 1, 0, 1, //
        4, 18, 1, 0, 1, 1, //
        36, 18, 0, 0, 1, 1, //
        40, 25, 60, 4,
      ],
    );
  });

  test('Fractal Noise takes the values as they are, and its ridges as what '
      'lies far from the middle turned over', () {
    List<double> clouds(Map<String, double> lanes) =>
        all(EffectKind.fractalNoise, lanes, 'ADBE Fractal Noise');
    expect(
      clouds({
        'fractalType': 1,
        'noiseContrast': 130,
        'noiseBrightness': -4,
        'noiseOverflow': 2,
        'noiseRotation': 12,
        'noiseUniformScaling': 0,
        'noiseScale': 70,
        'noiseScaleWidth': 80,
        'noiseScaleHeight': 90,
        'perspectiveOffset': 1,
        'complexity': 5,
        'subInfluence': 45,
        'subScaling': 55,
        'subRotation': 6,
        'evolution': 77,
        'cycleEvolution': 1,
        'cycle': 3,
        'randomSeed': 9,
        'patternOpacity': 60,
        'patternBlend': 2,
      }),
      [
        4, 0, 130, -4, 3, 12, 0, 70, 80, 90, //
        paper.width / 2, paper.height / 2, 1, 5, 45, 55, 6, 0, 0, //
        77, 1, 3, 9, 60, 4,
      ],
    );
    List<double> kind(double type, double inverted) => clouds({
      'fractalType': type,
      'noiseInverted': inverted,
    }).sublist(0, 2);
    expect([for (final inverted in [0.0, 1.0]) kind(0, inverted)], [
      [1, 0],
      [1, 1],
    ]);
    expect([for (final inverted in [0.0, 1.0]) kind(2, inverted)], [
      [4, 1],
      [4, 0],
    ]);
    double laid(EffectOperation blend) =>
        clouds({'patternBlend': blend.index.toDouble()}).last;
    expect(laid(EffectOperation.color), laid(EffectOperation.saturation));
    expect(laid(EffectOperation.luminosity), 21);
  });

  test('Beam, Ellipse, Solid Composite and Selective Color are AE\'s own', () {
    const inside = [1.0, 190 / 255, 250 / 255, 1.0];
    const outside = [1.0, 25 / 255, 25 / 255, 1.0];
    final (width, height) = (paper.width.toDouble(), paper.height.toDouble());
    expect(
      all(EffectKind.beam, {
        'beamLength': 0.4,
        'beamTime': 0.75,
        'beamStartThickness': 30,
        'beamEndThickness': 10,
        'beamSoftness': 0.2,
        'beamInDepth': 0,
        'overOriginal': 1,
      }, 'ADBE Laser'),
      [
        width * 0.1, height / 2, width * 0.9, height / 2, //
        0.4, 0.75, 30, 10, 0.2, ...inside, ...outside, 0, 1,
      ],
    );
    expect(
      all(EffectKind.ellipse, {
        'ellipseWidth': 60,
        'ellipseHeight': 70,
        'ellipseThickness': 9,
      }, 'ADBE ELLIPSE'),
      [width / 2, height / 2, 60, 70, 9, 0.5, ...inside, ...outside, 0],
    );
    // Two lines stand among the words of its menu.
    for (final (word, number) in const [(0, 1), (1, 3), (6, 8), (14, 10)]) {
      expect(
        all(EffectKind.solidComposite, {
          'sourceOpacity': 80,
          'solidOpacity': 70,
          'solidBlend': word.toDouble(),
        }, 'ADBE Solid Composite'),
        [80, 1, 1, 1, 1, 70, number],
      );
    }
    final inks = all(EffectKind.selectiveColor, {
      'inkMethod': 1,
      'redsCyan': 1,
      'redsBlack': 4,
      'yellowsMagenta': 6,
      'blacksYellow': 35,
    }, 'ADBE SelectiveColor');
    expect(inks, hasLength(1 + 4 * 9));
    expect(
      [
        for (final (at, value) in inks.indexed)
          if (value != 0) (at, value),
      ],
      [(0, 2), (1, 1), (4, 4), (6, 6), (35, 35)],
    );
    final moves = aeOf(
      effectOf(EffectKind.selectiveColor, {
        'redsCyan': 1,
        'yellowsCyan': 2,
        'blacksBlack': 3,
      }),
    );
    expect(
      [
        for (final number in const ['0009', '0015', '0060'])
          still(moves, number).single,
      ],
      [1, 2, 3],
      reason: 'a group\'s four, and between them its two marks',
    );
  });

  test('What moves pixels is AE\'s own', () {
    expect(
      all(EffectKind.bulge, {
        'bulgeDown': 20,
        'bulgeHeight': -1.5,
        'taperRadius': 7,
        'pinAllEdges': 1,
      }, 'ADBE Bulge'),
      [50, 20, paper.width / 2, paper.height / 2, -1.5, 7, 1],
    );
    expect(
      all(EffectKind.opticsCompensation, {
        'fieldOfView': 70,
        'reverseLensDistortion': 1,
        'fovOrientation': 2,
      }, 'ADBE Optics Compensation'),
      [70, 1, 3, paper.width / 2, paper.height / 2],
    );
    expect(
      all(EffectKind.ripple, {
        'rippleRadius': 40,
        'rippleConversion': 1,
        'rippleSpeed': -2.5,
        'ripplePhase': 30,
      }, 'ADBE Ripple'),
      [40, paper.width / 2, paper.height / 2, 2, -2.5, 20, 20, 30],
    );
    // Two of the lines of its menu of pins are none: the fourth, the ninth.
    for (final (pins, item) in [(0, 1), (2, 3), (3, 5), (6, 8), (7, 10), (8, 11)]) {
      expect(
        all(EffectKind.waveWarp, {
          'waveType': 3,
          'waveHeight': 12,
          'waveDirection': 45,
          'waveSpeed': 7,
          'wavePinning': pins.toDouble(),
          'wavePhase': 60,
        }, 'ADBE Wave Warp'),
        [4, 12, 40, 45, 7, item, 60],
      );
    }
    // Its values as they are; the smoother three of its menu, and the rules
    // in it, are none.
    for (final (kind, item) in [(0, 1), (1, 2), (2, 3), (3, 9), (4, 10)]) {
      for (final (pins, held) in [
        (0, 1), (1, 11), (2, 1), (3, 14), (4, 16), (5, 15), (6, 17), (7, 12),
        (8, 13), //
      ]) {
        expect(
          all(EffectKind.turbulentDisplace, {
            'displacement': kind.toDouble(),
            'displaceAmount': -35,
            'displaceSize': 80,
            'complexity': 2.5,
            'evolution': 400,
            'cycleEvolution': 1,
            'cycle': 4,
            'randomSeed': 12,
            'displacePinning': pins.toDouble(),
          }, 'ADBE Turbulent Displace'),
          [
            item, -35, 80, paper.width / 2, paper.height / 2, 2.5, 400, 1, 4, //
            12, held,
          ],
        );
      }
    }
    expect(
      all(EffectKind.roughenEdges, {
        'edgeType': 7,
        'edgeBorder': 20,
        'edgeSharpness': 0.5,
        'fractalInfluence': 0.7,
        'edgeScale': 45,
        'edgeStretch': -30,
        'complexity': 3,
        'evolution': 90,
        'cycleEvolution': 1,
        'cycle': 2,
        'randomSeed': 5,
      }, 'ADBE Roughen Edges'),
      [
        8, 0, 0, 0, 1, 20, 0.5, 0.7, 45, -30, //
        paper.width / 2, paper.height / 2, 3, 90, 1, 2, 5,
      ],
    );
    expect(
      all(EffectKind.spherize, {'sphereRadius': 30}, 'ADBE Spherize'),
      [30, paper.width / 2, paper.height / 2],
    );
    expect(
      all(EffectKind.twirl, {'twirlAngle': 45}, 'ADBE Twirl'),
      [45, 30, paper.width / 2, paper.height / 2],
    );
    expect(
      all(EffectKind.warp, {
        'warpStyle': 13,
        'warpAxis': 1,
        'warpBend': -35,
        'horizontalDistortion': 20,
        'verticalDistortion': -15,
      }, 'ADBE WRPMESH'),
      [14, 2, -35, 20, -15],
    );
    final set = aeOf(effectOf(EffectKind.transform, {
      'uniformScale': 0,
      'scaleHeight': 150,
      'scaleWidth': 80,
      'skew': 30,
      'skewAxis': 20,
      'transformRotation': 40,
      'transformOpacity': 60,
    }));
    expect(set.matchName, 'ADBE Geometry2');
    expect(
      {
        for (final id in set.values.keys)
          id.split('-').last: set.values[id]!.value,
      },
      {
        '0001': [paper.width / 2, paper.height / 2],
        '0002': [paper.width / 2, paper.height / 2],
        '0011': [0],
        '0003': [150],
        '0004': [80],
        '0005': [30],
        '0006': [20],
        '0007': [40],
        '0008': [60],
      },
      reason: 'its Uniform Scale is numbered after its shutter',
    );
  });

  test('What lays its picture elsewhere is AE\'s own', () {
    final (wide, high) = (paper.width.toDouble(), paper.height.toDouble());
    expect(
      all(EffectKind.cornerPin, const {}, 'ADBE Corner Pin'),
      [0, 0, wide, 0, 0, high, wide, high],
      reason: 'the lower left before the lower right',
    );
    expect(
      all(EffectKind.magnify, {
        'magnifyShape': 1,
        'magnification': 300,
        'magnifyLink': 2,
        'magnifySize': 12,
        'magnifyFeather': 5,
        'magnifyOpacity': 60,
        'magnifyBlend': 2,
      }, 'ADBE Magnify'),
      [2, wide / 2, high / 2, 300, 3, 12, 5, 60, 4],
      reason: 'the third line of its menu is none',
    );
    expect(
      all(EffectKind.mirror, {'mirrorAngle': 30}, 'ADBE Mirror'),
      [wide, high / 2, 30],
    );
    expect(
      all(EffectKind.offset, {'offsetBlend': 25}, 'ADBE Offset'),
      [wide / 2, high / 2, 0.25],
    );
    expect(
      all(EffectKind.polarCoordinates, {
        'polarInterpolation': 50,
      }, 'ADBE Polar Coordinates'),
      [0.5, 2],
    );
    expect(
      all(EffectKind.motionTile, {
        'tileWidth': 40,
        'tileHeight': 30,
        'tileOutputWidth': 47,
        'tileOutputHeight': 61,
        'tileMirrors': 1,
        'tilePhase': -50,
        'tilePhaseAcross': 1,
      }, 'ADBE Tile'),
      [wide / 2, high / 2, 40, 30, 47, 61, 1, -50, 1],
    );
  });

  test('waves run on in After Effects by its own clock — but over a row read '
      'by its blocks, which stands through each: there their phase says where '
      'they stand', () {
    final waves = LayerEffect(
      id: const EffectId('e'),
      kind: EffectKind.waveWarp,
      basis: FxBasis.block,
      parameters: {
        'waveSpeed': EffectParameter(value: 3),
        'wavePhase': EffectParameter(value: 100),
      },
    );
    AeEffect over(SplayTreeMap<int, TimelineExposure>? blocks) =>
        aeOf(waves, frames: 8, blocks: blocks);
    AeChannel of(AeEffect ae, String number) =>
        ae.values['ADBE Wave Warp-$number']!;

    final straight = over(null);
    expect(of(straight, '0005').value, [3]);
    expect(of(straight, '0007').value, [100]);

    final stood = over(
      SplayTreeMap.of({
        for (final (at, cel) in const [(0, 'a'), (4, 'b')])
          at: TimelineExposure.drawing(FrameId(cel), length: 4),
      }),
    );
    expect(of(stood, '0005').value, [0]);
    // Half a turn gone by frame four.
    expect(of(stood, '0007').frames, [
      for (var frame = 0; frame < 8; frame += 1)
        if (frame < 4) [100] else [100 - 180],
    ]);
  });

  test('Arithmetic is AE\'s own', () {
    expect(
      all(EffectKind.arithmetic, {
        'arithmeticOperator': 8,
        'redValue': 60,
        'blueValue': 200,
        'clipResultValues': 0,
      }, 'ADBE Arithmetic'),
      [9, 60, 0, 200, 0],
    );
  });

  test('Minimax, Mosaic and Median are AE\'s own', () {
    expect(
      all(EffectKind.minimax, {
        'minimaxRadius': 3,
        'minimaxChannel': 1,
        'dontShrinkEdges': 1,
      }, 'ADBE Minimax'),
      [2, 3, 2, 1, 1],
    );
    expect(
      all(EffectKind.mosaic, {
        'verticalBlocks': 7,
        'sharpColors': 1,
      }, 'ADBE Mosaic'),
      [10, 7, 1],
    );
    expect(
      all(EffectKind.median, {
        'medianRadius': 4,
        'operateOnAlpha': 1,
      }, 'ADBE Median'),
      [4, 1],
    );
  });

  test('what another row tells is AE\'s own, its menus counted from 1 and a '
      'wipe of 1 — and each says the row it reads', () {
    expect(
      all(EffectKind.displacementMap, {
        'displacedAcrossBy': 4,
        'mostAcross': 20,
        'displacedDownBy': 10,
        'mostDown': -7,
        'wrapPixelsAround': 1,
      }, 'ADBE Displacement Map'),
      [5, 20, 11, -7, 1],
    );
    expect(
      all(EffectKind.setMatte, {
        'mattedBy': 9,
        'invertMatte': 1,
      }, 'ADBE Set Matte3'),
      [10, 1, 1, 1],
    );
    expect(
      all(EffectKind.setMatte, {
        'matteCutsTheOriginal': 0,
        'premultiplyMatte': 0,
      }, 'ADBE Set Matte3'),
      [4, 0, 0, 0],
    );
    expect(
      all(EffectKind.gradientWipe, {
        'wipeCompletion': 40,
        'wipeSoftness': 25,
        'invertGradient': 1,
      }, 'ADBE Gradient Wipe'),
      [0.4, 0.25, 1],
    );
    expect(
      all(EffectKind.texturize, {
        'lightDirection': 200,
        'textureContrast': 0.3,
      }, 'ADBE Texturize'),
      [200, 0.3],
    );
    expect(
      all(EffectKind.compoundBlur, {
        'maximumBlur': 7.5,
        'invertBlur': 1,
      }, 'ADBE Compound Blur'),
      [7.5, 1],
    );

    // Each under the number After Effects gives it, those left out skipped.
    for (final (kind, numbers) in const [
      (EffectKind.displacementMap, ['0002', '0003', '0004', '0005', '0007']),
      (EffectKind.setMatte, ['0002', '0003', '0005', '0006']),
      (EffectKind.gradientWipe, ['0001', '0002', '0005']),
      (EffectKind.texturize, ['0002', '0003']),
      (EffectKind.compoundBlur, ['0002', '0004']),
    ]) {
      final ae = aeOf(effectOf(kind, {}));
      expect(ae.values.keys, [
        for (final number in numbers) '${ae.matchName}-$number',
      ]);
    }
    const map = LayerId('m');
    for (final kind in EffectKind.values) {
      for (final parameter in kind.parameters) {
        if (parameter.unit == EffectParameterUnit.layer) {
          final ae = aeOf(effectOf(kind, {}).withLayer(parameter.id, map));
          expect(ae.reads, map, reason: '$kind');
          expect(ae.isToldByIt, kind.isToldByARow, reason: '$kind');
          expect(aeOf(effectOf(kind, {})).reads, isNull, reason: '$kind');
        }
      }
    }
  });

  test('a Channel Blur and an Unsharp Mask take the values as they are, a '
      'threshold a share of the whole there', () {
    expect(
      all(EffectKind.channelBlur, {
        'redBlurriness': 1,
        'greenBlurriness': 2.5,
        'blueBlurriness': 3,
        'alphaBlurriness': 4,
        'blurDimensions': 2,
        'repeatEdgePixels': 1,
      }, 'ADBE Channel Blur'),
      [1, 2.5, 3, 4, 1, 3],
    );
    expect(
      all(EffectKind.unsharpMask, {
        'unsharpAmount': 150,
        'unsharpRadius': 2.5,
        'unsharpThreshold': 51,
      }, 'ADBE Unsharp Mask2'),
      [150, 2.5, 0.2],
    );
  });

  // 🗣️I-226-Q4 A: AE has but Repeat Edge Pixels — Black off, the rest
  // on, Reflect and Wrap Around as the nearest it has.
  test('a blur\'s Border Type is AE\'s Repeat Edge Pixels, off for Black '
      'alone', () {
    for (final (kind, box) in [
      (EffectKind.blur, '0004'),
      (EffectKind.cameraLensBlur, '0021'),
      (EffectKind.fastBoxBlur, '0004'),
      (EffectKind.channelBlur, '0005'),
    ]) {
      final ae = [
        for (var word = 0; word < 4; word++)
          aeOf(effectOf(kind, {'repeatEdgePixels': word.toDouble()})),
      ];
      expect([for (final at in ae) still(at, box).single], [0, 1, 1, 1]);
      // Said when the export ends (🗣️I-117-Q2, aeLeftOutOf).
      expect([for (final at in ae) at.nearer], [
        <AeNearer>{},
        <AeNearer>{},
        {AeNearer.edgeAsRepeated},
        {AeNearer.edgeAsRepeated},
      ], reason: '$kind');
    }
  });

  // 🗣️I-226-Q4 A: AE's Directional and Radial Blur read nothing past the
  // layer — Black, and every other word written as it.
  test('a directional or a radial blur\'s Border Type but Black is said '
      'as Black', () {
    for (final kind in [EffectKind.directionalBlur, EffectKind.radialBlur]) {
      final ae = [
        for (var word = 0; word < 4; word++)
          aeOf(effectOf(kind, {'repeatEdgePixels': word.toDouble()})),
      ];
      expect([for (final at in ae) at.nearer], [
        <AeNearer>{},
        {AeNearer.edgeAsBlack},
        {AeNearer.edgeAsBlack},
        {AeNearer.edgeAsBlack},
      ], reason: '$kind');
    }
  });

  // 🗣️I-226-Q1 (유저 2026-12-16): 「공통 바닥부터」 — every effect's opacity
  // is AE's Compositing Options ▸ Effect Opacity, as it is.
  test('an effect\'s opacity is AE\'s Effect Opacity, whole where it is '
      'whole', () {
    for (final kind in [EffectKind.blur, EffectKind.hueSaturation]) {
      final half = aeOf(effectOf(kind, {'effectOpacity': 40}));
      expect(half.opacity!.value, [40], reason: '$kind');
      expect(aeOf(effectOf(kind, {})).opacity!.value, [100], reason: '$kind');
    }
  });

  test('a Directional Blur\'s length is turned to AE\'s tent', () {
    final ae = aeOf(
      effectOf(EffectKind.directionalBlur, {'direction': 90, 'blurLength': 40}),
    );
    expect(ae.matchName, 'ADBE Motion Blur');
    expect(still(ae, '0001'), [90]);
    expect(still(ae, '0002').single, closeTo(40 * 0.93, 1e-9));
  });

  test('a colour key is AE\'s Linear Color Key: its colour, its tolerance '
      'a percent, at its effect opacity', () {
    final ae = aeOf(
      LayerEffect(
        id: const EffectId('e'),
        kind: EffectKind.colorKey,
        parameters: {
          'tolerance': EffectParameter(value: 51),
          'effectOpacity': EffectParameter(value: 60),
          'keyOperation': EffectParameter(value: 1),
        },
        colors: {
          'keyColor': PropertyTrack<int>(
            keys: {0: const PropertyKey<int>(0xFF336699)},
          ),
        },
      ),
    );
    expect(ae.matchName, 'ADBE Linear Color Key2');
    expect(still(ae, '0003'), [0x33 / 255, 0x66 / 255, 0x99 / 255, 1]);
    expect(still(ae, '0005').single, closeTo(20, 1e-9));
    expect(still(ae, '0006'), [0], reason: 'the app\'s key is hard');
    expect(still(ae, '0007'), [2], reason: 'Keep Colors, AE\'s second word');
    expect(ae.opacity!.value, [60]);
  });

  test('Tint and Fill are AE\'s own, a colour as 0…1 and Fill\'s Opacity '
      'as a share', () {
    LayerEffect coloured(EffectKind kind, String id, double value) =>
        LayerEffect(
          id: const EffectId('e'),
          kind: kind,
          parameters: {id: EffectParameter(value: value)},
          colors: {
            for (final spec in kind.parameters)
              if (spec.unit == EffectParameterUnit.color)
                spec.id: PropertyTrack<int>(
                  keys: {
                    0: PropertyKey<int>(
                      spec.id == 'mapBlackTo' ? 0xFF000033 : 0xFF336699,
                    ),
                  },
                ),
          },
        );
    final tint = aeOf(coloured(EffectKind.tint, 'amountToTint', 40));
    expect(tint.matchName, 'ADBE Tint');
    expect(still(tint, '0001'), [0, 0, 0.2, 1]);
    expect(still(tint, '0002'), [0.2, 0.4, 0.6, 1]);
    expect(still(tint, '0003'), [40]);
    expect(tint.opacity!.value, [100]);
    final tones = aeOf(coloured(EffectKind.tritone, 'toneBlend', 40));
    expect(tones.matchName, 'ADBE Tritone');
    for (final number in ['0001', '0002', '0003']) {
      expect(still(tones, number), [0.2, 0.4, 0.6, 1]);
    }
    expect(still(tones, '0004'), [40]);
    for (final (stops, colours, nearer) in [
      (null, const [255, 128, 0], const <AeNearer>{}),
      (
        const [
          (at: 0.0, color: 0xFF000000),
          (at: 0.5, color: 0xFFC8C8C8),
          (at: 1.0, color: 0xFFFFFFFF),
        ],
        const [255, 200, 0],
        const <AeNearer>{},
      ),
      (
        const [(at: 0.0, color: 0xFF000000), (at: 0.75, color: 0xFFFFFFFF)],
        const [255, 170, 0],
        {AeNearer.stripAsThreeColours},
      ),
    ]) {
      final plain = effectOf(EffectKind.gradientMap, const {
        'mapGradientBlend': 35,
      });
      final mapped = aeOf(
        stops == null
            ? plain
            : plain.withDrawn(
                'mapGradient',
                PropertyTrack(keys: {0: PropertyKey(ColorStrip(stops))}),
              ),
      );
      expect(mapped.matchName, 'ADBE Tritone');
      expect(
        [
          for (final number in ['0001', '0002', '0003'])
            (still(mapped, number).first * 255).round(),
        ],
        colours,
      );
      expect(still(mapped, '0004'), [35]);
      expect(mapped.nearer, nearer, reason: '$stops');
    }
    final fill = aeOf(coloured(EffectKind.fill, 'fillOpacity', 40));
    expect(fill.matchName, 'ADBE Fill');
    expect(still(fill, '0002'), [0.2, 0.4, 0.6, 1]);
    expect(still(fill, '0005'), [0.4]);
  });

  test('Change Color and Change to Color are AE\'s own, its tolerances of '
      '2 and its softness of 1 for our hundred', () {
    LayerEffect coloured(EffectKind kind, Map<String, double> values) =>
        LayerEffect(
          id: const EffectId('e'),
          kind: kind,
          parameters: {
            for (final MapEntry(:key, :value) in values.entries)
              key: EffectParameter(value: value),
          },
          colors: {
            for (final spec in kind.parameters)
              if (spec.unit == EffectParameterUnit.color)
                spec.id: PropertyTrack<int>(
                  keys: {
                    0: PropertyKey<int>(
                      spec.id == 'changeTo' ? 0xFF000033 : 0xFF336699,
                    ),
                  },
                ),
          },
        );
    List<double> all(AeEffect ae, int count) => [
      for (var at = 1; at <= count; at += 1)
        if (still(ae, '000$at') case [final value]) value else double.nan,
    ];
    final change = aeOf(
      coloured(EffectKind.changeColor, {
        'changeColorView': 1,
        'hueTransform': 400,
        'lightnessTransform': -20,
        'saturationTransform': 30,
        'matchingTolerance': 12,
        'matchingSoftness': 34,
        'matchColors': 2,
        'invertColorCorrectionMask': 1,
      }),
    );
    expect(change.matchName, 'ADBE Change Color');
    expect(all(change, 9), [2, 400, -20, 30, isNaN, 12, 34, 3, 1]);
    expect(still(change, '0005'), [0.2, 0.4, 0.6, 1]);
    final to = aeOf(
      coloured(EffectKind.changeToColor, {
        'changeWhat': 3,
        'changeBy': 1,
        'hueTolerance': 5,
        'lightnessTolerance': 50,
        'saturationTolerance': 100,
        'changeSoftness': 40,
        'viewCorrectionMatte': 1,
      }),
    );
    expect(to.matchName, 'ADBE Change To Color');
    expect(all(to, 9), [isNaN, isNaN, 4, 2, 0.1, 1, 2, 0.4, 1]);
    expect(still(to, '0001'), [0.2, 0.4, 0.6, 1]);
    expect(still(to, '0002'), [0, 0, 0.2, 1]);
    final leave = aeOf(
      coloured(EffectKind.leaveColor, {
        'amountToDecolor': 70,
        'leaveTolerance': 12,
        'edgeSoftness': 34,
        'matchColors': 1,
      }),
    );
    expect(leave.matchName, 'ADBE Leave Color');
    expect(all(leave, 5), [70, isNaN, 12, 34, 2]);
    expect(still(leave, '0002'), [0.2, 0.4, 0.6, 1]);
    // As AE adds it: nothing taken out, red left, 15, 0 and by RGB.
    final added = aeOf(effectOf(EffectKind.leaveColor, const {}));
    expect(all(added, 5), [0, isNaN, 15, 0, 1]);
    expect(still(added, '0002'), [1, 0, 0, 1]);
  });

  test('Levels is AE\'s own with a value a channel: a level of 1 for our '
      '255, a gamma as it is, each channel\'s five after its group\'s mark',
      () {
    final levels = aeOf(
      LayerEffect(
        id: const EffectId('e'),
        kind: EffectKind.levels,
        parameters: {
          for (final (at, spec) in EffectKind.levels.parameters.indexed)
            spec.id: EffectParameter(
              value: at % 5 == 2 ? 1 + at / 10 : at * 5.1,
            ),
        },
      ),
    );
    expect(levels.matchName, 'ADBE Pro Levels2');
    expect(
      [
        for (final MapEntry(:key, :value) in levels.values.entries)
          (key, double.parse(value.value!.single.toStringAsFixed(6))),
      ],
      [
        for (var at = 0; at < 25; at += 1)
          (
            'ADBE Pro Levels2-00'
                '${'${4 + at + at ~/ 5 * 2}'.padLeft(2, '0')}',
            double.parse(
              (at % 5 == 2 ? 1 + at / 10 : at * 0.02).toStringAsFixed(6),
            ),
          ),
      ],
    );
    expect(levels.values.keys.last, 'ADBE Pro Levels2-0036');
  });

  test('Exposure, Gamma/Pedestal/Gain and Color Balance are AE\'s own, value '
      'for value, a group\'s two marks between Exposure\'s channels', () {
    /// [kind]'s lanes each at a value of its own, by the number of AE's
    /// property it went to.
    Map<int, double> numbered(EffectKind kind, String matchName) {
      final made = aeOf(
        LayerEffect(
          id: const EffectId('e'),
          kind: kind,
          parameters: {
            for (final (at, spec) in kind.parameters.indexed)
              spec.id: EffectParameter(
                value: spec.clamp(
                  spec.minimum + (spec.maximum - spec.minimum) * (at + 1) / 32,
                ),
              ),
          },
        ),
      );
      expect(made.matchName, matchName);
      return {
        for (final MapEntry(:key, :value) in made.values.entries)
          int.parse(key.substring(matchName.length + 1)): value.value!.single,
      };
    }

    double at(EffectKind kind, int lane) {
      final EffectParameterSpec(:minimum, :maximum) = kind.parameters[lane];
      return minimum + (maximum - minimum) * (lane + 1) / 32;
    }

    final exposure = numbered(EffectKind.exposure, 'ADBE Exposure2');
    expect(exposure.keys, [1, 3, 4, 5, 8, 9, 10, 13, 14, 15, 18, 19, 20, 22]);
    expect(exposure.values, [
      1,
      for (var lane = 1; lane < 13; lane += 1) at(EffectKind.exposure, lane),
      0,
    ]);
    final gain = numbered(
      EffectKind.gammaPedestalGain,
      'ADBE Gamma/Pedestal/Gain2',
    );
    expect(gain, {
      for (var lane = 0; lane < 10; lane += 1)
        lane + 1: at(EffectKind.gammaPedestalGain, lane),
    });
    final balance = numbered(EffectKind.colorBalance, 'ADBE Color Balance 2');
    expect(balance, {
      for (var lane = 0; lane < 9; lane += 1)
        lane + 1: at(EffectKind.colorBalance, lane),
      10: 0,
    });
    expect(
      numbered(EffectKind.colorBalanceHls, 'ADBE Color Balance (HLS)'),
      {
        for (var lane = 0; lane < 3; lane += 1)
          lane + 1: at(EffectKind.colorBalanceHls, lane),
      },
    );
  });

  test('Black & White, Photo Filter and Vibrance are AE\'s own, its Filter '
      'counting the line of AE\'s menu', () {
    AeEffect of(EffectKind kind, Map<String, double> lanes) => aeOf(
      LayerEffect(
        id: const EffectId('e'),
        kind: kind,
        parameters: {
          for (final MapEntry(:key, :value) in lanes.entries)
            key: EffectParameter(value: value),
        },
      ),
    );
    List<double> value(AeEffect effect, int number) =>
        effect.values['${effect.matchName}-000$number']!.value!;
    final grey = of(EffectKind.blackAndWhite, const {
      'greyMagentas': -20,
      'greyIsTinted': 1,
    });
    expect(grey.matchName, 'ADBE Black&White');
    expect([for (var at = 1; at < 8; at += 1) value(grey, at).single], [
      40,
      60,
      40,
      60,
      20,
      -20,
      1,
    ]);
    expect(value(grey, 8), [225 / 255, 211 / 255, 179 / 255, 1]);
    for (final (word, line) in [(0, 1), (19, 20), (20, 22)]) {
      final glass = of(EffectKind.photoFilter, {
        'photoFilterGlass': word.toDouble(),
        'photoFilterDensity': 60,
      });
      expect(glass.matchName, 'ADBE PhotoFilterPS');
      expect(value(glass, 1), [line]);
      expect(value(glass, 2), [236 / 255, 138 / 255, 0, 1]);
      expect([...value(glass, 3), ...value(glass, 4)], [60, 1]);
    }
    final live = of(EffectKind.vibrance, const {
      'vibranceAmount': 30,
      'vibranceSaturation': -10,
    });
    expect(live.matchName, 'ADBE Vibrance');
    expect([...value(live, 1), ...value(live, 2)], [30, -10]);
  });

  test('Shift Channels, Posterize and Threshold are AE\'s own, a level 0…1 '
      'to a script', () {
    AeEffect of(EffectKind kind, Map<String, double> lanes) => aeOf(
      LayerEffect(
        id: const EffectId('e'),
        kind: kind,
        parameters: {
          for (final MapEntry(:key, :value) in lanes.entries)
            key: EffectParameter(value: value),
        },
      ),
    );
    final shift = of(EffectKind.shiftChannels, const {
      'takeAlphaFrom': 8,
      'takeRedFrom': 0,
      'takeBlueFrom': 9,
    });
    expect(shift.matchName, 'ADBE Shift Channels');
    expect(
      [for (final channel in shift.values.values) channel.value!.single],
      [9, 1, 3, 10],
    );
    expect(shift.values.keys.last, 'ADBE Shift Channels-0004');
    final posterize = of(EffectKind.posterize, const {'posterizeLevel': 5});
    expect(posterize.matchName, 'ADBE Posterize');
    expect(posterize.values['ADBE Posterize-0001']!.value, [5]);
    final threshold = of(EffectKind.threshold, const {'thresholdLevel': 51});
    expect(threshold.matchName, 'ADBE Threshold2');
    expect(threshold.values['ADBE Threshold2-0001']!.value, [0.2]);
  });

  test('Invert is AE\'s own, its Channel counting the lines of AE\'s menu', () {
    expect(
      [
        for (var channel = 0.0; channel < 13; channel += 1)
          aeOf(
            LayerEffect(
              id: const EffectId('e'),
              kind: EffectKind.invert,
              parameters: {'invertChannel': EffectParameter(value: channel)},
            ),
          ).values['ADBE Invert-0001']!.value!.single,
      ],
      // RGB and its three; HLS and its; YIQ and its; Alpha.
      [1, 2, 3, 4, 6, 7, 8, 9, 11, 12, 13, 14, 16],
    );
    final made = aeOf(
      LayerEffect(
        id: const EffectId('e'),
        kind: EffectKind.invert,
        parameters: {'invertBlend': EffectParameter(value: 30)},
      ),
    );
    expect(made.matchName, 'ADBE Invert');
    expect(made.values['ADBE Invert-0002']!.value, [30]);
  });

  test('Glow is AE\'s own: its threshold of 255 and its midpoint of 1 for '
      'our hundred, each operation the number AE has it at', () {
    final glow = aeOf(
      LayerEffect(
        id: const EffectId('e'),
        kind: EffectKind.glow,
        parameters: {
          for (final MapEntry(:key, :value) in const {
            'glowBasedOn': 0.0,
            'glowThreshold': 40.0,
            'glowRadius': 25.0,
            'glowIntensity': 1.5,
            'compositeOriginal': 2.0,
            'glowOperation': 4.0,
            'glowColors': 1.0,
            'colorLooping': 3.0,
            'colorLoops': 7.0,
            'colorPhase': 45.0,
            'glowMidpoint': 25.0,
            'glowDimensions': 1.0,
          }.entries)
            key: EffectParameter(value: value),
        },
        colors: {
          'glowColorA': PropertyTrack<int>(
            keys: {0: const PropertyKey<int>(0xFF336699)},
          ),
          'glowColorB': PropertyTrack<int>(
            keys: {0: const PropertyKey<int>(0xFF000033)},
          ),
        },
      ),
    );
    expect(glow.matchName, 'ADBE Glo2');
    expect(
      [
        for (final number in const [
          '0001', '0002', '0003', '0004', '0005', '0006', //
          '0007', '0008', '0009', '0010', '0011', '0014',
        ])
          still(glow, number).single,
      ],
      [1, closeTo(102, 1e-9), 25, 1.5, 3, 6, 2, 4, 7, 45, 0.25, 2],
    );
    expect(still(glow, '0012'), [0.2, 0.4, 0.6, 1]);
    expect(still(glow, '0013'), [0, 0, 0.2, 1]);
    List<double> colors(double glowColors) => still(
      aeOf(
        effectOf(EffectKind.glow, {
          'glowBasedOn': 0,
          'glowColors': glowColors,
        }),
      ),
      '0007',
    );
    expect([colors(0), colors(1)], [
      [1],
      [2],
    ]);
  });

  test('Gradient Ramp is AE\'s own, its points where they rest on the paper '
      'till they are keyed, its blend a share', () {
    final plain = aeOf(effectOf(EffectKind.gradientRamp, const {}));
    expect(plain.matchName, 'ADBE Ramp');
    List<List<double>> valuesOf(AeEffect of) => [
      for (final number in const [
        '0001',
        '0002',
        '0003',
        '0004',
        '0005',
        '0006',
        '0007',
      ])
        still(of, number),
    ];
    expect(valuesOf(plain), [
      [20, 0],
      [0, 0, 0, 1],
      [20, 20],
      [1, 1, 1, 1],
      [1],
      [0],
      [0],
    ]);
    final keyed = aeOf(
      LayerEffect(
        id: const EffectId('e'),
        kind: EffectKind.gradientRamp,
        parameters: {
          'rampShape': EffectParameter(value: 1),
          'rampScatter': EffectParameter(value: 40),
          'rampBlend': EffectParameter(value: 25),
        },
        colors: {
          'rampEndColor': PropertyTrack<int>(
            keys: {0: const PropertyKey<int>(0xFF336699)},
          ),
        },
        points: {
          'rampEnd': TransformTrack.empty().copyWith(
            position: PropertyTrack<CanvasPoint>(
              keys: {0: PropertyKey(CanvasPoint(x: 7, y: 9))},
            ),
          ),
        },
      ),
    );
    expect(valuesOf(keyed), [
      [20, 0],
      [0, 0, 0, 1],
      [7, 9],
      [0.2, 0.4, 0.6, 1],
      [2],
      [40],
      [0.25],
    ]);
  });

  test('Noise is AE\'s own', () {
    List<List<double>> valuesOf(AeEffect of) => [
      for (final number in const ['0001', '0002']) still(of, number),
    ];
    final plain = aeOf(effectOf(EffectKind.noise, const {}));
    expect(plain.matchName, 'ADBE Noise2');
    expect(valuesOf(plain), [
      [0],
      [1],
    ]);
    expect(
      valuesOf(
        aeOf(
          effectOf(EffectKind.noise, {'noiseAmount': 35, 'useColorNoise': 0}),
        ),
      ),
      [
        [35],
        [0],
      ],
    );
  });

  test('Simple Choker is AE\'s own', () {
    final choker = aeOf(effectOf(EffectKind.simpleChoker, {'chokeMatte': -7}));
    expect(choker.matchName, 'ADBE Simple Choker');
    expect(still(choker, '0002'), [-7]);
  });

  // Its light a quarter in from the upper left of the paper, and the layer
  // resized, that its shadow ends with it nowhere.
  test('Radial Shadow is AE\'s own, its opacity and its influence 0…1', () {
    expect(
      all(EffectKind.radialShadow, {
        'shadowOpacity': 40,
        'projectionDistance': 12,
        'shadowSoftness': 6,
        'shadowRender': 1,
        'colorInfluence': 150,
        'shadowOnly': 1,
      }, 'ADBE Radial Shadow'),
      [0, 0, 0, 1, 0.4, 10, 5, 12, 6, 2, 1.5, 1, 1],
    );
  });

  test('the two bevels are AE\'s own, value for value', () {
    const white = [1.0, 1.0, 1.0, 1.0];
    expect(
      all(
        EffectKind.bevelAlpha,
        {'edgeThickness': 7, 'lightAngle': 30},
        'ADBE Bevel Alpha',
      ),
      [7, 30, ...white, 0.4],
    );
    expect(
      all(
        EffectKind.bevelEdges,
        {'edgeThickness': 0.25, 'lightIntensity': 0.5},
        'ADBE Bevel Edges',
      ),
      [0.25, -60, ...white, 0.5],
    );
  });

  test('Matte Choker is AE\'s own, its grey softnesses 0…1', () {
    final choker = aeOf(
      effectOf(EffectKind.matteChoker, {
        'geometricSoftness1': 9,
        'choke1': 3,
        'greyLevelSoftness1': 25,
        'geometricSoftness2': 6,
        'choke2': -2,
        'greyLevelSoftness2': 80,
        'iterations': 4,
      }),
    );
    expect(choker.matchName, 'ADBE Matte Choker');
    expect(
      [for (var at = 1; at <= 7; at += 1) still(choker, '000$at')],
      [
        [9],
        [3],
        [0.25],
        [6],
        [-2],
        [0.8],
        [4],
      ],
    );
  });

  test('Drop Shadow is AE\'s own, its opacity of 255 for our hundred', () {
    final shadow = aeOf(
      LayerEffect(
        id: const EffectId('e'),
        kind: EffectKind.dropShadow,
        parameters: {
          for (final MapEntry(:key, :value) in const {
            'shadowOpacity': 40.0,
            'shadowDirection': 210.0,
            'shadowDistance': 12.5,
            'shadowSoftness': 7.0,
            'shadowOnly': 1.0,
          }.entries)
            key: EffectParameter(value: value),
        },
        colors: {
          'shadowColor': PropertyTrack<int>(
            keys: {0: const PropertyKey<int>(0xFF336699)},
          ),
        },
      ),
    );
    expect(shadow.matchName, 'ADBE Drop Shadow');
    expect(
      [
        for (final number in const ['0002', '0003', '0004', '0005', '0006'])
          still(shadow, number).single,
      ],
      [closeTo(102, 1e-9), 210, 12.5, 7, 1],
    );
    expect(still(shadow, '0001'), [0.2, 0.4, 0.6, 1]);
  });

  test('Radial Blur takes the app\'s values as they are, its centre at '
      'rest the paper\'s middle, Best AE\'s High', () {
    final ae = aeOf(
      effectOf(EffectKind.radialBlur, {'amount': 25, 'type': 1}),
    );
    expect(ae.matchName, 'ADBE Radial Blur');
    expect(still(ae, '0001'), [25]);
    expect(still(ae, '0002'), [20, 10]);
    expect(still(ae, '0003'), [2], reason: 'Zoom');
    expect(still(ae, '0004'), [2], reason: 'Best is High');
  });

  test('Camera Lens Blur divides what the app holds in 0…255 down to AE\'s '
      '0…1', () {
    final ae = aeOf(
      effectOf(EffectKind.cameraLensBlur, {
        'blurRadius': 12,
        'highlightThreshold': 204,
        'blurFocalDistance': 51,
      }),
    );
    expect(ae.matchName, 'ADBE Camera Lens Blur');
    expect(still(ae, '0001'), [12]);
    expect(still(ae, '0018').single, closeTo(0.8, 1e-9));
    expect(still(ae, '0013').single, closeTo(0.2, 1e-9));
  });

  test('Camera Lens Blur says what AE\'s has none of: a softened edge, a rim '
      'of colour, a highlight\'s colour kept', () {
    Set<AeNearer> nearerOf(Map<String, double> lanes) => aeOf(
      effectOf(EffectKind.cameraLensBlur, {'blurRadius': 12, ...lanes}),
    ).nearer;
    expect(nearerOf({}), isEmpty);
    for (final lane in {
      'irisSoftness': 20.0,
      'irisAberration': -20.0,
      'highlightPreserve': 20.0,
    }.entries) {
      expect(
        nearerOf({lane.key: lane.value}),
        {AeNearer.lensAsHardAndWhite},
        reason: lane.key,
      );
    }
    expect(
      nearerOf({'irisSoftness': 20, 'repeatEdgePixels': 2}),
      {AeNearer.edgeAsRepeated, AeNearer.lensAsHardAndWhite},
    );
  });

  test('Hue/Saturation is AE\'s master three', () {
    final ae = aeOf(
      effectOf(EffectKind.hueSaturation, {
        'hue': -30,
        'saturation': 40,
        'lightness': 10,
      }),
    );
    expect(ae.matchName, 'ADBE HUE SATURATION');
    expect(
      [still(ae, '0004'), still(ae, '0005'), still(ae, '0006')],
      [
        [-30],
        [40],
        [10],
      ],
    );
  });

  test('a keyed value is AE\'s at every frame; a switched-off effect is '
      'carried switched off', () {
    final ae = aeOf(
      LayerEffect(
        id: const EffectId('e'),
        kind: EffectKind.blur,
        enabled: false,
        parameters: {
          'blurriness': EffectParameter(
            track: PropertyTrack<double>(
              keys: {
                0: const PropertyKey<double>(0),
                2: const PropertyKey<double>(20),
              },
            ),
          ),
        },
      ),
      frames: 3,
    );
    expect(ae.enabled, isFalse);
    final frames = ae.values['ADBE Box Blur2-0001']!.frames!;
    expect(frames.map((value) => value.single), [
      0,
      aeBoxRadiusOf(10),
      aeBoxRadiusOf(20),
    ]);
  });

  // fx-masks-and-mattes: a mask is AE's own kind of thing — its layer's,
  // by its own names. That After Effects draws them so is to be seen there.
  group('a mask is one of After Effects\' own', () {
    EffectParameter keyed(Map<int, double> values) => EffectParameter(
      track: PropertyTrack<double>(
        keys: {
          for (final MapEntry(key: frame, :value) in values.entries)
            frame: PropertyKey<double>(value),
        },
      ),
    );

    /// A mask drawn as [drawn], 20 × 10 about the paper's middle, (20, 10).
    LayerEffect maskOf(
      MaskShape drawn, {
      Map<String, EffectParameter> parameters = const {},
      Map<int, MaskPath> path = const {},
      bool enabled = true,
    }) => LayerEffect(
      id: const EffectId('m'),
      kind: EffectKind.mask,
      enabled: enabled,
      drawn: drawn,
      parameters: {
        maskShapeId: EffectParameter(value: drawn.index.toDouble()),
        maskWidthId: EffectParameter(value: 20),
        maskHeightId: EffectParameter(value: 10),
        ...parameters,
      },
      handDrawn: {
        maskPathId: PropertyTrack<DrawnValue>(
          keys: {
            for (final MapEntry(key: frame, value: corners) in path.entries)
              frame: PropertyKey<DrawnValue>(corners),
          },
        ),
      },
    );

    AeMask aeMask(LayerEffect mask, {int frames = 1}) =>
        aeMaskOf(mask, frames: frames, paper: paper, blocks: null);

    /// Where the corners of a path's value lie.
    List<List<double>> cornersOf(List<double> path) => [
      for (var at = 0; at < path.length; at += 6) [path[at], path[at + 1]],
    ];

    /// The handles of a path's value, in and out of each corner.
    List<List<double>> handlesOf(List<double> path) => [
      for (var at = 0; at < path.length; at += 6) path.sublist(at + 2, at + 6),
    ];

    Matcher near(List<List<double>> corners) => equals([
      for (final corner in corners)
        [for (final number in corner) closeTo(number, 1e-9)],
    ]);

    test('a rectangle is its four corners, straight between, as it is '
        'turned', () {
      final still = aeMask(maskOf(MaskShape.rect)).path.value!;
      expect(
        cornersOf(still),
        near([
          [10, 5],
          [30, 5],
          [30, 15],
          [10, 15],
        ]),
      );
      expect(handlesOf(still).expand((of) => of).every((n) => n == 0), isTrue);

      final turned = aeMask(
        maskOf(
          MaskShape.rect,
          parameters: {maskRotationId: EffectParameter(value: 90)},
        ),
      ).path.value!;
      expect(
        cornersOf(turned),
        near([
          [25, 0],
          [25, 20],
          [15, 20],
          [15, 0],
        ]),
        reason: 'clockwise, as After Effects turns',
      );
    });

    test('an ellipse is four points and the handles that round it', () {
      final path = aeMask(maskOf(MaskShape.ellipse)).path.value!;
      expect(
        cornersOf(path),
        near([
          [20, 5],
          [30, 10],
          [20, 15],
          [10, 10],
        ]),
      );
      const rx = 10 * 0.5522847498;
      const ry = 5 * 0.5522847498;
      expect(handlesOf(path), [
        for (final (x, y) in const [(rx, 0.0), (0.0, ry), (-rx, 0.0), (0.0, -ry)])
          [
            closeTo(-x, 1e-6),
            closeTo(-y, 1e-6),
            closeTo(x, 1e-6),
            closeTo(y, 1e-6),
          ],
      ]);
    });

    test('a polygon is its corners as they walk, in its box — and of no '
        'three it covers nothing', () {
      MaskPath corners(double top) => MaskPath([
        CanvasPoint(x: 0, y: top),
        CanvasPoint(x: 0.5, y: 0.5),
        CanvasPoint(x: -0.5, y: 0.5),
      ]);
      final walked = aeMask(
        maskOf(
          MaskShape.polygon,
          path: {0: corners(-0.5), 2: corners(0.3)},
        ),
        frames: 3,
      ).path.frames!;
      expect(
        [for (final at in walked) cornersOf(at).first],
        near([
          [20, 5],
          [20, 9],
          [20, 13],
        ]),
      );
      expect(cornersOf(walked.last).last, [10, 15]);

      final bare = aeMask(maskOf(MaskShape.lasso)).path.value!;
      expect(cornersOf(bare), List.filled(3, [20, 10]));
    });

    test('its mode, Inverted, feather, opacity and expansion are AE\'s '
        'under the same names, a switched-off one in mode None', () {
      final ae = aeMask(
        maskOf(
          MaskShape.rect,
          parameters: {
            maskModeId: EffectParameter(
              value: MaskMode.subtract.index.toDouble(),
            ),
            maskInvertedId: EffectParameter(value: 1),
            maskFeatherId: keyed({0: 0, 2: 12}),
            maskOpacityId: EffectParameter(value: 40),
            maskExpansionId: EffectParameter(value: -3),
          },
        ),
        frames: 3,
      );
      expect((ae.mode, ae.inverted), (MaskMode.subtract, true));
      expect(ae.feather.frames, [
        [0],
        [6],
        [12],
      ]);
      expect(ae.opacity.value!.single, closeTo(40, 1e-9));
      expect(ae.expansion.value, [-3]);
      expect(ae.nearer, isEmpty);
      expect(aeMask(maskOf(MaskShape.rect, enabled: false)).mode, isNull);
    });

    test('a mode or Inverted that changes is what it is as the comp opens, '
        'and said', () {
      for (final (lane, values) in [
        (maskModeId, {0: 1.0, 2: 2.0}),
        (maskInvertedId, {0: 1.0, 2: 0.0}),
      ]) {
        final ae = aeMask(
          maskOf(MaskShape.rect, parameters: {lane: keyed(values)}),
          frames: 4,
        );
        expect(
          (ae.mode, ae.inverted),
          (
            lane == maskModeId ? MaskMode.subtract : MaskMode.add,
            lane == maskInvertedId,
          ),
        );
        expect(ae.nearer, {AeNearer.maskHeldAsItOpens}, reason: lane);
      }
    });
  });

  test('a kind After Effects has none of is not carried — nor one this '
      'build has no word for (-Q3, card '
      'files-open-across-versions-from-the-public-release)', () {
    for (final effect in [
      LayerEffect(id: const EffectId('e'), kind: EffectKind.celNumber),
      LayerEffect.fromJson({
        'id': {'value': 'e'},
        'kind': 'glow2',
      }),
    ]) {
      expect(
        aeEffectOf(
          effect,
          comp: (frames: 1, rate: ProjectFrameRate.fps24),
          paper: paper,
          blocks: null,
        ),
        isNull,
        reason: effect.label,
      );
    }
  });
}
