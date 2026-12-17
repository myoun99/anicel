import 'dart:typed_data';

import 'package:anicel/src/services/round_tip_profile.dart';

/// What [table] — [profile]'s coverage or its pile — holds for a pixel
/// [distance] from a round tip's centre: the law at the entry it lands on,
/// 0 past its last.
///
/// ⛔NEVER BETWEEN TWO ENTRIES — that is refused: what lies between them is
/// the engine's to read (dab.wgsl `dab_entry`, pinned in the crate's
/// `a_round_tip_reads_its_profile_along_the_radius`), and a reader of it
/// here would be a copy of the kernel's formula, which the law keeps none
/// of, not even as the tests' oracle (rust `kernels/mod.rs`). ↩️The tests
/// read a CPU copy of it (`tipCoverageAt` · `tipPileAt`) till 2026-12-17.
double radialEntry(
  RoundTipProfile profile,
  Float64List table,
  double distance,
) {
  if (profile.rowLength != 0) {
    throw ArgumentError('a square table is read by squareEntry');
  }
  final entry = _entryOf(profile, distance);
  return entry < table.length ? table[entry] : 0.0;
}

/// [radialEntry] of a small circle's SQUARE [table] ([profile]'s
/// `rowLength`), for a pixel [across] and [down] from its centre.
double squareEntry(
  RoundTipProfile profile,
  Float64List table,
  double across,
  double down,
) {
  final row = profile.rowLength;
  if (row == 0) {
    throw ArgumentError('a radial table is read by radialEntry');
  }
  final column = _entryOf(profile, across.abs());
  final line = _entryOf(profile, down.abs());
  return column < row && line < row ? table[line * row + column] : 0.0;
}

int _entryOf(RoundTipProfile profile, double distance) {
  final at = distance * profile.scale;
  if (at != at.roundToDouble()) {
    throw ArgumentError('$distance lies between two entries');
  }
  return at.round();
}
