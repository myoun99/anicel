import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;

import 'an_effect_sampled.dart';

/// (An effect and its lanes, what a pixel of each colour comes out as.)
typedef ColourDrawn = (
  EffectKind,
  Map<String, double>,
  List<((int, int, int), (double, double, double))>,
);

/// That each colour of [drawn] comes out so, as the eyedropper reads it, to
/// [within] of 255.
void expectDrawn(ColourDrawn drawn, {required double within}) {
  final (kind, lanes, pixels) = drawn;
  final effect = fx(kind, lanes);
  for (final ((red, green, blue), (r, g, b)) in pixels) {
    final out = pixelThroughChain(
      [effect],
      red: red,
      green: green,
      blue: blue,
      alpha: 90,
      on: const (paper: CanvasSize(width: 8, height: 8), x: 0, y: 0),
    );
    final reason = '${kind.label} $lanes of ($red, $green, $blue): $out';
    expect(out.red, closeTo(r, within), reason: reason);
    expect(out.green, closeTo(g, within), reason: reason);
    expect(out.blue, closeTo(b, within), reason: reason);
    expect(out.alpha, 90, reason: reason);
  }
}
