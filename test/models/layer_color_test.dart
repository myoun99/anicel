import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/color_matrix.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_kind.dart';

/// 🗣️a-row-shows-in-one-colour (유저 2026-12-20 「판단 알아서 클튜기준으로
/// 해줘」): CLIP STUDIO's レイヤーカラー — black shows in the layer colour,
/// white in the sub colour, what lies between in their mix.
void main() {
  List<int> shown(LayerColor color, List<int> rgba) {
    final out = applyColorMatrixToStraightColor(
      layerColorMatrix(main: color.main, sub: color.sub),
      rgba[0].toDouble(),
      rgba[1].toDouble(),
      rgba[2].toDouble(),
      rgba[3].toDouble(),
    );
    return [for (final c in [out.r, out.g, out.b, out.a]) c.round()];
  }

  const blue = LayerColor(main: 0xFF3E8CEC);
  const both = LayerColor(main: 0xFFFF0000, sub: 0xFF00FF00);

  test('🎯black shows in the main colour, white in the sub, grey halfway — '
      'and alpha stays', () {
    expect(shown(blue, [0, 0, 0, 255]), [62, 140, 236, 255]);
    expect(shown(blue, [255, 255, 255, 255]), [255, 255, 255, 255]);
    expect(shown(both, [0, 0, 0, 128]), [255, 0, 0, 128]);
    expect(shown(both, [255, 255, 255, 1]), [0, 255, 0, 1]);
    expect(shown(both, [51, 51, 51, 255]), [204, 51, 0, 255]);
  });

  test('a colour of the drawing shows by its luminance alone', () {
    // Rec. 709: green is the lightest of the three, blue the darkest.
    expect(shown(both, [255, 0, 0, 255]), [201, 54, 0, 255]);
    expect(shown(both, [0, 255, 0, 255]), [73, 182, 0, 255]);
    expect(shown(both, [0, 0, 255, 255]), [237, 18, 0, 255]);
  });

  test('a colour in a coloured folder is one colour: what the folder shows '
      'of it', () {
    final inFolder = both.shownIn(blue);
    for (final rgba in [
      [0, 0, 0, 255],
      [255, 255, 255, 255],
      [90, 90, 90, 255],
    ]) {
      final twice = shown(blue, shown(both, rgba));
      final once = shown(inFolder, rgba);
      for (var channel = 0; channel < 4; channel += 1) {
        expect(once[channel], closeTo(twice[channel], 1), reason: '$rgba');
      }
    }
    expect(inFolder.isOn, isTrue);
  });

  test('it is written as little as it says, and read back', () {
    expect(blue.toJson(), {'main': 0xFF3E8CEC});
    expect(
      both.copyWith(isOn: false).toJson(),
      {'main': 0xFFFF0000, 'sub': 0xFF00FF00, 'on': false},
    );
    for (final color in [blue, both, both.copyWith(isOn: false)]) {
      expect(LayerColor.fromJson(color.toJson()), color);
    }
    expect(LayerColor.fromJson(null), isNull);
  });

  test('every row whose picture is laid takes one — an adjustment row has '
      'none, and an S row takes no picture\'s look', () {
    expect(
      [
        for (final kind in LayerKind.values)
          if (kind.takesLayerColor) kind,
      ],
      [
        LayerKind.animation,
        LayerKind.storyboard,
        LayerKind.image,
        LayerKind.folder,
        LayerKind.instruction,
      ],
    );
  });

  test('⛔its step is no link of a chain: no file names one, and none is '
      'added', () {
    expect(EffectKind.fromJson(EffectKind.layerColor.jsonValue), isNull);
    expect(effectKindsAddedAlone, isNot(contains(EffectKind.layerColor)));
    expect(
      LayerEffect.fromJson({
        'id': const EffectId('e').toJson(),
        'kind': 'layerColor',
      }).kind,
      EffectKind.unread,
    );
  });
}
