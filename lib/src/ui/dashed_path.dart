import 'dart:math' as math;
import 'dart:ui';

/// HOW A LINE IS DASHED: [on] of line and then [off] of none, from where each
/// contour of it starts.
class DashPattern {
  const DashPattern({required this.on, required this.off});

  final double on;
  final double off;

  /// One dash and the gap after it.
  double get period => on + off;

  /// Whether [distance] along a contour is on one of the dashes
  /// [dashesAlong] draws there — what a press on a dashed line asks (F-262:
  /// 「보이는 만큼 존재하도록」).
  bool dashesAt(double distance) => distance >= 0 && distance % period <= on;

  /// WHERE EACH DASH LIES along a contour [length] long, in order: [span]
  /// is told each one's start and end — from the contour's own start a
  /// [period] apart, [on] long, the last cut short where the contour ends.
  ///
  /// 🚨THE ONE ANSWER every walk cuts by ([dashesAlong]).
  void spansAlong(
    double length,
    void Function(double start, double end) span,
  ) {
    for (var start = 0.0; start < length; start += period) {
      span(start, math.min(start + on, length));
    }
  }
}

/// 🚨★★★THE ANTS ARE BLACK — 유저 (F-65): 「선택툴의 개미행렬 색을 앱
/// 강조색이아니라 **검정색으로. 그러니 흰색바탕에 검정 개미가 지나가도록.
/// 앞으로 개미행렬은 이 공통 ui를 사용**」. The selection's march over the
/// white [paintDashedOutline] lays; a header graph's box (I-3 ⑤) stands
/// still in them.
///
/// ⚠️They read it as the app accent; it was actually
/// `AppColors.selectionSession`'s green (red while a move session holds
/// changes). Either way the instruction is the same, and the white
/// under-stroke this pairs with was already there — 「흰색바탕에 검정
/// 개미」 is that pair, now spelled the way they asked.
///
/// ⛔A constant, not a theme token: it must not follow the accent, and
/// following a THEME colour would be the same mistake one level up. The
/// white beneath it is `Colors.white` for the same reason.
const Color antsColour = Color(0xFF000000);

/// The ants' dashes ([antsColour]): five of line, four of none.
const DashPattern antsDashes = DashPattern(on: 5, off: 4);

/// THE DASHES OF A LINE: [source] walked contour by contour as [dashes]
/// says ([DashPattern.spansAlong]), each dash a path of its own.
///
/// 🚨ONE WALK. Three painters each walked a path this way by hand — the
/// selection's ants, the timeline's repeat span and its drop silhouette —
/// and the text tool's resting boxes would have been the fourth (R9-rest,
/// 2026-10-06; the same algorithm written apart is a copy, whatever its
/// text looks like). They differ in what they do WITH a dash — stroke each,
/// or gather them into one path — and in nothing about where a dash is, so
/// where a dash is, is what is here.
Iterable<Path> dashesAlong(Path source, DashPattern dashes) {
  final pieces = <Path>[];
  for (final metric in source.computeMetrics()) {
    dashes.spansAlong(
      metric.length,
      (start, end) => pieces.add(metric.extractPath(start, end)),
    );
  }
  return pieces;
}

/// Draws [outline] as a dashed line that reads on ANY artwork: white along
/// the whole of it, and over that its [dashes] in [color].
///
/// 🗣️유저 (F-65): 「흰색바탕에 검정 개미가 지나가도록. **앞으로 개미행렬은 이
/// 공통 ui를 사용**」 — the white is what keeps the dashes readable on dark
/// artwork and the dashes what keep the white readable on light: the pair
/// is the line, not the dash alone. The selection's ants are this with
/// black dashes that march, laid as a strip of their own (`AntsStrip`).
void paintDashedOutline(
  Canvas canvas,
  Path outline, {
  required Color color,
  required DashPattern dashes,
}) {
  final dashed = Path();
  for (final dash in dashesAlong(outline, dashes)) {
    dashed.addPath(dash, Offset.zero);
  }
  Paint stroke(Color color) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = color;
  canvas
    ..drawPath(outline, stroke(const Color(0xFFFFFFFF)))
    ..drawPath(dashed, stroke(color));
}
