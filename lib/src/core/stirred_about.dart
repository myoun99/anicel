/// A PICTURE STIRRED BY A NOISE — fx Turbulent Displace: each pixel read from
/// where that pushes it —, as the numbers the engine's kernel takes
/// (rust/src/kernels/effects/blur/stirred.wgsl).
///
/// 📐Where it is from: a place disturbed by a noise before it is looked up
/// (Perlin, "An Image Synthesizer", SIGGRAPH 1985), a noise of its own across
/// and down; the way a noise rises, which swells its hills and draws in its
/// valleys; and that way a quarter turned, which goes round them and spreads
/// nothing — curl noise (Bridson, Hourihan and Nordenstam, "Curl-Noise for
/// Procedural Fluid Flow", SIGGRAPH 2007). Each noise is half as large and
/// half as strong as the one before, as Perlin's are.
///
/// ⛔Nothing here moves a pixel: the eyedropper reads one, which cannot reach
/// another.
library;

import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'gradient_noise.dart';
import 'let_go.dart';
import 'place_law.dart';
import 'plane_map.dart';
import 'point_bounds.dart';

/// What pushes a pixel, in the order of fx Turbulent Displace's menu.
enum StirKind {
  /// Across and down, a noise of its own each.
  turbulent,

  /// The way a noise rises.
  bulge,

  /// That a quarter turned.
  twist,

  /// Down alone, or across alone.
  vertical,
  horizontal;

  bool get _isASlope => this == bulge || this == twist;
}

final class StirredAbout implements PlaceLaw {
  /// A picture on [paper] stirred by [kind]: of [deep] noises — a last part of
  /// one as much of it —, [noise] at its moment and drawn by [seed], the first
  /// of cells [size] pixels wide that lie by [offset]; a pixel pushed [amount]
  /// times that far by all of one, and held still by [pins].
  factory StirredAbout(
    StirKind kind,
    GradientNoise noise, {
    required Rect paper,
    required double amount,
    required double size,
    required (double, double) offset,
    required double deep,
    required int seed,
    required Pinning pins,
  }) {
    final shares = noiseShares(deep, each: .5, most: mostNoises);
    final (across, down) = switch (kind) {
      StirKind.vertical => (0.0, 1.0),
      StirKind.horizontal => (1.0, 0.0),
      _ => (1.0, 1.0),
    };
    final far = amount * size;
    // The farthest a pixel is pushed.
    final most =
        far.abs() *
        (kind._isASlope ? _slope * _steepest : _highest) *
        shares.fold(0.0, (sum, share) => sum + share);
    final let = LetGo.towards(
      paper,
      pins,
      // The least from which no pixel is read from past the edge that holds
      // it: 3p² − 2p³ is nowhere more than nine eighths of p.
      over: (math.max(1, most * 9 / 8), math.max(1, most * 9 / 8)),
    );
    return StirredAbout._([
      ...noise.words,
      if (kind._isASlope) kind.index else 0,
      shares.length,
      for (final way in [across, down]) (far * way * 1024).round(),
      let.sides,
      ...let.words,
      for (final way in [across, down]) (most * way).ceil() + 2,
      for (final (at, share) in shares.indexed) ...[
        ...NoiseLattice.of(
          _cellsOf(size / (1 << at), offset),
          seed: seed,
          at: at,
        ).words,
        (share * (kind._isASlope ? _slope : 1) * 65536).round(),
      ],
      for (var at = shares.length; at < mostNoises; at += 1)
        for (var word = 0; word <= NoiseLattice.count; word += 1) 0,
    ]);
  }

  const StirredAbout._(this.words);

  /// The most noises one is stirred by.
  static const int mostNoises = 10;

  /// How much of how steep a noise is pushes a pixel as far as one that is
  /// that high does: they are .75 and .28 off nothing.
  static const double _slope = 3 / 8;

  /// How high a noise is at the most, and how steep: what the slopes at its
  /// corners come to where each points the worst way there is.
  ///
  /// ⛔The one place that says how far a pixel is read from: the engine goes
  /// by the words, and holds them to no reckoning of its own.
  static const double _highest = 1.29;
  static const double _steepest = 4.02;

  static PlaneMap _cellsOf(double size, (double, double) offset) => PlaneMap([
    1 / size, 0, 0, //
    0, 1 / size, 0, //
    0, 0, 1,
  ]).after(PlaneMap.move(-offset.$1, -offset.$2));

  @override
  PlaceLawKind get kind => PlaceLawKind.stirred;

  @override
  final List<int> words;

  @override
  Rect past(Rect drawn) => boxRound(drawn, _round(drawn));

  @override
  Rect takes(Rect shows) => boxRound(shows, _round(shows));

  /// As far round [rect] as a pixel is read from.
  Rect _round(Rect rect) {
    final [across, down] = words.sublist(13, 15);
    return Rect.fromLTRB(
      rect.left - across,
      rect.top - down,
      rect.right + across,
      rect.bottom + down,
    );
  }
}
