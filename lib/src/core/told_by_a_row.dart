/// LAWS THAT ANOTHER ROW'S PICTURE TELLS: where each pixel of a picture is
/// read from (Displacement Map), or how much of it is left (Set Matte,
/// Gradient Wipe), by a number of the row's pixel that lies there, as the
/// numbers their kernels in the engine take
/// (rust/src/kernels/effects/blur/told.rs).
///
/// ⛔Nothing here makes a pixel: the eyedropper reads one of its own row,
/// which another row's cannot reach.
library;

import 'dart:ui' show Rect;

import 'channel_shift.dart' show ChannelSource;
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

  /// Whether it leaves every pixel where it is.
  bool get staysPut => across.most == 0 && down.most == 0;

  @override
  List<int> get words => [
    ...sidesOf(paper),
    for (final way in [across, down]) ...[
      way.by.index,
      // A step of the 65535 there are either way, in 2^32ths of a pixel.
      (way.most * 0x100000000 / 65535).round(),
    ],
    if (wraps) 1 else 0,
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
  static double _reachOf(Displaced way) => way.most.abs().ceilToDouble() + 1;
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
  }) : _low = low,
       _way = way;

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
       );

  /// The picture gone where the row is dark, [completion] of the way to
  /// where it is bright, 0…1 — Gradient Wipe: [softness] of all there is of
  /// brightness goes at once, and a byte's level of it at the least: a byte
  /// stands for all that rounds to it, and is gone by as much of that as is.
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

  @override
  List<int> get words => [
    ...sidesOf(paper),
    by.index,
    if (premultiplied) 1 else 0,
    if (inverted) 1 else 0,
    _low,
    _way,
    if (cuts) 1 else 0,
  ];

  @override
  bool get showsTheClear => !cuts;
}
