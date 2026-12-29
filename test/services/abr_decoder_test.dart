import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_tip_mask.dart' show maxBrushTipMaskSide;
import 'package:anicel/src/models/brush_tip_rotation_mode.dart';
import 'package:anicel/src/models/separable_blend_mode.dart';
import 'package:anicel/src/services/photoshop/photoshop_byte_reader.dart';
import 'package:anicel/src/services/abr/abr_decoder.dart';
import 'package:anicel/src/services/abr/photoshop_descriptor.dart';
import 'package:anicel/src/services/brush_tip_coverage.dart';

import 'abr_test_builder.dart';

/// Sampled + computed brush descriptor payload (`desc` section). The first
/// brush blends with [mainBlend], and its dual tip names [dualBlend] when
/// one is given — `BlnM` terms, written as Photoshop writes them.
///
/// With [dualWay] the dual tip has a spacing, angle, roundness and
/// scatter of its own, under the keys the main tip's are written with.
///
/// Its tool settings keep [smoothing] on or off, with the options bar's
/// [smoothingValue] where one is given — none, as older Photoshops wrote.
Uint8List _descPayload({
  required String sampledUuid,
  int angleControl = 6,
  String mainBlend = 'Mltp',
  String? dualBlend,
  bool dualWay = false,
  bool smoothing = true,
  double? smoothingValue,
}) {
  final desc = AbrBytes();
  desc.i32(16); // descriptor version
  desc.unicode(''); // root class name
  desc.key('null'); // root classID
  desc.i32(1); // one item: the brush list
  desc.key('Brsh');
  desc.asciiChars('VlLs');
  desc.i32(2);

  // Brush 1: sampled, wrapped element with a name, nested tip object, and
  // preset-level dynamics (as real Photoshop writes them).
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('null');
  desc.i32(14);
  desc.key('Nm  ');
  desc.text('Fancy Chalk');
  // Photoshop's tool-settings bundle: opacity, flow and smoothing import,
  // a normal blend mode locks nothing (R26 #10).
  desc.key('toolOptions');
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('PbTl');
  desc.i32(smoothingValue == null ? 4 : 5);
  desc.key('Opct');
  desc.asciiChars('long');
  desc.i32(70);
  desc.key('flow');
  desc.asciiChars('long');
  desc.i32(60);
  desc.key('Md  ');
  desc.asciiChars('enum');
  desc.key('BlnM');
  desc.key(mainBlend);
  desc.key('smoothing');
  desc.asciiChars('bool');
  desc.u8(smoothing ? 1 : 0);
  if (smoothingValue != null) {
    desc.key('smoothingValue');
    desc.asciiChars('doub');
    desc.f64(smoothingValue);
  }
  desc.key('dualBrush');
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('dualBrush');
  desc.i32((dualBlend == null ? 2 : 3) + (dualWay ? 4 : 0));
  desc.key('useDualBrush');
  desc.asciiChars('bool');
  desc.u8(1);
  if (dualBlend != null) {
    desc.key('BlnM');
    desc.asciiChars('enum');
    desc.key('BlnM');
    desc.key(dualBlend);
  }
  desc.key('Brsh');
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('sampledBrush');
  desc.i32(dualWay ? 5 : 2);
  desc.key('sampledData');
  desc.text('tip-two-uuid');
  desc.key('Dmtr');
  desc.untf('#Pxl', 22);
  if (dualWay) {
    desc.key('Spcn');
    desc.untf('#Prc', 60);
    desc.key('Angl');
    desc.untf('#Ang', -30);
    desc.key('Rndn');
    desc.untf('#Prc', 50);
    desc.key('useScatter');
    desc.asciiChars('bool');
    desc.u8(1);
    desc.key('Cnt ');
    desc.asciiChars('doub');
    desc.f64(2);
    desc.key('bothAxes');
    desc.asciiChars('bool');
    desc.u8(0);
    writeBrVr(desc, 'scatterDynamics', control: 0, jitterPercent: 120);
  }
  desc.key('useTipDynamics');
  desc.asciiChars('bool');
  desc.u8(1);
  desc.key('minimumDiameter');
  desc.untf('#Prc', 65);
  writeBrVr(desc, 'szVr', control: 2, jitterPercent: 30);
  writeBrVr(desc, 'angleDynamics', control: angleControl, jitterPercent: 10);
  desc.key('usePaintDynamics');
  desc.asciiChars('bool');
  desc.u8(1);
  writeBrVr(desc, 'opVr', control: 2, jitterPercent: 0);
  desc.key('useScatter');
  desc.asciiChars('bool');
  desc.u8(1);
  desc.key('Cnt ');
  desc.asciiChars('doub');
  desc.f64(3);
  desc.key('bothAxes');
  desc.asciiChars('bool');
  desc.u8(1);
  writeBrVr(desc, 'scatterDynamics', control: 0, jitterPercent: 200);
  desc.key('Brsh');
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('sampledBrush');
  desc.i32(6);
  desc.key('sampledData');
  desc.text(sampledUuid);
  desc.key('Dmtr');
  desc.untf('#Pxl', 44);
  desc.key('Spcn');
  desc.untf('#Prc', 25);
  desc.key('Angl');
  desc.untf('#Ang', -60);
  desc.key('Rndn');
  desc.untf('#Prc', 40);
  desc.key('Intr');
  desc.asciiChars('bool');
  desc.u8(1);

  // Brush 2: computed round brush, carrying a paper texture.
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('null');
  desc.i32(9);
  desc.key('Nm  ');
  desc.text('Soft Round 16');
  desc.key('useTexture');
  desc.asciiChars('bool');
  desc.u8(1);
  desc.key('Txtr');
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('Ptrn');
  desc.i32(2);
  desc.key('Nm  ');
  desc.text('packed paper');
  desc.key('Idnt');
  desc.text('pattern-rle-uuid');
  desc.key('textureScale');
  desc.untf('#Prc', 150);
  desc.key('InvT');
  desc.asciiChars('bool');
  desc.u8(1);
  desc.key('textureBrightness');
  desc.untf('#Prc', -50);
  desc.key('textureContrast');
  desc.untf('#Prc', 25);
  desc.key('textureDepth');
  desc.untf('#Prc', 40);
  desc.key('Brsh');
  desc.asciiChars('Objc');
  desc.unicode('');
  desc.key('computedBrush');
  desc.i32(5);
  desc.key('Dmtr');
  desc.untf('#Pxl', 16);
  desc.key('Hrdn');
  desc.untf('#Prc', 80);
  desc.key('Spcn');
  desc.untf('#Prc', 30);
  desc.key('Angl');
  desc.untf('#Ang', 0);
  desc.key('Rndn');
  desc.untf('#Prc', 100);

  return desc.bytes;
}

/// A 6x4 gradient tip (non-square, to exercise padding).
final List<int> _tipOnePixels = [
  for (var index = 0; index < 24; index += 1) (index * 10 + 5) % 256,
];

/// A 4x4 uniform tip.
final List<int> _tipTwoPixels = List<int>.filled(16, 200);

Uint8List _fixtureAbr({
  bool includeDesc = true,
  bool corruptDesc = false,
  bool patternsMissing = false,
  int paperSide = 4,
  int angleControl = 6,
  String mainBlend = 'Mltp',
  String? dualBlend,
  bool dualWay = false,
  bool smoothing = true,
  double? smoothingValue,
}) {
  final samp = AbrBytes();
  writeSampEntry(
    samp,
    uuid: 'tip-one-uuid',
    width: 6,
    height: 4,
    pixels: _tipOnePixels,
    rle: true,
  );
  writeSampEntry(
    samp,
    uuid: 'tip-two-uuid',
    width: 4,
    height: 4,
    pixels: _tipTwoPixels,
  );

  // Two patterns: a raw one that nothing references, and the RLE one the
  // computed brush asks for by uuid.
  final patt = AbrBytes();
  writePatternRecord(
    patt,
    name: 'plain paper',
    id: 'pattern-raw-uuid',
    width: 4,
    height: 4,
    plane: (_) => List<int>.filled(16, 90),
  );
  writePatternRecord(
    patt,
    name: 'packed paper',
    id: 'pattern-rle-uuid',
    width: paperSide,
    height: 4,
    // The writer's one run a row holds no more.
    rle: paperSide <= 128,
    // Channel 0 is the only one that differs, so a decoder that ignored the
    // green/blue planes would produce a different luminance.
    plane: (channel) => List<int>.generate(
      paperSide * 4,
      (i) => channel == 0 ? (i * 16) % 256 : 0,
    ),
  );

  final file = AbrBytes();
  file.i16(6); // version
  file.i16(2); // subversion
  write8bimSection(file, 'samp', samp.bytes);
  if (!patternsMissing) {
    write8bimSection(file, 'patt', patt.bytes);
  }
  if (includeDesc) {
    final payload = corruptDesc
        ? Uint8List.fromList([0, 0, 0, 99, 1, 2, 3])
        : _descPayload(
            sampledUuid: 'tip-one-uuid',
            angleControl: angleControl,
            mainBlend: mainBlend,
            dualBlend: dualBlend,
            dualWay: dualWay,
            smoothing: smoothing,
            smoothingValue: smoothingValue,
          );
    write8bimSection(file, 'desc', payload);
  }
  return file.bytes;
}

void main() {
  group('decodeAbrBrushFile', () {
    test('the Pen Tilt angle control turns the tip with the pen', () async {
      // Photoshop's list: Off · Fade · Pen Pressure · Pen Tilt · … — 3 is the
      // lean, Clip Studio's ペンの方向 (F-176-Q1).
      final result = await decodeAbrBrushFile(
        _fixtureAbr(angleControl: 3),
        sourceName: 'fixture',
      );
      final chalk = result.presets.firstWhere((p) => p.name == 'Fancy Chalk');
      expect(chalk.settings.rotationMode, BrushTipRotationMode.penTilt);
    });

    test('the Rotation angle control turns the tip as the pen turns about '
        'its barrel', () async {
      // 5 is Photoshop's Rotation — Clip Studio's ペン軸の回転 (F-176-Q9).
      final result = await decodeAbrBrushFile(
        _fixtureAbr(angleControl: 5),
        sourceName: 'fixture',
      );
      final chalk = result.presets.firstWhere((p) => p.name == 'Fancy Chalk');
      expect(chalk.settings.rotationMode, BrushTipRotationMode.penTwist);
    });

    test('imports sampled and computed brushes with their '
        'parameters', () async {
      final result = await decodeAbrBrushFile(
        _fixtureAbr(),
        sourceName: 'fixture',
      );

      expect(result.warnings, isEmpty);
      // Two desc brushes; the second samp tip is consumed as the dual
      // texture, so no orphan preset is created for it.
      expect(result.presets, hasLength(2));

      final chalk = result.presets.firstWhere((p) => p.name == 'Fancy Chalk');
      expect(chalk.id.value, 'abr-tip-one-uuid');
      expect(chalk.settings.size, 44.0);
      expect(chalk.settings.spacing, 0.25);
      expect(chalk.settings.angleDegrees, 120.0); // -60 normalized into 0-180
      expect(chalk.settings.roundness, 0.4);
      expect(chalk.settings.tipMask, isNotNull);
      // Preset-level dynamics: szVr control 2 = pen pressure, minimum
      // diameter, jitters, direction-following angle, scatter block.
      // BB-3: szVr pen pressure + minimum diameter 65% = the size curve
      // (0, 0.65)-(1, 1); opVr pen pressure = the identity opacity curve
      // (prVr is absent, so the flow channel stays pressure-free).
      expect(
        chalk.settings.sizePressureCurve,
        BrushPressureCurve.linearFrom(0.65),
      );
      // The size jitter is the size row's ランダム 最小値 now (F-176-Q2).
      expect(
        chalk.settings.shape
            .curveFor(BrushPressureTarget.size, BrushInputSource.random)!
            .minimum,
        closeTo(0.7, 1e-9),
      );
      expect(
        chalk.settings.opacityPressureCurve,
        BrushPressureCurve.identity(),
      );
      expect(chalk.settings.flowPressureCurve, isNull);
      expect(chalk.settings.rotationMode, BrushTipRotationMode.direction);
      expect(chalk.settings.angleJitter, closeTo(0.1, 1e-9));
      expect(chalk.settings.scatterRadiusRatio, closeTo(2.0, 1e-9));
      expect(chalk.settings.scatterCount, 3);
      expect(chalk.settings.scatterBothAxes, isTrue);
      // Dual brush: the second tip joins by uuid and scales relative to
      // the primary diameter (22 / 44).
      expect(chalk.settings.dualMask, isNotNull);
      expect(chalk.settings.dualMask!.id, 'abr-tip-two-uuid');
      expect(chalk.settings.dualMaskScale, closeTo(0.5, 1e-9));

      // Photoshop keeps opacity and flow in the `toolOptions` bundle; both
      // are preset fields on this engine, so both import.
      expect(chalk.settings.opacity, closeTo(0.7, 1e-9));
      expect(chalk.settings.flow, closeTo(0.6, 1e-9));

      final round = result.presets.firstWhere((p) => p.name == 'Soft Round 16');
      expect(round.settings.tipMask, isNull);
      expect(round.settings.size, 16.0);
      expect(round.settings.hardness, closeTo(0.8, 1e-9));
      expect(round.settings.spacing, closeTo(0.3, 1e-9));
      // No toolOptions on this one: opacity and flow fall back to full.
      expect(round.settings.opacity, 1.0);
      expect(round.settings.flow, 1.0);
      // Paper texture joins the `patt` section by uuid; the referenced
      // pattern is RLE-packed, which is what Photoshop writes once a
      // pattern gets large.
      expect(round.settings.textureMaskSource, isNotNull);
      expect(
        round.settings.textureMaskSource!.id,
        'abr-pattern-pattern-rle-uuid',
      );
      expect(round.settings.textureMaskSource!.size, 4);
      expect(round.settings.textureScale, closeTo(1.5, 1e-9));
      // Photoshop's texture depth is Clip Studio's density.
      expect(round.settings.textureDensity, closeTo(0.4, 1e-9));
      // Coverage reads dark-means-paint, over the luminance of all three
      // channels: pixel 0 is black -> full, and the ramp darkens coverage.
      final paper = round.settings.textureMaskSource!;
      expect(paper.alpha[0], 255);
      expect(paper.alpha[1], lessThan(255));
      expect(paper.alpha[15], lessThan(paper.alpha[1]));

      // 🚨THE LEVELS ARE CARRIED, NOT BAKED. The importer used to fold
      // InvT/brightness/contrast into the mask, which left the panel nothing
      // to offer a control over — the source above is the raw pattern, and
      // the painted mask is what those three make of it.
      expect(round.settings.textureInvert, isTrue);
      expect(round.settings.textureBrightness, closeTo(-0.5, 1e-9));
      expect(round.settings.textureContrast, closeTo(0.25, 1e-9));
      expect(round.settings.textureMask, isNot(same(paper)));
      expect(
        round.settings.textureMask!.alpha[0],
        isNot(paper.alpha[0]),
        reason: 'an inverted full-coverage texel cannot stay at full',
      );

      // The brush that asked for no texture keeps none.
      expect(chalk.settings.textureMaskSource, isNull);
      expect(chalk.settings.textureMask, isNull);
    });

    test('the BlnM terms import as the blends they name', () async {
      // brush-fidelity: the thirteen beyond the first twelve, under the
      // enumeration's own terms — string ids for the newer ones.
      const expected = <String, BrushBlendMode>{
        'Nrml': BrushBlendMode.color,
        'Mltp': BrushBlendMode.multiply,
        'linearBurn': BrushBlendMode.linearBurn,
        'blendSubtraction': BrushBlendMode.subtract,
        'vividLight': BrushBlendMode.vividLight,
        'linearLight': BrushBlendMode.linearLight,
        'pinLight': BrushBlendMode.pinLight,
        'hardMix': BrushBlendMode.hardMix,
        'darkerColor': BrushBlendMode.darkerColor,
        'lighterColor': BrushBlendMode.lighterColor,
        'blendDivide': BrushBlendMode.divide,
        'H   ': BrushBlendMode.hue,
        'Strt': BrushBlendMode.saturation,
        'Clr ': BrushBlendMode.chroma,
        'Lmns': BrushBlendMode.luminosity,
      };
      for (final MapEntry(key: term, value: mode) in expected.entries) {
        final result = await decodeAbrBrushFile(
          _fixtureAbr(mainBlend: term),
          sourceName: 'fixture',
        );
        final chalk = result.presets.firstWhere(
          (p) => p.name == 'Fancy Chalk',
        );
        expect(chalk.settings.blendMode, mode, reason: term);
      }
    });

    test('🗣️the smoothing kept with the tool settings is the brush\'s '
        'stabilization, on the scale the options bar shows it — none where '
        'it is off or holds no value', () async {
      // brush-readers-drop-settings-the-app-has-Q2 (유저 2026-12-12) 「가져온다
      // — 두 리더 한 법」; -Q3: Gouache Detail keeps 26, and Photoshop
      // shows 「10% 로 나온다」 — a 0..255 scale. 168 is NOAH's. -Q4: NOAH's
      // ALL PURPOSE keeps 168 with it off, and Photoshop shows none —
      // 「우리식으로 꺼짐으로 하면될듯」.
      Future<double> stabilizationOf({
        bool smoothing = true,
        double? smoothingValue,
      }) async => (await decodeAbrBrushFile(
        _fixtureAbr(smoothing: smoothing, smoothingValue: smoothingValue),
        sourceName: 'fixture',
      )).presets
          .firstWhere((p) => p.name == 'Fancy Chalk')
          .settings
          .correction
          .stabilization;

      expect(await stabilizationOf(smoothingValue: 26), 10);
      expect(await stabilizationOf(smoothingValue: 168), 66);
      expect(await stabilizationOf(smoothingValue: 255), 100);
      expect(
        await stabilizationOf(smoothing: false, smoothingValue: 168),
        0,
        reason: 'off, its value kept for when it comes back on',
      );
      expect(
        await stabilizationOf(),
        0,
        reason: 'no value: our 0, as a Clip Studio file without its '
            '手ブレ補正 reads (F-418-Q6)',
      );
    });

    test('a dual tip combines through linear burn and hard mix', () async {
      // 🔬2026-10-17, the user's nine packs: 11 dual tips name linearBurn
      // and 10 hardMix — both arrived as multiply, with a warning, until
      // the brush learned them.
      for (final (term, mode) in [
        ('linearBurn', SeparableBlendMode.linearBurn),
        ('hardMix', SeparableBlendMode.hardMix),
      ]) {
        final result = await decodeAbrBrushFile(
          _fixtureAbr(dualBlend: term),
          sourceName: 'fixture',
        );
        final chalk = result.presets.firstWhere(
          (p) => p.name == 'Fancy Chalk',
        );
        expect(chalk.settings.dualCompositeMode, mode, reason: term);
        expect(result.warnings, isEmpty, reason: term);
      }
    });

    test('🚨the dual brush\'s spacing, angle, roundness and scatter read as '
        'the main brush\'s do', () async {
      final chalk = (await decodeAbrBrushFile(
        _fixtureAbr(dualWay: true),
        sourceName: 'fixture',
      )).presets.firstWhere((p) => p.name == 'Fancy Chalk').settings;
      expect(chalk.dualSpacing, closeTo(0.6, 1e-9));
      expect(chalk.dualAngleDegrees, closeTo(150, 1e-9));
      expect(chalk.dualRoundness, closeTo(0.5, 1e-9));
      expect(chalk.dualScatterRadiusRatio, closeTo(1.2, 1e-9));
      expect(chalk.dualScatterCount, 2);
      expect(chalk.dualScatterBothAxes, isFalse);
      // The main brush's own stay its own.
      expect(chalk.spacing, closeTo(0.25, 1e-9));
      expect(chalk.scatterCount, 3);
      expect(chalk.scatterBothAxes, isTrue);

      final plain = (await decodeAbrBrushFile(
        _fixtureAbr(),
        sourceName: 'fixture',
      )).presets.firstWhere((p) => p.name == 'Fancy Chalk').settings;
      expect(plain.dualSpacing, closeTo(0.25, 1e-9), reason: 'no `Spcn`');
      expect(plain.dualScatterCount, 1, reason: 'no `useScatter`');
    });

    test('a dual tip naming a blend of three channels keeps the multiply '
        'and says so', () async {
      final result = await decodeAbrBrushFile(
        _fixtureAbr(dualBlend: 'H   '),
        sourceName: 'fixture',
      );
      final chalk = result.presets.firstWhere((p) => p.name == 'Fancy Chalk');
      expect(chalk.settings.dualCompositeMode, SeparableBlendMode.multiply);
      expect(
        result.warnings.any((w) => w.contains('dual-brush blend mode')),
        isTrue,
      );
    });

    test('🚨a paper larger than the most kept is laid as large as it was '
        'drawn', () async {
      final result = await decodeAbrBrushFile(
        _fixtureAbr(paperSide: 1536),
        sourceName: 'fixture',
      );
      final settings = result.presets
          .firstWhere((preset) => preset.settings.textureMaskSource != null)
          .settings;
      final paper = settings.textureMaskSource!;
      expect((paper.width, paper.height), (1024, 3));
      // 150% of a picture kept at two thirds of its size.
      expect(settings.textureScale, closeTo(2.25, 1e-9));
    });

    test('a texture reference with no embedded pattern warns', () async {
      // Real packs ship brushes whose paper was never embedded.
      final result = await decodeAbrBrushFile(
        _fixtureAbr(patternsMissing: true),
        sourceName: 'fixture',
      );
      final round = result.presets.firstWhere((p) => p.name == 'Soft Round 16');

      expect(round.settings.textureMask, isNull);
      expect(
        result.warnings.any((w) => w.contains('not embedded in this file')),
        isTrue,
      );
    });

    test('pads non-square tips to a centered square mask', () async {
      final result = await decodeAbrBrushFile(
        _fixtureAbr(),
        sourceName: 'fixture',
      );
      final mask = result.presets
          .firstWhere((p) => p.name == 'Fancy Chalk')
          .settings
          .tipMask!;

      // 6x4 source -> 6x6 mask with one empty row above and below.
      expect(mask.size, 6);
      for (var x = 0; x < 6; x += 1) {
        expect(mask.alpha[x], 0); // padded top row
        expect(mask.alpha[5 * 6 + x], 0); // padded bottom row
      }
      for (var y = 0; y < 4; y += 1) {
        for (var x = 0; x < 6; x += 1) {
          expect(mask.alpha[(y + 1) * 6 + x], _tipOnePixels[y * 6 + x]);
        }
      }
    });

    // 🚨THE ONE FIT EVERY TIP TAKES (card an-abr-sampled-tip-skips-the-one-
    // fit-every-tip-takes, 2026-11-13): ↩️a sampled tip was squared as it
    // came, a 2500px one kept at 2500².
    test('a sampled tip past the tip size is fitted as every imported tip '
        'is', () async {
      // Split along the ROW axis, as the image tip's pin is: a mask that
      // kept the full buffer while claiming the fitted side would read its
      // first rows alone and come out clear.
      const width = maxBrushTipMaskSide * 2;
      const height = maxBrushTipMaskSide + 44;
      final pixels = Uint8List(width * height);
      for (var y = height ~/ 2; y < height; y += 1) {
        pixels.fillRange(y * width, (y + 1) * width, 255);
      }
      final samp = AbrBytes();
      writeSampEntry(
        samp,
        uuid: 'big-tip',
        width: width,
        height: height,
        pixels: pixels,
      );
      final file = AbrBytes()
        ..i16(6)
        ..i16(2);
      write8bimSection(file, 'samp', samp.bytes);

      final mask = (await decodeAbrBrushFile(
        file.bytes,
        sourceName: 'fixture',
      )).presets.single.settings.tipMask!;

      expect(mask.size, maxBrushTipMaskSide);
      final fitted = await brushTipMaskFromCoverage(
        pixels,
        size: (width: width, height: height),
        id: 'abr-big-tip',
      );
      expect(mask.alpha, fitted.alpha, reason: 'the one fit, not another');
      const row = maxBrushTipMaskSide * 3 ~/ 4;
      expect(
        mask.alpha.sublist(
          row * maxBrushTipMaskSide + 4,
          (row + 1) * maxBrushTipMaskSide - 4,
        ),
        everyElement(255),
        reason: 'LIVENESS: the inked half is read',
      );
    });

    test('RLE and raw tips decode to the exact pixel bytes', () async {
      final result = await decodeAbrBrushFile(
        _fixtureAbr(),
        sourceName: 'fixture',
      );
      // The raw (uniform) tip is consumed as the chalk brush's dual mask.
      final uniform = result.presets
          .firstWhere((p) => p.name == 'Fancy Chalk')
          .settings
          .dualMask!;
      expect(uniform.alpha, everyElement(200));
    });

    test('imports tips with default settings when desc is corrupt', () async {
      final result = await decodeAbrBrushFile(
        _fixtureAbr(corruptDesc: true),
        sourceName: 'fixture',
      );

      expect(result.warnings, isNotEmpty);
      expect(result.presets, hasLength(2));
      expect(result.presets.first.name, 'fixture tip 1');
      expect(result.presets.first.settings.tipMask, isNotNull);
    });

    test('imports tips when there is no desc section at all', () async {
      final result = await decodeAbrBrushFile(
        _fixtureAbr(includeDesc: false),
        sourceName: 'fixture',
      );
      expect(result.presets, hasLength(2));
      expect(result.presets.every((p) => p.settings.tipMask != null), isTrue);
    });

    test('rejects legacy and non-ABR files with clear errors', () async {
      final legacy = AbrBytes()
        ..i16(1)
        ..i16(0);
      await expectLater(
        decodeAbrBrushFile(legacy.bytes, sourceName: 'old'),
        throwsA(isA<AbrDecodeException>()),
      );
      await expectLater(
        decodeAbrBrushFile(
          Uint8List.fromList([0x50, 0x4B, 3, 4, 0, 0, 0, 0]),
          sourceName: 'zip',
        ),
        throwsA(isA<AbrDecodeException>()),
      );
      await expectLater(
        decodeAbrBrushFile(Uint8List(2), sourceName: 'tiny'),
        throwsA(isA<AbrDecodeException>()),
      );
    });

    test('brushes sharing one sampled tip get unique preset ids', () async {
      // Real packs commonly define several brushes as variants of the SAME
      // tip bitmap. Duplicate preset ids crashed the preset chips (duplicate
      // widget keys), so the decoder must de-collide them deterministically.
      final desc = AbrBytes();
      desc.i32(16);
      desc.unicode('');
      desc.key('null');
      desc.i32(1);
      desc.key('Brsh');
      desc.asciiChars('VlLs');
      desc.i32(2);
      for (final name in ['Variant A', 'Variant B']) {
        desc.asciiChars('Objc');
        desc.unicode('');
        desc.key('null');
        desc.i32(2);
        desc.key('Nm  ');
        desc.text(name);
        desc.key('Brsh');
        desc.asciiChars('Objc');
        desc.unicode('');
        desc.key('sampledBrush');
        desc.i32(2);
        desc.key('sampledData');
        desc.text('shared-tip');
        desc.key('Dmtr');
        desc.untf('#Pxl', 20);
      }

      final samp = AbrBytes();
      writeSampEntry(
        samp,
        uuid: 'shared-tip',
        width: 2,
        height: 2,
        pixels: List<int>.filled(4, 7),
      );
      final file = AbrBytes()
        ..i16(6)
        ..i16(2);
      write8bimSection(file, 'samp', samp.bytes);
      write8bimSection(file, 'desc', desc.bytes);

      final result = await decodeAbrBrushFile(
        file.bytes,
        sourceName: 'fixture',
      );
      expect(result.presets, hasLength(2));
      expect(result.presets[0].id.value, 'abr-shared-tip');
      expect(result.presets[1].id.value, 'abr-shared-tip-2');
      expect(result.presets[0].name, 'Variant A');
      expect(result.presets[1].name, 'Variant B');
      // Both variants carry the shared tip bitmap.
      expect(result.presets[0].settings.tipMask, isNotNull);
      expect(
        result.presets[1].settings.tipMask,
        result.presets[0].settings.tipMask,
      );
    });

    test('skips unsupported 16-bit tips with a warning', () async {
      final samp = AbrBytes();
      writeSampEntry(
        samp,
        uuid: 'deep-tip',
        width: 2,
        height: 2,
        pixels: List<int>.filled(8, 1),
        depth: 16,
      );
      writeSampEntry(
        samp,
        uuid: 'ok-tip',
        width: 2,
        height: 2,
        pixels: List<int>.filled(4, 9),
      );
      final file = AbrBytes()
        ..i16(6)
        ..i16(2);
      write8bimSection(file, 'samp', samp.bytes);

      final result = await decodeAbrBrushFile(
        file.bytes,
        sourceName: 'fixture',
      );
      expect(result.warnings.single, contains('16-bit'));
      expect(result.presets.single.id.value, 'abr-ok-tip');
    });
  });

  group('photoshop descriptor parser', () {
    test('round-trips the fixture descriptor structure', () {
      final reader = PhotoshopByteReader(_descPayload(sampledUuid: 'u'));
      final descriptor = readVersionedDescriptor(reader);

      final brushes = descriptor['Brsh']! as List;
      expect(brushes, hasLength(2));
      final sampled = brushes.first as PsDescriptor;
      expect(sampled.textValue('Nm  '), 'Fancy Chalk');
      final tip = sampled.childDescriptor('Brsh')!;
      expect(tip.classId, 'sampledBrush');
      expect(tip.textValue('sampledData'), 'u');
      expect(tip.numberValue('Dmtr'), 44.0);
      expect(tip['Intr'], isTrue);
    });

    test('fails cleanly on unknown value types', () {
      final bytes = AbrBytes()
        ..i32(16)
        ..unicode('')
        ..key('null')
        ..i32(1)
        ..key('Wht?')
        ..asciiChars('XXXX');
      expect(
        () => readVersionedDescriptor(PhotoshopByteReader(bytes.bytes)),
        throwsFormatException,
      );
    });
  });
}
