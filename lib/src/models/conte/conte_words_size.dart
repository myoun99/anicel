/// How large a conte cell writes its words, in points on its paper.
///
/// 🗣️I-215 (유저 2026-12-10): 「콘티용지패널의 용지서식설정쪽에서 내용/대사의
/// 글자 크기, 폰트 변경가능하게… 글자 크기는 내용이랑 대사만 적용하는
/// 동작이도록」 — so the format window sets the ACTION and DIALOGUE words'
/// size (`TimesheetInfo.conteWordsSize`), and every other word on the sheet
/// keeps its own.
library;

/// A cell's ACTION and DIALOGUE size until the format window says another,
/// and always the size its fixed lines are written at: they are the
/// camera's lines over the ACTION words, not the words typed there.
const double conteCellTextSize = 8.5;

/// The smallest and the largest the format window sets the words at, a
/// half point a step.
const double conteWordsSizeMin = 5;
const double conteWordsSizeMax = 16;
