import 'package:flutter/foundation.dart';

import 'layer_id.dart';

/// What of a matte's picture cuts a row: its alpha, or how bright it is —
/// nothing where nothing is drawn — and which side of it the row stays on.
typedef MatteReading = ({bool byLuminance, bool inverted});

/// How bright a matte's pixel is, 0…255, of its straight [red], [green] and
/// [blue] — as composite.wgsl's `matte_light` reads it.
///
/// 🚨AS AFTER EFFECTS WEIGHS THEM, NOT AS THE REST OF THE APP (card a-luma-
/// matte-weighs-colours-as-after-effects): pure red, green and blue let
/// 0.293, 0.581 and 0.110 through there (AE 2027, 관제 2026-12-20, off its
/// pixels, a step of a byte under) — 0.299, 0.587 and 0.114. A light's, a
/// lens blur's and a grey's stay Rec. 709's (color_matrix.dart).
double matteLightOf(num red, num green, num blue) =>
    0.299 * red + 0.587 * green + 0.114 * blue;

/// A row's TRACK MATTE: the row of its cut it is shown through — where
/// [row]'s picture has none, neither has this one.
///
/// 🗣️fx-masks-and-mattes-Q1 (유저 2026-12): a track matte and the mask fx
/// are two things, as After Effects has them. The row it names lends its
/// shape: it is read where it lies, its eye not asked (as a chain reads a
/// row, `_rowAsRead`).
@immutable
final class TrackMatte {
  const TrackMatte({
    required this.row,
    this.byLuminance = false,
    this.inverted = false,
  });

  final LayerId row;

  /// Cut by how bright [row]'s picture is, not by its alpha.
  final bool byLuminance;

  /// Shown where [row]'s picture is not.
  final bool inverted;

  /// What of [row]'s picture cuts.
  MatteReading get by => (byLuminance: byLuminance, inverted: inverted);

  TrackMatte copyWith({LayerId? row, bool? byLuminance, bool? inverted}) =>
      TrackMatte(
        row: row ?? this.row,
        byLuminance: byLuminance ?? this.byLuminance,
        inverted: inverted ?? this.inverted,
      );

  Map<String, dynamic> toJson() => {
    'row': row.toJson(),
    if (byLuminance) 'byLuminance': true,
    if (inverted) 'inverted': true,
  };

  factory TrackMatte.fromJson(Map<String, dynamic> json) => TrackMatte(
    row: LayerId.fromJson(json['row'] as Map<String, dynamic>),
    byLuminance: json['byLuminance'] as bool? ?? false,
    inverted: json['inverted'] as bool? ?? false,
  );

  @override
  bool operator ==(Object other) =>
      other is TrackMatte &&
      other.row == row &&
      other.byLuminance == byLuminance &&
      other.inverted == inverted;

  @override
  int get hashCode => Object.hash(row, byLuminance, inverted);

  @override
  String toString() =>
      'TrackMatte(${row.value}${byLuminance ? ', by luminance' : ''}'
      '${inverted ? ', inverted' : ''})';
}
