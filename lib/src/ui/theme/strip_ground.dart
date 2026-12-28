import 'package:flutter/widgets.dart';

import 'app_theme.dart';

/// WHAT THE STRIPS' PILLS STAND ON — the one place that is asked ([worn]),
/// and everything that turns on the answer.
///
/// 🗣️None is how the app comes (유저 2026-12-28): 「툴바 띠 배경없음은
/// 나쁘지않아서 그냥 기본값 없음으로」, and a ground of the strips' own is the
/// switch's (`AppAccentSettings.stripGround`, F-750-Q2).
///
/// With a ground the strips stand beside the canvas, which starts where they
/// end. With none only the pills are there, lying ON the canvas, which runs
/// under them to the window's edges — so what they take of it is cover, as a
/// panel's is ([besideCanvas], [onCanvas]).
///
/// ⛔Nothing else asks which it is. The buttons, the pills, where each stands
/// and what gives way to what are one code that reads these measures; a
/// second place that asked would be a second look to keep.
enum StripGround {
  laid(margin: 2, inner: 2, start: 4, gap: 6),
  none(margin: 8, inner: 0, start: 8, gap: 8);

  const StripGround({
    required this.margin,
    required this.inner,
    required this.start,
    required this.gap,
  });

  static StripGround get worn =>
      AppColors.accentSettings.value.stripGround ? laid : none;

  /// Between a pill and the window's edge.
  final double margin;

  /// Between a pill and the canvas its strip stands beside.
  final double inner;

  /// Between the top strip and a side strip's first pill.
  final double start;

  /// Between two pills of a strip.
  final double gap;

  /// Between the strips and the region that would lie along them: a ground
  /// ends where the region starts, and a pill does not touch it.
  double get clear => switch (this) {
    laid => 0,
    none => gap,
  };

  /// The ground itself, or null where there is none.
  Color? get colour => switch (this) {
    laid => AppColors.strip,
    none => null,
  };

  /// A pill, and what is shown in one: the colour of the panels where it
  /// floats as they do.
  Color get pill => switch (this) {
    laid => AppColors.pill,
    none => AppColors.surface,
  };
  Color get pillShown => switch (this) {
    laid => AppColors.pillShown,
    none => AppColors.surfaceHigh,
  };

  /// Of [strips], what the strips take of the window's edges, how far in the
  /// canvas starts.
  EdgeInsets besideCanvas(EdgeInsets strips) => switch (this) {
    laid => strips,
    none => EdgeInsets.zero,
  };

  /// Of [strips], how much of the canvas they lie on.
  EdgeInsets onCanvas(EdgeInsets strips) => strips - besideCanvas(strips);
}
