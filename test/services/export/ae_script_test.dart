import 'dart:math' as math;

import 'package:anicel/src/core/neighbour_pairs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/services/export/ae_script.dart';

void main() {
  /// A transform property's path from its layer starts at the group.
  const tf = '"ADBE Transform Group"';

  AeTransform still({
    List<double> anchor = const [4, 4],
    List<double> position = const [4, 4],
  }) => AeTransform(
    anchor: AeChannel.still(anchor),
    position: AeChannel.still(position),
    scale: const AeChannel.still([100, 100]),
    rotation: const AeChannel.still([0]),
    opacity: const AeChannel.still([100]),
  );

  String scriptOf(List<AeComp> comps, {ProjectFrameRate? rate}) =>
      writeAeScript(
        AeScript(
          name: 'Work',
          rate: rate ?? ProjectFrameRate.fps24,
          comps: comps,
        ),
      );

  AeComp compOf(List<AeLayer> layers, {String name = 'c1 canvas'}) => AeComp(
    name: name,
    width: 8,
    height: 8,
    frames: 11,
    layers: layers,
  );

  test('an effect reads a row by the layer its comp has it on, once both '
      'stand — one a row tells is off where there is none', () {
    AeEffect reading(String row, {bool told = true}) => AeEffect(
      matchName: 'ADBE Set Matte3',
      values: const {},
      reads: LayerId(row),
      isToldByIt: told,
    );
    final map = AeLayer(
      name: 'M map',
      source: const AeNullSource(),
      transform: still(),
      enabled: false,
    );
    final script = scriptOf([
      AeComp(
        name: 'c1 canvas',
        width: 8,
        height: 8,
        frames: 11,
        layers: [
          AeLayer(
            name: 'A',
            source: const AeNullSource(),
            transform: still(),
            effects: [
              const AeEffect(matchName: 'ADBE Tint', values: {}),
              reading('m'),
              reading('gone'),
              reading('gone', told: false),
            ],
          ),
          map,
        ],
        maps: {const LayerId('m'): map},
      ),
    ]);
    final calls = [
      for (final line in script.split('\n'))
        if (line.startsWith('  read(') || line.contains(').enabled = false;'))
          line.trim(),
    ];
    expect(calls, [
      'read(L[0], 2, L[1]);',
      'prop(L[0], ["ADBE Effect Parade", 3]).enabled = false;',
    ]);
    expect(
      script.indexOf(calls.first),
      greaterThan(script.lastIndexOf('L[1] = ')),
    );
  });

  test('a layer is shown through another by After Effects\' own track '
      'matte, once both stand — read as it is set', () {
    for (final (luminance, inverted, type) in const [
      (false, false, 'ALPHA'),
      (false, true, 'ALPHA_INVERTED'),
      (true, false, 'LUMA'),
      (true, true, 'LUMA_INVERTED'),
    ]) {
      final cut = AeLayer(
        name: 'A',
        source: const AeNullSource(),
        transform: still(),
      );
      final by = AeLayer(
        name: 'M',
        source: const AeNullSource(),
        transform: still(),
      );
      final script = scriptOf([
        AeComp(
          name: 'c1 canvas',
          width: 8,
          height: 8,
          frames: 11,
          layers: [cut, by],
          mattes: [
            (layer: cut, by: by, luminance: luminance, inverted: inverted),
          ],
        ),
      ]);
      final linked = script.indexOf('matte(L[0], L[1], TrackMatteType.$type);');
      expect(linked, greaterThan(script.lastIndexOf('L[1] = ')));
    }
    expect(scriptOf([compOf(const [])]), isNot(contains('  matte(L')));
  });

  group('a value that never changes is held, one that does is keyed', () {
    test('a still channel is one value', () {
      expect(AeChannel.sampled(5, (_) => [3, 4]).value, [3, 4]);
      expect(
        AeChannel.sampled(5, (frame) => [frame * 1.0]).frames,
        hasLength(5),
      );
    });

    test('keys stand only where a line through the frames bends', () {
      // 0 → 50 over frames 0..5, then held at 50 to frame 10.
      final rotation = AeChannel.sampled(
        11,
        (frame) => [if (frame <= 5) frame * 10.0 else 50],
      );
      final script = scriptOf([
        compOf([
          AeLayer(
            name: 'A',
            source: const AeNullSource(),
            transform: AeTransform(
              anchor: const AeChannel.still([4, 4]),
              position: const AeChannel.still([4, 4]),
              scale: const AeChannel.still([100, 100]),
              rotation: rotation,
              opacity: const AeChannel.still([100]),
            ),
          ),
        ]),
      ]);
      expect(
        script,
        contains(
          'keys(L[0], [$tf, "ADBE Rotate Z"], [0, 5, 10], [0, 50, 50]);',
        ),
      );
      expect(
        script,
        contains('hold(L[0], [$tf, "ADBE Scale"], [100, 100]);'),
      );
    });

    /// The frames [value] is keyed on, turning over [count] of them.
    List<int> keyedOn(int count, double Function(int frame) value) {
      final script = scriptOf([
        compOf([
          AeLayer(
            name: 'A',
            source: const AeNullSource(),
            transform: AeTransform(
              anchor: const AeChannel.still([4, 4]),
              position: const AeChannel.still([4, 4]),
              scale: const AeChannel.still([100, 100]),
              rotation: AeChannel.sampled(count, (frame) => [value(frame)]),
              opacity: const AeChannel.still([100]),
            ),
          ),
        ]),
      ]);
      final keyed = RegExp(
        r'"ADBE Rotate Z"\], \[([^\]]*)\]',
      ).firstMatch(script)!.group(1)!;
      return [for (final frame in keyed.split(', ')) int.parse(frame)];
    }

    // 🐛card a-straight-zoom-leaves-for-after-effects-with-a-key-on-every-
    // frame (검증/서피스 2026-12-24).
    test('a line no one sees a frame leave is its two ends', () {
      // A frame of 24 off a line of 100 → 200 by 3e-4, as a straight zoom of
      // an older build plays.
      expect(
        keyedOn(24, (at) => 100 + 100 * at / 23 + 3e-4 * (at.isOdd ? 1 : -1)),
        [0, 23],
      );
    });

    test('🚨but a slow curve is keyed where it is off the line between its '
        'keys, however little it bends at a frame', () {
      // An arc 0.05 off its line at the middle, and by a few 1e-5 a frame.
      double arc(int at) => 0.05 * (1 - math.pow(at / 50 - 1, 2));
      final keyed = keyedOn(101, arc);
      expect(keyed, contains(50));
      expect(keyed.length, inInclusiveRange(5, 20));
      for (final (from, to) in neighbourPairs(keyed)) {
        for (var at = from; at <= to; at += 1) {
          final line =
              arc(from) + (arc(to) - arc(from)) * (at - from) / (to - from);
          expect((arc(at) - line).abs(), lessThanOrEqualTo(1e-3));
        }
      }
    });

    test('a moving anchor is keyed at every frame — it is spatial', () {
      final script = scriptOf([
        compOf([
          AeLayer(
            name: 'A',
            source: const AeNullSource(),
            transform: AeTransform(
              anchor: AeChannel.sampled(3, (frame) => [frame * 2.0, 0]),
              position: const AeChannel.still([4, 4]),
              scale: const AeChannel.still([100, 100]),
              rotation: const AeChannel.still([0]),
              opacity: const AeChannel.still([100]),
            ),
          ),
        ]),
      ]);
      expect(
        script,
        contains(
          'keys(L[0], [$tf, "ADBE Anchor Point"], [0, 1, 2], '
          '[[0, 0], [2, 0], [4, 0]]);',
        ),
      );
    });

    test('a moving position is keyed as its two dimensions apart', () {
      final script = scriptOf([
        compOf([
          AeLayer(
            name: 'A',
            source: const AeNullSource(),
            transform: AeTransform(
              anchor: const AeChannel.still([4, 4]),
              // x runs a line; y holds, then steps once.
              position: AeChannel.sampled(
                5,
                (frame) => [frame * 1.0, if (frame < 3) 0 else 7],
              ),
              scale: const AeChannel.still([100, 100]),
              rotation: const AeChannel.still([0]),
              opacity: const AeChannel.still([100]),
            ),
          ),
        ]),
      ]);
      expect(script, contains('split(L[0]);'));
      expect(
        script,
        contains('keys(L[0], [$tf, "ADBE Position_0"], [0, 4], [0, 4]);'),
      );
      expect(
        script,
        contains(
          'keys(L[0], [$tf, "ADBE Position_1"], [0, 2, 3, 4], '
          '[0, 0, 7, 7]);',
        ),
      );
      expect(script, isNot(contains('(L[0], [$tf, "ADBE Position"]')));
    });
  });

  group('the layers of a comp', () {
    test('a cel comp holds each cel a frame, its file imported once', () {
      const bank = AeComp(
        name: 'A cels',
        width: 8,
        height: 8,
        frames: 3,
        tucked: true,
        layers: [
          AeLayer(name: '1', source: AeStill(path: 'A/A0001.png', frame: 0)),
          AeLayer(name: '2', source: AeStill(path: 'A/A0002.png', frame: 1)),
        ],
      );
      final script = scriptOf([
        bank,
        compOf([
          AeLayer(
            name: 'A',
            source: const AeCompSource(bank),
            timeRemap: const [
              (frame: 0, source: 0),
              (frame: 3, source: 2),
              (frame: 5, source: 1),
            ],
            transform: still(),
          ),
        ]),
      ]);
      expect(script, contains('C[0] = comp("A cels", 8, 8, 3, parts);'));
      expect(script, contains('S[0] = footage("A/A0001.png");'));
      expect(script, contains('L[1] = still(C[0], S[1], 1, 1);'));
      expect(script, contains('C[1] = comp("c1 canvas", 8, 8, 11, bin);'));
      expect(script, contains('L[0] = C[1].layers.add(C[0]);'));
      expect(script, contains('remap(L[0], [0, 3, 5], [0, 2, 1]);'));
      // Measured in AE: a remapped comp left to follow its holder's rate
      // drew the wrong cels; a value between two frames is read as the
      // lower one.
      expect(script, contains('layer.source.preserveNestedFrameRate = true;'));
      expect(script, contains('values.push(t(sources[i]));'));
    });

    test('a layer under a folder is parented to its null, which goes on top',
        () {
      final folder = AeLayer(
        name: 'F',
        source: const AeNullSource(),
        transform: still(),
      );
      final script = scriptOf([
        compOf([
          folder,
          AeLayer(
            name: 'A',
            source: const AeNullSource(),
            parent: folder,
            transform: still(),
          ),
        ]),
      ]);
      expect(script, contains('L[0] = C[0].layers.addNull(C[0].duration);'));
      expect(script, contains('parent(L[1], L[0]);'));
      expect(script, contains('L[0].moveToBeginning();'));
      // The parent is set before the values, which are in its space.
      expect(
        script.indexOf('parent(L[1], L[0]);'),
        lessThan(
          script.indexOf('hold(L[1], [$tf, "ADBE Anchor Point"]'),
        ),
      );
    });

    test('a blend is After Effects\' own name, a hidden row is off', () {
      final script = scriptOf([
        compOf(const [
          AeLayer(
            name: 'A',
            source: AeNullSource(),
            blend: LayerBlendMode.multiply,
            enabled: false,
          ),
          AeLayer(
            name: 'B',
            source: AeNullSource(),
            blend: LayerBlendMode.passThrough,
          ),
        ]),
      ]);
      expect(script, contains('L[0].blendingMode = BlendingMode.MULTIPLY;'));
      expect(script, contains('L[0].enabled = false;'));
      expect(script, isNot(contains('L[1].blendingMode')));
      expect(script, isNot(contains('L[1].enabled')));
    });
  });

  test('a guide is After Effects\' guide layer, a still held as long as '
      'it is told', () {
    final script = scriptOf([
      compOf(const [
        AeLayer(
          name: 'C1_camera.png',
          source: AeStill(path: 'C1_camera.png', frame: 0, length: 11),
          guide: true,
        ),
        AeLayer(name: 'B', source: AeNullSource()),
      ]),
    ]);
    expect(script, contains('L[0] = still(C[0], S[0], 0, 11);'));
    // After Effects holds it that long — checked there (2026-10-30); here,
    // that the script says so.
    expect(script, contains('layer.outPoint = t(frame + length);'));
    expect(script, contains('L[0].guideLayer = true;'));
    expect(script, isNot(contains('L[1].guideLayer')));
  });

  test('a layer that stencils what is under it is so in place of a blend',
      () {
    final script = scriptOf([
      compOf(const [
        AeLayer(name: 'B', source: AeNullSource()),
        AeLayer(name: 'C', source: AeNullSource(), stencils: true),
      ]),
    ]);
    expect(
      script,
      contains('L[1].blendingMode = BlendingMode.STENCIL_ALPHA;'),
    );
    expect(script, isNot(contains('L[0].blendingMode')));
  });

  test('a sound is its file beside the script, laid as it is', () {
    final script = scriptOf([
      compOf(const [AeLayer(name: 'C1.wav', source: AeSound('C1.wav'))]),
    ]);
    expect(script, contains('S[0] = footage("C1.wav");'));
    expect(script, contains('L[0] = C[0].layers.add(S[0]);'));
    expect(script, contains('L[0].name = "C1.wav";'));
    expect(script, isNot(contains('hold(L[0]')));
  });

  test('the rate is written as its fraction', () {
    final script = scriptOf([
      compOf(const []),
    ], rate: const ProjectFrameRate.ntsc(24));
    expect(script, contains('var RATE_N = 24000;'));
    expect(script, contains('var RATE_D = 1001;'));
  });

  test('the script is ASCII alone — every other character escaped', () {
    final script = writeAeScript(
      AeScript(
        name: '作品 "1"',
        rate: ProjectFrameRate.fps24,
        comps: [
          compOf(const [], name: 'カット\\1'),
        ],
      ),
    );
    expect(script.codeUnits.every((unit) => unit < 0x80), isTrue);
    // Each character past ASCII as its escape, spelled out here from char
    // codes so the expectation does not go through the same escaping.
    final slash = String.fromCharCode(0x5c);
    String escaped(String text) => [
      for (final unit in text.codeUnits)
        '${slash}u${unit.toRadixString(16).padLeft(4, '0')}',
    ].join();
    expect(
      script,
      contains('addFolder("${escaped('作品')} $slash"1$slash"")'),
    );
    expect(
      script,
      contains('comp("${escaped('カット')}$slash${slash}1", 8, 8, 11, bin)'),
    );
  });

  group('formatAeNumber', () {
    test('integers bare, fractions trimmed to four decimals', () {
      expect(formatAeNumber(960), '960');
      expect(formatAeNumber(-45), '-45');
      expect(formatAeNumber(970.5), '970.5');
      expect(formatAeNumber(150.25), '150.25');
      expect(formatAeNumber(1.23456789), '1.2346');
      expect(formatAeNumber(0.10000), '0.1');
    });
  });

  test('a layer\'s effects are After Effects\' own, each by its place among '
      'the layer\'s — its values, its mix, its switch', () {
    final script = scriptOf([
      compOf([
        AeLayer(
          name: 'A',
          source: const AeNullSource(),
          effects: [
            const AeEffect(
              matchName: 'ADBE Gaussian Blur 2',
              values: {
                'ADBE Gaussian Blur 2-0001': AeChannel.still([11.7]),
              },
            ),
            AeEffect(
              matchName: 'ADBE Linear Color Key2',
              values: {
                'ADBE Linear Color Key2-0005': AeChannel.sampled(
                  3,
                  (frame) => [frame * 10.0],
                ),
              },
              opacity: const AeChannel.still([40]),
              enabled: false,
            ),
          ],
        ),
      ]),
    ]);
    const parade = '"ADBE Effect Parade"';
    expect(script, contains('fx(L[0], "ADBE Gaussian Blur 2");'));
    expect(
      script,
      contains('hold(L[0], [$parade, 1, "ADBE Gaussian Blur 2-0001"], 11.7);'),
    );
    expect(script, contains('fx(L[0], "ADBE Linear Color Key2");'));
    expect(
      script,
      contains(
        'keys(L[0], [$parade, 2, "ADBE Linear Color Key2-0005"], [0, 2], '
        '[0, 20]);',
      ),
    );
    expect(
      script,
      contains(
        'hold(L[0], [$parade, 2, "ADBE Effect Built In Params", '
        '"ADBE Effect Mask Opacity"], 40);',
      ),
    );
    expect(script, contains('prop(L[0], [$parade, 2]).enabled = false;'));
    expect(script, isNot(contains('prop(L[0], [$parade, 1]).enabled')));
    // A value past what After Effects takes is its end there — it throws
    // otherwise (checked there, 2026-10-30); here, that the script says so.
    expect(
      script,
      contains('if (at.hasMax && value > at.maxValue) { return at.maxValue; }'),
    );
  });

  test('a layer\'s masks are After Effects\' own, each by its place among '
      'the layer\'s, laid before its effects', () {
    const corners = <double>[
      ...[1, 2, 0, 0, 0, 0],
      ...[3, 2, 0, 0, 0, 0],
      ...[3, 4, 0, 0, 0, 0],
    ];
    const still = AeChannel.still([0]);
    String scriptWith(List<AeMask> masks) => scriptOf([
      compOf([
        AeLayer(
          name: 'A',
          source: const AeNullSource(),
          masks: masks,
          effects: const [
            AeEffect(matchName: 'ADBE Gaussian Blur 2', values: {}),
          ],
        ),
      ]),
    ]);
    final script = scriptWith([
      const AeMask(
        mode: MaskMode.add,
        inverted: false,
        path: AeChannel.still(corners),
        feather: AeChannel.still([8]),
        opacity: AeChannel.still([40]),
        expansion: AeChannel.still([-3]),
      ),
      AeMask(
        mode: null,
        inverted: true,
        // Three corners, and from the fourth frame four: no line between.
        path: AeChannel.sampled(
          6,
          (frame) => frame < 3 ? corners : [...corners, 5, 5, 0, 0, 0, 0],
        ),
        feather: still,
        opacity: still,
        expansion: still,
      ),
    ]);
    const parade = '"ADBE Mask Parade"';
    const said = '1, 2, 0, 0, 0, 0, 3, 2, 0, 0, 0, 0, 3, 4, 0, 0, 0, 0';
    for (final line in [
      'mask(L[0], MaskMode.ADD, false);',
      'hold(L[0], [$parade, 1, "ADBE Mask Shape"], outline([$said]));',
      'hold(L[0], [$parade, 1, "ADBE Mask Feather"], [8, 8]);',
      'hold(L[0], [$parade, 1, "ADBE Mask Opacity"], 40);',
      'hold(L[0], [$parade, 1, "ADBE Mask Offset"], -3);',
      'mask(L[0], MaskMode.NONE, true);',
      'keys(L[0], [$parade, 2, "ADBE Mask Shape"], [0, 2, 3, 5], '
          '[outline([$said]), outline([$said]), '
          'outline([$said, 5, 5, 0, 0, 0, 0]), '
          'outline([$said, 5, 5, 0, 0, 0, 0])]);',
    ]) {
      expect(script, contains('  $line\n'));
    }
    expect(script.indexOf('mask(L[0]'), lessThan(script.indexOf('fx(L[0]')));
    for (final (mode, word) in [
      (MaskMode.subtract, 'SUBTRACT'),
      (MaskMode.intersect, 'INTERSECT'),
    ]) {
      expect(
        scriptWith([
          AeMask(
            mode: mode,
            inverted: false,
            path: const AeChannel.still(corners),
            feather: still,
            opacity: still,
            expansion: still,
          ),
        ]),
        contains('mask(L[0], MaskMode.$word, false);'),
      );
    }
  });

  test('an adjustment row is an adjustment layer', () {
    final script = scriptOf([
      compOf(const [AeLayer(name: 'Grade', source: AeAdjustmentSource())]),
    ]);
    expect(script, contains('L[0] = adjustment(C[0]);'));
    expect(script, contains('layer.adjustmentLayer = true;'));
  });

  // 관제 2026-12-22, After Effects 2027 beside the app: the two adds and the
  // two dodges by what they draw where the picture is half there.
  test('every blend is one of After Effects\' own, no two the same — the '
      'adds and the dodges by what they draw', () {
    expect(
      [
        for (final blend in const [
          LayerBlendMode.add,
          LayerBlendMode.glowAdd,
          LayerBlendMode.colorDodge,
          LayerBlendMode.glowDodge,
        ])
          aeBlendingModeOf(blend),
      ],
      ['LINEAR_DODGE', 'ADD', 'COLOR_DODGE', 'CLASSIC_COLOR_DODGE'],
    );
    final blends = [
      for (final blend in LayerBlendMode.values)
        if (blend != LayerBlendMode.passThrough) aeBlendingModeOf(blend),
    ];
    expect(blends.toSet(), hasLength(blends.length));
  });
}
