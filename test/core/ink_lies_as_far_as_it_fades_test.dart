import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:anicel/src/core/ink_fade.dart';
import 'package:flutter_test/flutter_test.dart';

/// What [InkFade] says of a picture is held to the pixels themselves: an edge
/// laid a pixel at a time, in the engine's 16 bits, through the same blurs,
/// growths and cuts — whatever it says is clear, is (card a-matte-choker-of-
/// many-rounds-holds-gigabytes).
void main() {
  const ink = Rect.fromLTRB(-40, -30, 0, 0);

  /// An edge at the middle of [_long]: opaque before it, clear from it on.
  Float64List edge() => Float64List(_long)..fillRange(0, _long ~/ 2, 1);

  /// How many pixels past the edge there is any of [made].
  int lit(Float64List made) =>
      made.lastIndexWhere((each) => each > 0) + 1 - _long ~/ 2;

  /// One softness past another, as the choker's stages go: what is said of
  /// it, and the edge itself, held to each other after every one.
  ({InkFade said, Float64List made}) through(
    List<_Step> steps, {
    required int times,
    Rect within = ink,
  }) {
    var said = InkFade.within(within);
    var made = edge();
    for (var round = 0; round < times; round += 1) {
      for (final step in steps) {
        said = step.told(said);
        made = _inWholes(step.laid(made));
        expect(
          lit(made),
          lessThanOrEqualTo(said.any.right),
          reason: '$step, round $round',
        );
      }
    }
    return (said: said, made: made);
  }

  test('🎯a hundred blurs each cut back lie by the edge, not a hundred '
      'reaches past it', () {
    final (:said, :made) = through(const [
      _Blur(37),
      _Cut(0.45),
      _Blur(12),
      _Cut(0.3),
    ], times: 100);
    expect(lit(made), lessThan(400));
    expect(said.any.right, lessThan(700), reason: 'a reach of 4900 in all');
  });

  test('a hundred blurs uncut lie as far as one as wide as all of them', () {
    final (:said, :made) = through(const [_Blur(30)], times: 100);
    // Ten times as wide a sigma: 100 pixels, and five of it.
    expect(said.any.right, inInclusiveRange(lit(made), 502));
    expect(lit(made), greaterThan(400), reason: '⛔premise: it does go on');
  });

  test('one blur, and one after another, go no farther than they reach', () {
    expect(through(const [_Blur(30)], times: 1).said.any.right, 30);
    expect(
      through(const [_Blur(30), _Blur(6)], times: 1).said.any.right,
      36,
    );
  });

  test('what it grows by it goes on by, all of it', () {
    final (:said, :made) = through(const [
      _Grow(7),
      _Blur(9),
      _Cut(0.5),
    ], times: 10);
    expect(lit(made), 70);
    expect(said.any.right, inInclusiveRange(70, 90));
  });

  /// As wide as the edge is long, for no other side to come near.
  const wide = Rect.fromLTRB(-1000, -1000, 0, 0);

  test('🎯what it shrinks by it lies farther in by, all of it, and what is '
      'grown after goes on from there', () {
    // Each cut may leave a pixel more, by what is said.
    for (final (steps, times, ends, more) in const [
      ([_Shrink(7), _Blur(9), _Cut(0.5)], 10, -70, 10),
      ([_Shrink(40), _Blur(12), _Cut(0.5), _Grow(20)], 20, -400, 20),
      ([_Shrink(300)], 1, -300, 0),
    ]) {
      final (:said, :made) = through(steps, times: times, within: wide);
      expect(lit(made), ends, reason: '$steps');
      expect(
        said.any.right,
        inInclusiveRange(ends, ends + more),
        reason: '$steps',
      );
    }
    // And what fades goes in as it is: three blurs of a sigma of 10 are one
    // of 17.3, five of which are 87 pixels.
    final (:said, :made) = through(
      const [_Blur(30), _Shrink(25)],
      times: 3,
      within: wide,
    );
    expect(said.any.right, inInclusiveRange(lit(made), 88 - 75));
    expect(lit(made), greaterThan(-15), reason: '⛔premise: it fades');
  });

  test('shrunk by more than there is of it, it lies at its middle, and grows '
      'from there', () {
    final gone = const InkFade.within(ink).shrunk((30, 19));
    expect(gone.any, const Rect.fromLTRB(-20, -15, -20, -15));
    expect(
      gone.grown((5, 5)).any,
      const Rect.fromLTRB(-25, -20, -15, -10),
    );
    expect(
      through(const [
        _Shrink(40),
        _Blur(37),
        _Cut(0.5),
        _Grow(20),
        _Blur(37),
        _Cut(0.5),
      ], times: 100).said.any.right,
      lessThan(20),
    );
  });

  test('a cut at any level leaves none past what it says', () {
    // Past a half it draws back, and is said to stay but for a pixel.
    expect(
      through(const [_Blur(60), _Cut(0.9)], times: 1).said.any.right,
      1,
    );
    for (final level in const [0.0, 0.0005, 0.01, 0.1, 0.25, 0.49, 0.5]) {
      final (:said, :made) = through([
        const _Blur(60),
        _Cut(level),
      ], times: 1);
      expect(
        said.any.right - lit(made),
        inInclusiveRange(0, level == 0 ? 60 : 4),
        reason: '$level',
      );
    }
  });

  test('a cut leaves a wide blur to where a table of the normal says', () {
    for (final (level, sigmas) in const [
      (0.01, 2.326348),
      (0.1, 1.281552),
      (0.25, 0.674490),
      (0.4, 0.253347),
    ]) {
      expect(
        const InkFade.within(ink)
            .blurred((2000, 2000), (9000, 9000))
            .cut(level)
            .any
            .right,
        inInclusiveRange(sigmas * 2000, sigmas * 2000 + 4),
        reason: '$level',
      );
    }
  });

  test('each side by its own way', () {
    final said = const InkFade.within(ink)
        .grown((3, 0))
        .blurred((1, 4), (3, 12));
    expect(said.any, const Rect.fromLTRB(-46, -42, 6, 12));
    // By a tenth, 1.28 sigmas and what a pixel's half and half a one more
    // come to.
    expect(said.cut(0.1).any, const Rect.fromLTRB(-45, -36, 5, 6));
  });
}

/// Room for the widest here, and no more: every step walks it.
const _long = 2000;

/// [made] in the engine's 16 bits.
Float64List _inWholes(Float64List made) {
  for (var at = 0; at < made.length; at += 1) {
    made[at] = (made[at] * 65535).round() / 65535;
  }
  return made;
}

sealed class _Step {
  const _Step();

  InkFade told(InkFade ink);
  Float64List laid(Float64List of);
}

/// A Gaussian of a softness of [by], a sigma of a third of it.
final class _Blur extends _Step {
  const _Blur(this.by);

  final int by;

  @override
  InkFade told(InkFade ink) => ink.blurred((by / 3, by / 3), (by, by));

  @override
  Float64List laid(Float64List of) {
    final weights = [
      for (var far = 0; far <= by; far += 1)
        math.exp(-far * far / (2 * (by / 3) * (by / 3))),
    ];
    final all = weights.first + 2 * weights.skip(1).reduce((a, b) => a + b);
    double at(int place) => of[place.clamp(0, _long - 1)];
    // What is as it was all round is as it was.
    final from = math.max(0, of.indexWhere((each) => each < 1) - by);
    final to = math.min(_long, of.lastIndexWhere((each) => each > 0) + by + 1);
    final made = Float64List.fromList(of);
    for (var place = from; place < to; place += 1) {
      var sum = weights.first * at(place);
      for (var far = 1; far <= by; far += 1) {
        sum += weights[far] * (at(place - far) + at(place + far));
      }
      made[place] = math.min(1, sum / all);
    }
    return made;
  }
}

/// All of it [by] pixels farther.
final class _Grow extends _Step {
  const _Grow(this.by);

  final int by;

  @override
  InkFade told(InkFade ink) => ink.grown((by, by));

  @override
  Float64List laid(Float64List of) => Float64List.fromList([
    for (var place = 0; place < _long; place += 1) of[math.max(0, place - by)],
  ]);
}

/// All of it [by] pixels less far.
final class _Shrink extends _Step {
  const _Shrink(this.by);

  final int by;

  @override
  InkFade told(InkFade ink) => ink.shrunk((by, by));

  @override
  Float64List laid(Float64List of) => Float64List.fromList([
    for (var place = 0; place < _long; place += 1)
      of[math.min(_long - 1, place + by)],
  ]);
}

/// Nothing up to [level], all from as far under the whole.
final class _Cut extends _Step {
  const _Cut(this.level);

  final double level;

  double _left(double each) => each <= level
      ? 0
      : level >= 0.5
      ? 1
      : math.min(1, (each - level) / (1 - 2 * level));

  @override
  InkFade told(InkFade ink) => ink.cut(level);

  @override
  Float64List laid(Float64List of) => Float64List.fromList([
    for (final each in of) _left(each),
  ]);
}
