/// AN EDGE EATEN INTO AS FAR AS CLOUDS SAY — fx Roughen Edges —, as the
/// numbers the engine's kernel takes
/// (rust/src/kernels/effects/blur/rough.wgsl).
///
/// 📐A shape whose surface a noise moves, told by how deep within it a place
/// lies (Perlin and Hoffert, "Hypertexture", SIGGRAPH 1989): a pixel goes
/// where it lies less deep than the clouds there say (`cloud_noise.dart`,
/// `depth_within.dart`).
library;

import 'dart:math' as math;

import 'alike_maths.dart' show alikeExp;
import 'cloud_noise.dart';
import 'depth_within.dart';

/// How an edge is eaten, in the order of fx Roughen Edges' menu.
enum RoughKind {
  /// By clouds as they come.
  roughen(CloudKind.basic),
  roughenColor(CloudKind.basic, isColoured: true),

  /// By how far those are from their middle: rounded bites that meet in a
  /// point.
  cut(CloudKind.turbulent),

  /// By how near they are to it: points that go in.
  spiky(CloudKind.ridged),

  /// Little by little, as far as an edge goes.
  rusty(CloudKind.basic, isSoft: true),
  rustyColor(CloudKind.basic, isSoft: true, isColoured: true),

  /// What is eaten stays, and all within it goes.
  photocopy(CloudKind.basic, isTurned: true),
  photocopyColor(CloudKind.basic, isTurned: true, isColoured: true);

  const RoughKind(
    this.clouds, {
    this.isSoft = false,
    this.isTurned = false,
    this.isColoured = false,
  });

  final CloudKind clouds;
  final bool isSoft;
  final bool isTurned;

  /// Whether what goes leaves a colour where it was.
  final bool isColoured;
}

final class RoughEdge {
  /// An edge eaten [border] pixels deep at the most, as [clouds] say — its
  /// own edge as soft as a tenth of that for each of [sharpness], and a pixel
  /// at the least.
  factory RoughEdge(
    RoughKind kind, {
    required double border,
    required double sharpness,
    required CloudNoise clouds,
    required (int, int, int) colour,
  }) {
    final soft = kind.isSoft
        ? border
        : border * alikeExp(-sharpness * math.ln10);
    final over = math.max(1.0, soft);
    return RoughEdge._(
      kind,
      DepthWithin(border + over / 2),
      border: border,
      over: over,
      clouds: clouds,
      colour: colour,
    );
  }

  const RoughEdge._(
    this._kind,
    this.depth, {
    required double border,
    required double over,
    required CloudNoise clouds,
    required (int, int, int) colour,
  }) : _border = border,
       _over = over,
       _clouds = clouds,
       _colour = colour;

  /// How deep a pixel is told to lie.
  final DepthWithin depth;

  final RoughKind _kind;
  final double _border;
  final double _over;
  final CloudNoise _clouds;
  final (int, int, int) _colour;

  /// It as its kernel reads it, [alone] what the engine numbers a cloud by
  /// that is laid by no blend.
  List<int> words({required int alone}) {
    final [...sky] = _clouds.words(blend: alone, share: 65535);
    final (red, green, blue) = _colour;
    int deep(double pixels) => (pixels * depth.pixel).round();
    return [
      (_kind.isTurned ? 1 : 0) | (_kind.isColoured ? 2 : 0),
      ...sky.take(CloudNoise.howWords),
      depth.pixel,
      deep(_border),
      deep(_over),
      for (final channel in [red, green, blue]) channel * 257,
      ...sky.skip(CloudNoise.howWords),
    ];
  }
}
