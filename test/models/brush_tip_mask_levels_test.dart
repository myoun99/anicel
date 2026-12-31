import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_paper_levels.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_texture_mode.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';

BrushTipMask maskOf(List<int> alpha) =>
    BrushTipMask(id: 't', size: 2, alpha: Uint8List.fromList(alpha));

void main() {
  test('neutral levels return the mask untouched', () {
    final mask = maskOf(const [0, 80, 160, 255]);

    final out = brushTipMaskWithLevels(mask, const BrushMaskLevels());

    expect(identical(out, mask), isTrue);
  });

  test('invert flips coverage', () {
    final out = brushTipMaskWithLevels(
      maskOf(const [0, 80, 160, 255]),
      const BrushMaskLevels(invert: true),
    );

    expect(out.alpha, [255, 175, 95, 0]);
  });

  test('brightness scales coverage down without annihilating it', () {
    // The trap this guards: read as an offset, ウェット水彩's brightness of
    // 75 subtracts more than any texture holds and flattens the grain to
    // nothing. As a lerp toward white it thins the paper instead.
    final out = brushTipMaskWithLevels(
      maskOf(const [0, 80, 160, 255]),
      const BrushMaskLevels(brightness: 0.75),
    );

    expect(out.alpha, [0, 20, 40, 64]);
    expect(out.alpha.any((a) => a > 0), isTrue);
  });

  test('negative brightness pushes coverage up, still bounded', () {
    final out = brushTipMaskWithLevels(
      maskOf(const [0, 80, 160, 255]),
      const BrushMaskLevels(brightness: -0.75),
    );

    expect(out.alpha.first, greaterThan(0));
    expect(out.alpha.last, 255);
    expect(out.alpha, everyElement(lessThanOrEqualTo(255)));
  });

  test('contrast pivots on mid-grey', () {
    // Mid-grey is the fixed point, so contrast means the same thing whether
    // it is applied to the image or to the coverage that image inverts to.
    final out = brushTipMaskWithLevels(
      maskOf(const [0, 128, 255, 128]),
      const BrushMaskLevels(contrast: -1.0),
    );

    expect(out.alpha, [128, 128, 128, 128]);
  });

  // 📏검증/메인PC 2026-12-31, card
  // every-column-of-a-clip-studio-brush-is-measured-or-guessed.
  group('a paper that came with Clip Studio\'s law', () {
    const paper = [0, 80, 160, 255];
    List<Matcher> near(List<double> bytes) => [
      for (final byte in bytes) closeTo(byte, 0.6),
    ];
    List<int> shifted({double brightness = 0, double contrast = 0}) =>
        brushTipMaskWithLevels(
          maskOf(paper),
          BrushMaskLevels(
            brightness: brightness,
            contrast: contrast,
            by: BrushPaperLevels.shifted,
          ),
        ).alpha;

    test('is moved by half its brightness', () {
      expect(shifted(brightness: 0.5), [0, 16, 96, 191]);
      expect(shifted(brightness: -0.5), [64, 144, 224, 255]);
    });

    test('is spread about its middle by its contrast', () {
      expect(shifted(contrast: 0.5), near(const [0, 32.5, 192.5, 255]));
      expect(shifted(contrast: -0.5), [64, 104, 144, 191]);
      expect(shifted(contrast: 1), [0, 0, 255, 255], reason: 'no end to it');
    });

    // 📏(가) of the same card.
    test('takes its brightness first under more contrast, and its contrast '
        'first under less', () {
      int one(int grey, {required double brightness, required double contrast}) =>
          brushTipMaskWithLevels(
            BrushTipMask(id: 'one', size: 1, alpha: Uint8List.fromList([grey])),
            BrushMaskLevels(
              brightness: brightness,
              contrast: contrast,
              by: BrushPaperLevels.shifted,
            ),
          ).alpha.single;
      expect(one(160, brightness: 0.5, contrast: 0.5), closeTo(65, 1.5));
      expect(one(64, brightness: -0.5, contrast: 0.5), closeTo(128, 1.5));
      expect(one(160, brightness: 0.5, contrast: -0.5), closeTo(80, 1.5));
      expect(one(64, brightness: -0.5, contrast: -0.5), closeTo(160, 1.5));
    });

    test('met by 高さ, is spread by nothing: its density is a depth', () {
      final paper = BrushTipMask(
        id: 'deep',
        size: 2,
        alpha: Uint8List.fromList(const [90, 110, 110, 90]),
      );
      final brush = BrushShape(
        textureMaskSource: paper,
        textureDensity: 0.2,
        textureLevels: BrushPaperLevels.stressed,
        textureMode: BrushTextureMode.height,
      );
      expect(brush.textureMask, same(paper));
      expect(brush.stampTextureDensity, 0.2);
    });

    /// A mean of 100: 40 and 160.
    final even = maskOf(const [40, 160, 160, 40]);
    BrushShape stressed({
      double density = 0.05,
      bool invert = false,
      double brightness = 0,
      BrushTextureMode mode = BrushTextureMode.multiply,
    }) => BrushShape(
      textureMaskSource: even,
      textureLevels: BrushPaperLevels.stressed,
      textureDensity: density,
      textureInvert: invert,
      textureBrightness: brightness,
      textureMode: mode,
    );

    test('stressed, is spread about its own mean by ten times its density, '
        'and all of it is taken', () {
      expect(stressed().textureMask!.alpha, [70, 130, 130, 70]);
      expect(stressed(density: 0.2).textureMask!.alpha, [0, 220, 220, 0]);
      expect(stressed().stampTextureDensity, 1);
      expect(
        stressed()
            .copyWith(textureLevels: BrushPaperLevels.shifted)
            .stampTextureDensity,
        0.05,
      );
      // Its own mean: brightened by 51, the paper is spread about 100 yet.
      expect(
        stressed(brightness: -0.4).textureMask!.alpha,
        near(const [95.5, 155.5, 155.5, 95.5]),
      );
      // The other way up, it is spread about the mean of that: 155.
      expect(
        stressed(invert: true).textureMask!.alpha,
        near(const [185, 125, 125, 185]),
      );
    });

    test('stressed and laid by 通常, its half goes to that mean', () {
      // a(1 - p + t) as a(1/2 + t), the paper moved by the rest.
      expect(
        stressed(
          density: 0.1,
          mode: BrushTextureMode.normal,
        ).textureMask!.alpha,
        near(const [67.5, 187.5, 187.5, 67.5]),
      );
    });

    test('takes the mean of its picture, not of the square it is kept in', () {
      final narrow = BrushTipMask(
        id: 'narrow',
        size: 2,
        width: 1,
        alpha: Uint8List.fromList(const [200, 0, 101, 0]),
      );
      expect(brushPaperMeanOf(narrow), 150 / 255, reason: 'whole bytes of it');
    });

    test('is kept with the brush, and a paper of ours says nothing', () {
      for (final by in BrushPaperLevels.values) {
        final brush = BrushSettings(textureLevels: by);
        expect(BrushSettings.fromJson(brush.toJson()), brush);
        expect(
          brush.toJson().containsKey('textureLevels'),
          by != BrushPaperLevels.scaled,
        );
      }
    });
  });

  // The path a dab is built on asks for the levels thousands of times a
  // stroke ([brushTipMaskWithCachedLevels]); a 256² texture is 65k pixels.
  test('levels asked again hand back the mask they baked', () {
    final mask = maskOf(const [0, 80, 160, 255]);

    BrushTipMask asked(BrushMaskLevels levels) =>
        brushTipMaskWithCachedLevels(mask, levels);
    final first = asked(const BrushMaskLevels(invert: true));
    asked(const BrushMaskLevels(brightness: 0.5));
    // As a brush asks: of levels put together anew.
    final again = BrushMaskLevels(invert: first.size == 2);
    expect(identical(asked(again), first), isTrue);
  });
}
