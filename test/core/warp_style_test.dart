import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/warp_style.dart';

import '../helpers/a_bicubic_patch.dart';

/// What each shape of fx Warp is: where its net draws the paper. That the
/// engine draws the picture between the sixteen is its own tests'
/// (kernels/chain/warped_tests.rs).
void main() {
  const width = 300.0;
  const height = 210.0;

  WarpNet net(
    WarpStyle style, [
    double bend = 0,
    bool onItsSide = false,
    (double, double) paper = (width, height),
  ]) => style.net(
    bend,
    width: paper.$1,
    height: paper.$2,
    onItsSide: onItsSide,
  );

  /// Where [u] across and [v] down a net draws the paper, and which way it
  /// goes from there to the right and down, by the whole of it.
  WarpPlace drawn(WarpNet net, double u, double v) =>
      patchAt(net, u, v).drawn;

  void near(WarpPlace place, WarpPlace there, {double by = 1e-9, String? of}) {
    expect(
      math.max((place.$1 - there.$1).abs(), (place.$2 - there.$2).abs()),
      lessThan(by),
      reason: '$of: $place for $there',
    );
  }

  test('one bent by nothing lies where it is, whichever way', () {
    for (final style in WarpStyle.values) {
      for (final onItsSide in const [false, true]) {
        for (final (at, place) in net(style, 0, onItsSide).indexed) {
          near(place, (at % 4 * 100, at ~/ 4 * 70), of: '$style, $at');
        }
      }
    }
  });

  test('no bend turns any of the picture over, on whichever paper', () {
    for (final style in WarpStyle.values) {
      for (final paper in const [
        (1920.0, 1080.0),
        (1000.0, 1000.0),
        (1080.0, 1920.0),
        (3000.0, 400.0),
      ]) {
        for (final bend in const [-1.0, -0.7, -0.3, 0.3, 0.7, 1.0]) {
          final least = [
            for (var at = 0; at < 31 * 31; at += 1)
              patchAt(
                net(style, bend, false, paper),
                at % 31 / 30,
                at ~/ 31 / 30,
              ).face,
          ].reduce(math.min);
          expect(
            least / (paper.$1 * paper.$2),
            greaterThan(-1e-9),
            reason: '$style by $bend on $paper',
          );
        }
      }
    }
  });

  test('on its side it is as the paper lying so would bend', () {
    for (final style in WarpStyle.values) {
      final upright = net(style, 0.3, false, (height, width));
      final aside = net(style, 0.3, true);
      for (var at = 0; at < 16; at += 1) {
        final (x, y) = upright[at % 4 * 4 + at ~/ 4];
        near(aside[at], (y, x), of: '$style, $at');
      }
    }
  });

  test('an arc is round one middle: its lower edge over the paper\'s own '
      'width, its upper one a height farther out', () {
    // Half as far as a whole one: its lower edge's middle a quarter of its
    // width up, and so of a radius of 5/8 of that.
    final arc = net(WarpStyle.arc, 0.5);
    const middle = (width / 2, height - width / 4 + width * 5 / 8);
    double out(double u, double v) {
      final (x, y) = drawn(arc, u, v);
      return math.sqrt(
        math.pow(x - middle.$1, 2) + math.pow(y - middle.$2, 2),
      );
    }

    near(drawn(arc, 0, 1), (0, height));
    near(drawn(arc, 1, 1), (width, height));
    for (var at = 0; at <= 20; at += 1) {
      for (final v in const [0.0, 0.5, 1.0]) {
        final radius = width * 5 / 8 + height * (1 - v);
        expect(out(at / 20, v), closeTo(radius, radius / 1000));
      }
    }
    // And a whole one is half a ring.
    final whole = net(WarpStyle.arc, 1);
    near(drawn(whole, 0.5, 1), (width / 2, height - width / 2));
    near(drawn(whole, 0.5, 0), (width / 2, -width / 2));
    near(drawn(whole, 0, 0), (-height, height));
    near(drawn(whole, 1, 0), (width + height, height));
  });

  test('an arc or a shell the other way is it turned over', () {
    void over(WarpNet one, WarpNet other) {
      for (var at = 0; at < 16; at += 1) {
        final (x, y) = other[(3 - at ~/ 4) * 4 + at % 4];
        near(one[at], (x, height - y), of: '$at');
      }
    }

    over(net(WarpStyle.arc, 0.4), net(WarpStyle.arc, -0.4));
    for (final bend in const [-0.6, 0.6]) {
      over(net(WarpStyle.shellLower, bend), net(WarpStyle.shellUpper, bend));
    }
  });

  test('an edge bowed out goes half the paper\'s width at the most, and one '
      'bowed in as far as where it touches', () {
    // How far down the middle of the upper edge and of the lower one goes.
    (double, double) goes(WarpStyle style, double bend, [double high = 100]) {
      final bent = net(style, bend, false, (width, high));
      return (drawn(bent, 0.5, 0).$2, drawn(bent, 0.5, 1).$2 - high);
    }

    const half = width / 2;
    near(goes(WarpStyle.arcLower, 1), (0, half));
    near(goes(WarpStyle.arcLower, 0.4), (0, 0.4 * half));
    near(goes(WarpStyle.arcLower, -1), (0, -100));
    near(goes(WarpStyle.arcUpper, 1), (-half, 0));
    near(goes(WarpStyle.arcUpper, -0.5), (50, 0));
    near(goes(WarpStyle.arch, 1), (-half, -half));
    near(goes(WarpStyle.arch, -1), (half, half));
    near(goes(WarpStyle.bulge, 1), (-half, half));
    near(goes(WarpStyle.bulge, -1), (50, -50));
    // Where there is more room than half a circle takes, half a circle.
    near(goes(WarpStyle.arcLower, -1, 400), (0, -half));
    near(goes(WarpStyle.bulge, -1, 400), (half, -half));
  });

  test('a shell stands on one edge, its corners square, and the other fans '
      'out or draws in to half its width', () {
    final arc = net(WarpStyle.arc, 0.5);
    for (final bend in const [-1.0, -0.4, 0.5, 1.0]) {
      final shell = net(WarpStyle.shellUpper, bend);
      expect(shell.sublist(12), net(WarpStyle.arc).sublist(12));
      for (final corner in const [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)]) {
        final (:across, :down, face: _, drawn: _) = patchAt(
          shell,
          corner.$1,
          corner.$2,
        );
        expect(
          across.$1 * down.$1 + across.$2 * down.$2,
          closeTo(0, 1e-6),
          reason: '$bend at $corner',
        );
      }
    }
    expect(net(WarpStyle.shellUpper, 0.5).sublist(0, 4), arc.sublist(0, 4));
    final drawnIn = net(WarpStyle.shellUpper, -1);
    near(drawnIn[0], (width / 4, 0));
    near(drawnIn[3], (width * 3 / 4, 0));
  });

  test('a wave\'s crest goes as far as its lines come to touch', () {
    // Where a cubic of two handles, one as far down as the other is up, has
    // its crests.
    const first = 0.21132486540518713;
    const second = 0.7886751345948129;
    double down(WarpNet net, double u, double v) =>
        drawn(net, u, v).$2 - v * height;

    final flag = net(WarpStyle.flag, 1);
    final wave = net(WarpStyle.wave, 1);
    final fish = net(WarpStyle.fish, 1);
    for (final v in const [0.0, 0.3, 1.0]) {
      expect(down(flag, first, v), closeTo(height / 2, 1e-9));
      expect(down(flag, second, v), closeTo(-height / 2, 1e-9));
    }
    // Its own edges as they are.
    expect(down(wave, first, 0), closeTo(0, 1e-9));
    expect(down(wave, first, 0.5), closeTo(height / 4, 1e-9));
    expect(patchAt(wave, first, 1).down.$2, closeTo(0, 1e-9));
    // Twice as high at its head, and nothing where its tail begins.
    expect(down(fish, first, 0), closeTo(-height / 2, 1e-9));
    expect(down(fish, first, 1), closeTo(height / 2, 1e-9));
    near(drawn(fish, second, 0), drawn(fish, second, 1));
    final rise = net(WarpStyle.rise, 1);
    near(drawn(rise, 0, 0), (0, height / 2));
    near(drawn(rise, 1, 0), (width, -height / 2));
    expect(patchAt(rise, 0, 0.5).across.$2, closeTo(0, 1e-9));
  });

  test('inside its edges a fisheye is half as large again at the most or '
      'half as large at its middle, and a twist turned a quarter', () {
    void middle(WarpStyle style, double bend, WarpPlace across, WarpPlace down) {
      final (across: x, down: y, face: _, drawn: at) = patchAt(
        net(style, bend),
        0.5,
        0.5,
      );
      near(at, (width / 2, height / 2));
      near((x.$1 / width, x.$2 / height), across, of: '$style across');
      near((y.$1 / width, y.$2 / height), down, of: '$style down');
      for (final (at, place) in net(style, bend).indexed) {
        if (at % 4 % 3 == 0 || at ~/ 4 % 3 == 0) {
          near(place, (at % 4 * 100, at ~/ 4 * 70), of: '$style, $at');
        }
      }
    }

    middle(WarpStyle.fisheye, 1, (1.5, 0), (0, 1.5));
    middle(WarpStyle.fisheye, -1, (0.5, 0), (0, 0.5));
    middle(WarpStyle.twist, 1, (0, 1), (-1, 0));
    const part = math.sqrt1_2;
    middle(WarpStyle.twist, -0.5, (part, -part), (part, part));
  });

  test('a whole inflate is the oval through the paper\'s corners, and a '
      'squeeze that at its other two edges alone', () {
    final inflated = net(WarpStyle.inflate, 1);
    final squeezed = net(WarpStyle.squeeze, 1);
    for (var at = 0; at <= 20; at += 1) {
      for (final (u, v) in [
        (at / 20, 0.0),
        (at / 20, 1.0),
        (0.0, at / 20),
        (1.0, at / 20),
      ]) {
        final (x, y) = drawn(inflated, u, v);
        final (own, high) = (x / width - 0.5, y / height - 0.5);
        expect(own * own + high * high, closeTo(0.5, 3e-4), reason: '$u, $v');
      }
      near(drawn(squeezed, at / 20, 0), drawn(inflated, at / 20, 0));
      // Its sides as far in as those are out.
      final (out, down) = drawn(inflated, 0, at / 20);
      near(drawn(squeezed, 0, at / 20), (-out, down));
    }
  });

  test('tapered, its columns are longer or shorter by how far across they '
      'lie, about their middles, and then its rows by how far down', () {
    final net = [for (var at = 0; at < 16; at += 1) (at % 4 * 100.0, at ~/ 4 * 70.0)];
    final right = taperedNet(net, across: 0.5, down: 0);
    // Half as high at its left, and half as high again at its right.
    near(right[0], (0, 105 - 52.5));
    near(right[12], (0, 105 + 52.5));
    near(right[3], (300, 105 - 157.5));
    near(right[5], (100, 105 - 35 * (1 - 0.5 / 3)));
    final both = taperedNet(net, across: 0.5, down: 0.2);
    // Its upper edge a fifth shorter about its own middle.
    near(both[0], (30, 52.5 + (-52.5 - 52.5) * 0.1));
    near(both[15], (330, 262.5 + (262.5 - 157.5) * 0.1));
    final all = taperedNet(net, across: -1, down: 0);
    near(all[3], all[15], of: 'a whole one comes to a point');
  });
}
