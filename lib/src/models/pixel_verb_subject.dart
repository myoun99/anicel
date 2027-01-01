/// WHAT the two PIXEL verbs — 색 변환 and 픽셀 비우기 — would act on right now.
///
/// 🗣️유저 2027-01-01: 「서있거나 선택한 대상에 라고 확장하면될듯. 모두적용」 —
/// the range's cels, else the picked LAYER rows' cels at the playhead, else
/// the cel stood on.
///
/// ↩️It was 「조작은 무조건 서있는 레이어에 조작하게 하는거야. 그러니
/// 선택범위 있으면 그거 전부, 아니면 서있는곳」 (유저 2026-08-26), and picked
/// rows were no rung. What that was said of still holds: a picked LANE is no
/// layer row, and recolours no drawing of its layer — 「프로퍼티행에
/// 서있는데도 레이어 그림에 적용하게한거 아니지?」.
///
/// ⛔The enum names the TIME axis only. The SPACE axis is a separate law and
/// is not a rung here: 「선택 있으면 그 영역, 없으면 전체(페이스트보드 포함)」,
/// which the user has now said three times (③·⑤·색 변환) — it applies to every
/// cel this ladder names, whichever rung produced it.
///
/// Stated once, here, so the buttons, their tooltips and their enablement
/// cannot drift from what the press actually does.
enum PixelVerbSubject {
  /// A live frame-range selection: every cel in its (frame × row) block.
  range,

  /// No range, and layer rows are picked: each one's cel at the playhead —
  /// or lines of the layer panel: what each holds.
  rows,

  /// Neither: the one cel where you are standing.
  standing,

  /// No cel this verb may touch; the buttons dim.
  ///
  /// ⛔Dimmed, never hidden (「없다가 생기는 UI 금지」).
  nothing,
}
