import '../../models/layer_sections.dart' show TimelineSection;
import 'timeline_section_runs.dart';

/// HOW MANY ROWS A SECTION PIN KEEPS IN VIEW — counted from the end the
/// sections stand at, along [runsFromTheEnd]: the timeline's top (camera,
/// then SE), the X-sheet's right end (camera, then SE; F-689-Q3 「X시트도
/// 같은 법으로 열을 고정」). Those rows stay in view while the rest scroll
/// under them.
///
/// 🗣️F-689 (유저 2026-12-10): 「각 버튼 위에 섹션 고정 버튼 넣음 … 동작은
/// 엑셀이나 구글스프레드시트 행/열 고정이랑 똑같음. 스크롤해도 항상
/// 표시되는거고」.
///
/// THE ONE ANSWER every surface reads: which rows stand frozen, and
/// nothing else, is decided here.
///
/// ⚠️The freeze is ONE LINE, as Excel's is: it falls under the last of the
/// leading sections that is pinned, so a pinned SE takes the camera rows
/// over it along. That is F-689-Q4's recommendation, asked after the
/// user's correction of Q2 (「아니 답변 정정 엑셀처럼 위에 붙도록」) — its
/// answer decides it, here.
///
/// Only the LEADING runs count: the sections stand in their order from the
/// end, and the first drawing run ends them — a camera row a folder holds
/// among the drawing rows is no part of a section at the end. A hidden
/// section draws no rows, so it has no run here, pinned or not (F-689-Q1).
int timelineFrozenRowCount(
  Iterable<TimelineSectionRun> runsFromTheEnd,
  Set<TimelineSection> pinned,
) {
  var rows = 0;
  var frozen = 0;
  for (final run in runsFromTheEnd) {
    if (run.section == TimelineSection.drawing) {
      break;
    }
    rows += run.rowCount;
    if (pinned.contains(run.section)) {
      frozen = rows;
    }
  }
  return frozen;
}
