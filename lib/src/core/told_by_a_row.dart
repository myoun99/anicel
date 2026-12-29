/// LAWS THAT ANOTHER ROW'S PICTURE TELLS: where each pixel of a picture is
/// read from (Displacement Map), how much of it is left (Set Matte, Gradient
/// Wipe), how it is lit (Texturize) or how far it is blurred (Compound Blur),
/// by the row's picture there, as the numbers their kernels in the engine
/// take (rust/src/kernels/effects/blur/told.rs).
///
/// ⛔Nothing here makes a pixel: the eyedropper reads one of its own row,
/// which another row's cannot reach.
library;

import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'alike_maths.dart' show alikeCos, alikeSin;
import 'channel_shift.dart' show ChannelSource;
import 'light_table.dart' show LightTable;
import 'place_law.dart' show sidesOf;

/// One of them, as an effect sets it on a [paper] of whole pixels.
sealed class ToldByARow {
  const ToldByARow(this.paper);

  final Rect paper;

  /// The law as its kernel reads it (the kernel's head has the layout).
  List<int> get words;

  /// As far as what is [drawn] may show: there, and where it is laid.
  Rect past(Rect drawn) => drawn;

  /// Whether it shows what is clear, all over the paper.
  bool get showsTheClear => false;

  /// Whether it leaves every pixel as it is, whatever the row's is.
  bool get changesNothing => false;
}

/// What a pixel moves by one way, and how far at the most: [by] the row's
/// number that is all there, [most] pixels on, by one that is none as many
/// back, and by a half nowhere.
typedef Displaced = ({ChannelSource by, double most});

/// Each pixel read from as far off as the row's says, and what lies between
/// the four pixels that falls between (`displaced.wgsl`).
final class DisplacedByARow extends ToldByARow {
  const DisplacedByARow(
    super.paper, {
    required this.across,
    required this.down,
    required this.wraps,
  });

  final Displaced across;
  final Displaced down;

  /// Whether the paper's other side lies past it, and nothing is laid off
  /// it — else what the picture has there does.
  final bool wraps;

  @override
  bool get changesNothing => across.most == 0 && down.most == 0;

  @override
  List<int> get words => [
    ...sidesOf(paper),
    for (final way in [across, down]) ...[
      way.by.index,
      // A step of the 65535 there are either way, in 2^32ths of a pixel.
      (way.most * 0x100000000 / 65535).round(),
    ],
    if (wraps) 1 else 0,
    for (final way in [across, down]) _reachOf(way),
  ];

  @override
  Rect past(Rect drawn) => wraps
      ? drawn.expandToInclude(paper)
      : Rect.fromLTRB(
          drawn.left - _reachOf(across),
          drawn.top - _reachOf(down),
          drawn.right + _reachOf(across),
          drawn.bottom + _reachOf(down),
        );

  /// As far as [way] moves a pixel, and the next, which it reads between.
  static int _reachOf(Displaced way) => way.most.abs().ceil() + 1;
}

/// How much of the picture is left where the row's number lies between two
/// levels: none at the lower and all at the higher (`matted.wgsl`).
final class MattedByARow extends ToldByARow {
  const MattedByARow._(
    super.paper, {
    required this.by,
    required this.premultiplied,
    required this.inverted,
    required int low,
    required int way,
    required this.cuts,
    required bool eased,
  }) : _low = low,
       _way = way,
       _eased = eased;

  /// As opaque as [by] is — Set Matte: that much of the picture's own alpha
  /// left where it [cuts], and else in its place.
  const MattedByARow.matte(
    Rect paper, {
    required ChannelSource by,
    required bool premultiplied,
    required bool inverted,
    required bool cuts,
  }) : this._(
         paper,
         by: by,
         premultiplied: premultiplied,
         inverted: inverted,
         low: 0,
         way: 65535,
         cuts: cuts,
         eased: false,
       );

  /// The picture gone where the row is dark, [completion] of the way to
  /// where it is bright, 0…1 — Gradient Wipe: [softness] of all there is of
  /// brightness goes at once, and a byte's level of it at the least: a byte
  /// stands for all that rounds to it, and is gone by as much of that as is.
  /// It goes as a glow's threshold does, by Hermite's 3x² − 2x³, so that what
  /// is going begins and ends with no crease in it.
  ///
  /// ↩️Evenly till 2026-12-28, which no source was told for (🗣️유저 12-28,
  /// card effects-made-our-own-way-Q1: each such spot anew).
  factory MattedByARow.wipe(
    Rect paper, {
    required double completion,
    required double softness,
    required bool inverted,
  }) {
    final way = (softness * 65535).round().clamp(257, 65535);
    return MattedByARow._(
      paper,
      by: ChannelSource.luminance,
      premultiplied: true,
      inverted: inverted,
      low: (completion * (65535 + way)).round() - way,
      way: way,
      cuts: true,
      eased: true,
    );
  }

  final ChannelSource by;

  /// Whether the row's colours tell by as much as it is opaque: a half-clear
  /// white as a grey.
  final bool premultiplied;
  final bool inverted;
  final int _low;
  final int _way;
  final bool cuts;
  final bool _eased;

  @override
  List<int> get words => [
    ...sidesOf(paper),
    by.index,
    if (premultiplied) 1 else 0,
    if (inverted) 1 else 0,
    _low,
    _way,
    if (cuts) 1 else 0,
    if (_eased) 1 else 0,
  ];

  @override
  bool get showsTheClear => !cuts;
}

/// The picture lit as though it lay on the row's, a surface the higher the
/// brighter it is: brighter where that rises away from the light, and darker
/// where it falls (`textured.wgsl`).
final class TexturedByARow extends ToldByARow {
  const TexturedByARow(
    super.paper, {
    required this.light,
    required this.contrast,
  });

  /// Which way the light goes, degrees clockwise from straight up: 135 comes
  /// from the upper left, as maps and buttons are lit.
  final double light;

  /// How high the row's white stands over its black, of [_height].
  final double contrast;

  /// In pixels: a white line on black rises as steeply as a light at 45
  /// degrees falls, and paper's grain of a tenth is seen.
  static const double _height = 3;

  @override
  List<int> get words {
    final way = light * math.pi / 180;
    return [
      ...sidesOf(paper),
      (-alikeSin(way) * 0x4000).round(),
      (alikeCos(way) * 0x4000).round(),
      // An eighth of it is what a side's four pixels' worth rise a pixel.
      (contrast * _height / 8 * 0x20000000000 / 65535).round(),
      ...LightTable.srgb.words,
    ];
  }

  /// Every pixel is lit by the eight round it.
  @override
  Rect past(Rect drawn) => drawn.inflate(1);
}

/// Each pixel laid by a Gaussian of its own, as wide as the row is bright
/// there (`compound.wgsl`).
final class BlurredByARow extends ToldByARow {
  const BlurredByARow(
    super.paper, {
    required this.sigma,
    required this.inverted,
  });

  /// How wide it is where the row is white — or black, where [inverted] —, in
  /// pixels.
  final double sigma;
  final bool inverted;

  /// How far from itself a pixel is read at the most: a Gaussian is laid by
  /// texels 2^k pixels apart from a variance of 11 · 4^k / 12 − 1 / 3 on, and
  /// the last pixel of the farthest lies seven and a half of those off.
  ///
  /// ↩️Three of its sigmas till 2026-12-29, as a Gaussian Blur ends there:
  /// what lies past them is little, and a level of one pixel or another.
  int get _reach => (7.5 * math.sqrt((12 * sigma * sigma + 4) / 11)).ceil();

  /// 65536ths of a pixel.
  int get _sigma => (sigma * 65536).round();

  @override
  bool get changesNothing => _sigma == 0;

  @override
  List<int> get words => [
    ...sidesOf(paper),
    _sigma,
    if (inverted) 1 else 0,
    _reach,
  ];

  @override
  Rect past(Rect drawn) => drawn.inflate(_reach.toDouble());
}
