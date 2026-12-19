import 'dart:math' as math;

/// What one column of the brush library takes across: the width it WANTS,
/// and the LEAST it is laid at.
typedef LibraryColumn = ({double wants, double least});

/// HOW WIDE THE LIBRARY'S RAIL STANDS in a body [width] wide — the list
/// beside it has the rest.
///
/// 🗣️F-723 (유저 2026-12-19): 「지금 브러시 그룹쪽 쓸데없이 공간 차지하니까
/// 줄어들면 공간줄어들고 이름줄어들고 ...되도록 … 브러시 프리뷰쪽 영역도
/// 마찬가지로 줄어들고」. ONE LAW FOR THE TWO: while the body holds what both
/// want, the rail has what it wants and the list the rest; narrower, the
/// two give way together, each in the share it has to give, and come to
/// their least at one width. ↩️The rail kept 128 whatever the body, the
/// list gave all of it, and a panel under 221 scrolled sideways.
///
/// ⚠️A list that wants no more than its least — bare tips (H37) — gives
/// nothing, so the rail stands still for as long as the body holds the two:
/// its edge is where the tips stand, and a rail that moved by a share of
/// every step had them creeping (F-726).
double brushRailWidthIn(
  double width, {
  required LibraryColumn rail,
  required LibraryColumn list,
}) {
  final short = rail.wants + list.wants - width;
  final railGives = rail.wants - rail.least;
  final gives = railGives + (list.wants - list.least);
  if (short <= 0 || gives <= 0) {
    return rail.wants;
  }
  return rail.wants - railGives * math.min(1.0, short / gives);
}
