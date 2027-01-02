import 'dart:math' as math;

/// How a brush's stamps are thinned by how close they lie: what the brush
/// carries, whatever it came from.
enum BrushFlowBySpacing {
  /// Each lays its share of one stamp per tenth of the size, so that they
  /// pile up as dark at any spacing (`stampShareOf`, 유저 2026-10-01) — every
  /// brush's, unless it says another.
  evened,

  /// Each lays whole, however close they lie.
  whole,

  /// The flow falls straight with the gap, whole from a third of the nib on
  /// ([flowAt]): Clip Studio's 「間隔に応じて濃度を調節」, a brush's of its own
  /// that asks for it.
  ///
  /// 🗣️유저 2026-10-31 (board imported-water-blend-lays-almost-nothing-Q3):
  /// 「파일 값을 따른다」. 📏In Clip Studio, twelve single stamps of three
  /// flows at gaps of 4 to 30 % and a nib whole and half as thick, each
  /// within one of 255 (검증/메인PC 2026-12-31, card an-imported-brushs-stamp-
  /// share-is-not-clip-studios). ↩️It was read as [evened], which at 10 %
  /// lays a stamp whole where Clip Studio's lays 0.3 of its flow. ⚠️Gaps
  /// past 30 % were not measured.
  ///
  /// ⛔Not [evened] at another gap: that raises what a stamp leaves bare to
  /// the share, and at a flow of one lays whole whatever the gap.
  scaled;

  /// The flow a stamp lays of [flow], [spacing] of the size from the next
  /// and [roundness] as thick as it is wide.
  double flowAt(
    double flow, {
    required double spacing,
    required double roundness,
  }) => switch (this) {
    evened || whole => flow,
    scaled => flow * math.min(1.0, 3 * spacing / roundness),
  };

  /// [json]'s, as [toJson] wrote it into a brush's.
  static BrushFlowBySpacing fromJson(Map<String, dynamic> json) =>
      json['flowBySpacing'] == scaled.name
      ? scaled
      : json['adjustsFlowBySpacing'] == false
      ? whole
      : evened;

  /// Off what every brush does only, so a preset saved before it round-trips
  /// byte-identically; [whole] as 1.0.1 writes and reads it.
  Map<String, dynamic> toJson() => switch (this) {
    evened => const {},
    whole => const {'adjustsFlowBySpacing': false},
    scaled => {'flowBySpacing': name},
  };
}
