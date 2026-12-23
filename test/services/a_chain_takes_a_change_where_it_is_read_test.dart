import 'dart:ui';

import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/composite_effect_paint.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/an_effect_sampled.dart';

/// 🚨WHERE A CHAIN TAKES A CHANGE OF WHAT IT IS HANDED
/// ([CompositeEffectPlan.past]): what a chain's picture is as large as, what
/// a stroke's step is drawn again in and what a step run apart is made again
/// in are this one rect. ↩️Each effect said how far past its input it
/// paints, a number a side, which says nothing of a blur round a point or of
/// one that comes back at the paper's other side.
void main() {
  const paper = Rect.fromLTRB(0, 0, 100, 80);
  Rect past(List<ResolvedLayerEffect> effects, Rect drawn) =>
      resolveCompositeEffectPlan(effects, paper: paper).past(drawn);

  ResolvedLayerEffect blur([BlurEdge edge = BlurEdge.black]) => fx(
    EffectKind.blur,
    {'blurriness': 10, blurEdgeSpec.id: edge.index + 0.0},
  );
  // Nine taps a pixel apart, straight down, and a pixel past them.
  ResolvedLayerEffect line([BlurEdge edge = BlurEdge.black]) => fx(
    EffectKind.directionalBlur,
    {'blurLength': 9, blurEdgeSpec.id: edge.index + 0.0},
  );

  const inside = Rect.fromLTRB(40, 30, 50, 40);
  const atTheRight = Rect.fromLTRB(95, 40, 100, 44);
  const across = Rect.fromLTRB(-30, 10, 5, 20);
  const away = Rect.fromLTRB(200, 10, 210, 20);

  for (final (edge, right, over) in [
    (
      BlurEdge.black,
      const Rect.fromLTRB(85, 30, 110, 54),
      const Rect.fromLTRB(-40, 0, 15, 30),
    ),
    (
      BlurEdge.replicate,
      const Rect.fromLTRB(85, 30, 100, 54),
      const Rect.fromLTRB(-30, 0, 15, 30),
    ),
    (
      BlurEdge.reflect,
      const Rect.fromLTRB(85, 30, 100, 54),
      const Rect.fromLTRB(-30, 0, 15, 30),
    ),
    (BlurEdge.wrapAround, paper, const Rect.fromLTRB(-30, 0, 100, 80)),
  ]) {
    test('a blur whose border is ${edge.name}', () {
      expect(past([blur(edge)], inside), inside.inflate(10));
      expect(past([blur(edge)], atTheRight), right);
      expect(past([blur(edge)], across), over);
    });
  }

  test('one cut to the paper leaves what is drawn past it where it is', () {
    for (final edge in [
      BlurEdge.replicate,
      BlurEdge.reflect,
    ]) {
      expect(past([blur(edge)], away), away);
    }
    expect(past([blur()], away), away.inflate(10));
  });

  test('a line: past the paper it goes on, cut to it it does not', () {
    const top = Rect.fromLTRB(40, 0, 50, 4);
    expect(past([line()], top), const Rect.fromLTRB(39, -5, 51, 9));
    expect(
      past([line(BlurEdge.replicate)], top),
      const Rect.fromLTRB(39, 0, 51, 9),
    );
    expect(past([line(BlurEdge.wrapAround)], top), paper);
  });

  test('each draw takes what the one before it made', () {
    expect(past([blur(), line()], inside), const Rect.fromLTRB(29, 15, 61, 55));
    expect(past([line(), blur()], inside), const Rect.fromLTRB(29, 15, 61, 55));
    // Cut to the paper by the second alone.
    expect(
      past([blur(), blur(BlurEdge.replicate)], atTheRight),
      const Rect.fromLTRB(75, 20, 110, 64),
    );
  });

  test('and in their order: out along the rays before a blur, or after', () {
    // Out from the middle by a tenth of the way and more.
    final out = fx(
      EffectKind.radialBlur,
      const {'amount': 40, 'type': 1},
      points: const {'center': null},
    );
    const right = Rect.fromLTRB(80, 40, 90, 44);
    final first = past([out], right);
    expect(first.right, greaterThan(right.right + 5), reason: '⛔premise');
    expect(past([out, blur()], right), first.inflate(10));
    expect(past([blur(), out], right), past([out], right.inflate(10)));
    expect(
      past([blur(), out], right).right,
      greaterThan(first.right + 10),
      reason: 'what the blur put is taken out too',
    );
  });

  test('nothing drawn is taken nowhere', () {
    expect(past([blur(), line()], Rect.zero), Rect.zero);
    expect(
      resolveCompositeEffectPlan([blur()], paper: paper).grown(Rect.zero),
      Rect.zero,
    );
  });

  test('where of all a row stands for its ink is taken: as far as it goes, '
      'or all of it where a draw may draw there', () {
    Rect ink(ResolvedLayerEffect effect) => resolveCompositeEffectPlan([
      effect,
    ], paper: paper).inkPast(inside, stands: paper);
    ResolvedLayerEffect round([BlurEdge edge = BlurEdge.black]) => fx(
      EffectKind.radialBlur,
      {'amount': 20, 'type': 1, blurEdgeSpec.id: edge.index + 0.0},
      points: const {'center': null},
    );
    expect(ink(blur()), inside.inflate(10));
    expect(ink(line()), const Rect.fromLTRB(39, 25, 51, 45));
    // Out from the middle by e^0.1, and in: about it, hardly farther.
    expect(ink(round()).left, inInclusiveRange(36, 39));
    for (final all in [
      blur(BlurEdge.replicate),
      line(BlurEdge.reflect),
      round(BlurEdge.replicate),
      fx(EffectKind.cameraLensBlur, const {'blurRadius': 4}),
    ]) {
      expect(ink(all), paper, reason: '${all.kind}');
    }
  });
}
